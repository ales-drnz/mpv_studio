import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../ui/tokens.dart';
import '../../../ui/widgets/meta_line.dart';
import '../../../util/reactive.dart';
import '../widgets/board_loudness.dart';
import '../widgets/board_ppm.dart';
import '../widgets/board_sound.dart';
import '../widgets/meter_parts.dart';

/// The desktop's meters on the phone: the pictures of the sound, the level with
/// its figures, and the loudness, one over the other. The page scrolls to
/// them where the screen is short.
class PhoneMeters extends StatelessWidget {
  const PhoneMeters({super.key});

  @override
  Widget build(BuildContext context) {
    Widget card(Widget child) => Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      decoration: ShapeDecoration(
        color: Tokens.surface,
        shape: Tokens.shape(24),
      ),
      child: child,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        card(
          const SizedBox(
            height: 264,
            child: LiveArea(child: BoardSound(phone: true)),
          ),
        ),
        card(const PhoneReadings()),
      ],
    );
  }
}

/// The level and the loudness as the desktop's card has them, side by
/// side; one over the other on a phone too narrow for both.
class PhoneReadings extends StatelessWidget {
  const PhoneReadings({super.key});

  /// The bars, the two columns of boxes and the room between them.
  static const double _sideBySide = 316;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      const level = MeterHead('Level${metaSeparator}dBFS');
      const loudness = MeterHead('Loudness${metaSeparator}LUFS');
      if (c.maxWidth < _sideBySide) {
        return const Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            level,
            SizedBox(
              height: 180,
              child: LiveArea(child: BoardPpm(narrow: false)),
            ),
            SizedBox(height: 8),
            loudness,
            SizedBox(
              height: 56,
              child: LiveArea(child: BoardLoudness(across: true)),
            ),
          ],
        );
      }
      return SizedBox(
        height: 208,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 10,
          children: [
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  level,
                  Expanded(child: LiveArea(child: BoardPpm(narrow: false))),
                ],
              ),
            ),
            SizedBox(
              // As wide as the level's boxes, which take 124 for their two
              // figures; the head needs 106.
              width: math.min((c.maxWidth - 86) / 2, c.maxWidth - 210),
              child: const Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  loudness,
                  Expanded(child: LiveArea(child: BoardLoudness())),
                ],
              ),
            ),
          ],
        ),
      );
    },
  );
}
