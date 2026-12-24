import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../studio/control_steps.dart';
import '../studio/playback_issues.dart';
import '../ui/layout/layout.dart';
import '../ui/tokens.dart';
import '../util/duration_format.dart';
import '../util/reactive.dart';
import '../util/track_length.dart';

/// A slim progress pill of the mini-player. With a pointer, a click or
/// drag anywhere on it seeks (the hit area is taller than the pill). On
/// touch it only shows the progress: a strip this thin is no tap target
/// and sits next to the swipe area, so seeking is left to Now Playing and to
/// the screen reader's increase and decrease actions.
class MiniProgressBar extends StatelessWidget {
  final PlayerApi player;
  final CallGuard guard;
  const MiniProgressBar({
    super.key,
    required this.player,
    this.guard = unguarded,
  });

  static const double _hit = 16;

  static String _of(Duration at, Duration total) {
    final clamped = at < Duration.zero
        ? Duration.zero
        : (at > total ? total : at);
    return '${formatDuration(clamped)} of ${formatDuration(total)}';
  }

  void _seekAt(double dx, double width, Duration duration) {
    if (width <= 0 || duration <= Duration.zero) return;
    final f = (dx / width).clamp(0.0, 1.0);
    guard(() => player.seek(duration * f));
  }

  @override
  Widget build(BuildContext context) {
    final touch = context.layout.isTouch;
    return Live<Duration>(
      stream: player.lengthChanges,
      initial: player.length,
      builder: (context, duration) => LivePosition(
        player: player,
        builder: (context, position) {
          final f = playedShare(position, duration);
          final seekable = duration.inMilliseconds > 0;
          return Semantics(
            slider: true,
            label: 'Seek',
            value: seekable
                ? '${formatDuration(position)} of ${formatDuration(duration)}'
                : 'Not seekable',
            increasedValue: seekable
                ? _of(position + ControlSteps.now.value.seek, duration)
                : null,
            decreasedValue: seekable
                ? _of(position - ControlSteps.now.value.seek, duration)
                : null,
            onIncrease: seekable
                ? () => guard(
                    () => player.seek(
                      ControlSteps.now.value.seek,
                      relative: true,
                    ),
                  )
                : null,
            onDecrease: seekable
                ? () => guard(
                    () => player.seek(
                      -ControlSteps.now.value.seek,
                      relative: true,
                    ),
                  )
                : null,
            child: Tooltip(
              message: seekable
                  ? '${formatDuration(position)} of ${formatDuration(duration)}'
                  : 'Nothing to seek',
              waitDuration: const Duration(milliseconds: 600),
              child: LayoutBuilder(
                builder: (context, c) => MouseRegion(
                  cursor: seekable && !touch
                      ? SystemMouseCursors.click
                      : SystemMouseCursors.basic,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapDown: touch
                        ? null
                        : (d) =>
                              _seekAt(d.localPosition.dx, c.maxWidth, duration),
                    onHorizontalDragUpdate: touch
                        ? null
                        : (d) =>
                              _seekAt(d.localPosition.dx, c.maxWidth, duration),
                    child: SizedBox(
                      key: const ValueKey('mini-progress'),
                      height: _hit,
                      child: Center(
                        child: SizedBox(
                          height: 4,
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(2),
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                ColoredBox(color: Tokens.surface4),
                                FractionallySizedBox(
                                  alignment: Alignment.centerLeft,
                                  widthFactor: f,
                                  child: DecoratedBox(
                                    decoration: ShapeDecoration(
                                      color: Tokens.accent,
                                      shape: Tokens.pill,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Position, the progress pill and the length, in a row.
class MiniTimedProgress extends StatelessWidget {
  const MiniTimedProgress({
    super.key,
    required this.player,
    required this.guard,
  });

  final PlayerApi player;
  final CallGuard guard;

  /// The least the progress pill keeps between the times.
  static const double _minBar = 48;

  @override
  Widget build(BuildContext context) {
    final style = Tokens.numeric.copyWith(fontSize: 11);
    final scaler = MediaQuery.textScalerOf(context);
    double widthOf(String text) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: style),
        textDirection: TextDirection.ltr,
        textScaler: scaler,
        maxLines: 1,
      )..layout();
      final w = painter.width.ceilToDouble();
      painter.dispose();
      return w;
    }

    Widget time(String text, TextAlign align) => Text(
      text,
      style: style,
      maxLines: 1,
      softWrap: false,
      textAlign: align,
    );

    return LayoutBuilder(
      builder: (context, c) => Live<Playlist>(
        stream: player.stream.playlist,
        initial: player.state.playback.playlist,
        builder: (context, pl) => Live<Duration>(
          stream: player.lengthChanges,
          initial: player.length,
          builder: (context, d) => LivePosition(
            player: player,
            builder: (context, p) {
              // Nothing on: no time, as the full transport bar says it.
              final none = pl.current == null;
              final at = none ? '-:--' : formatDuration(p);
              final length = none
                  ? '-:--'
                  : d <= Duration.zero
                  ? (p > Duration.zero ? 'LIVE' : '-:--')
                  : markEstimated(
                      formatDuration(d),
                      player.state.playback.durationEstimated,
                    );
              // Both labels take the wider one's width, so the pill does not
              // shift as the position grows.
              final label = math.max(widthOf(at), widthOf(length));
              final bar = MiniProgressBar(player: player, guard: guard);
              // Hour-long times on a narrow bar: the pill alone.
              if (c.maxWidth < 2 * (label + Tokens.s12) + _minBar) return bar;
              return Row(
                children: [
                  SizedBox(width: label, child: time(at, TextAlign.end)),
                  const SizedBox(width: Tokens.s12),
                  Expanded(child: bar),
                  const SizedBox(width: Tokens.s12),
                  SizedBox(width: label, child: time(length, TextAlign.start)),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

/// The phone's progress: a 3 high line, the played part in the accent.
class MiniThinProgress extends StatelessWidget {
  const MiniThinProgress({super.key, required this.player});

  final PlayerApi player;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Live<Duration>(
      stream: player.lengthChanges,
      initial: player.length,
      builder: (context, duration) => LivePosition(
        player: player,
        builder: (context, position) {
          final f = playedShare(position, duration);
          return SizedBox(
            key: const ValueKey('mini-progress'),
            height: 3,
            child: Stack(
              fit: StackFit.expand,
              children: [
                DecoratedBox(
                  decoration: ShapeDecoration(
                    color: Tokens.trackOff,
                    shape: Tokens.shape(2),
                  ),
                ),
                FractionallySizedBox(
                  alignment: Alignment.centerLeft,
                  widthFactor: f,
                  child: DecoratedBox(
                    decoration: ShapeDecoration(
                      color: Tokens.accent,
                      shape: Tokens.shape(2),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    ),
  );
}
