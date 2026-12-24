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
import '../ui/widgets/meta_line.dart';

/// The id of the command that opens the palette.
const String paletteCommandId = 'palette.open';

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

/// A row of the result list: a group's heading, an entry, or one of the
/// choices of the open entry.
sealed class _Row {
  const _Row();
}

class _Heading extends _Row {
  const _Heading(this.group, this.count);

  final PaletteGroup group;
  final int count;
}

class _Entry extends _Row {
  const _Entry(this.item, this.groupIndex);

  final PaletteItem item;
  final int groupIndex;
}

class _Choice extends _Row {
  const _Choice(this.choice, this.groupIndex);

  final PaletteChoice choice;
  final int groupIndex;
}

class _CommandPaletteHostState extends State<CommandPaletteHost> {
  final _portal = OverlayPortalController();
  final _query = TextEditingController();
  final _field = FocusNode(debugLabel: 'Command palette');
  final _scroll = ScrollController();
  VoidCallback? _unregister;
  FocusNode? _returnFocus;

  PaletteScope _scope = PaletteScope.everything;
  List<PaletteGroup> _commandGroups = const [];
  final Map<PaletteSource, PaletteGroup?> _found = {};
  int _generation = 0;
  Timer? _debounce;

  /// The sources have not all answered the query yet.
  bool _asking = false;

