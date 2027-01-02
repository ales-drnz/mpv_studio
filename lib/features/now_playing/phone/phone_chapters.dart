import 'package:material_ui/material_ui.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../studio/playback_issues.dart';
import '../../../ui/tokens.dart';
import '../../../util/duration_format.dart';
import '../../../util/reactive.dart';
import '../transport_actions.dart';
import 'phone_sides.dart';

/// The chapters of the track, each a tap away; nothing for a track with
/// fewer than two.
class PhoneChapters extends StatelessWidget {
  const PhoneChapters({super.key, required this.player, required this.guard});

  final PlayerApi player;
  final CallGuard guard;

  @override
  Widget build(BuildContext context) => Live<List<Chapter>>(
    stream: player.stream.chapters,
    initial: player.state.file.chapters,
    builder: (context, chapters) {
      if (chapters.length < 2) return const SizedBox.shrink();
      return Live<int?>(
        stream: player.stream.currentChapter,
        initial: player.state.playback.currentChapter,
        builder: (context, current) => Padding(
          padding: EdgeInsets.fromLTRB(
            cardSide(context),
            14,
            cardSide(context),
            0,
          ),
          child: Material(
            color: Tokens.surface,
            shape: Tokens.shape(24),
            clipBehavior: Clip.antiAlias,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
                  child: Semantics(
                    header: true,
                    child: Text(
                      'Chapters',
                      style: Tokens.label.copyWith(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: Tokens.fg,
                      ),
                    ),
                  ),
                ),
                for (final (i, c) in chapters.indexed)
                  MergeSemantics(
                    child: Semantics(
                      selected: i == current,
                      button: true,
                      child: InkWell(
                        onTap: () => guard(() => player.setChapter(i)),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 48),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 8,
                            ),
                            child: Row(
                              spacing: 12,
                              children: [
                                Expanded(
                                  child: Text(
                                    chapterTitle(player.state, i),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: Tokens.label.copyWith(
                                      fontSize: 13.5,
                                      fontWeight: i == current
                                          ? FontWeight.w700
                                          : FontWeight.w500,
                                      color: i == current
                                          ? Tokens.accent
                                          : Tokens.fg,
                                    ),
                                  ),
                                ),
                                Text(
                                  formatDuration(c.time),
                                  style: Tokens.numeric.copyWith(
                                    fontSize: 12,
                                    color: Tokens.fgDim,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                const SizedBox(height: 8),
              ],
            ),
          ),
        ),
      );
    },
  );
}
