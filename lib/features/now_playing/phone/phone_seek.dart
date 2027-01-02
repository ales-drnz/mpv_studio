import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../studio/playback_issues.dart';
import '../../../ui/tokens.dart';
import '../../../ui/widgets/meta_line.dart';
import '../../../util/duration_format.dart';
import '../../../util/reactive.dart';
import '../../../util/track_length.dart';
import '../transport_actions.dart';
import '../widgets/seek_control.dart';

/// The board's wavy seek line: the played part a sine wave in the accent
/// (flat in pause, the wave easing in and out), the rest a straight rail
/// with a dot at its end, a 4 by 24 bar for the thumb; under it the time
/// played, the chapter and the time left. A tap or a drag seeks.
class WavySeek extends StatefulWidget {
  const WavySeek({super.key, required this.player, required this.guard});

  final PlayerApi player;
  final CallGuard guard;

  @override
  State<WavySeek> createState() => _WavySeekState();
}

class _WavySeekState extends State<WavySeek> {
  /// Where a drag holds the thumb, as a share of the track.
  double? _drag;

  PlayerApi get _player => widget.player;

  void _seekTo(double share, Duration total) =>
      widget.guard(() => _player.seek(total * share.clamp(0.0, 1.0)));

  /// The entry a drag began on: it seeks no other.
  Media? _dragOn;

  Media? get _entry {
    final Playlist(:items, :index) = _player.state.playback.playlist;
    return index >= 0 && index < items.length ? items[index] : null;
  }

  void _hold(double share) => setState(() {
    if (_drag == null) _dragOn = _entry;
    _drag = share;
  });

  /// Ends a drag, with a seek when the track it was on still plays.
  void _letGo(Duration? total) {
    final to = _drag;
    if (to == null) return;
    setState(() => _drag = null);
    if (total == null || total <= Duration.zero || _dragOn != _entry) return;
    _seekTo(to, total);
  }

  @override
  Widget build(BuildContext context) {
    final time = Tokens.numeric.copyWith(
      fontSize: 12,
      fontWeight: FontWeight.w500,
      color: Tokens.fgDim,
    );
    return Live<Duration>(
      stream: _player.lengthChanges,
      initial: _player.length,
      builder: (context, total) => LivePosition(
        player: _player,
        builder: (context, position) => Live<bool>(
          stream: _player.stream.playWhenReady,
          initial: _player.state.playback.playWhenReady,
          builder: (context, playing) => Live<int?>(
            stream: _player.stream.currentChapter,
            initial: _player.state.playback.currentChapter,
            builder: (context, chapter) {
              final ms = total.inMilliseconds;
              final share = ms <= 0
                  ? 0.0
                  : (position.inMilliseconds / ms).clamp(0.0, 1.0);
              final played = _drag ?? share;
              final shown = _drag == null ? position : total * played;
              final chapters = _player.state.file.chapters;
              final c = chapter ?? -1;
              final label = c >= 0 && chapters.length > 1
                  ? [
                      chapterTitle(_player.state, c),
                      '${c + 1} / ${chapters.length}',
                    ]
                  : const <String>[];
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  LayoutBuilder(
                    builder: (context, box) {
                      double at(double dx) =>
                          (dx / box.maxWidth).clamp(0.0, 1.0);
                      return SeekControl(
                        player: _player,
                        guard: widget.guard,
                        position: shown,
                        total: total,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTapUp: ms <= 0
                              ? null
                              : (d) => _seekTo(at(d.localPosition.dx), total),
                          onHorizontalDragUpdate: ms <= 0
                              ? null
                              : (d) => _hold(at(d.localPosition.dx)),
                          // Always there: the track may end, and
                          // take its length along, during a drag.
                          onHorizontalDragEnd: (_) => _letGo(total),
                          onHorizontalDragCancel: () => _letGo(null),
                          // The wave rises when it plays and lies down in
                          // pause.
                          child: TweenAnimationBuilder<double>(
                            tween: Tween(end: playing ? 1 : 0),
                            duration: Tokens.motion(context, Tokens.motionLong),
                            curve: Curves.easeOutCubic,
                            builder: (context, wave, _) => CustomPaint(
                              size: Size(box.maxWidth, 24),
                              painter: WavySeekPainter(
                                played: played,
                                wave: wave,
                                accent: Tokens.accent,
                                rail: Tokens.surface4,
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Text(formatDuration(shown), style: time),
                      Expanded(
                        child: MetaLine(
                          label,
                          textAlign: TextAlign.center,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Tokens.label.copyWith(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: Tokens.fg,
                          ),
                        ),
                      ),
                      Text(
                        ms <= 0
                            ? (position > Duration.zero ? 'LIVE' : '')
                            : markEstimated(
                                '−${formatDuration(total - shown)}',
                                _player.state.playback.durationEstimated,
                              ),
                        style: time,
                      ),
                    ],
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

/// Paints [WavySeek]'s line: [played] a share of the width, [wave] how
/// high the wave stands, 0 (flat) to 1.
class WavySeekPainter extends CustomPainter {
  WavySeekPainter({
    required this.played,
    required this.wave,
    required this.accent,
    required this.rail,
  });

  final double played;
  final double wave;
  final Color accent;
  final Color rail;

  /// The board's wave: 3.2 high, 22 long.
  static const double amplitude = 3.2;
  static const double length = 22;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final mid = size.height / 2;
    final px = played * w;
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round;
    if (px - 6 >= 0) {
      final path = Path()..moveTo(0, mid);
      for (var x = 1.0; x <= px - 6; x += 1) {
        path.lineTo(
          x,
          mid + amplitude * wave * math.sin(2 * math.pi * x / length),
        );
      }
      canvas.drawPath(path, stroke..color = accent);
    }
    if (px + 8 < w - 2) {
      canvas.drawLine(
        Offset(px + 8, mid),
        Offset(w - 2, mid),
        stroke..color = rail,
      );
    }
    final fill = Paint()..color = accent;
    canvas.drawCircle(Offset(w - 2, mid), 2, fill);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(px - 2, mid - 12, 4, 24),
        const Radius.circular(2),
      ),
      fill,
    );
  }

  @override
  bool shouldRebuildSemantics(WavySeekPainter oldDelegate) => false;

  @override
  bool shouldRepaint(WavySeekPainter old) =>
      old.played != played ||
      old.wave != wave ||
      old.accent != accent ||
      old.rail != rail;
}
