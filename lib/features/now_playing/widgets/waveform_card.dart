import 'package:material_ui/material_ui.dart';

import '../../../ui/glyphs.dart';
import '../../../ui/tokens.dart';
import '../../../ui/widgets/state_pill.dart';
import '../../../util/duration_format.dart' show markEstimated;
import '../../../util/reactive.dart';
import '../../../util/track_length.dart';
import '../playback_scope.dart';
import '../transport_actions.dart';
import 'go_live_button.dart';
import 'loop_region_bar.dart';
import 'wave_tool_icon.dart';
import 'waveform/board_wave_painter.dart' show formatDurationMs;
import 'waveform/waveform_controls.dart';
import 'waveform/waveform_meter.dart';
import 'waveform/waveform_zoom.dart';

/// The waveform card: its toolbar (zoom out, in, the whole track, the
/// samples, the zoom factor; following the playhead, the A-B loop, the chapters; the
/// time under the pointer and the position to the millisecond), the
/// meter (with the ruler and the chapter lane), and the A-B loop bar
/// while a loop is set.
class WaveformCard extends StatelessWidget {
  const WaveformCard({
    super.key,
    required this.meter,
    required this.controller,
    required this.showChapters,
    required this.onChapters,
  });

  /// The waveform itself, made by the page (it keeps one identity across
  /// layouts).
  final Widget meter;
  final WaveformController controller;
  final bool showChapters;
  final VoidCallback onChapters;

  @override
  Widget build(BuildContext context) {
    final scope = PlaybackScope.of(context);
    final player = scope.player;
    final notify = feedbackFor(context);
    final ro = Tokens.numeric.copyWith(fontSize: 12, color: Tokens.fgDim);
    final strong = ro.copyWith(color: Tokens.fg);
    const sides = EdgeInsets.symmetric(horizontal: 12);
    return Container(
      padding: const EdgeInsets.only(top: 6, bottom: 12),
      // The waveform goes from side to side, under the round corners.
      clipBehavior: Clip.antiAlias,
      decoration: ShapeDecoration(
        color: Tokens.surface,
        shape: Tokens.shape(Tokens.rLg),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: sides,
            child: SizedBox(
              height: 40,
              child: LiveArea(
                child: ListenableBuilder(
                  listenable: controller,
                  builder: (context, _) => Row(
                    spacing: 4,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: Text(
                          'Waveform',
                          style: Tokens.label.copyWith(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: Tokens.fgDim,
                          ),
                        ),
                      ),
                      WaveToolIcon(
                        icon: Glyphs.zoomOut,
                        tooltip: 'Zoom out',
                        onTap: controller.canZoomOut
                            ? controller.zoomOut
                            : null,
                      ),
                      WaveToolIcon(
                        icon: Glyphs.zoomIn,
                        tooltip: 'Zoom in',
                        onTap: controller.canZoomIn ? controller.zoomIn : null,
                      ),
                      WaveToolIcon(
                        icon: Glyphs.fit,
                        tooltip: 'The whole track',
                        onTap: controller.canZoomOut ? controller.fit : null,
                      ),
                      WaveToolIcon(
                        icon: Glyphs.samples,
                        tooltip: 'To the samples',
                        onTap: controller.canZoomToSamples
                            ? controller.toSamples
                            : null,
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: WaveformZoomFactor(controller.factor, style: ro),
                      ),
                      const _Sep(),
                      WaveToolIcon(
                        icon: Glyphs.follow,
                        tooltip: 'Follow the playhead',
                        toggle: true,
                        on: controller.follows,
                        onTap: controller.toggleFollow,
                      ),
                      Live<Duration?>(
                        stream: player.stream.abLoopA,
                        initial: player.state.playback.abLoopA,
                        builder: (context, a) => WaveToolIcon(
                          icon: Glyphs.loop,
                          tooltip: a == null
                              ? 'Loop from here'
                              : 'Clear the loop',
                          toggle: true,
                          on: a != null,
                          onTap: () => a == null
                              ? cycleAbLoop(player, scope.guard, notify: notify)
                              : clearLoop(player, scope.guard),
                        ),
                      ),
                      WaveToolIcon(
                        icon: Glyphs.chapters,
                        tooltip: showChapters
                            ? 'Hide the chapters'
                            : 'Show the chapters',
                        toggle: true,
                        onTap: onChapters,
                      ),
                      const Spacer(),
                      // The time under the pointer takes its place.
                      if (controller.scan case final scan?
                          when controller.hover == null) ...[
                        WaveformScanIndicator(fraction: scan.fraction),
                        const SizedBox(width: 8),
                      ],
                      if (controller.hover case final at?) ...[
                        Text.rich(
                          TextSpan(
                            children: [
                              const TextSpan(text: 'cursor '),
                              TextSpan(
                                text: formatPoint(
                                  at,
                                  controller.hoverPixel,
                                  least: 3,
                                ),
                                style: strong,
                              ),
                            ],
                          ),
                          style: ro,
                        ),
                        const _Sep(),
                      ],
                      Live<Duration>(
                        stream: player.stream.position,
                        initial: player.state.playback.position,
                        builder: (context, pos) => Live<Duration>(
                          stream: player.lengthChanges,
                          initial: player.length,
                          // No length but playing on: a live stream says so.
                          builder: (context, dur) =>
                              dur <= Duration.zero && pos <= Duration.zero
                              ? Text('-:--', style: ro)
                              : dur <= Duration.zero
                              ? Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(formatDurationMs(pos), style: strong),
                                    const SizedBox(width: 8),
                                    // The card's own live mark: behind the
                                    // newest audio, the way back to it.
                                    if (controller.awayFromLive)
                                      GoLiveButton(onTap: controller.goLive)
                                    else
                                      const StatePill('LIVE'),
                                  ],
                                )
                              : Text.rich(
                                  TextSpan(
                                    children: [
                                      TextSpan(
                                        text: formatDurationMs(pos),
                                        style: strong,
                                      ),
                                      TextSpan(
                                        text:
                                            ' / ${markEstimated(formatDurationMs(dur), player.state.playback.durationEstimated)}',
                                      ),
                                    ],
                                  ),
                                  style: ro,
                                ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          Expanded(child: LiveArea(child: meter)),
          Padding(
            padding: sides,
            child: LoopRegionBar(player: player, guard: scope.guard),
          ),
        ],
      ),
    );
  }
}

class _Sep extends StatelessWidget {
  const _Sep();

  @override
  Widget build(BuildContext context) => Container(
    width: 1,
    height: 20,
    margin: const EdgeInsets.symmetric(horizontal: 6),
    color: Tokens.line2,
  );
}
