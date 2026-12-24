part of 'phone_now_playing.dart';

/// The desktop's waveform card on the phone: the zoom and the playhead to
/// follow on a line, the waveform (one finger seeks, two zoom, a long
/// press opens its menu), the time to the millisecond under it, and the
/// A-B loop while one is set.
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
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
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
                const SizedBox(width: 8),
                const Expanded(child: MeterHead('Waveform')),
                Text('×${_wave.factor.toStringAsFixed(1)}', style: ro),
                const SizedBox(width: 4),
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
                  icon: Glyphs.follow,
                  tooltip: 'Follow the playhead',
                  toggle: true,
                  on: _wave.follow,
                  onTap: () => _wave.follow = !_wave.follow,
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: SizedBox(height: 160, child: LiveArea(child: meter!)),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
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
                              child: _wave.scan == null
                                  ? null
                                  : FittedBox(
                                      fit: BoxFit.scaleDown,
                                      child: WaveformScanIndicator(
                                        fraction: _wave.scan!.fraction,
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
            LoopRegionBar(player: player, guard: widget.guard, stacked: true),
          ],
        ),
        child: WaveformMeter(key: widget.meterKey, controller: _wave),
      ),
    );
  }
}

/// The desktop's meters on the phone: the output spectrum, the level with
/// its figures, and the loudness, one over the other. The page scrolls to
/// them where the screen is short.
class PhoneMeters extends StatelessWidget {
  const PhoneMeters({super.key});

  @override
  Widget build(BuildContext context) {
    Widget card(Widget child) => Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      decoration: ShapeDecoration(
        color: Tokens.surface,
        shape: Tokens.shape(24),
      ),
      child: child,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        card(
          const SizedBox(height: 168, child: LiveArea(child: BoardSpectrum())),
        ),
        card(const PhoneReadings()),
      ],
    );
  }
}

/// The level and the loudness as the desktop's card has them, side by
/// side; one over the other on a phone too narrow for both.
class PhoneReadings extends StatelessWidget {
  const PhoneReadings({super.key});

  /// The bars, the two columns of boxes and the room between them.
  static const double _sideBySide = 316;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      const level = MeterHead('Level${metaSeparator}dBFS');
      const loudness = MeterHead('Loudness${metaSeparator}LUFS');
      if (c.maxWidth < _sideBySide) {
        return const Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            level,
            SizedBox(
              height: 180,
              child: LiveArea(child: BoardPpm(narrow: false)),
            ),
            SizedBox(height: 8),
            loudness,
            SizedBox(
              height: 56,
              child: LiveArea(child: BoardLoudness(across: true)),
            ),
          ],
        );
      }
      return SizedBox(
        height: 208,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 10,
          children: [
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  level,
                  Expanded(child: LiveArea(child: BoardPpm(narrow: false))),
                ],
              ),
            ),
            SizedBox(
              // As wide as the level's boxes, which take 124 for their two
              // figures; the head needs 106.
              width: math.min((c.maxWidth - 86) / 2, c.maxWidth - 210),
              child: const Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  loudness,
                  Expanded(child: LiveArea(child: BoardLoudness())),
                ],
              ),
            ),
          ],
        ),
      );
    },
  );
}

/// The room beside the page's cards: 16, or 20 with a pointer, clear of
/// the scroll bar it brings.
double cardSide(BuildContext context) => context.layout.isPointer ? 20 : 16;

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
