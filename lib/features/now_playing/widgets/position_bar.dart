import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../ui/tokens.dart';
import '../../../ui/widgets/focus_ring.dart';
import '../../../util/duration_format.dart';
import '../../../util/reactive.dart';
import '../playback_scope.dart';
import '../transport_actions.dart';
import '../../../util/track_length.dart';

/// The chapters as a lane of named blocks, each as wide as its share of
/// the track, the current one in the accent: one click seeks to a
/// chapter. The wide Now Playing shows it over the waveform in place of
/// [ChapterBar]'s carousel. Nothing for a track without chapters.
class ChapterLane extends StatelessWidget {
  const ChapterLane({super.key, this.gapBelow = Tokens.s8});

  /// The space under the lane.
  final double gapBelow;

  @override
  Widget build(BuildContext context) {
    final scope = PlaybackScope.of(context);
    final player = scope.player;
    return Live<List<Chapter>>(
      stream: player.stream.chapters,
      initial: player.state.file.chapters,
      builder: (context, chapters) {
        if (chapters.isEmpty) return const SizedBox.shrink();
        return Live<Duration>(
          stream: player.lengthChanges,
          initial: player.length,
          builder: (context, duration) => Live<int?>(
            stream: player.stream.currentChapter,
            initial: player.state.playback.currentChapter,
            builder: (context, current) {
              final total = duration.inMilliseconds;
              int share(int i) {
                if (total <= 0) return 1;
                final end = i + 1 < chapters.length
                    ? chapters[i + 1].time.inMilliseconds
                    : total;
                return math.max(1, end - chapters[i].time.inMilliseconds);
              }

              return Padding(
                padding: EdgeInsets.only(bottom: gapBelow),
                child: SizedBox(
                  height: 28,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (var i = 0; i < chapters.length; i++) ...[
                        if (i > 0) const SizedBox(width: 2),
                        Expanded(
                          flex: share(i),
                          child: _ChapterBlock(
                            title: chapterTitle(player.state, i),
                            start: formatDuration(chapters[i].time),
                            current: i == current,
                            onTap: () =>
                                scope.guard(() => player.setChapter(i)),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              );
            },
          ),
        );
      },
    );
  }
}

class _ChapterBlock extends StatelessWidget {
  const _ChapterBlock({
    required this.title,
    required this.start,
    required this.current,
    required this.onTap,
  });

  final String title;
  final String start;
  final bool current;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final shape = Tokens.shape(Tokens.rXs);
    final fg = current ? Tokens.onAccent : Tokens.fgDim;
    return Semantics(
      button: true,
      selected: current,
      label: 'Chapter $title, at $start',
      excludeSemantics: true,
      onTap: onTap,
      child: Tooltip(
        message: '$title, $start',
        child: FocusRing(
          shape: shape,
          child: Material(
            color: current ? Tokens.accent : Tokens.surface3,
            shape: shape,
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onTap,
              customBorder: shape,
              child: SizedBox(
                height: 26,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: Tokens.s8),
                  child: Row(
                    children: [
                      Flexible(
                        child: Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.clip,
                          softWrap: false,
                          style: Tokens.label.copyWith(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: fg,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          start,
                          maxLines: 1,
                          overflow: TextOverflow.clip,
                          softWrap: false,
                          style: Tokens.numeric.copyWith(
                            fontSize: 10.5,
                            color: fg.withValues(alpha: 0.75),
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
    );
  }
}
