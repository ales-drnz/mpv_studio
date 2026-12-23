part of 'phone_now_playing.dart';

/// The desktop's meters on the phone: the output spectrum with the sample
/// peak beside it, and the loudness under them on one line. The page
/// scrolls to it where the screen is short.
class PhoneMeters extends StatelessWidget {
  const PhoneMeters({super.key});

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
    decoration: ShapeDecoration(color: Tokens.surface, shape: Tokens.shape(24)),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 168,
          child: LayoutBuilder(
            builder: (context, c) => Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 12,
              children: [
                const Expanded(child: BoardSpectrum()),
                if (c.maxWidth >= 220)
                  const Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      MeterHead('Peak${metaSeparator}dBFS'),
                      Expanded(child: BoardPpm()),
                    ],
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        const BoardLoudness(across: true),
      ],
    ),
  );
}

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
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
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