  /// The entry whose choices show, by title.
  String? _expanded;
  List<_Row> _rows = const [];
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
    _debounce?.cancel();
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
        glyph: Glyphs.search,
        shortcut: paletteShortcut,
        run: _open,
      ),
    );
  }

  void _onRegistry() {
    if (_portal.isShowing) _search();
  }

  String get _text => _query.text.trim();

  bool _wants(PaletteScope s) =>
      _scope == PaletteScope.everything || _scope == s;

  static List<String> _keysOf(SingleActivator a) =>
      shortcutLabel(a).replaceAll('+', ' ').split(' ');

  PaletteItem _itemOf(StudioCommand c) {
    final a = c.shortcut;
    return PaletteItem(
      title: c.label,
      detail: c.detail?.call() ?? c.group,
      glyph: c.glyph,
      keys: a == null ? const [] : _keysOf(a),
      value: c.value?.call(),
      choices: c.choices,
      enabled: c.enabled,
      run: c.run,
    );
  }

  /// The commands for the query: "?" lists the keys, ">" leaves them to
  /// mpv.
  List<PaletteGroup> _commands() {
    final q = _text;
    if (q.startsWith('>') || !_wants(PaletteScope.commands)) return const [];
    final all = widget.registry.all.where((c) => c.id != paletteCommandId);
    if (q == '?') {
      return [
        PaletteGroup('Shortcuts', [
          for (final c in all)
            if (c.shortcut != null) _itemOf(c),
        ]),
      ];
    }
    final found = widget.registry
        .search(q)
        .where((c) => c.id != paletteCommandId)
        .toList();
    if (found.isEmpty) return const [];
    return [
      PaletteGroup('Commands', [for (final c in found) _itemOf(c)]),
    ];
  }

  void _search() {
    _commandGroups = _commands();
    _expanded = null;
    _asking = widget.registry.sources.isNotEmpty;
    _rebuild(resetIndex: true);
    _debounce?.cancel();
    final generation = ++_generation;
    final q = _text;
    _debounce = Timer(const Duration(milliseconds: 120), () async {
      for (final source in widget.registry.sources) {
        if (!_wants(source.scope) &&
            !(q.startsWith('>') && source.scope == PaletteScope.mpv)) {
          _found.remove(source);
          continue;
        }
        PaletteGroup? group;
        try {
          group = await source.search(q);
        } catch (_) {
          group = null;
        }
        if (!mounted || generation != _generation) return;
        _found[source] = group;
        _rebuild();
      }
      _asking = false;
      _rebuild();
    });
  }

  /// Lays the groups out as rows, the open entry's choices under it.
  void _rebuild({bool resetIndex = false}) {
    final groups = [
      ..._commandGroups,
      for (final s in widget.registry.sources)
        if (_found[s] case final g? when g.items.isNotEmpty) g,
    ];
    final rows = <_Row>[];
    for (final (gi, g) in groups.indexed) {
      rows.add(_Heading(g, g.items.length));
      for (final item in g.items) {
        rows.add(_Entry(item, gi));
        if (item.title == _expanded && item.choices != null) {
          for (final c in item.choices!()) {
            rows.add(_Choice(c, gi));
          }
        }
      }
    }
    if (!mounted) return;
    setState(() {
      _rows = rows;
      if (resetIndex || _index >= rows.length || rows[_index] is _Heading) {
        _index = rows
            .indexWhere((r) => r is _Entry && r.item.enabled)
            .clamp(0, rows.isEmpty ? 0 : rows.length - 1);
      }
    });
  }

  int get _shown => _rows.whereType<_Entry>().length;

  int get _total =>
      widget.registry.all.length -
      1 +
      [
        for (final s in widget.registry.sources) s.size ?? 0,
      ].fold(0, (a, b) => a + b);

  void _open() {
    if (_portal.isShowing) {
      _field.requestFocus();
      return;
    }
    _returnFocus = FocusManager.instance.primaryFocus;
    _query.clear();
    _scope = PaletteScope.everything;
    _search();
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
    _debounce?.cancel();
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

  void _activate(int i, {bool alt = false}) {
    if (i < 0 || i >= _rows.length) return;
    switch (_rows[i]) {
      case _Entry(:final item):
        if (!item.enabled) return;
        if (item.choices != null) {
          setState(
            () => _expanded = _expanded == item.title ? null : item.title,
          );
          _rebuild();
          return;
        }
        // Every entry closes the palette first, then runs on the page.
        _runLater(alt ? (item.runAlt ?? item.run) : item.run);
      case _Choice(:final choice):
        _runLater(choice.run);
      case _Heading():
        return;
    }
  }

  bool _selectable(_Row r) => switch (r) {
    _Entry(:final item) => item.enabled,
    _Choice() => true,
    _Heading() => false,
  };

  void _move(int delta) {
    if (_rows.isEmpty) return;
    var i = _index;
    for (var n = 0; n < _rows.length; n++) {
      i = (i + delta) % _rows.length;
      if (i < 0) i += _rows.length;
      if (_selectable(_rows[i])) break;
    }
    setState(() => _index = i);
    _reveal(i);
  }

  /// The first entry of the next group.
  void _nextGroup() {
    if (_rows.isEmpty) return;
    for (var n = 1; n <= _rows.length; n++) {
      final i = (_index + n) % _rows.length;
      if (_rows[i] is _Heading) {
        for (var k = i + 1; k < _rows.length; k++) {
          if (_selectable(_rows[k])) {
            setState(() => _index = k);
            _reveal(k);
            return;
          }
        }
      }
    }
  }

  double _heightOf(_Row r) =>
      r is _Heading ? _GroupHead.height : _ItemRow.height + _ItemRow.gap;

  void _reveal(int i) {
    if (!_scroll.hasClients) return;
    var top = 6.0;
    for (var k = 0; k < i; k++) {
      top += _heightOf(_rows[k]);
    }
    final h = _heightOf(_rows[i]);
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
            icon: s == _scope ? Icons.check_rounded : null,
          ),
      ],
    );
    if (picked == null || !mounted) return;
    setState(() => _scope = picked);
    _search();
    _field.requestFocus();
  }

  Widget _overlay(BuildContext context) {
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
        _footHeight -
        Tokens.s16;
    var listH = 14.0;
    for (final r in _rows) {
      listH += _heightOf(r);
    }
    listH = math.min(listH, math.max(_ItemRow.height, room));
    final q = _text;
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
                  _field_(context),
                  if (_rows.isEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
                      child: Text(
                        q.isEmpty
                            ? 'Nothing to search yet'
                            : _asking
                            ? 'Searching…'
                            : 'Nothing matches “$q”',
                        semanticsLabel: _asking ? null : 'Nothing matches $q',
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
                        itemCount: _rows.length,
                        // A gap under each row but the headings, as
                        // between the sidebar's.
                        itemBuilder: (context, i) => _rows[i] is _Heading
                            ? _row(i, q)
                            : Padding(
                                padding: const EdgeInsets.only(
                                  bottom: _ItemRow.gap,
                                ),
                                child: _row(i, q),
                              ),
                      ),
                    ),
                  _Foot(shown: _shown, total: _total),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    return Positioned(top: at.dy, left: at.dx, width: width, child: panel);
  }

  Widget _row(int i, String q) => switch (_rows[i]) {
    _Heading(:final group, :final count) => _GroupHead(
      group: group,
      count: group.title == 'Commands' ? count : null,
    ),
    _Entry(:final item) => _ItemRow(
      item: item,
      query: q.startsWith('>') ? q.substring(1).trim() : q,
      selected: i == _index,
      open: item.title == _expanded,
      onTap: () {
        setState(() => _index = i);
        _activate(i);
      },
      onHover: () {
        if (i != _index && item.enabled) {
          setState(() => _index = i);
        }
      },
    ),
    _Choice(:final choice) => _ChoiceRow(
      choice: choice,
      selected: i == _index,
      onTap: () => _activate(i),
      onHover: () {
        if (i != _index) setState(() => _index = i);
      },
    ),
  };

  static const double _fieldHeight = 60;
  static const double _footHeight = 40;

  Widget _field_(BuildContext context) => Container(
    height: _fieldHeight,
    padding: const EdgeInsets.only(left: 18, right: 14),
    foregroundDecoration: const _Hairline(top: false),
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
                  _activate(_index, alt: true),
            },
            child: TextField(
              controller: _query,
              focusNode: _field,
              style: Tokens.body.copyWith(fontSize: 17),
              cursorColor: Tokens.fg,
              cursorWidth: 2,
              textInputAction: TextInputAction.go,
              onSubmitted: (_) {
                _activate(_index);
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
            label: 'Search in: ${_scope.label}',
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
                      _scope.label,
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

class _Hairline extends Decoration {
  const _Hairline({required this.top});

  final bool top;

  @override
  BoxPainter createBoxPainter([VoidCallback? onChanged]) =>
      _HairlinePainter(top);
}

class _HairlinePainter extends BoxPainter {
  _HairlinePainter(this.top);

  final bool top;

  @override
  void paint(Canvas canvas, Offset offset, ImageConfiguration configuration) {
    final size = configuration.size;
    if (size == null) return;
    canvas.drawRect(
      Rect.fromLTWH(
        offset.dx,
        top ? offset.dy : offset.dy + size.height - 1,
        size.width,
        1,
      ),
      Paint()..color = Tokens.line,
    );
  }
}

class _GroupHead extends StatelessWidget {
  const _GroupHead({required this.group, this.count});

  final PaletteGroup group;
  final int? count;

  static const double height = 31;

  @override
  Widget build(BuildContext context) {
    final style = Tokens.label.copyWith(
      fontSize: 11.5,
      fontWeight: FontWeight.w600,
      color: Tokens.fgFaint,
    );
    final note = group.note ?? (count == null ? null : '$count');
    return SizedBox(
      height: height,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
        child: Semantics(
          header: true,
          child: Row(
            spacing: 8,
            children: [
              if (group.hint case final h?) ...[
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(group.title, style: style),
                    MetaRule(style: style),
                    Text('type', style: style),
                  ],
                ),
                KeyCap(h, fontSize: 10.5),
                Text('to run a command', style: style),
              ] else
                Text(group.title, style: style),
              const Spacer(),
              // Roboto Mono has no arrow: drawn.
              if (note != null && note.startsWith('→ ')) ...[
                GlyphIcon(
                  Glyphs.arrowRight,
                  size: 11,
                  strokeWidth: 2,
                  color: Tokens.fgFaint,
                ),
                Text(
                  note.substring(2),
                  style: Tokens.numeric.copyWith(
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                    color: Tokens.fgFaint,
                  ),
                ),
              ] else if (note != null)
                MetaLine.text(
                  note,
                  overflow: TextOverflow.clip,
                  style: Tokens.numeric.copyWith(
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                    color: Tokens.fgFaint,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A result: 44 high, its icon on a 28 tile (in the accent when picked),
/// its title with the words found in bold and underlined, the line
/// beside it, and on the right its keys, its value or its note.
class _ItemRow extends StatelessWidget {
  const _ItemRow({
    required this.item,
    required this.query,
    required this.selected,
    required this.open,
    required this.onTap,
    required this.onHover,
  });

  final PaletteItem item;
  final String query;
  final bool selected;
  final bool open;
  final VoidCallback onTap;
  final VoidCallback onHover;

  static const double height = 44;

  /// The space under each row, as between the sidebar's.
  static const double gap = Tokens.s4;

  List<InlineSpan> _title(TextStyle base) {
    final t = item.title;
    final words = query.toLowerCase().split(RegExp(r'\s+'))
      ..removeWhere((w) => w.isEmpty);
    final lower = t.toLowerCase();
    for (final w in words) {
      final at = lower.indexOf(w);
      if (at < 0) continue;
      return [
        TextSpan(text: t.substring(0, at)),
        TextSpan(
          text: t.substring(at, at + w.length),
          style: base.copyWith(
            fontWeight: FontWeight.w700,
            decoration: TextDecoration.underline,
            decorationColor: Tokens.fgDim,
            decorationThickness: 2,
          ),
        ),
        TextSpan(text: t.substring(at + w.length)),
      ];
    }
    return [TextSpan(text: t)];
  }

  @override
  Widget build(BuildContext context) {
    final enabled = item.enabled;
    final base = (item.mono ? Tokens.numeric : Tokens.body).copyWith(
      fontSize: item.mono ? 13 : 14,
      fontWeight: FontWeight.w500,
      color: enabled ? Tokens.fg : Tokens.fgFaint,
    );
    final lead =
        item.lead ??
        Container(
          width: 28,
          height: 28,
          alignment: Alignment.center,
          decoration: ShapeDecoration(
            color: selected ? Tokens.accent : Tokens.surface3,
            shape: Tokens.shape(Tokens.rXs),
          ),
          child: item.glyph == null
              ? null
              : GlyphIcon(
                  item.glyph!,
                  size: 16,
                  color: selected ? Tokens.onAccent : Tokens.fgDim,
                ),
        );
    final right = <Widget>[
      if (item.keys.isNotEmpty)
        Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 4,
          children: [for (final k in item.keys) KeyCap(k)],
        ),
      if (item.value case final v?)
        Text(
          v,
          style: Tokens.numeric.copyWith(fontSize: 12, color: Tokens.fgDim),
        ),
      if (item.choices != null)
        GlyphIcon(
          open ? Glyphs.chevronDown : Glyphs.chevronRight,
          size: 16,
          color: Tokens.fgDim,
        ),
      if (item.note case final n?)
        MetaLine.text(
          n,
          overflow: TextOverflow.clip,
          style: Tokens.numeric.copyWith(fontSize: 11, color: Tokens.fgDim),
        ),
    ];
    return Semantics(
      button: true,
      enabled: enabled,
      selected: selected,
      expanded: item.choices == null ? null : open,
      label: [
        item.title,
        if (item.detail case final d?) metaSpoken(d),
      ].join(', '),
      value: item.value,
      hint: item.keys.isEmpty ? null : item.keys.join(' '),
      excludeSemantics: true,
      onTap: enabled ? onTap : null,
      child: MouseRegion(
        onHover: (_) => onHover(),
        child: Material(
          color: selected ? Tokens.surface3 : Colors.transparent,
          shape: Tokens.shape(Tokens.rSm),
          child: InkWell(
            onTap: enabled ? onTap : null,
            customBorder: Tokens.shape(Tokens.rSm),
            child: SizedBox(
              height: height,
              child: Padding(
                padding: const EdgeInsets.only(left: 8, right: 12),
                child: Row(
                  spacing: 12,
                  children: [
                    SizedBox(
                      width: 28,
                      height: 28,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(Tokens.rXs),
                        child: lead,
                      ),
                    ),
                    // The title at its width (three fifths at most), then
                    // its line in the dim tone on the same baseline.
                    Expanded(
                      child: LayoutBuilder(
                        builder: (context, c) {
                          final title = TextSpan(
                            children: _title(base),
                            style: base,
                          );
                          return Row(
                            crossAxisAlignment: CrossAxisAlignment.baseline,
                            textBaseline: TextBaseline.alphabetic,
                            children: [
                              ConstrainedBox(
                                constraints: BoxConstraints(
                                  maxWidth: item.detail == null
                                      ? c.maxWidth
                                      : c.maxWidth * 0.6,
                                ),
                                child: Text.rich(
                                  title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              if (item.detail case final d?) ...[
                                const SizedBox(width: 10),
                                Expanded(
                                  child: MetaLine.text(
                                    d,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: Tokens.body.copyWith(
                                      fontSize: 12.5,
                                      color: Tokens.fgDim,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          );
                        },
                      ),
                    ),
                    ...right,
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// One choice of the open entry, under it.
class _ChoiceRow extends StatelessWidget {
  const _ChoiceRow({
    required this.choice,
    required this.selected,
    required this.onTap,
    required this.onHover,
  });

  final PaletteChoice choice;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onHover;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: choice.selected,
    label: choice.label,
    excludeSemantics: true,
    onTap: onTap,
    child: MouseRegion(
      onHover: (_) => onHover(),
      child: Material(
        color: selected ? Tokens.surface3 : Colors.transparent,
        shape: Tokens.shape(Tokens.rSm),
        child: InkWell(
          onTap: onTap,
          customBorder: Tokens.shape(Tokens.rSm),
          child: SizedBox(
            height: _ItemRow.height,
            child: Padding(
              padding: const EdgeInsets.only(left: 48, right: 12),
              child: Row(
                spacing: 10,
                children: [
                  SizedBox(
                    width: 16,
                    child: choice.selected
                        ? GlyphIcon(Glyphs.check, size: 16, color: Tokens.fg)
                        : null,
                  ),
                  Text(choice.label, style: Tokens.body.copyWith(fontSize: 14)),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// The keys that drive the palette, and how many actions it shows.
class _Foot extends StatelessWidget {
  const _Foot({required this.shown, required this.total});

  final int shown;
  final int total;

  @override
  Widget build(BuildContext context) {
    final style = Tokens.body.copyWith(fontSize: 12, color: Tokens.fgDim);
    Widget hint(List<String> keys, String what) => Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 6,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 4,
          children: [for (final k in keys) KeyCap(k)],
        ),
        Text(what, style: style),
      ],
    );
    return Container(
      height: 40,
      padding: const EdgeInsets.symmetric(horizontal: 18),
      foregroundDecoration: const _Hairline(top: true),
      child: ExcludeSemantics(
        child: Row(
          spacing: 16,
          children: [
            // A narrow window keeps the count and clips the last keys.
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                physics: const NeverScrollableScrollPhysics(),
                child: Row(
                  spacing: 16,
                  children: [
                    hint(const ['↑', '↓'], 'move'),
                    hint(const ['↵'], 'run'),
                    hint(const ['Tab'], 'next group'),
                    hint(const ['>'], 'mpv'),
                    hint(const ['?'], 'shortcuts'),
                  ],
                ),
              ),
            ),
            Text(
              '$shown of $total actions',
              style: Tokens.numeric.copyWith(
                fontSize: 11,
                color: Tokens.fgFaint,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A key or a chord as the keyboard shows it: mono text in a small
/// rounded cap. In the palette, the sidebar's search field and tooltips.
class KeyCap extends StatelessWidget {
  const KeyCap(
    this.label, {
    super.key,
    this.fontSize = 11,
    this.fill,
    this.ink,
  });

  final String label;
  final double fontSize;

  /// The cap and its text, when it sits on a fill of its own (the first
  /// run's accent card).
  final Color? fill, ink;

  /// Keys whose sign Roboto Mono lacks: drawn instead.
  static final _drawn = {
    '↑': Glyphs.arrowUpKey,
    '↓': Glyphs.arrowDownKey,
    '↵': Glyphs.enterKey,
  };

  @override
  Widget build(BuildContext context) {
    final ink = this.ink ?? Tokens.fgDim;
    final style = Tokens.numeric.copyWith(fontSize: fontSize, color: ink);
    final drawn = _drawn[label];
    // Two drawn keys in one cap: "↑ ↓".
    final pair = label.split(' ');
    final drawnPair =
        drawn == null && pair.length > 1 && pair.every(_drawn.containsKey);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: ShapeDecoration(
        color: fill ?? Tokens.surface4,
        shape: Tokens.shape(6),
      ),
      child: drawnPair
          ? SizedBox(
              height: fontSize * 1.3,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 3,
                children: [
                  for (final k in pair)
                    GlyphIcon(
                      _drawn[k]!,
                      size: fontSize,
                      strokeWidth: 2.4,
                      color: ink,
                    ),
                ],
              ),
            )
          : drawn == null
          ? Text(label, style: style)
          : SizedBox(
              height: fontSize * 1.3,
              child: Center(
                widthFactor: 1,
                child: GlyphIcon(
                  drawn,
                  size: fontSize,
                  strokeWidth: 2.4,
                  color: ink,
                ),
              ),
            ),
    );
  }
}
