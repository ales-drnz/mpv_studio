import 'package:material_ui/material_ui.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../studio/playback_issues.dart';
import '../../../ui/glyphs.dart';
import '../../../ui/tokens.dart';
import '../../../ui/widgets/state_pill.dart';
import '../../../util/duration_format.dart';
import '../../../util/reactive.dart';
import '../../../util/track_length.dart';
import '../widgets/go_live_button.dart';
import '../widgets/loop_region_bar.dart';
import '../widgets/meter_parts.dart';
import '../widgets/wave_tool_icon.dart';
import '../widgets/waveform/board_wave_painter.dart' show formatDurationMs;
import '../widgets/waveform/waveform_controls.dart';
import '../widgets/waveform/waveform_meter.dart';

/// The desktop's waveform card on the phone: the zoom and the playhead to
/// follow on a line, the waveform (one finger seeks, two zoom, a long
/// press opens its menu), the time to the millisecond and how far in it is
/// under it, and the A-B loop while one is set.
class PhoneWaveform extends StatefulWidget {
  const PhoneWaveform({
    super.key,
    required this.player,
    required this.guard,
    this.meterKey,
  });

  final PlayerApi player;
  final CallGuard guard;
  final Key? meterKey;

  @override
  State<PhoneWaveform> createState() => _PhoneWaveformState();
}

class _PhoneWaveformState extends State<PhoneWaveform> {
  final _wave = WaveformController();

  @override
  void dispose() {
    _wave.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final player = widget.player;
    final ro = Tokens.numeric.copyWith(fontSize: 12, color: Tokens.fgDim);
    final strong = ro.copyWith(color: Tokens.fg);
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8),
      // The waveform goes from side to side, under the round corners.
      clipBehavior: Clip.antiAlias,
      decoration: ShapeDecoration(
        color: Tokens.surface,
        shape: Tokens.shape(24),
      ),
      child: ListenableBuilder(
        listenable: _wave,
        builder: (context, meter) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const SizedBox(width: 16),
                Expanded(
                  // Whole, or not at all: the picture says it too.
                  child: LayoutBuilder(
                    builder: (context, c) => c.maxWidth < 44
                        ? const SizedBox()
                        : const MeterHead('Waveform'),
                  ),
                ),
                WaveToolIcon(
                  size: 40,
                  icon: Glyphs.zoomOut,
                  tooltip: 'Zoom out',
                  onTap: _wave.canZoomOut ? _wave.zoomOut : null,
                ),
                WaveToolIcon(
                  size: 40,
                  icon: Glyphs.zoomIn,
                  tooltip: 'Zoom in',
                  onTap: _wave.canZoomIn ? _wave.zoomIn : null,
                ),
                WaveToolIcon(
                  size: 40,
                  icon: Glyphs.fit,
                  tooltip: 'The whole track',
                  onTap: _wave.canZoomOut ? _wave.fit : null,
                ),
                WaveToolIcon(
                  size: 40,
                  icon: Glyphs.samples,
                  tooltip: 'To the samples',
                  onTap: _wave.canZoomToSamples ? _wave.toSamples : null,
                ),
                WaveToolIcon(
                  size: 40,
                  icon: Glyphs.follow,
                  tooltip: 'Follow the playhead',
                  toggle: true,
                  on: _wave.follows,
                  onTap: _wave.toggleFollow,
                ),
                const SizedBox(width: 8),
              ],
            ),
            SizedBox(height: 160, child: LiveArea(child: meter!)),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
              child: SizedBox(
                height: 28,
                child: LiveArea(
                  child: Live<Duration>(
                    stream: player.stream.position,
                    initial: player.state.playback.position,
                    builder: (context, pos) => Live<Duration>(
                      stream: player.lengthChanges,
                      initial: player.length,
                      builder: (context, dur) => Row(
                        children: [
                          Text(formatDurationMs(pos), style: strong),
                          Expanded(
                            child: Center(
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Row(
                                  spacing: 8,
                                  children: [
                                    WaveformZoomFactor(_wave.factor, style: ro),
                                    if (_wave.scan case final scan?)
                                      WaveformScanIndicator(
                                        fraction: scan.fraction,
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          if (dur > Duration.zero)
                            Text(
                              markEstimated(
                                formatDurationMs(dur),
                                player.state.playback.durationEstimated,
                              ),
                              style: ro,
                            )
                          else if (_wave.awayFromLive)
                            GoLiveButton(onTap: _wave.goLive)
                          else if (pos > Duration.zero)
                            const StatePill('LIVE'),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: LoopRegionBar(
                player: player,
                guard: widget.guard,
                stacked: true,
              ),
            ),
          ],
        ),
        child: WaveformMeter(
          key: widget.meterKey,
          controller: _wave,
          inset: 16,
        ),
      ),
    );
  }
}
