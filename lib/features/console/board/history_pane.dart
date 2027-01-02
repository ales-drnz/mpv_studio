import 'package:material_ui/material_ui.dart';

import '../../../ui/glyphs.dart';
import '../../../ui/layout/layout.dart';
import '../../../ui/tokens.dart';
import '../../../ui/widgets/meta_line.dart';
import '../../../util/redact.dart';
import '../command_history.dart';
import 'side_text.dart';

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
                child: Text('Pinned', style: sideHeading),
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
              child: Text('Today', style: sideHeading),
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
    // The line itself keeps its password: running it again needs it.
    final shown = redactSecrets(widget.line);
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
        label: shown,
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
                          shown,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: sideMono,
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
