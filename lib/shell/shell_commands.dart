import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../features/effects/rack_controller.dart';
import '../features/now_playing/transport_actions.dart';
import '../studio/playback_issues.dart';
import '../ui/commands.dart';
import 'playback_shortcuts.dart';

/// The playback commands for the palette: what the playback keys do,
/// with those keys shown but not bound here ([PlaybackShortcuts] keeps
/// handling them, as it follows the character a layout types). [notify]
/// says what changed, as the keys do.
List<StudioCommand> playbackCommands({
  required PlayerApi player,
  required CallGuard guard,
  RackController? rack,
  Notify? notify,
  VoidCallback? showShortcuts,
}) {
  const group = 'Playback';
  StudioCommand cmd(
    String id,
    String label,
    IconData icon,
    LogicalKeyboardKey? key,
    VoidCallback run, {
    List<String> keywords = const [],
    bool Function()? isEnabled,
  }) => StudioCommand(
    id: 'playback.$id',
    label: label,
    group: group,
    icon: icon,
    shortcut: key == null ? null : SingleActivator(key),
    bindShortcut: false,
    keywords: keywords,
    run: run,
    isEnabled: isEnabled,
  );

  final seek = PlaybackShortcuts.seekStep.inSeconds;
  return [
    cmd(
      'toggle',
      'Play or pause',
      Icons.play_arrow_rounded,
      LogicalKeyboardKey.space,
      () => togglePlay(player, guard),
      keywords: ['resume', 'start'],
    ),
    cmd(
      'next',
      'Next track',
      Icons.skip_next_rounded,
      LogicalKeyboardKey.keyN,
      () => skipTrack(player, guard, forward: true, notify: notify),
      keywords: ['skip'],
    ),
    cmd(
      'previous',
      'Previous track',
      Icons.skip_previous_rounded,
      LogicalKeyboardKey.keyP,
      () => skipTrack(player, guard, forward: false, notify: notify),
      keywords: ['back'],
    ),
    cmd(
      'stop',
      'Stop',
      Icons.stop_rounded,
      null,
      () => stopKeepingQueue(player, guard),
    ),
    cmd(
      'seekBack',
      'Seek $seek s back',
      Icons.replay_rounded,
      LogicalKeyboardKey.arrowLeft,
      () =>
          guard(() => player.seek(-PlaybackShortcuts.seekStep, relative: true)),
      keywords: ['rewind'],
    ),
    cmd(
      'seekForward',
      'Seek $seek s forward',
      Icons.forward_rounded,
      LogicalKeyboardKey.arrowRight,
      () =>
          guard(() => player.seek(PlaybackShortcuts.seekStep, relative: true)),
      keywords: ['fast forward'],
    ),
    cmd(
      'volumeUp',
      'Volume up',
      Icons.volume_up_rounded,
      LogicalKeyboardKey.arrowUp,
      () => stepVolume(player, guard, PlaybackShortcuts.volumeStep),
      keywords: ['louder'],
    ),
    cmd(
      'volumeDown',
      'Volume down',
      Icons.volume_down_rounded,
      LogicalKeyboardKey.arrowDown,
      () => stepVolume(player, guard, -PlaybackShortcuts.volumeStep),
      keywords: ['quieter'],
    ),
    cmd(
      'mute',
      'Mute or unmute',
      Icons.volume_off_rounded,
      LogicalKeyboardKey.keyM,
      () => guard(() => player.setMute(!player.state.settings.mute)),
      keywords: ['silence', 'sound'],
    ),
    cmd(
      'abLoop',
      'A-B loop: set A, then B, then clear',
      Icons.repeat_one_rounded,
      LogicalKeyboardKey.keyL,
      () => cycleAbLoop(player, guard, notify: notify),
      keywords: ['loop', 'repeat section'],
    ),
    cmd(
      'slower',
      'Slower',
      Icons.slow_motion_video_rounded,
      LogicalKeyboardKey.bracketLeft,
      () => stepRate(
        player,
        guard,
        delta: -PlaybackShortcuts.rateStep,
        notify: notify,
      ),
      keywords: ['speed'],
    ),
    cmd(
      'faster',
      'Faster',
      Icons.speed_rounded,
      LogicalKeyboardKey.bracketRight,
      () => stepRate(
        player,
        guard,
        delta: PlaybackShortcuts.rateStep,
        notify: notify,
      ),
      keywords: ['speed'],
    ),
    cmd(
      'normalSpeed',
      'Normal speed',
      Icons.speed_rounded,
      LogicalKeyboardKey.backspace,
      () => stepRate(player, guard, reset: true, notify: notify),
      keywords: ['speed', 'reset'],
    ),
    cmd(
      'previousChapter',
      'Previous chapter',
      Icons.first_page_rounded,
      null,
      () => stepChapter(player, guard, -1, notify: notify),
    ),
    cmd(
      'nextChapter',
      'Next chapter',
      Icons.last_page_rounded,
      null,
      () => stepChapter(player, guard, 1, notify: notify),
    ),
    if (rack != null)
      cmd(
        'bypass',
        'Bypass the effects, or play them again',
        Icons.layers_clear_rounded,
        LogicalKeyboardKey.keyB,
        () {
          final on = !rack.bypass;
          rack.setBypass(on);
          notify?.call(on ? 'Effects bypassed' : 'Effects on');
        },
        keywords: ['fx', 'dry'],
        isEnabled: () => rack.canBypass,
      ),
    if (showShortcuts != null)
      StudioCommand(
        id: 'app.shortcuts',
        label: 'Keyboard shortcuts',
        group: 'App',
        icon: Icons.keyboard_outlined,
        shortcut: const SingleActivator(LogicalKeyboardKey.f1),
        bindShortcut: false,
        keywords: ['keys', 'help'],
        run: showShortcuts,
      ),
  ];
}
