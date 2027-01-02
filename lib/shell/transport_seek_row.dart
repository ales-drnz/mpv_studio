import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../features/now_playing/widgets/seek_control.dart';
import '../studio/playback_issues.dart';
import '../ui/tokens.dart';
import '../util/duration_format.dart';
import '../util/reactive.dart';
import '../util/track_length.dart';

/// The time played, the seek line and the time left.
class TransportSeekRow extends StatefulWidget {
  const TransportSeekRow({
    super.key,
    required this.player,
    required this.guard,
    this.empty = false,
  });

  final PlayerApi player;
  final CallGuard guard;

  /// Nothing on: dashes for the times, a bare rail.
  final bool empty;

  @override
  State<TransportSeekRow> createState() => _TransportSeekRowState();
}

class _TransportSeekRowState extends State<TransportSeekRow> {
  /// Where a drag holds the thumb, as a share of the track; null when
  /// nothing drags.
  double? _drag;

  PlayerApi get _player => widget.player;

  void _seekTo(double share, Duration total) {
    final at = total * share.clamp(0.0, 1.0);
    widget.guard(() => _player.seek(at));
  }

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
    final time = Tokens.numeric.copyWith(fontSize: 11.5, color: Tokens.fgDim);
    return Live<Duration>(
      stream: _player.lengthChanges,
      initial: _player.length,
      builder: (context, total) => LivePosition(
        player: _player,
        builder: (context, position) => Live<List<Chapter>>(
          stream: _player.stream.chapters,
          initial: _player.state.file.chapters,
          builder: (context, chapters) => Live<Duration?>(
            stream: _player.stream.abLoopA,
            initial: _player.state.playback.abLoopA,
            builder: (context, a) => Live<Duration?>(
              stream: _player.stream.abLoopB,
              initial: _player.state.playback.abLoopB,
              builder: (context, b) {
                final ms = total.inMilliseconds;
                double share(Duration d) =>
                    ms <= 0 ? 0 : (d.inMilliseconds / ms).clamp(0.0, 1.0);
                final played = _drag ?? share(position);
                final shown = _drag == null ? position : total * played;
                final left = total - shown;
                // An Ogg radio starts at its server's clock: hundreds of
                // hours, at times.
                final timeWidth = math.max(total.inHours, shown.inHours) >= 10
                    ? 66.0
                    : 52.0;
                return SizedBox(
                  height: 18,
                  child: Row(
                    children: [
                      SizedBox(
                        width: timeWidth,
                        child: Text(
                          widget.empty ? '-:--' : formatDuration(shown),
                          textAlign: TextAlign.end,
                          style: time,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: LayoutBuilder(
                          builder: (context, c) {
                            double at(double dx) =>
                                (dx / c.maxWidth).clamp(0.0, 1.0);
                            return SeekControl(
                              player: _player,
                              guard: widget.guard,
                              position: shown,
                              total: total,
                              child: GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTapUp: ms <= 0
                                    ? null
                                    : (d) => _seekTo(
                                        at(d.localPosition.dx),
                                        total,
                                      ),
                                onHorizontalDragUpdate: ms <= 0
                                    ? null
                                    : (d) => _hold(at(d.localPosition.dx)),
                                // Always there: the track may end, and
                                // take its length along, during a drag.
                                onHorizontalDragEnd: (_) => _letGo(total),
                                onHorizontalDragCancel: () => _letGo(null),
                                child: MouseRegion(
                                  cursor: ms <= 0
                                      ? MouseCursor.defer
                                      : SystemMouseCursors.click,
                                  child: CustomPaint(
                                    size: Size(c.maxWidth, 18),
                                    painter: SeekLinePainter(
                                      bare: widget.empty,
                                      played: played,
                                      chapters: [
                                        for (final ch in chapters.skip(1))
                                          share(ch.time),
                                      ],
                                      a: a == null ? null : share(a),
                                      b: b == null ? null : share(b),
                                      palette: Tokens.palette,
                                    ),
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                      const SizedBox(width: 10),
                      SizedBox(
                        width: timeWidth,
                        child: Text(
                          widget.empty
                              ? '-:--'
                              : ms <= 0
                              ? (position > Duration.zero ? 'LIVE' : '')
                              : '−${formatDuration(left)}',
                          style: time,
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// The bar's seek line: a 4 high rail, the A-B region as a washed box
/// over it, the played part in the accent, chapter starts cut into it in
/// the chrome tone, and a 4 by 14 thumb.
@visibleForTesting
class SeekLinePainter extends CustomPainter {
  SeekLinePainter({
    this.bare = false,
    required this.played,
    required this.chapters,
    required this.palette,
    this.a,
    this.b,
  });

  /// The rail alone, no thumb: nothing queued.
  final bool bare;
  final double played;
  final List<double> chapters;
  final double? a;
  final double? b;
  final Palette palette;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final rail = RRect.fromRectAndRadius(
      Rect.fromLTWH(0, 7, w, 4),
      const Radius.circular(2),
    );
    canvas.drawRRect(rail, Paint()..color = palette.surface4);
    if (bare) return;
    if (a != null) {
      final end = b ?? played;
      final region = RRect.fromRectAndRadius(
        Rect.fromLTWH(a! * w, 2, math.max(2, (end - a!) * w), 14),
        const Radius.circular(4),
      );
      canvas.drawRRect(region, Paint()..color = palette.accentWash);
    }
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(0, 7, played * w, 4),
        const Radius.circular(2),
      ),
      Paint()..color = palette.accent,
    );
    final cut = Paint()..color = palette.surface2;
    for (final c in chapters) {
      canvas.drawRect(Rect.fromLTWH(c * w - 1.5, 5, 3, 8), cut);
    }
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(played * w - 2, 2, 4, 14),
        const Radius.circular(2),
      ),
      Paint()..color = palette.accent,
    );
  }

  @override
  bool shouldRebuildSemantics(SeekLinePainter oldDelegate) => false;

  @override
  bool shouldRepaint(SeekLinePainter old) =>
      played != old.played ||
      bare != old.bare ||
      a != old.a ||
      b != old.b ||
      palette != old.palette ||
      !listEquals(chapters, old.chapters);
}
