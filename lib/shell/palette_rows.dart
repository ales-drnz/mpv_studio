import 'package:material_ui/material_ui.dart';

import '../ui/commands.dart';
import '../ui/glyphs.dart';
import '../ui/tokens.dart';
import '../ui/widgets/edge_hairline.dart';
import '../ui/widgets/key_cap.dart';
import '../ui/widgets/meta_line.dart';
import 'command_palette_host.dart';

/// The heading of a group of results.
class PaletteGroupHead extends StatelessWidget {
  const PaletteGroupHead({super.key, required this.group, this.count});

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
class PaletteItemRow extends StatelessWidget {
  const PaletteItemRow({
    super.key,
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
class PaletteChoiceRow extends StatelessWidget {
  const PaletteChoiceRow({
    super.key,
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
            height: PaletteItemRow.height,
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
class PaletteFoot extends StatelessWidget {
  const PaletteFoot({super.key, required this.shown, required this.total});

  final int shown;
  final int total;

  static const double height = 40;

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
      height: height,
      padding: const EdgeInsets.symmetric(horizontal: 18),
      foregroundDecoration: EdgeHairline(Tokens.line, top: true),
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
