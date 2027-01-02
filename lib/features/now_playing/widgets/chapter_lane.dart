import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../ui/tokens.dart';
import '../../../ui/widgets/focus_ring.dart';
import '../../../util/duration_format.dart';
import '../../../util/reactive.dart';
import '../playback_scope.dart';
import '../transport_actions.dart';
import 'waveform/waveform_viewport.dart';

/// The chapters as a lane of named blocks over the waveform's ruler, each
/// where its time is in the [view], the current one in the accent: one
/// click seeks to a chapter. Nothing for a track without chapters.
class ChapterLane extends StatelessWidget {
  const ChapterLane(this.view, {super.key});

  final WaveformViewport view;

  /// The blocks stay this far from the card's sides, which the waveform
  /// under them reaches.
  static const double inset = 12;

  @override
  Widget build(BuildContext context) {
    final scope = PlaybackScope.of(context);
    final player = scope.player;
    return Live<List<Chapter>>(
      stream: player.stream.chapters,
      initial: player.state.file.chapters,
      builder: (context, chapters) {
        if (chapters.isEmpty) return const SizedBox.shrink();
        return Live<int?>(
          stream: player.stream.currentChapter,
          initial: player.state.playback.currentChapter,
          builder: (context, current) => Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: SizedBox(
              height: 26,
              child: LayoutBuilder(
                builder: (context, c) => Stack(
                  clipBehavior: Clip.hardEdge,
                  children: [
                    for (final (i, chapter) in chapters.indexed)
                      ?_place(
                        from: view.xOf(chapter.time, c.maxWidth),
                        to: i + 1 < chapters.length
                            ? view.xOf(chapters[i + 1].time, c.maxWidth) - 2
                            : c.maxWidth,
                        width: c.maxWidth,
                        child: _ChapterBlock(
                          title: chapterTitle(player.state, i),
                          start: formatDuration(chapter.time),
                          current: i == current,
                          onTap: () => scope.guard(() => player.setChapter(i)),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  /// The part of a chapter in view, so that its name shows however far
  /// into it the view starts; nothing for one out of view.
  Widget? _place({
    required double from,
    required double to,
    required double width,
    required Widget child,
  }) {
    final left = math.max(inset, from), right = math.min(width - inset, to);
    if (right <= left) return null;
    return Positioned(
      left: left,
      width: right - left,
      top: 0,
      bottom: 0,
      child: child,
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
                // The sliver of a chapter leaving the view has no name.
                child: LayoutBuilder(
                  builder: (context, c) => c.maxWidth < 32
                      ? const SizedBox.shrink()
                      : Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: Tokens.s8,
                          ),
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
      ),
    );
  }
}
