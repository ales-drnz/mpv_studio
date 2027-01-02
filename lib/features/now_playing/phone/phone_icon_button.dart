import 'package:material_ui/material_ui.dart';

import '../../../ui/glyphs.dart';
import '../../../ui/tokens.dart';
import '../../../ui/widgets/focus_ring.dart';

/// A 48 round icon button of the board's phone bars.
class PhoneIconButton extends StatelessWidget {
  const PhoneIconButton({
    super.key,
    required this.glyph,
    required this.tooltip,
    required this.onTap,
    this.size = 20,
    this.diameter = 48,
    this.color,
  });

  final Glyph glyph;
  final String tooltip;
  final VoidCallback? onTap;
  final double size;
  final double diameter;
  final Color? color;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: tooltip,
    excludeSemantics: true,
    onTap: onTap,
    child: Tooltip(
      message: tooltip,
      child: FocusRing(
        shape: const CircleBorder(),
        child: Material(
          type: MaterialType.transparency,
          shape: const CircleBorder(),
          child: InkWell(
            onTap: onTap,
            customBorder: const CircleBorder(),
            child: SizedBox.square(
              dimension: diameter,
              child: Center(
                child: GlyphIcon(glyph, size: size, color: color ?? Tokens.fg),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
