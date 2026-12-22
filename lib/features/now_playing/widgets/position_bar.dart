import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../studio/playback_issues.dart';
import '../../../ui/layout/layout.dart';
import '../../../ui/tokens.dart';
import '../../../ui/widgets/studio_spinner.dart';
import '../../../ui/widgets/focus_ring.dart';
import '../../../ui/widgets/round_icon_button.dart';
import '../../../ui/widgets/state_pill.dart';
import '../../../util/duration_format.dart';
import '../../../util/reactive.dart';
import '../playback_scope.dart';
import '../transport_actions.dart';
import 'transport_controls.dart';

/// The line under the waveform: the elapsed time, the A-B loop chip, what
/// the player waits on (loading, buffering, seeking) and the length.
class PositionBar extends StatelessWidget {
  const PositionBar({super.key});

  @override
  Widget build(BuildContext context) {
    final player = PlaybackScope.of(context).player;
    return Row(
      children: [
        Live<Duration>(
          stream: player.stream.position,
          initial: player.state.playback.position,
          builder: (context, p) => Text(
            formatDuration(p),
            key: const ValueKey('position-elapsed'),
            style: Tokens.numeric.copyWith(color: Tokens.fg),
          ),
        ),
        const SizedBox(width: Tokens.s8),
        PlaybackBusy(
          player: player,
          builder: (context, wait) => wait == null
              ? const SizedBox.shrink()
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const StudioSpinner(
                      key: ValueKey('position-busy'),
                      size: 12,
                    ),
                    const SizedBox(width: Tokens.s4),
                    Text(wait.label, style: Tokens.caption),
                  ],
                ),
        ),
        const Expanded(child: Center(child: AbLoopChip())),
        Live<Duration>(
          stream: player.stream.duration,
          initial: player.state.playback.duration,
          // No length but playing on: a live stream says so.
          builder: (context, d) => d > Duration.zero
              ? Text(
                  markEstimated(
                    formatDuration(d),
                    player.state.playback.durationEstimated,
                  ),
                  style: Tokens.numeric,
                )
              // Followed too: a radio started from idle has no length
              // before it plays.
              : Live<bool>(
                  stream: player.stream.position
                      .map((p) => p > Duration.zero)
                      .distinct(),
                  initial: player.state.playback.position > Duration.zero,
                  builder: (context, playing) => playing
                      ? const StatePill('LIVE')
                      : Text('-:--', style: Tokens.numeric),
                ),
        ),
      ],
    );
  }
}

