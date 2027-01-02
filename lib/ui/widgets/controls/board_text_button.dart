import 'package:material_ui/material_ui.dart';

import '../../glyphs.dart';
import '../../tokens.dart';
import '../focus_ring.dart';

/// A text button of the board (`tbtn`): 32 high, the glyph and the label.
class BoardTextButton extends StatelessWidget {
  const BoardTextButton({
    super.key,
    required this.label,
    required this.onTap,
    this.glyph,
    this.trailingGlyph,
    this.tonal = false,
    this.height = 32,
  });

  final double height;

  final String label;
  final Glyph? glyph, trailingGlyph;
  final VoidCallback? onTap;
  final bool tonal;

  @override
  Widget build(BuildContext context) {
    // Off, a tonal button goes grey and a text button faint.
    final off = onTap == null;
    final fg = off
        ? Tokens.fgFaint
        : tonal
        ? Tokens.onTonal
        : Tokens.fg;
    return Semantics(
      container: true,
      button: true,
      enabled: !off,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: FocusRing(
        child: Material(
          color: !tonal
              ? Colors.transparent
              : off
              ? Tokens.surface3
              : Tokens.tonal,
          shape: Tokens.pill,
          child: InkWell(
            onTap: onTap,
            customBorder: Tokens.pill,
            child: Container(
              height: height,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 6,
                children: [
                  if (glyph != null) GlyphIcon(glyph!, size: 16, color: fg),
                  Text(
                    label,
                    style: Tokens.body.copyWith(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: fg,
                    ),
                  ),
                  if (trailingGlyph != null)
                    GlyphIcon(trailingGlyph!, size: 16, color: fg),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
