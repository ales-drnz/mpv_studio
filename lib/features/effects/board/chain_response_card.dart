import 'package:material_ui/material_ui.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../ui/tokens.dart';
import '../rack_catalog.dart';
import 'board_eq_graph.dart';
import 'fx_parts.dart';
import 'stage_text.dart';

/// The response of the whole chain at the rack's foot: its curve, its
/// peak, and the stages the curve leaves out.
class ChainResponseCard extends StatelessWidget {
  const ChainResponseCard({
    super.key,
    required this.chain,
    required this.rate,
    this.narrow = false,
    this.low = false,
  });

  final List<AudioEffect> chain;

  /// The rate the filters run at, in Hz; null while nothing plays.
  final int? rate;

  /// Whether the rack is at its narrow width, or its window low.
  final bool narrow, low;

  @override
  Widget build(BuildContext context) {
    final fs = switch (rate) {
      final r? when r > 0 => r.toDouble(),
      _ => kCurveRate,
    };
    final response = chainResponse(chain, fs: fs);
    final (peakHz, peakDb) = chainPeak(response);
    final unplotted = [
      for (final e in chainUnplotted(chain, fs: fs)) stageTitle(e),
    ];
    return Container(
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 6),
      decoration: ShapeDecoration(
        color: Tokens.palette.isDark ? Tokens.surface2 : Tokens.bg,
        shape: Tokens.shape(Tokens.rSm),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 20,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 2),
              child: Row(
                children: [
                  Text('Chain response', style: fxLabel(Tokens.fg)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      peakDb.abs() < 0.05
                          ? 'flat'
                          : '${narrow ? '' : 'net '}${signed(peakDb, 1)} dB @ ${hz(peakHz)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.end,
                      style: fxCap(mono: true),
                    ),
                  ),
                ],
              ),
            ),
          ),
          SizedBox(
            // Half as tall in a low window: the chain comes first.
            height: low ? 56 : 104,
            child: BoardEqGraph(response: response, compact: true),
          ),
          if (unplotted.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
              child: Text(
                'without ${unplotted.join(', ')}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: fxCap(),
              ),
            ),
        ],
      ),
    );
  }
}
