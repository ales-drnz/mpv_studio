import 'package:material_ui/material_ui.dart';

import '../ui/glyphs.dart';
import '../ui/tokens.dart';
import '../ui/widgets/focus_ring.dart';
import '../ui/widgets/meta_line.dart';
import 'dock_info.dart';
import 'track_report.dart';

/// A card of the Info tab: its title and note, its rows, the box of a
/// long value. On a [phone] the board's larger rows (32 high, 14 and 13)
/// and [actions] under the box.
class InfoCardView extends StatelessWidget {
  const InfoCardView(this.card, {super.key, this.phone = false, this.actions});

  final InfoCard card;
  final bool phone;
  final Widget? actions;

  @override
  Widget build(BuildContext context) {
    final head = Tokens.label.copyWith(
      fontSize: phone ? 12.5 : 11.5,
      fontWeight: FontWeight.w600,
      color: Tokens.fgFaint,
    );
    return Container(
      margin: EdgeInsets.only(bottom: phone ? 0 : 8),
      padding: const EdgeInsets.all(4),
      decoration: ShapeDecoration(
        // A phone's page sits on the chrome: white on white in light.
        color: phone ? Tokens.cardOnChrome : Tokens.surface,
        shape: Tokens.shape(Tokens.rMd),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 10, 8, 4),
            child: Row(
              children: [
                Semantics(header: true, child: Text(card.title, style: head)),
                // The note at the end of the head, as the board's.
                if (card.note case (final text, final color))
                  Expanded(
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        // A coloured note says a state: a dot before it.
                        if (color != Tokens.fgFaint) ...[
                          Container(
                            width: 6,
                            height: 6,
                            decoration: BoxDecoration(
                              color: color,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 6),
                        ],
                        Flexible(
                          child: MetaLine.text(
                            text,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Tokens.numeric.copyWith(
                              fontSize: 11,
                              fontWeight: FontWeight.w500,
                              color: color,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          for (final (k, v) in card.rows)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: SizedBox(
                height: phone ? 32 : 30,
                child: Row(
                  children: [
                    SizedBox(
                      width: 104,
                      child: Text(
                        k,
                        style: Tokens.body.copyWith(
                          fontSize: phone ? 14 : 13,
                          color: Tokens.fgDim,
                        ),
                      ),
                    ),
                    Expanded(
                      child: MetaLine.text(
                        v,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.end,
                        style: Tokens.numeric.copyWith(
                          fontSize: phone ? 13 : 12.5,
                          fontWeight: phone ? FontWeight.w400 : null,
                          color: Tokens.fg,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          if (card.box case final b?)
            Container(
              margin: phone
                  ? const EdgeInsets.fromLTRB(8, 2, 8, 8)
                  : const EdgeInsets.fromLTRB(8, 2, 8, 8),
              padding: phone
                  ? const EdgeInsets.symmetric(horizontal: 12, vertical: 10)
                  : const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: ShapeDecoration(
                // On the phone's card: where it shares the inset's tone
                // (light), the box takes the white back.
                color: phone && Tokens.cardOnChrome == Tokens.inset
                    ? Tokens.surface
                    : Tokens.inset,
                shape: Tokens.shape(phone ? Tokens.rSm : 10),
              ),
              child: SelectableText(
                b,
                style: Tokens.numeric.copyWith(
                  fontSize: phone ? 12 : 11.5,
                  fontWeight: phone ? FontWeight.w500 : null,
                  height: 1.5,
                  color: Tokens.fgDim,
                ),
              ),
            ),
          if (actions case final a?)
            Padding(padding: const EdgeInsets.fromLTRB(8, 0, 8, 8), child: a),
        ],
      ),
    );
  }
}

/// A small button of the panel: 32 high, its icon and label; tonal, or
/// plain text.
class InfoButton extends StatelessWidget {
  const InfoButton({
    super.key,
    required this.glyph,
    required this.label,
    required this.onTap,
    this.tonal = false,
  });

  final Glyph glyph;
  final String label;
  final VoidCallback onTap;
  final bool tonal;

  @override
  Widget build(BuildContext context) {
    final fg = tonal ? Tokens.onTonal : Tokens.fg;
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: FocusRing(
        shape: Tokens.pill,
        child: Material(
          color: tonal ? Tokens.tonal : Colors.transparent,
          shape: Tokens.pill,
          child: InkWell(
            onTap: onTap,
            customBorder: Tokens.pill,
            child: Container(
              height: 32,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 8,
                children: [
                  GlyphIcon(glyph, size: 16, color: fg),
                  Text(
                    label,
                    style: Tokens.label.copyWith(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: fg,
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
