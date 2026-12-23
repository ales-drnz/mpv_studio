import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../studio/control_steps.dart';
import '../../../studio/playback_issues.dart';
import '../../../ui/layout/layout.dart';
import '../../../ui/tokens.dart';
import '../../../ui/widgets/studio_spinner.dart';
import '../../../ui/widgets/focus_ring.dart';
import '../../../ui/widgets/round_icon_button.dart';
import '../../../util/reactive.dart';
import '../playback_scope.dart';
import '../transport_actions.dart';
import 'info_sheet.dart';
import 'speed_pitch.dart';

/// The full transport: previous, skip back, play and pause, skip forward
/// and next, over a row of modes (shuffle, stop, repeat, undo seek, speed
/// and track info). Play and pause is the big accent circle, previous and
/// next tonal circles, the rest bare icons in round hit areas. Play and
/// pause binds to `playWhenReady`, the intent, so it never flickers during
/// seeks or buffering; a ring spins inside it while the track loads,
/// buffers or seeks. Next and previous say so when the queue has no entry
/// that way; a long press forces past the end (which stops).
class TransportControls extends StatelessWidget {
  const TransportControls({super.key, this.dense = false});

  /// Smaller circles, for short windows.
  final bool dense;

  /// The arrow with [secs] in it where there is one.
  static IconData _skipIcon(int secs, {required bool forward}) =>
      switch (secs) {
        5 => forward ? Icons.forward_5_rounded : Icons.replay_5_rounded,
        10 => forward ? Icons.forward_10_rounded : Icons.replay_10_rounded,
        30 => forward ? Icons.forward_30_rounded : Icons.replay_30_rounded,
        _ => forward ? Icons.fast_forward_rounded : Icons.fast_rewind_rounded,
      };

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: ControlSteps.now,
    builder: (context, steps, _) => _controls(context, steps.skip),
  );

  Widget _controls(BuildContext context, Duration step) {
    final scope = PlaybackScope.of(context);
    final player = scope.player;
    final guard = scope.guard;
    final notify = feedbackFor(context);
    final minTap = context.layout.minTap;
    final play = dense ? 64.0 : 80.0;
    final skip = math.max(dense ? 48.0 : 56.0, minTap);
    final seek = math.max(dense ? 40.0 : 48.0, minTap);
    final maxGap = dense ? Tokens.s8 : Tokens.s12;
    return LayoutBuilder(
      builder: (context, c) {
        // The gaps give way first, so the circles keep their full size;
        // the FittedBoxes only shrink a row that still does not fit.
        double gapFor(double fixed, int gaps) => c.maxWidth.isFinite
            ? ((c.maxWidth - fixed) / gaps).clamp(0.0, maxGap).toDouble()
            : maxGap;
        final gap = gapFor(play + 2 * skip + 2 * seek, 4);
        final modeGap = gapFor(6 * minTap + Tokens.s16, 5);
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  RoundIconButton(
                    icon: Icons.skip_previous_rounded,
                    tone: RoundTone.tonal,
                    diameter: skip,
                    size: 28,
                    tooltip: 'Previous (long press to force)',
                    label: 'Previous',
                    onTap: () => skipTrack(
                      player,
                      guard,
                      forward: false,
                      notify: notify,
                    ),
                    onLongPress: () =>
                        skipTrack(player, guard, forward: false, force: true),
                  ),
                  SizedBox(width: gap),
                  RoundIconButton(
                    icon: _skipIcon(step.inSeconds, forward: false),
                    diameter: seek,
                    size: 26,
                    tooltip: 'Back ${step.inSeconds} s',
                    onTap: () =>
                        guard(() => player.seek(-step, relative: true)),
                  ),
                  SizedBox(width: gap),
                  PlayPauseButton(player: player, guard: guard, size: play),
                  SizedBox(width: gap),
                  RoundIconButton(
                    icon: _skipIcon(step.inSeconds, forward: true),
                    diameter: seek,
                    size: 26,
                    tooltip: 'Forward ${step.inSeconds} s',
                    onTap: () => guard(() => player.seek(step, relative: true)),
                  ),
                  SizedBox(width: gap),
                  RoundIconButton(
                    icon: Icons.skip_next_rounded,
                    tone: RoundTone.tonal,
                    diameter: skip,
                    size: 28,
                    tooltip: 'Next (long press to force)',
                    label: 'Next',
                    onTap: () =>
                        skipTrack(player, guard, forward: true, notify: notify),
                    onLongPress: () =>
                        skipTrack(player, guard, forward: true, force: true),
                  ),
                ],
              ),
            ),
            SizedBox(height: dense ? Tokens.s4 : Tokens.s12),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Live<bool>(
                    stream: player.stream.shuffle,
                    initial: player.state.playback.shuffle,
                    builder: (context, on) => RoundIconButton(
                      icon: Icons.shuffle_rounded,
                      size: 20,
                      active: on,
                      tooltip: on ? 'Shuffle on' : 'Shuffle off',
                      label: 'Shuffle',
                      toggled: on,
                      onTap: () => guard(() => player.setShuffle(!on)),
                    ),
                  ),
                  SizedBox(width: modeGap),
                  RoundIconButton(
                    icon: Icons.stop_rounded,
                    size: 20,
                    tooltip: 'Stop',
                    onTap: () => stopKeepingQueue(player, guard),
                  ),
                  SizedBox(width: modeGap),
                  Live<Loop>(
                    stream: player.stream.loop,
                    initial: player.state.playback.loop,
                    builder: (context, loop) => RoundIconButton(
                      icon: loop == Loop.file
                          ? Icons.repeat_one_rounded
                          : Icons.repeat_rounded,
                      size: 20,
                      active: loop != Loop.off,
                      tooltip: switch (loop) {
                        Loop.off => 'Repeat off',
                        Loop.file => 'Repeat this track',
                        Loop.playlist => 'Repeat the queue',
                      },
                      label: 'Repeat',
                      value: switch (loop) {
                        Loop.off => 'off',
                        Loop.file => 'this track',
                        Loop.playlist => 'the queue',
                      },
                      onTap: () => guard(() => player.setLoop(nextLoop(loop))),
                    ),
                  ),
                  SizedBox(width: modeGap),
                  RoundIconButton(
                    icon: Icons.settings_backup_restore_rounded,
                    size: 20,
                    tooltip: 'Undo last seek',
                    onTap: () => guard(player.revertSeek),
                  ),
                  SizedBox(width: modeGap),
                  SpeedChip(player: player, guard: guard),
                  SizedBox(width: modeGap),
                  RoundIconButton(
                    icon: Icons.info_outline_rounded,
                    size: 20,
                    tooltip: 'Track and playback info',
                    onTap: () => openTrackInfo(context),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

/// The big play and pause circle in the accent, with a spinner inside its
/// rim while the track loads, buffers or seeks.
class PlayPauseButton extends StatelessWidget {
  const PlayPauseButton({
    super.key,
    required this.player,
    required this.guard,
    this.size = 80,
  });

  final PlayerApi player;
  final CallGuard guard;

  /// The circle's diameter.
  final double size;

  @override
  Widget build(BuildContext context) {
    return PlaybackBusy(
      player: player,
      builder: (context, busy) => Live<bool>(
        stream: player.stream.playWhenReady,
        initial: player.state.playback.playWhenReady,
        builder: (context, playing) {
          final action = playing ? 'Pause' : 'Play';
          void onTap() => guard(playing ? player.pause : player.play);
          return Semantics(
            button: true,
            label: action,
            value: busy?.label,
            excludeSemantics: true,
            onTap: onTap,
            child: Tooltip(
              message: busy == null ? action : '$action (${busy.label})',
              child: SizedBox.square(
                dimension: size,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    FocusRing(
                      shape: const CircleBorder(),
                      child: Material(
                        color: Tokens.accent,
                        shape: const CircleBorder(),
                        child: InkWell(
                          onTap: onTap,
                          customBorder: const CircleBorder(),
                          child: SizedBox.square(
                            dimension: size,
                            child: AnimatedSwitcher(
                              duration: Tokens.motion(
                                context,
                                Tokens.motionShort,
                              ),
                              transitionBuilder: (child, anim) =>
                                  ScaleTransition(
                                    scale: anim,
                                    child: FadeTransition(
                                      opacity: anim,
                                      child: child,
                                    ),
                                  ),
                              child: Icon(
                                playing
                                    ? Icons.pause_rounded
                                    : Icons.play_arrow_rounded,
                                key: ValueKey(playing),
                                size: size * 0.45,
                                color: Tokens.onAccent,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (busy != null)
                      IgnorePointer(
                        child: StudioSpinner(
                          key: const ValueKey('play-busy'),
                          size: size - Tokens.s8,
                          onAccent: true,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// What the player is waiting on, when it is.
enum PlaybackWait {
  loading('Loading'),
  buffering('Buffering'),
  seeking('Seeking'),

  /// Held by a network error, until the player reads the entry again.
  network('Waiting for the network');

  const PlaybackWait(this.label);

  /// The word the UI shows.
  final String label;
}

/// Rebuilds [builder] with what [player] is waiting on: the track loading
/// or buffering (`playbackState`), the network after an error
/// (`networkWait`) or a seek in flight (`seeking`), or null when it is not
/// waiting.
class PlaybackBusy extends StatelessWidget {
  const PlaybackBusy({super.key, required this.player, required this.builder});

  final PlayerApi player;
  final Widget Function(BuildContext context, PlaybackWait? wait) builder;

  @override
  Widget build(BuildContext context) {
    return Live<MpvPlaybackState>(
      stream: player.stream.playbackState,
      initial: MpvPlaybackState.idle,
      builder: (context, phase) => Live<bool>(
        stream: player.stream.seeking,
        initial: player.state.playback.seeking,
        builder: (context, seeking) => Live<NetworkWait>(
          stream: player.stream.networkWait,
          initial: player.state.network.wait,
          builder: (context, wait) => builder(context, switch (phase) {
            _ when wait.phase == NetworkWaitPhase.waiting =>
              PlaybackWait.network,
            MpvPlaybackState.loading => PlaybackWait.loading,
            MpvPlaybackState.buffering => PlaybackWait.buffering,
            _ => seeking ? PlaybackWait.seeking : null,
          }),
        ),
      ),
    );
  }
}
