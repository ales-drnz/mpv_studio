import 'package:material_ui/material_ui.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../ui/tokens.dart';
import '../../../util/reactive.dart';
import '../../effects/rack_catalog.dart' show isMeterStage;
import '../playback_scope.dart';
import 'meter_figures.dart';
import 'meter_parts.dart';

/// The loudness of the meter card: momentary, short-term and integrated
/// in LUFS, in three boxes that share the height given, as those of the
/// level beside them. The live readings come from the meter of the effect
/// chain, which the first box adds when there is none; the third is then
/// the scan of the whole file, and says so.
class BoardLoudness extends StatelessWidget {
  const BoardLoudness({super.key, this.across = false});

  /// The boxes side by side, where there is no room beside the level.
  final bool across;

  @override
  Widget build(BuildContext context) {
    final scope = PlaybackScope.of(context);
    final player = scope.player;
    return Live<List<AudioEffect>>(
      stream: player.stream.audioEffects,
      initial: player.state.settings.audioEffects,
      builder: (context, chain) {
        final metered = chain.any((e) => isMeterStage(e) && e.enabled);
        return Live<Loudness?>(
          stream: player.stream.loudnessMeter,
          initial: null,
          builder: (context, live) => Live<LoudnessScan?>(
            stream: player.stream.loudnessScan,
            initial: scope.loudnessSeed?.call(),
            builder: (context, scan) {
              // The last reading of a meter that is gone is not a reading.
              final l = metered ? live : null;
              final whole = l?.integrated == null;
              final boxes = [
                if (!metered && scope.onAddMeter != null)
                  AddMeter(onTap: scope.onAddMeter!)
                else ...[
                  _box('Momentary', l?.momentary),
                  _box('Short-term', l?.shortTerm),
                ],
                _box(
                  whole ? 'Whole file' : 'Integrated',
                  l?.integrated ?? scan?.integrated,
                ),
              ];
              return MeterBoxes(boxes, across: across);
            },
          ),
        );
      },
    );
  }

  Widget _box(String label, double? v) => MeterBox(
    label: label,
    reading: (size) => Text(
      v == null || !v.isFinite ? Tokens.noValue : signed(v),
      maxLines: 1,
      style: Tokens.numeric.copyWith(
        fontSize: size,
        fontWeight: FontWeight.w500,
        letterSpacing: -0.3,
        color: Tokens.fg,
      ),
    ),
  );
}
