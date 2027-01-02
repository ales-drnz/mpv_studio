import 'package:material_ui/material_ui.dart';

import '../../../ui/tokens.dart';
import '../../../ui/widgets/meta_line.dart';
import '../../../util/reactive.dart';
import 'board_loudness.dart';
import 'board_ppm.dart';
import 'board_sound.dart';
import 'meter_parts.dart';

/// The meter card: the pictures of the sound, the PPM and the loudness, side
/// by side, 16 apart, a hairline after the picture.
class MeterCard extends StatelessWidget {
  const MeterCard({super.key});

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
    decoration: ShapeDecoration(
      color: Tokens.surface,
      shape: Tokens.shape(Tokens.rLg),
    ),
    child: LayoutBuilder(
      builder: (context, card) => Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 16,
        children: [
          const Expanded(child: LiveArea(child: BoardSound())),
          Container(width: 1, color: Tokens.line),
          // The figures beside the bars where the picture keeps its room.
          if (card.maxWidth >= 720)
            const SizedBox(
              width: BoardPpm.wideWidth,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  MeterHead('Level${metaSeparator}dBFS'),
                  Expanded(child: LiveArea(child: BoardPpm(narrow: false))),
                ],
              ),
            )
          else
            const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                MeterHead('Level${metaSeparator}dBFS'),
                Expanded(
                  child: SizedBox(
                    width: BoardPpm.narrowWidth,
                    child: LiveArea(child: BoardPpm()),
                  ),
                ),
              ],
            ),
          const SizedBox(
            width: 132,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                MeterHead('Loudness${metaSeparator}LUFS'),
                Expanded(child: LiveArea(child: BoardLoudness())),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}
