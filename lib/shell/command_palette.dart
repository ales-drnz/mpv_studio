import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../ui/commands.dart';
import '../ui/glyphs.dart';
import '../ui/layout/adaptive_menu.dart';
import '../ui/tokens.dart';
import '../ui/widgets/edge_hairline.dart';
import '../ui/widgets/key_cap.dart';
import 'palette_rows.dart';
import 'palette_search.dart';

export '../ui/widgets/key_cap.dart';
export 'palette_search.dart' show paletteCommandId;

/// The palette's own shortcut: Ctrl+K, Cmd+K on Apple platforms.
SingleActivator get paletteShortcut =>
    SingleActivator(LogicalKeyboardKey.keyK, control: !_apple, meta: _apple);

bool get _apple =>
    defaultTargetPlatform == TargetPlatform.macOS ||
    defaultTargetPlatform == TargetPlatform.iOS;

/// Hosts the command palette over [child], as the design board draws
/// it: it opens from the sidebar's "Search or run…" field (where it was
/// looked for), 700 wide; a field with the scope it searches, then the
/// results in groups (the commands, with their keys, values and choices;
/// the library of the connected servers; the settings with their values;
/// mpv's own commands, with ">"), then the keys that drive it. Ctrl+K
/// opens it (it registers that command itself), as does anything that
/// invokes [paletteCommandId].
///
/// It is not a dialog: there is no barrier and nothing behind it stops.
/// The arrows pick a result, Enter runs it (Ctrl+Enter queues a track),
/// Tab goes to the next group, Escape or a click outside closes it, and
/// the focus goes back where it was. An entry with choices opens them in
/// place.
class CommandPaletteHost extends StatefulWidget {
  const CommandPaletteHost({
    super.key,
    required this.registry,
    required this.child,
  });

  final CommandRegistry registry;
  final Widget child;

  /// The palette's width at most, and its distance from the window's top
  /// when there is no field to open from.
  static const double maxWidth = 700;
  static const double top = 64;

  /// The sidebar's search field, which the palette opens over.
  static final anchor = GlobalKey(debugLabel: 'palette anchor');

  /// Whether the palette shows (the field it opens from lights up).
  static final showing = ValueNotifier<bool>(false);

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

  late final _search = PaletteSearch(widget.registry);

  @override
  void initState() {
    super.initState();
    _register();
    _query.addListener(_searchTyped);
    widget.registry.addListener(_onRegistry);
  }

