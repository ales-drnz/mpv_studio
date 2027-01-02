import 'package:material_ui/material_ui.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../features/now_playing/transport_actions.dart';
import '../studio/playback_issues.dart';
import '../ui/tokens.dart';
import '../util/duration_format.dart';
import '../util/reactive.dart';
import 'dock_list_parts.dart';

/// The Chapters tab: a tap goes to one.
class DockChapters extends StatelessWidget {
  const DockChapters({super.key, required this.player, required this.guard});

  final PlayerApi player;
  final CallGuard guard;

  @override
  Widget build(BuildContext context) => Live<List<Chapter>>(
    stream: player.stream.chapters,
    initial: player.state.file.chapters,
    builder: (context, chapters) => Live<int?>(
      stream: player.stream.currentChapter,
      initial: player.state.playback.currentChapter,
      builder: (context, current) {
        if (chapters.isEmpty) {
          return const DockEmpty('This track has no chapters');
        }
        return ListView(
          // The right 12 is the scroll bar's gutter.
          padding: const EdgeInsets.fromLTRB(
            Tokens.s8,
            Tokens.s8,
            Tokens.scrollGutter,
            Tokens.s16,
          ),
          children: [
            for (final (i, c) in chapters.indexed)
              DockRow(
                title: chapterTitle(player.state, i),
                trailing: formatDuration(c.time),
                current: i == current,
                lead: Text('${i + 1}', style: Tokens.numeric),
                onTap: () => guard(() => player.setChapter(i)),
              ),
          ],
        );
      },
    ),
  );
}
