import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../features/effects/rack_controller.dart';
import '../features/now_playing/transport_actions.dart';
import '../studio/playback_issues.dart';
import '../ui/commands.dart';
import '../ui/glyphs.dart';
import 'playback_shortcuts.dart';
import '../ui/widgets/meta_line.dart';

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
    Glyph glyph,
    LogicalKeyboardKey? key,
    VoidCallback run, {
    List<String> keywords = const [],
    bool Function()? isEnabled,
  }) => StudioCommand(
    id: 'playback.$id',
    label: label,
    group: group,
    icon: icon,
    glyph: glyph,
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
      Glyphs.play,
      LogicalKeyboardKey.space,
      () => togglePlay(player, guard),
      keywords: ['resume', 'start'],
    ),
    cmd(
      'next',
      'Next track',
      Icons.skip_next_rounded,
      Glyphs.next,
      LogicalKeyboardKey.keyN,
      () => skipTrack(player, guard, forward: true, notify: notify),
      keywords: ['skip'],
    ),
    cmd(
      'previous',
      'Previous track',
      Icons.skip_previous_rounded,
      Glyphs.prev,
      LogicalKeyboardKey.keyP,
      () => skipTrack(player, guard, forward: false, notify: notify),
      keywords: ['back'],
    ),
    cmd(
      'stop',
      'Stop',
      Icons.stop_rounded,
      Glyphs.discPlain,
      null,
      () => stopKeepingQueue(player, guard),
    ),
    cmd(
      'seekBack',
      'Seek $seek s back',
      Icons.replay_rounded,
      Glyphs.back,
      LogicalKeyboardKey.arrowLeft,
      () =>
          guard(() => player.seek(-PlaybackShortcuts.seekStep, relative: true)),
      keywords: ['rewind'],
    ),
    cmd(
      'seekForward',
      'Seek $seek s forward',
      Icons.forward_rounded,
      Glyphs.arrowRight,
      LogicalKeyboardKey.arrowRight,
      () =>
          guard(() => player.seek(PlaybackShortcuts.seekStep, relative: true)),
      keywords: ['fast forward'],
    ),
    cmd(
      'volumeUp',
      'Volume up',
      Icons.volume_up_rounded,
      Glyphs.volume,
      LogicalKeyboardKey.arrowUp,
      () => stepVolume(player, guard, PlaybackShortcuts.volumeStep),
      keywords: ['louder'],
    ),
    cmd(
      'volumeDown',
      'Volume down',
      Icons.volume_down_rounded,
      Glyphs.volume,
      LogicalKeyboardKey.arrowDown,
      () => stepVolume(player, guard, -PlaybackShortcuts.volumeStep),
      keywords: ['quieter'],
    ),
    cmd(
      'mute',
      'Mute or unmute',
      Icons.volume_off_rounded,
      Glyphs.volumeOff,
      LogicalKeyboardKey.keyM,
      () => guard(() => player.setMute(!player.state.settings.mute)),
      keywords: ['silence', 'sound'],
    ),
    cmd(
      'undoSeek',
      'Undo the last seek',
      Icons.settings_backup_restore_rounded,
      Glyphs.undo,
      LogicalKeyboardKey.keyU,
      () => guard(player.revertSeek),
      keywords: ['back', 'revert', 'position'],
    ),
    cmd(
      'abLoop',
      'A-B loop: set A, then B, then clear',
      Icons.repeat_one_rounded,
      Glyphs.loop,
      LogicalKeyboardKey.keyL,
      () => cycleAbLoop(player, guard, notify: notify),
      keywords: ['loop', 'repeat section'],
    ),
    cmd(
      'slower',
      'Slower',
      Icons.slow_motion_video_rounded,
      Glyphs.speed,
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
      Glyphs.speed,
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
      Glyphs.speed,
      LogicalKeyboardKey.backspace,
      () => stepRate(player, guard, reset: true, notify: notify),
      keywords: ['speed', 'reset'],
    ),
    cmd(
      'previousChapter',
      'Previous chapter',
      Icons.first_page_rounded,
      Glyphs.chevronLeft,
      null,
      () => stepChapter(player, guard, -1, notify: notify),
    ),
    cmd(
      'nextChapter',
      'Next chapter',
      Icons.last_page_rounded,
      Glyphs.chevronRight,
      null,
      () => stepChapter(player, guard, 1, notify: notify),
    ),
    if (rack != null)
      cmd(
        'bypass',
        'Bypass the effects, or play them again',
        Icons.layers_clear_rounded,
        Glyphs.bypass,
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
        glyph: Glyphs.shiftKey,
        shortcut: const SingleActivator(LogicalKeyboardKey.f1),
        bindShortcut: false,
        keywords: ['keys', 'help'],
        run: showShortcuts,
      ),
  ];
}

/// The loudness commands of the palette: the volume normalization on and
/// off (Ctrl+L, but for where [consoleShown] says the Console clears its
/// log with it), the Now Playing meters shown or hidden (Ctrl+M, only
/// where [metersShown] says the page has them), the ReplayGain mode with
/// its choices in place.
List<StudioCommand> loudnessCommands({
  required PlayerApi player,
  required CallGuard guard,
  required bool Function() normalizing,
  required void Function(bool on) setNormalizing,
  required VoidCallback toggleMeters,
  bool Function()? consoleShown,
  bool Function()? metersShown,
}) {
  final apple =
      defaultTargetPlatform == TargetPlatform.macOS ||
      defaultTargetPlatform == TargetPlatform.iOS;
  String mode(ReplayGain m) => switch (m) {
    ReplayGain.track => 'track',
    ReplayGain.album => 'album',
    ReplayGain.no => 'off',
  };
  return [
    StudioCommand(
      id: 'loudness.normalize',
      label: 'Toggle loudness normalization',
      group: 'Loudness',
      glyph: Glyphs.effects,
      shortcut: SingleActivator(
        LogicalKeyboardKey.keyL,
        control: !apple,
        meta: apple,
      ),
      keyTaken: consoleShown,
      keywords: const ['loudness', 'lufs', 'level', 'normalize'],
      detail: () =>
          'Listening › Normalize volume$metaSeparator'
          '${normalizing() ? 'on' : 'off'}',
      run: () => setNormalizing(!normalizing()),
    ),
    StudioCommand(
      id: 'view.meters',
      label: 'Show loudness meters',
      group: 'Loudness',
      glyph: Glyphs.wave,
      shortcut: SingleActivator(
        LogicalKeyboardKey.keyM,
        control: !apple,
        meta: apple,
      ),
      keywords: const ['loudness', 'spectrum', 'ppm', 'meters'],
      detail: () => 'Now Playing › Meters',
      run: toggleMeters,
      isEnabled: metersShown,
    ),
    StudioCommand(
      id: 'loudness.replayGain',
      label: 'ReplayGain mode',
      group: 'Loudness',
      glyph: Glyphs.tune,
      keywords: const ['loudness', 'tags', 'track', 'album'],
      detail: () => 'track${metaSeparator}album${metaSeparator}off',
      value: () => mode(player.state.settings.replayGain.mode),
      choices: () => [
        for (final m in const [
          ReplayGain.track,
          ReplayGain.album,
          ReplayGain.no,
        ])
          PaletteChoice(
            mode(m),
            selected: player.state.settings.replayGain.mode == m,
            run: () => guard(
              () => player.setReplayGain(
                player.state.settings.replayGain.copyWith(mode: m),
              ),
            ),
          ),
      ],
      run: () {},
    ),
  ];
}
