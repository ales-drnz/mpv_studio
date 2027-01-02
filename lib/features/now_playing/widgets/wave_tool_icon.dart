import 'package:material_ui/material_ui.dart';

import '../../../ui/glyphs.dart';
import '../../../ui/tokens.dart';
import '../../../ui/widgets/focus_ring.dart';

/// A small icon button of a card's toolbar: [size] across, washed when
/// [on].
class WaveToolIcon extends StatelessWidget {
  const WaveToolIcon({
    super.key,
    this.size = 32,
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.on = false,
    this.toggle = false,
  });

  final double size;
  final Glyph icon;
  final String tooltip;
  final VoidCallback? onTap;
  final bool on;

  /// Reads as a switch to a screen reader.
  final bool toggle;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: tooltip,
    toggled: toggle ? on : null,
    excludeSemantics: true,
    onTap: onTap,
    child: Tooltip(
      message: tooltip,
      child: FocusRing(
        shape: const CircleBorder(),
        child: Material(
          color: on ? Tokens.accentWash : Colors.transparent,
          shape: const CircleBorder(),
          child: InkWell(
            onTap: onTap,
            customBorder: const CircleBorder(),
            child: SizedBox.square(
              dimension: size,
              child: Center(
                child: GlyphIcon(
                  icon,
                  size: size >= 40 ? 20 : 18,
                  color: onTap == null
                      ? Tokens.fgFaint
                      : on
                      ? Tokens.fg
                      : Tokens.fgDim,
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