  @override
  void didUpdateWidget(CommandPaletteHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.registry != widget.registry) {
      _unregister?.call();
      oldWidget.registry.removeListener(_onRegistry);
      widget.registry.addListener(_onRegistry);
      _search.registry = widget.registry;
      _register();
    }
  }

  @override
  void dispose() {
    widget.registry.removeListener(_onRegistry);
    _unregister?.call();
    _search.dispose();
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
        glyph: Glyphs.search,
        shortcut: paletteShortcut,
        run: _open,
      ),
    );
  }

  void _onRegistry() {
    if (_portal.isShowing) _searchTyped();
  }

  void _searchTyped() => _search.search(text: _query.text);

  void _open() {
    if (_portal.isShowing) {
      _field.requestFocus();
      return;
    }
    _returnFocus = FocusManager.instance.primaryFocus;
    _query.clear();
    _search.search(text: '', scope: PaletteScope.everything);
    _portal.show();
    CommandPaletteHost.showing.value = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (mounted && _portal.isShowing) _field.requestFocus();
    });
  }

  void _close() {
    if (!_portal.isShowing) return;
    _portal.hide();
    CommandPaletteHost.showing.value = false;
    _search.stop();
    final back = _returnFocus;
    _returnFocus = null;
    if (back != null && back.context != null && back.canRequestFocus) {
      back.requestFocus();
    } else {
      _field.unfocus(disposition: UnfocusDisposition.previouslyFocusedChild);
    }
  }

  bool _boundElsewhere(KeyEvent event) {
    final keys = HardwareKeyboard.instance;
    for (final c in widget.registry.all) {
      final a = c.shortcut;
      if (c.id == paletteCommandId || a == null || !c.bindShortcut) continue;
      if (a.accepts(event, keys)) return true;
    }
    return false;
  }

  /// Closes, then runs [action] once the focus is back on the page.
  void _runLater(VoidCallback action) {
    _close();
    SchedulerBinding.instance.addPostFrameCallback((_) => action());
  }

  void _activate(int i, {bool alt = false}) =>
      // Every entry closes the palette first, then runs on the page.
      _search.activate(i, _runLater, alt: alt);

  void _move(int delta) {
    _search.move(delta);
    _reveal(_search.index);
  }

  void _nextGroup() {
    _search.nextGroup();
    _reveal(_search.index);
  }

  static double _heightOf(PaletteRow r) => r is PaletteHeading
      ? PaletteGroupHead.height
      : PaletteItemRow.height + PaletteItemRow.gap;

  void _reveal(int i) {
    final rows = _search.rows;
    if (!_scroll.hasClients || rows.isEmpty) return;
    var top = 6.0;
    for (var k = 0; k < i; k++) {
      top += _heightOf(rows[k]);
    }
    final h = _heightOf(rows[i]);
    final view = _scroll.position.viewportDimension;
    final at = _scroll.offset;
    if (top < at) {
      _scroll.jumpTo(top);
    } else if (top + h > at + view) {
      _scroll.jumpTo(top + h - view);
    }
  }

  Future<void> _pickScope(BuildContext context) async {
    final at = menuAnchor(context);
    final picked = await showStudioMenu<PaletteScope>(
      context,
      position: at,
      items: [
        for (final s in PaletteScope.values)
          StudioMenuItem(
            value: s,
            label: s.label,
            icon: s == _search.scope ? Icons.check_rounded : null,
          ),
      ],
    );
    if (picked == null || !mounted) return;
    _search.search(scope: picked);
    _field.requestFocus();
  }

  Widget _overlay(BuildContext context) => ListenableBuilder(
    listenable: _search,
    builder: (context, _) => _panel(context),
  );

  Widget _panel(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final width = math.min(
      CommandPaletteHost.maxWidth,
      size.width - 2 * Tokens.s12,
    );
    // Over the sidebar's field when it shows; else at the top, centred.
    final anchorBox =
        CommandPaletteHost.anchor.currentContext?.findRenderObject()
            as RenderBox?;
    final Offset at;
    if (anchorBox != null && anchorBox.attached && anchorBox.hasSize) {
      final o = anchorBox.localToGlobal(Offset.zero);
      at = Offset(o.dx, o.dy - 4);
    } else {
      at = Offset(
        (size.width - width) / 2,
        math.min(CommandPaletteHost.top, size.height * 0.1),
      );
    }
    final room =
        size.height -
        MediaQuery.viewInsetsOf(context).bottom -
        at.dy -
        _fieldHeight -
        PaletteFoot.height -
        Tokens.s16;
    final rows = _search.rows;
    var listH = 14.0;
    for (final r in rows) {
      listH += _heightOf(r);
    }
    listH = math.min(listH, math.max(PaletteItemRow.height, room));
    final q = _search.query;
    final panel = TapRegion(
      onTapOutside: (_) => _close(),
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
              color: Tokens.popover,
              shape: Tokens.shape(Tokens.rLg),
              clipBehavior: Clip.antiAlias,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _fieldRow(context),
                  if (rows.isEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
                      child: Text(
                        q.isEmpty
                            ? 'Nothing to search yet'
                            : _search.asking
                            ? 'Searching…'
                            : 'Nothing matches “$q”',
                        semanticsLabel: _search.asking
                            ? null
                            : 'Nothing matches $q',
                        style: Tokens.body.copyWith(color: Tokens.fgDim),
                      ),
                    )
                  else
                    SizedBox(
                      height: listH,
                      child: ListView.builder(
                        controller: _scroll,
                        // The right 12 is the scroll bar's gutter.
                        padding: const EdgeInsets.fromLTRB(
                          8,
                          6,
                          Tokens.scrollGutter,
                          8,
                        ),
                        itemCount: rows.length,
                        // A gap under each row but the headings, as
                        // between the sidebar's.
                        itemBuilder: (context, i) => rows[i] is PaletteHeading
                            ? _row(i, rows[i], q)
                            : Padding(
                                padding: const EdgeInsets.only(
                                  bottom: PaletteItemRow.gap,
                                ),
                                child: _row(i, rows[i], q),
                              ),
                      ),
                    ),
                  PaletteFoot(shown: _search.shown, total: _search.total),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    return Positioned(top: at.dy, left: at.dx, width: width, child: panel);
  }

  Widget _row(int i, PaletteRow row, String q) => switch (row) {
    PaletteHeading(:final group) => PaletteGroupHead(
      group: group,
      count: group.title == 'Commands' ? group.items.length : null,
    ),
    PaletteEntry(:final item) => PaletteItemRow(
      item: item,
      query: q.startsWith('>') ? q.substring(1).trim() : q,
      selected: i == _search.index,
      open: _search.isOpen(item),
      onTap: () {
        _search.pick(i);
        _activate(i);
      },
      onHover: () {
        if (item.enabled) _search.pick(i);
      },
    ),
    PaletteOption(:final choice) => PaletteChoiceRow(
      choice: choice,
      selected: i == _search.index,
      onTap: () => _activate(i),
      onHover: () => _search.pick(i),
    ),
  };

  static const double _fieldHeight = 60;

  Widget _fieldRow(BuildContext context) => Container(
    height: _fieldHeight,
    padding: const EdgeInsets.only(left: 18, right: 14),
    foregroundDecoration: EdgeHairline(Tokens.line, top: false),
    child: Row(
      spacing: 12,
      children: [
        GlyphIcon(Glyphs.search, size: 22, color: Tokens.fg),
        Expanded(
          child: CallbackShortcuts(
            bindings: {
              const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
                  _move(1),
              const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
                  _move(-1),
              const SingleActivator(LogicalKeyboardKey.escape): _close,
              const SingleActivator(LogicalKeyboardKey.tab): _nextGroup,
              SingleActivator(
                LogicalKeyboardKey.enter,
                control: !_apple,
                meta: _apple,
              ): () =>
                  _activate(_search.index, alt: true),
            },
            child: TextField(
              controller: _query,
              focusNode: _field,
              style: Tokens.body.copyWith(fontSize: 17),
              cursorColor: Tokens.fg,
              cursorWidth: 2,
              textInputAction: TextInputAction.go,
              onSubmitted: (_) {
                _activate(_search.index);
                if (_portal.isShowing) _field.requestFocus();
              },
              onEditingComplete: () {},
              decoration: InputDecoration(
                isCollapsed: true,
                filled: false,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                hintText: 'Search or run a command',
                hintStyle: Tokens.body.copyWith(
                  fontSize: 17,
                  color: Tokens.fgFaint,
                ),
              ),
            ),
          ),
        ),
        Builder(
          builder: (context) => Semantics(
            button: true,
            label: 'Search in: ${_search.scope.label}',
            excludeSemantics: true,
            onTap: () => _pickScope(context),
            child: InkWell(
              onTap: () => _pickScope(context),
              customBorder: Tokens.shape(Tokens.rXs),
              child: Container(
                height: 30,
                padding: const EdgeInsets.only(left: 10, right: 8),
                decoration: ShapeDecoration(
                  color: Tokens.surface3,
                  shape: Tokens.shape(Tokens.rXs),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 4,
                  children: [
                    Text(
                      _search.scope.label,
                      style: Tokens.label.copyWith(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: Tokens.fgDim,
                      ),
                    ),
                    GlyphIcon(
                      Glyphs.chevronDown,
                      size: 16,
                      color: Tokens.fgDim,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        const ExcludeSemantics(child: KeyCap('Esc')),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => OverlayPortal(
    controller: _portal,
    overlayChildBuilder: _overlay,
    child: widget.child,
  );
}
