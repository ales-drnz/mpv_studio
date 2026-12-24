import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../shell/command_palette.dart' show KeyCap;
import '../../../ui/glyphs.dart';
import '../../../ui/layout/layout.dart';
import '../../../ui/tokens.dart';
import '../../../ui/widgets/focus_ring.dart';
import '../../../ui/widgets/meta_line.dart';
import '../console_runner.dart' show kConsoleHelp;

/// The tabs of the Console's side panel.
enum ConsoleSideTab { reference, history, watches }

/// The side panel's width.
const double kConsoleSideWidth = 340;

TextStyle get _h3 => Tokens.body.copyWith(
  fontSize: 11.5,
  height: 16 / 11.5,
  fontWeight: FontWeight.w600,
  color: Tokens.fgFaint,
);

TextStyle get _mono => Tokens.numeric.copyWith(
  fontSize: 12.5,
  height: 18 / 12.5,
  fontWeight: FontWeight.w400,
  color: Tokens.fg,
);

/// The side panel: its tabs, then the tab's page.
class ConsoleSide extends StatelessWidget {
  const ConsoleSide({
    super.key,
    required this.tab,
    required this.onTab,
    required this.history,
    required this.watches,
    required this.child,
  });

  final ConsoleSideTab tab;
  final ValueChanged<ConsoleSideTab> onTab;
  final int history, watches;
  final Widget child;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: Tokens.bg,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          height: 48,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: FittedBox(
            // With larger text the tabs shrink to the panel rather than overflow it.
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: ConsoleTabs(
              tab: tab,
              onTab: (t) => onTab(t!),
              history: history,
              watches: watches,
            ),
          ),
        ),
        Container(height: 1, color: Tokens.line),
        Expanded(child: child),
      ],
    ),
  );
}

/// The Console's tabs in a row, each with its count. On a phone the log is
/// the first of them ([withLog]), picked when [tab] is null.
class ConsoleTabs extends StatelessWidget {
  const ConsoleTabs({
    super.key,
    required this.tab,
    required this.onTab,
    required this.history,
    required this.watches,
    this.withLog = false,
  });

  final ConsoleSideTab? tab;

  /// Null for the log.
  final ValueChanged<ConsoleSideTab?> onTab;
  final int history, watches;
  final bool withLog;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    spacing: 2,
    children: [
      if (withLog)
        _Tab(
          glyph: Glyphs.console,
          label: 'Log',
          on: tab == null,
          onTap: () => onTab(null),
        ),
      _Tab(
        glyph: Glyphs.book,
        label: 'Reference',
        on: tab == ConsoleSideTab.reference,
        onTap: () => onTab(ConsoleSideTab.reference),
      ),
      _Tab(
        glyph: Glyphs.history,
        label: 'History',
        count: history,
        on: tab == ConsoleSideTab.history,
        onTap: () => onTab(ConsoleSideTab.history),
      ),
      _Tab(
        glyph: Glyphs.eye,
        label: 'Watches',
        count: watches,
        on: tab == ConsoleSideTab.watches,
        onTap: () => onTab(ConsoleSideTab.watches),
      ),
    ],
  );
}

class _Tab extends StatelessWidget {
  const _Tab({
    required this.glyph,
    required this.label,
    required this.on,
    required this.onTap,
    this.count,
  });