/// The chapter line: previous chapter, the current chapter's title and
/// number, next chapter. Shows nothing for a track without chapters.
class ChapterBar extends StatelessWidget {
  const ChapterBar({super.key});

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
          builder: (context, current) => Live<Map<String, String>>(
            stream: player.stream.chapterMetadata,
            initial: player.state.file.chapterMetadata,
            builder: (context, _) {
              final notify = feedbackFor(context);
              // Before the first chapter starts, mpv reports none.
              final index = current ?? -1;
              final title = index < 0
                  ? 'Before the first chapter'
                  : chapterTitle(player.state, index);
              final count = index < 0
                  ? '${chapters.length} chapters'
                  : 'Chapter ${index + 1} of ${chapters.length}';
              // Chevrons, not the track's skip glyphs; held together
              // under a wide wave instead of at its two far ends.
              return Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 480),
                  child: Row(
                    children: [
                      RoundIconButton(
                        icon: Icons.chevron_left_rounded,
                        size: Tokens.iconMd,
                        tooltip: 'Previous chapter',
                        onTap: () => stepChapter(
                          player,
                          scope.guard,
                          -1,
                          notify: notify,
                        ),
                      ),
                      Expanded(
                        child: Semantics(
                          label: count,
                          value: title,
                          excludeSemantics: true,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                title,
                                key: const ValueKey('chapter-title'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.center,
                                style: Tokens.label.copyWith(color: Tokens.fg),
                              ),
                              Text(
                                count,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Tokens.caption,
                              ),
                            ],
                          ),
                        ),
                      ),
                      RoundIconButton(
                        icon: Icons.chevron_right_rounded,
                        size: Tokens.iconMd,
                        tooltip: 'Next chapter',
                        onTap: index < chapters.length - 1
                            ? () => stepChapter(
                                player,
                                scope.guard,
                                1,
                                notify: notify,
                              )
                            : null,
                      ),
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

enum _LoopAction { setA, setB, clear, count }

/// The A-B loop at a glance, and its menu: "A-B loop" when off, the two
/// points when set, and a badge with the loops left when it repeats a set
/// number of times. Tap for the menu: set A or B at the playhead, clear,
/// and how many times to repeat (`setAbLoopCount`).
class AbLoopChip extends StatelessWidget {
  const AbLoopChip({super.key});

  static const _counts = <int?>[null, 1, 2, 3, 5, 10];

  static String _countLabel(int? n) => switch (n) {
    null => 'Repeat forever',
    1 => 'Repeat once',
    _ => 'Repeat $n times',
  };

  Future<void> _menu(
    BuildContext context,
    PlayerApi player,
    CallGuard guard,
  ) async {
    final s = player.state;
    final at = s.playback.position;
    final time = formatDuration(at);
    final hasLoop = s.playback.abLoopA != null || s.playback.abLoopB != null;
    final box = context.findRenderObject() as RenderBox?;
    final position = box?.localToGlobal(box.size.bottomLeft(Offset.zero));
    final notify = feedbackFor(context);
    final picked = await showStudioMenu<(_LoopAction, int?)>(
      context,
      position: position,
      title: 'A-B loop',
      items: [
        StudioMenuItem(
          value: (_LoopAction.setA, null),
          label: 'Set A at $time',
          icon: Icons.flag_outlined,
        ),
        StudioMenuItem(
          value: (_LoopAction.setB, null),
          label: 'Set B at $time',
          icon: Icons.flag_rounded,
        ),
        if (hasLoop)
          const StudioMenuItem(
            value: (_LoopAction.clear, null),
            label: 'Clear A-B loop',
            icon: Icons.layers_clear_rounded,
            destructive: true,
          ),
        for (final n in _counts)
          StudioMenuItem(
            value: (_LoopAction.count, n),
            label: _countLabel(n),
            icon: n == s.playback.abLoopCount
                ? Icons.check_rounded
                : Icons.repeat_rounded,
          ),
      ],
    );
    switch (picked) {
      case null:
        return;
      case (_LoopAction.setA, _):
        await setLoopA(player, guard, at, notify: notify);
      case (_LoopAction.setB, _):
        await setLoopB(player, guard, at, notify: notify);
      case (_LoopAction.clear, _):
        await clearLoop(player, guard, notify: notify);
      case (_LoopAction.count, final n):
        await guard(() => player.setAbLoopCount(n));
    }
  }

  @override
  Widget build(BuildContext context) {
    final scope = PlaybackScope.of(context);
    final player = scope.player;
    return Live<Duration?>(
      stream: player.stream.abLoopA,
      initial: player.state.playback.abLoopA,
      builder: (context, a) => Live<Duration?>(
        stream: player.stream.abLoopB,
        initial: player.state.playback.abLoopB,
        builder: (context, b) => Live<int?>(
          stream: player.stream.remainingAbLoops,
          initial: player.state.playback.remainingAbLoops,
          builder: (context, left) => Live<int?>(
            stream: player.stream.abLoopCount,
            initial: player.state.playback.abLoopCount,
            builder: (context, count) {
              final on = a != null || b != null;
              final text = switch ((a, b)) {
                (null, null) => 'A-B loop',
                (final a?, null) => 'A ${formatDuration(a)}',
                (null, final b?) => 'B ${formatDuration(b)}',
                (final a?, final b?) =>
                  '${formatDuration(a)} to ${formatDuration(b)}',
              };
              // The loops left while a counted loop runs, else the count.
              final badge = !on
                  ? null
                  : left != null
                  ? '$left left'
                  : count != null
                  ? '${count}x'
                  : null;
              final semanticsValue = [
                if (on) text else 'off',
                ?badge,
              ].join(', ');
              final color = on ? Tokens.onAccentContainer : Tokens.fgDim;
              final tap = context.layout.minTap;
              return Semantics(
                button: true,
                label: 'A-B loop',
                value: semanticsValue,
                excludeSemantics: true,
                onTap: () => _menu(context, player, scope.guard),
                child: Tooltip(
                  message: 'A-B loop (L)',
                  // The pill is a control high; the hit area a full tap
                  // target around it.
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => _menu(context, player, scope.guard),
                    child: ConstrainedBox(
                      constraints: BoxConstraints(minHeight: tap),
                      child: Center(
                        widthFactor: 1,
                        // At least 32 tall; large text grows it, badge and
                        // all, instead of clipping them.
                        child: AnimatedContainer(
                          duration: Tokens.motion(context, Tokens.motionShort),
                          constraints: const BoxConstraints(
                            minHeight: Tokens.s32,
                          ),
                          decoration: ShapeDecoration(
                            color: on
                                ? Tokens.accentContainer
                                : Colors.transparent,
                            shape: Tokens.pill,
                          ),
                          child: FocusRing(
                            child: Material(
                              type: MaterialType.transparency,
                              child: InkWell(
                                onTap: () =>
                                    _menu(context, player, scope.guard),
                                customBorder: Tokens.pill,
                                child: Padding(
                                  padding: EdgeInsets.only(
                                    left: Tokens.s12,
                                    right: badge == null
                                        ? Tokens.s12
                                        : Tokens.s4,
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        Icons.repeat_on_rounded,
                                        size: Tokens.iconSm,
                                        color: color,
                                      ),
                                      const SizedBox(width: Tokens.s8),
                                      Flexible(
                                        child: Text(
                                          text,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: Tokens.label.copyWith(
                                            color: color,
                                            fontWeight: on
                                                ? FontWeight.w600
                                                : FontWeight.w500,
                                          ),
                                        ),
                                      ),
                                      if (badge != null) ...[
                                        const SizedBox(width: Tokens.s8),
                                        Container(
                                          key: const ValueKey('ab-badge'),
                                          constraints: const BoxConstraints(
                                            minHeight: Tokens.s24,
                                          ),
                                          alignment: Alignment.center,
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: Tokens.s8,
                                          ),
                                          decoration: ShapeDecoration(
                                            color: Tokens.onAccentContainer,
                                            shape: Tokens.pill,
                                          ),
                                          child: Text(
                                            badge,
                                            maxLines: 1,
                                            style: Tokens.caption.copyWith(
                                              color: Tokens.accentContainer,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ),
                                      ],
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
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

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
          stream: player.stream.duration,
          initial: player.state.playback.duration,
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
