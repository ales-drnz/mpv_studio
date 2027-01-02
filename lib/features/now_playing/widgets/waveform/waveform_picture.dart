import 'package:material_ui/material_ui.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../../ui/tokens.dart';
import 'board_wave_painter.dart';
import 'waveform_envelope.dart';
import 'waveform_ruler.dart';
import 'waveform_samples.dart';
import 'waveform_viewport.dart';

/// The ruler standing on the bars, with the playhead at [position].
class WaveformPicture extends StatelessWidget {
  const WaveformPicture({
    super.key,
    required this.view,
    required this.position,
    required this.hoverX,
    required this.abA,
    required this.abB,
    required this.cached,
    required this.labels,
    required this.envelope,
    this.samples,
  });

  final WaveformViewport view;
  final Duration position;

  /// The pointer's x over the bars (preview cursor); null when away.
  final double? hoverX;
  final Duration? abA, abB;

  /// What the cache of a network source holds.
  final List<CacheRange> cached;

  final RulerLabels labels;

  /// The bars' paths, built once a view and size, not every frame.
  final WaveEnvelopeCache envelope;

  /// What the bars are drawn from where the overview says too little; they
  /// are drawn again as more of them arrive.
  final WaveformSamples? samples;

  @override
  Widget build(BuildContext context) {
    final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 1;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Redrawn when the view moves, not with the playhead.
        RepaintBoundary(
          child: SizedBox(
            height: WaveformRulerPainter.height,
            child: CustomPaint(
              painter: WaveformRulerPainter(
                view: view,
                palette: Tokens.palette,
                labels: labels,
                abA: abA,
                abB: abB,
                dpr: dpr,
                cached: cached,
              ),
            ),
          ),
        ),
        Expanded(
          child: CustomPaint(
            size: Size.infinite,
            painter: BoardWavePainter(
              view: view,
              position: position,
              palette: Tokens.palette,
              hoverX: hoverX,
              abA: abA,
              abB: abB,
              dpr: dpr,
              cache: envelope,
              samples: samples,
            ),
          ),
        ),
      ],
    );
  }
}
