import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';

import '../../../ui/glyphs.dart';
import '../../../ui/tokens.dart';
import 'chain_wire.dart';
import 'fx_parts.dart';

/// The loudness meter as a tap on the wire: where the bridge measures.
class MeterTap extends StatelessWidget {
  const MeterTap({
    super.key,
    required this.reading,
    required this.on,
    required this.onMenu,
    this.short = false,
  });

  final ValueListenable<double?>? reading;

  /// The figure alone, as the phone board writes it.
  final bool short;
  final bool on;
  final void Function(Rect at) onMenu;

  @override
  Widget build(BuildContext context) {
    final r = reading;
    if (r == null) return _tile(null);
    return ValueListenableBuilder<double?>(
      valueListenable: r,
      builder: (context, v, _) => _tile(v),
    );
  }

  Widget _tile(double? reading) {
    final figure = reading == null || reading <= -70
        ? Tokens.noValue
        : signed(reading, 1, plus: false);
    final value = short ? figure : 'S $figure LUFS';
    return Semantics(
      container: true,
      label: 'Meter tap: $figure LUFS. Drag to measure elsewhere.',
      excludeSemantics: true,
      child: GestureDetector(
        onSecondaryTapUp: (d) => onMenu(d.globalPosition & Size.zero),
        child: MouseRegion(
          cursor: SystemMouseCursors.grab,
          child: SizedBox(
            height: 30,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                WireNode(
                  size: 16,
                  child: ColoredBox(
                    color: Tokens.surface,
                    child: GlyphIcon(
                      Glyphs.diamond,
                      size: 16,
                      strokeWidth: 2.4,
                      color: on ? Tokens.accent : Tokens.fgFaint,
                    ),
                  ),
                ),
                Positioned.fill(
                  child: DecoratedBox(
                    decoration: ShapeDecoration(
                      color: Tokens.inset,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.only(left: 10, right: 4),
                      child: Row(
                        spacing: 8,
                        children: [
                          Text(
                            'Meter tap',
                            style: Tokens.body.copyWith(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const Spacer(),
                          Text(value, style: fxCap(mono: true)),
                          GlyphIcon(
                            Glyphs.dragDots,
                            size: 16,
                            color: Tokens.fgFaint,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