  final Glyph glyph;
  final String label;
  final bool on;
  final int? count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    // Under a finger the picked tab alone keeps its icon: the four names
    // fit a phone's width.
    final touch = context.layout.isTouch;
    final shape = Tokens.shape(touch ? 20 : 16);
    final ink = on ? Tokens.onAccentContainer : Tokens.fgDim;
    return Semantics(
      button: true,
      selected: on,
      label: count == null ? label : '$label, $count',
      excludeSemantics: true,
      onTap: onTap,
      child: FocusRing(
        shape: shape,
        child: Material(
          color: on ? Tokens.accentContainer : Colors.transparent,
          shape: shape,
          child: InkWell(
            onTap: onTap,
            customBorder: shape,
            child: Container(
              height: touch ? 40 : 32,
              padding: EdgeInsets.symmetric(horizontal: touch ? 12 : 9),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 7,
                children: [
                  if (!touch || on) GlyphIcon(glyph, size: 16, color: ink),
                  Text(
                    label,
                    style: Tokens.body.copyWith(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: ink,
                    ),
                  ),
                  if (count != null)
                    Text(
                      '$count',
                      style: Tokens.numeric.copyWith(
                        fontSize: 11,
                        color: on ? Tokens.onAccentContainer : Tokens.fgFaint,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// What the Reference says about the word under the cursor.
@immutable
class ReferenceInfo {
  const ReferenceInfo({
    required this.name,
    required this.kind,
    this.doc,
    this.facts = const [],
    this.example,
    this.link,
  });

  final String name;

  /// Under the name: what it is and how it is used.
  final String kind;
  final String? doc;

  /// Type, Range, Now…
  final List<(String, String)> facts;
  final String? example;

  /// The setting that changes it: "Output › Sample rate".
  final String? link;
}

/// The Reference tab: the word under the cursor, the keys, and the help
/// folded at the foot.
class ReferencePane extends StatelessWidget {
  const ReferencePane({
    super.key,
    required this.info,
    required this.onCopy,
    required this.onLink,
    required this.helpOpen,
    required this.onHelp,
  });

  final ReferenceInfo? info;
  final ValueChanged<String> onCopy;
  final VoidCallback onLink;
  final bool helpOpen;
  final VoidCallback onHelp;

  @override
  Widget build(BuildContext context) {
    final i = info;
    final small = Tokens.body.copyWith(fontSize: 12.5, height: 16 / 12.5);
    // The right 18 goes inside the scroll view, where its bar runs.
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 12, 0, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.only(right: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('Under the cursor', style: _h3),
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                    decoration: ShapeDecoration(
                      color: Tokens.surface,
                      shape: Tokens.shape(Tokens.rMd),
                    ),
                    child: i == null
                        ? Text(
                            'Type a command or a property: what it takes and '
                            'what it does show here.',
                            style: Tokens.body.copyWith(
                              fontSize: 13,
                              height: 1.5,
                              color: Tokens.fgDim,
                            ),
                          )
                        : _card(i, small),
                  ),
                  const SizedBox(height: 14),
                  if (!context.layout.isTouch) ...[
                    Text('Keys', style: _h3),
                    const SizedBox(height: 14),
                    for (final (k, what) in const [
                      ('Enter', 'Run the line'),
                      ('Tab', 'Complete commands, properties, values'),
                      ('↑ ↓', 'Recall earlier lines (History)'),
                      ('Ctrl L', 'Clear the log, with Undo'),
                      ('F3', 'Next search match'),
                    ])
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Row(
                          children: [
                            SizedBox(
                              width: 63,
                              child: Align(
                                alignment: Alignment.centerLeft,
                                child: KeyCap(k),
                              ),
                            ),
                            Expanded(
                              child: Text(
                                what,
                                style: small.copyWith(color: Tokens.fgDim),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                  if (helpOpen) ...[
                    const SizedBox(height: 8),
                    for (final p in kConsoleHelp)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Text(
                          p,
                          style: Tokens.body.copyWith(
                            fontSize: 12.5,
                            height: 1.5,
                            color: Tokens.fgDim,
                          ),
                        ),
                      ),
                  ],
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: Container(height: 1, color: Tokens.line),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: Semantics(
              button: true,
              expanded: helpOpen,
              label: 'Quoting, hooks, Player API routing',
              excludeSemantics: true,
              onTap: onHelp,
              child: Material(
                type: MaterialType.transparency,
                shape: Tokens.shape(Tokens.rXs),
                child: InkWell(
                  onTap: onHelp,
                  customBorder: Tokens.shape(Tokens.rXs),
                  child: Container(
                    height: context.layout.isTouch ? 48 : 36,
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Row(
                      spacing: 8,
                      children: [
                        GlyphIcon(Glyphs.notice, size: 16, color: Tokens.fgDim),
                        Expanded(
                          child: Text(
                            'Quoting, hooks, Player API routing',
                            style: Tokens.body.copyWith(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: Tokens.fgDim,
                            ),
                          ),
                        ),
                        GlyphIcon(
                          helpOpen ? Glyphs.chevronUp : Glyphs.chevronDown,
                          size: 16,
                          color: Tokens.fgDim,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _card(ReferenceInfo i, TextStyle small) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(
        i.name,
        style: _mono.copyWith(fontSize: 14, fontWeight: FontWeight.w600),
      ),
      const SizedBox(height: 2),
      MetaLine.text(
        i.kind,
        style: _mono.copyWith(color: Tokens.fgDim),
        maxLines: null,
        overflow: TextOverflow.clip,
      ),
      if (i.doc != null) ...[
        const SizedBox(height: 8),
        Text(
          i.doc!,
          style: Tokens.body.copyWith(
            fontSize: 13,
            height: 1.5,
            color: Tokens.fgDim,
          ),
        ),
      ],
      if (i.facts.isNotEmpty) ...[
        const SizedBox(height: 10),
        for (final (k, v) in i.facts)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 82,
                  child: Text(k, style: small.copyWith(color: Tokens.fgFaint)),
                ),
                Expanded(child: _arrowed(v, _mono.copyWith(height: 16 / 12.5))),
              ],
            ),
          ),
      ],
      if (i.example != null) ...[
        const SizedBox(height: 6),
        Semantics(
          button: true,
          label: 'Copy ${i.example}',
          excludeSemantics: true,
          onTap: () => onCopy(i.example!),
          child: Material(
            color: Tokens.inset,
            shape: Tokens.shape(Tokens.rXs),
            child: InkWell(
              onTap: () => onCopy(i.example!),
              customBorder: Tokens.shape(Tokens.rXs),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 7,
                ),
                child: Row(
                  children: [
                    Expanded(child: Text(i.example!, style: _mono)),
                    GlyphIcon(Glyphs.copySys, size: 14, color: Tokens.fgDim),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
      if (i.link != null) ...[
        const SizedBox(height: 12),
        Semantics(
          link: true,
          label: 'Open ${i.link} in Settings',
          excludeSemantics: true,
          onTap: onLink,
          child: Material(
            type: MaterialType.transparency,
            shape: Tokens.shape(Tokens.rXs),
            child: InkWell(
              onTap: onLink,
              customBorder: Tokens.shape(Tokens.rXs),
              child: Row(
                spacing: 8,
                children: [
                  GlyphIcon(Glyphs.settings, size: 16, color: Tokens.fg),
                  Text(
                    i.link!,
                    style: Tokens.body.copyWith(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  GlyphIcon(Glyphs.chevronRight, size: 16, color: Tokens.fg),
                ],
              ),
            ),
          ),
        ),
      ],
    ],
  );
}

/// A line run in the Console, with how it went.
@immutable
class HistoryItem {
  const HistoryItem({
    required this.line,
    required this.at,
    required this.ok,
    required this.summary,
  });

  final String line;
  final DateTime at;
  final bool ok;

  /// What it answered, in a few words.
  final String summary;
}

/// The History tab: a filter, the lines pinned, then the lines run, the
/// newest first, each with how it went. A click puts it in the field;
/// Run and the pin show on hover, and always under touch.
class HistoryPane extends StatelessWidget {
  const HistoryPane({
    super.key,
    required this.items,
    required this.pinned,
    required this.filter,
    required this.onPick,
    required this.onRun,
    required this.onPin,
  });

  /// Newest first.
  final List<HistoryItem> items;
  final List<String> pinned;
  final TextEditingController filter;
  final ValueChanged<String> onPick, onRun, onPin;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: filter,
      builder: (context, _) {
        final q = filter.text.trim().toLowerCase();
        bool keep(String l) => q.isEmpty || l.toLowerCase().contains(q);
        final pins = pinned.where(keep).toList();
        final runs = items.where((i) => keep(i.line)).toList();
        return ListView(
          padding: const EdgeInsets.all(12),
          children: [
            _FilterField(controller: filter, hint: 'Filter history'),
            if (pins.isNotEmpty) ...[
              const SizedBox(height: 6),
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 10, 10, 2),
                child: Text('Pinned', style: _h3),
              ),
              for (final p in pins)
                Padding(
                  padding: const EdgeInsets.only(top: Tokens.s4),
                  child: _HistoryRow(
                    key: ValueKey('pinned $p'),
                    line: p,
                    pinned: true,
                    onPick: () => onPick(p),
                    onRun: () => onRun(p),
                    onPin: () => onPin(p),
                  ),
                ),
            ],
            const SizedBox(height: 6),
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 10, 10, 2),
              child: Text('Today', style: _h3),
            ),
            if (runs.isEmpty)
              Padding(
                padding: const EdgeInsets.all(10),
                child: Text(
                  q.isEmpty
                      ? 'The lines you run show here.'
                      : 'No line matches.',
                  style: Tokens.body.copyWith(
                    fontSize: 12.5,
                    color: Tokens.fgFaint,
                  ),
                ),
              ),
            for (final i in runs)
              Padding(
                padding: const EdgeInsets.only(top: Tokens.s4),
                child: _HistoryRow(
                  key: ObjectKey(i),
                  line: i.line,
                  item: i,
                  pinned: pinned.contains(i.line),
                  onPick: () => onPick(i.line),
                  onRun: () => onRun(i.line),
                  onPin: () => onPin(i.line),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _FilterField extends StatelessWidget {
  const _FilterField({required this.controller, required this.hint});

  final TextEditingController controller;
  final String hint;

  @override
  Widget build(BuildContext context) {
    final style = Tokens.body.copyWith(fontSize: 13);
    return Container(
      height: context.layout.isTouch ? 44 : 36,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: ShapeDecoration(
        color: Tokens.surface3,
        shape: Tokens.shape(Tokens.rSm),
      ),
      child: Row(
        spacing: 8,
        children: [
          GlyphIcon(Glyphs.search, size: 16, color: Tokens.fgFaint),
          Expanded(
            child: TextField(
              controller: controller,
              style: style,
              cursorColor: Tokens.accent,
              decoration: InputDecoration(
                isCollapsed: true,
                filled: false,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                contentPadding: EdgeInsets.zero,
                hintText: hint,
                hintStyle: style.copyWith(color: Tokens.fgFaint),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _HistoryRow extends StatefulWidget {
  const _HistoryRow({
    super.key,
    required this.line,
    required this.pinned,
    required this.onPick,
    required this.onRun,
    required this.onPin,
    this.item,
  });

  final String line;
  final HistoryItem? item;
  final bool pinned;
  final VoidCallback onPick, onRun, onPin;

  @override
  State<_HistoryRow> createState() => _HistoryRowState();
}

class _HistoryRowState extends State<_HistoryRow> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final i = widget.item;
    final shape = Tokens.shape(10);
    final time = i == null
        ? null
        : '${i.at.hour.toString().padLeft(2, '0')}:'
              '${i.at.minute.toString().padLeft(2, '0')}:'
              '${i.at.second.toString().padLeft(2, '0')}';
    final small = Tokens.body.copyWith(fontSize: 12, color: Tokens.fgDim);
    final touch = context.layout.isTouch;
    final acts = _hover || touch;
    Widget trailing;
    if (acts) {
      trailing = Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 4,
        children: [
          _SmallButton(
            label: 'Run',
            glyph: Glyphs.chevronRight,
            onTap: widget.onRun,
          ),
          _SmallIcon(
            glyph: Glyphs.pushpin,
            tooltip: widget.pinned ? 'Unpin' : 'Pin',
            on: widget.pinned,
            onTap: widget.onPin,
          ),
        ],
      );
    } else if (i == null || widget.pinned && i.summary.isEmpty) {
      trailing = GlyphIcon(Glyphs.pushpin, size: 13, color: Tokens.fgFaint);
    } else {
      trailing = Text(
        time!,
        style: Tokens.numeric.copyWith(
          fontSize: 11,
          fontWeight: FontWeight.w400,
          color: Tokens.fgFaint,
        ),
      );
    }
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: Semantics(
        button: true,
        label: widget.line,
        onTap: widget.onPick,
        child: Material(
          color: _hover ? Tokens.surface3 : Colors.transparent,
          shape: shape,
          child: InkWell(
            onTap: widget.onPick,
            customBorder: shape,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          widget.line,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: _mono,
                        ),
                      ),
                      const SizedBox(width: 8),
                      trailing,
                    ],
                  ),
                  if (i != null) ...[
                    const SizedBox(height: 2),
                    Row(
                      spacing: 6,
                      children: [
                        GlyphIcon(
                          i.ok ? Glyphs.check : Glyphs.close,
                          size: 13,
                          color: i.ok ? Tokens.green : Tokens.red,
                        ),
                        Expanded(
                          child: MetaLine(
                            [if (acts) ?time, i.summary],
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: small,
                          ),
                        ),
                      ],
                    ),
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

class _SmallButton extends StatelessWidget {
  const _SmallButton({
    required this.label,
    required this.glyph,
    required this.onTap,
  });

  final String label;
  final Glyph glyph;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final touch = context.layout.isTouch;
    return Material(
      color: Tokens.tonal,
      shape: Tokens.pill,
      child: InkWell(
        onTap: onTap,
        customBorder: Tokens.pill,
        child: Container(
          height: touch ? 40 : 26,
          padding: EdgeInsets.symmetric(horizontal: touch ? 12 : 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 2,
            children: [
              Text(
                label,
                style: Tokens.body.copyWith(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: Tokens.onTonal,
                ),
              ),
              GlyphIcon(glyph, size: 14, color: Tokens.onTonal),
            ],
          ),
        ),
      ),
    );
  }
}

class _SmallIcon extends StatelessWidget {
  const _SmallIcon({
    required this.glyph,
    required this.tooltip,
    required this.on,
    required this.onTap,
  });

  final Glyph glyph;
  final String tooltip;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: tooltip,
    child: Material(
      type: MaterialType.transparency,
      shape: const CircleBorder(),
      child: InkWell(
        onTap: onTap,
        customBorder: const CircleBorder(),
        child: SizedBox.square(
          dimension: context.layout.isTouch ? 40 : 26,
          child: Center(
            child: GlyphIcon(
              glyph,
              size: context.layout.isTouch ? 18 : 14,
              color: on ? Tokens.fg : Tokens.fgDim,
            ),
          ),
        ),
      ),
    ),
  );
}

/// A property watched, its value now, and whether it just changed.
@immutable
class WatchItem {
  const WatchItem({
    required this.name,
    required this.value,
    this.fraction,
    this.changed = false,
  });

  final String name;
  final String value;

  /// How full, 0 to 1, for a value with a bound (the cache ahead).
  final double? fraction;

  /// Changed within the last 600 ms: it flashes.
  final bool changed;
}

/// The Watches tab: properties and their values as they change, and a
/// field to watch one more.
class WatchesPane extends StatefulWidget {
  const WatchesPane({
    super.key,
    required this.items,
    required this.onAdd,
    required this.onMenu,
  });

  final List<WatchItem> items;
  final ValueChanged<String> onAdd;

  /// A right-click on a watch, or a tap under touch, at a global
  /// position.
  final void Function(String name, Rect at) onMenu;

  @override
  State<WatchesPane> createState() => _WatchesPaneState();
}

class _WatchesPaneState extends State<WatchesPane> {
  bool _adding = false;
  final _field = TextEditingController();
  final _focus = FocusNode();

  @override
  void dispose() {
    _field.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _start() {
    setState(() => _adding = true);
    WidgetsBinding.instance.addPostFrameCallback((_) => _focus.requestFocus());
  }

  void _done([String? name]) {
    final n = (name ?? '').trim();
    if (n.isNotEmpty) widget.onAdd(n);
    _field.clear();
    setState(() => _adding = false);
  }

  @override
  Widget build(BuildContext context) {
    final touch = context.layout.isTouch;
    return CallbackShortcuts(
      // Not while the name is typed: a W in it is a letter.
      bindings: {
        if (!_adding) const SingleActivator(LogicalKeyboardKey.keyW): _start,
      },
      child: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          for (final w in widget.items)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: GestureDetector(
                onSecondaryTapUp: (d) =>
                    widget.onMenu(w.name, d.globalPosition & Size.zero),
                onTapUp: touch
                    ? (d) => widget.onMenu(w.name, d.globalPosition & Size.zero)
                    : null,
                onLongPressStart: (d) =>
                    widget.onMenu(w.name, d.globalPosition & Size.zero),
                child: Semantics(
                  label: '${w.name}, ${w.value}',
                  child: Container(
                    padding: EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: touch ? 14 : 9,
                    ),
                    decoration: ShapeDecoration(
                      color: Tokens.surface,
                      shape: Tokens.shape(Tokens.rSm),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                w.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Tokens.numeric.copyWith(
                                  fontSize: 12.5,
                                  color: Tokens.fgDim,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              padding: EdgeInsets.symmetric(
                                horizontal: w.changed ? 6 : 0,
                              ),
                              decoration: ShapeDecoration(
                                color: w.changed
                                    ? Tokens.green.withValues(alpha: 0.18)
                                    : Colors.transparent,
                                shape: Tokens.shape(6),
                              ),
                              child: Text(
                                w.value,
                                style: Tokens.numeric.copyWith(
                                  fontSize: 13.5,
                                  color: Tokens.fg,
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (w.fraction != null) ...[
                          const SizedBox(height: 6),
                          SizedBox(
                            height: 4,
                            child: CustomPaint(
                              painter: _BarPainter(
                                w.fraction!,
                                Tokens.surface4,
                                Tokens.green,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          if (_adding)
            Container(
              height: touch ? 48 : 40,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              decoration: ShapeDecoration(
                color: Tokens.surface2,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(Tokens.rSm),
                  side: BorderSide(
                    color: Tokens.accent,
                    width: 2,
                    strokeAlign: BorderSide.strokeAlignInside,
                  ),
                ),
              ),
              alignment: Alignment.centerLeft,
              child: CallbackShortcuts(
                bindings: {
                  const SingleActivator(LogicalKeyboardKey.escape): _done,
                },
                child: TextField(
                  controller: _field,
                  focusNode: _focus,
                  onSubmitted: _done,
                  style: _mono,
                  cursorColor: Tokens.accent,
                  autocorrect: false,
                  decoration: InputDecoration(
                    isCollapsed: true,
                    filled: false,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    contentPadding: EdgeInsets.zero,
                    hintText: 'Property name, Enter to watch',
                    hintStyle: _mono.copyWith(color: Tokens.fgFaint),
                  ),
                ),
              ),
            )
          else
            Semantics(
              button: true,
              label: 'Watch a property',
              excludeSemantics: true,
              onTap: _start,
              child: Material(
                color: Tokens.inset,
                shape: Tokens.shape(Tokens.rSm),
                child: InkWell(
                  onTap: _start,
                  customBorder: Tokens.shape(Tokens.rSm),
                  child: Container(
                    height: touch ? 48 : 40,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Row(
                      spacing: 8,
                      children: [
                        GlyphIcon(Glyphs.plus, size: 16, color: Tokens.fgFaint),
                        Expanded(
                          child: Text(
                            'Watch a property…',
                            style: Tokens.body.copyWith(
                              fontSize: 13,
                              color: Tokens.fgFaint,
                            ),
                          ),
                        ),
                        if (!touch) const KeyCap('W'),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 12, 4, 0),
            child: Text(
              touch
                  ? 'Tap a value to copy or set it.'
                  : 'Right-click a value to copy or set it.',
              style: Tokens.body.copyWith(
                fontSize: 12,
                height: 1.5,
                color: Tokens.fgFaint,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _BarPainter extends CustomPainter {
  const _BarPainter(this.fraction, this.track, this.fill);

  final double fraction;
  final Color track, fill;

  @override
  void paint(Canvas canvas, Size size) {
    final r = Radius.circular(size.height / 2);
    canvas.drawRRect(
      RRect.fromRectAndRadius(Offset.zero & size, r),
      Paint()..color = track,
    );
    final w = size.width * fraction.clamp(0, 1);
    if (w <= 0) return;
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(0, 0, w, size.height), r),
      Paint()..color = fill,
    );
  }

  @override
  bool shouldRepaint(_BarPainter old) =>
      old.fraction != fraction || old.track != track || old.fill != fill;
}

/// [text] with its arrows drawn: Roboto Mono has no →.
Widget _arrowed(String text, TextStyle style) {
  final parts = text.split(' → ');
  return Text.rich(
    TextSpan(
      style: style,
      children: [
        for (final (i, p) in parts.indexed) ...[
          if (i > 0) ...[
            const TextSpan(text: ' '),
            WidgetSpan(
              alignment: PlaceholderAlignment.middle,
              child: GlyphIcon(
                Glyphs.arrowRight,
                size: 11,
                strokeWidth: 2,
                color: style.color,
              ),
            ),
            const TextSpan(text: ' '),
          ],
          TextSpan(text: p),
        ],
      ],
    ),
  );
}
