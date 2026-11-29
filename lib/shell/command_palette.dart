import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../ui/commands.dart';
import '../ui/tokens.dart';

/// The id of the command that opens the palette.
const String paletteCommandId = 'palette.open';

/// The palette's own shortcut: Ctrl+K, Cmd+K on Apple platforms.
SingleActivator get paletteShortcut =>
    SingleActivator(LogicalKeyboardKey.keyK, control: !_apple, meta: _apple);

bool get _apple =>
    defaultTargetPlatform == TargetPlatform.macOS ||
    defaultTargetPlatform == TargetPlatform.iOS;

/// Hosts the command palette over [child]: a search field and the
/// commands of [registry] that match it, opened by Ctrl+K (it registers
/// that command itself) or by anything that invokes [paletteCommandId],
/// such as the sidebar's search field.
///
/// It is not a dialog: there is no barrier and nothing behind it stops.
/// The arrows pick a result, Enter runs it, Escape or a click outside
/// closes it, and the focus goes back where it was. Running a command
/// closes the palette first, so the command works on the page as the user
/// left it.
class CommandPaletteHost extends StatefulWidget {
  const CommandPaletteHost({
    super.key,
    required this.registry,
    required this.child,
  });

  final CommandRegistry registry;
  final Widget child;

  /// The palette's width at most, and its distance from the window's top.
  static const double maxWidth = 640;
  static const double top = 64;

  @override
  State<CommandPaletteHost> createState() => _CommandPaletteHostState();
}

class _CommandPaletteHostState extends State<CommandPaletteHost> {
  final _portal = OverlayPortalController();
  final _query = TextEditingController();
  final _field = FocusNode(debugLabel: 'Command palette');
  final _scroll = ScrollController();
  VoidCallback? _unregister;
  FocusNode? _returnFocus;
  List<StudioCommand> _results = const [];
  int _index = 0;

  @override
  void initState() {
    super.initState();
    _register();
    _query.addListener(_search);
    widget.registry.addListener(_onRegistry);
  }

  @override
  void didUpdateWidget(CommandPaletteHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.registry != widget.registry) {
      _unregister?.call();
      oldWidget.registry.removeListener(_onRegistry);
      widget.registry.addListener(_onRegistry);
      _register();
    }
  }

  @override
  void dispose() {
    widget.registry.removeListener(_onRegistry);
    _unregister?.call();
    _query.dispose();
    _field.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _register() {
    _unregister = widget.registry.register(
      StudioCommand(
        id: paletteCommandId,
        label: 'Search or run a command',
        group: 'App',
        icon: Icons.search_rounded,
        shortcut: paletteShortcut,
        run: _open,
      ),
    );
  }

  void _onRegistry() {
    if (_portal.isShowing) _search();
  }

  /// The commands for the query, the palette's own left out.
  void _search() {
    final found = widget.registry
        .search(_query.text)
        .where((c) => c.id != paletteCommandId)
        .toList();
    setState(() {
      _results = _query.text.trim().isEmpty ? _grouped(found) : found;
      _index = _results.isEmpty ? 0 : _firstEnabled();
    });
  }

  /// With no query: by group, in the order the groups first appear.
  static List<StudioCommand> _grouped(List<StudioCommand> all) {
    final groups = <String?, List<StudioCommand>>{};
    for (final c in all) {
      (groups[c.group] ??= []).add(c);
    }
    return [for (final g in groups.values) ...g];
  }

  int _firstEnabled() {
    final i = _results.indexWhere((c) => c.enabled);
    return i < 0 ? 0 : i;
  }

  void _open() {
    if (_portal.isShowing) {
      _field.requestFocus();
      return;
    }
    final focus = FocusManager.instance.primaryFocus;
    // A scope too (a section's page has focus after a switch): it gives
    // the focus back to what it held, or holds it itself.
    _returnFocus = focus;
    _query.clear();
    _search();
    _portal.show();
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (mounted && _portal.isShowing) _field.requestFocus();
    });
  }

  void _close() {
    if (!_portal.isShowing) return;
    _portal.hide();
    final back = _returnFocus;
    _returnFocus = null;
    if (back != null && back.context != null && back.canRequestFocus) {
      back.requestFocus();
    } else {
      _field.unfocus(disposition: UnfocusDisposition.previouslyFocusedChild);
    }
  }

  /// The height of the search field and its padding.
  static const double _fieldHeight = 64;

  /// Whether [event] is the key of a command bound by the shell (not the
  /// palette's own).
  bool _boundElsewhere(KeyEvent event) {
    final keys = HardwareKeyboard.instance;
    for (final c in widget.registry.all) {
      final a = c.shortcut;
      if (c.id == paletteCommandId || a == null || !c.bindShortcut) continue;
      if (a.accepts(event, keys)) return true;
    }
    return false;
  }

  void _run(StudioCommand command) {
    if (!command.enabled) return;
    _close();
    // After the frame: the focus is back on the page by then.
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (command.enabled) command.run();
    });
  }

  void _move(int delta) {
    if (_results.isEmpty) return;
    var i = _index;
    for (var n = 0; n < _results.length; n++) {
      i = (i + delta) % _results.length;
      if (i < 0) i += _results.length;
      if (_results[i].enabled) break;
    }
    setState(() => _index = i);
    _reveal(i);
  }

  void _reveal(int i) {
    if (!_scroll.hasClients) return;
    final top = i * _PaletteRow.height;
    final view = _scroll.position.viewportDimension;
    final at = _scroll.offset;
    if (top < at) {
      _scroll.jumpTo(top);
    } else if (top + _PaletteRow.height > at + view) {
      _scroll.jumpTo(top + _PaletteRow.height - view);
    }
  }

  Widget _overlay(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final width = math.min(
      CommandPaletteHost.maxWidth,
      size.width - 2 * Tokens.s16,
    );
    // As many rows as the window has room for under the field, the soft
    // keyboard aside: at most 8, at least 1.
    final top = math.min(CommandPaletteHost.top, size.height * 0.1);
    final room =
        size.height -
        MediaQuery.viewInsetsOf(context).bottom -
        top -
        _fieldHeight -
        Tokens.s16;
    final rows = math.min(
      _results.length,
      (room / _PaletteRow.height).floor().clamp(1, 8),
    );
    final empty = _results.isEmpty;
    final panel = TapRegion(
      onTapOutside: (_) => _close(),
      // A command's own key (a section key, the side panel) runs it and
      // closes the palette on the way.
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onKeyEvent: (node, event) {
          if (event is KeyDownEvent && _boundElsewhere(event)) _close();
          return KeyEventResult.ignored;
        },
        child: Actions(
          actions: {
            DismissIntent: CallbackAction<DismissIntent>(
              onInvoke: (_) {
                _close();
                return null;
              },
            ),
          },
          child: Semantics(
            container: true,
            explicitChildNodes: true,
            label: 'Command palette',
            child: Material(
              color: Tokens.surface2,
              shape: Tokens.shape(
                Tokens.rLg,
                side: BorderSide(color: Tokens.line2),
              ),
              clipBehavior: Clip.antiAlias,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  CallbackShortcuts(
                    bindings: {
                      const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
                          _move(1),
                      const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
                          _move(-1),
                      const SingleActivator(LogicalKeyboardKey.escape): _close,
                    },
                    child: Padding(
                      padding: const EdgeInsets.all(Tokens.s8),
                      child: TextField(
                        controller: _query,
                        focusNode: _field,
                        style: Tokens.body.copyWith(fontSize: 16),
                        cursorColor: Tokens.accent,
                        textInputAction: TextInputAction.go,
                        onSubmitted: (_) {
                          if (_results.isNotEmpty) _run(_results[_index]);
                        },
                        onEditingComplete: () {},
                        decoration: InputDecoration(
                          hintText: 'Search or run a command',
                          hintStyle: Tokens.body.copyWith(
                            fontSize: 16,
                            color: Tokens.fgFaint,
                          ),
                          prefixIcon: Icon(
                            Icons.search_rounded,
                            color: Tokens.fgDim,
                            size: Tokens.iconMd,
                          ),
                          filled: true,
                          fillColor: Tokens.surface3,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(Tokens.rMd),
                            borderSide: BorderSide.none,
                          ),
                          contentPadding: const EdgeInsets.symmetric(
                            vertical: Tokens.s12,
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (empty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(
                        Tokens.s24,
                        Tokens.s8,
                        Tokens.s24,
                        Tokens.s24,
                      ),
                      child: Text(
                        semanticsLabel:
                            'No command matches ${_query.text.trim()}',
                        'No command matches “${_query.text.trim()}”',
                        style: Tokens.body.copyWith(color: Tokens.fgDim),
                      ),
                    )
                  else
                    SizedBox(
                      height: rows * _PaletteRow.height + Tokens.s8,
                      child: ListView.builder(
                        controller: _scroll,
                        padding: const EdgeInsets.fromLTRB(
                          Tokens.s8,
                          0,
                          Tokens.s8,
                          Tokens.s8,
                        ),
                        itemExtent: _PaletteRow.height,
                        itemCount: _results.length,
                        itemBuilder: (context, i) => _PaletteRow(
                          command: _results[i],
                          selected: i == _index,
                          onTap: () => _run(_results[i]),
                          onHover: () {
                            if (_results[i].enabled && i != _index) {
                              setState(() => _index = i);
                            }
                          },
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    return Positioned(
      top: top,
      left: (size.width - width) / 2,
      width: width,
      child: panel,
    );
  }

  @override
  Widget build(BuildContext context) => OverlayPortal(
    controller: _portal,
    overlayChildBuilder: _overlay,
    child: widget.child,
  );
}

class _PaletteRow extends StatelessWidget {
  const _PaletteRow({
    required this.command,
    required this.selected,
    required this.onTap,
    required this.onHover,
  });

  final StudioCommand command;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onHover;

  static const double height = 44;

  @override
  Widget build(BuildContext context) {
    final enabled = command.enabled;
    final fg = enabled ? Tokens.fg : Tokens.fgFaint;
    final shortcut = command.shortcut;
    return Semantics(
      button: true,
      enabled: enabled,
      selected: selected,
      label: command.label,
      hint: shortcut == null ? null : shortcutLabel(shortcut),
      excludeSemantics: true,
      onTap: enabled ? onTap : null,
      child: MouseRegion(
        onHover: (_) => onHover(),
        child: Material(
          color: selected ? Tokens.accentWash : Colors.transparent,
          shape: Tokens.shape(Tokens.rSm),
          child: InkWell(
            onTap: enabled ? onTap : null,
            customBorder: Tokens.shape(Tokens.rSm),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: Tokens.s12),
              child: Row(
                children: [
                  Icon(
                    command.icon ?? Icons.bolt_rounded,
                    size: Tokens.iconMd,
                    color: enabled ? Tokens.fgDim : Tokens.fgFaint,
                  ),
                  const SizedBox(width: Tokens.s12),
                  Expanded(
                    child: Text(
                      command.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Tokens.body.copyWith(color: fg),
                    ),
                  ),
                  if (command.group != null) ...[
                    const SizedBox(width: Tokens.s12),
                    Text(command.group!, style: Tokens.caption),
                  ],
                  if (shortcut != null) ...[
                    const SizedBox(width: Tokens.s12),
                    KeyCap(shortcutLabel(shortcut)),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A key or a chord as the keyboard shows it: mono text in a small
/// rounded cap. In the palette, the sidebar's search field and tooltips.
class KeyCap extends StatelessWidget {
  const KeyCap(this.label, {super.key, this.fontSize = 11});

  final String label;
  final double fontSize;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
    decoration: ShapeDecoration(color: Tokens.surface4, shape: Tokens.shape(6)),
    child: Text(
      label,
      style: Tokens.numeric.copyWith(fontSize: fontSize, color: Tokens.fgDim),
    ),
  );
}
