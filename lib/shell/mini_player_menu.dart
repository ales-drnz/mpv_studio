import 'package:material_ui/material_ui.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../features/now_playing/transport_actions.dart';
import '../studio/playback_issues.dart';
import '../ui/layout/layout.dart';

enum _MiniAction { open, playPause, previous, next, mute, stop }

/// The mini-player's own menu at [position]: what its buttons do, with
/// mute and stop.
Future<void> showMiniPlayerMenu(
  BuildContext context,
  Rect position, {
  required PlayerApi player,
  required CallGuard guard,
  VoidCallback? onOpen,
}) async {
  Future<void> skip({required bool forward}) =>
      skipTrack(player, guard, forward: forward, notify: feedbackFor(context));
  final s = player.state;
  final picked = await showStudioMenu<_MiniAction>(
    context,
    position: position,
    title: 'Now Playing',
    items: [
      if (onOpen != null)
        const StudioMenuItem(
          value: _MiniAction.open,
          label: 'Open Now Playing',
          icon: Icons.open_in_full_rounded,
        ),
      StudioMenuItem(
        value: _MiniAction.playPause,
        label: s.playback.playWhenReady ? 'Pause' : 'Play',
        icon: s.playback.playWhenReady
            ? Icons.pause_rounded
            : Icons.play_arrow_rounded,
      ),
      const StudioMenuItem(
        value: _MiniAction.previous,
        label: 'Previous track',
        icon: Icons.skip_previous_rounded,
      ),
      const StudioMenuItem(
        value: _MiniAction.next,
        label: 'Next track',
        icon: Icons.skip_next_rounded,
      ),
      StudioMenuItem(
        value: _MiniAction.mute,
        label: s.settings.mute ? 'Unmute' : 'Mute',
        icon: s.settings.mute
            ? Icons.volume_up_rounded
            : Icons.volume_off_rounded,
      ),
      const StudioMenuItem(
        value: _MiniAction.stop,
        label: 'Stop',
        icon: Icons.stop_rounded,
      ),
    ],
  );
  if (!context.mounted) return;
  switch (picked) {
    case null:
      return;
    case _MiniAction.open:
      onOpen?.call();
    case _MiniAction.playPause:
      await togglePlay(player, guard);
    case _MiniAction.previous:
      await skip(forward: false);
    case _MiniAction.next:
      await skip(forward: true);
    case _MiniAction.mute:
      await guard(() => player.setMute(!s.settings.mute));
    case _MiniAction.stop:
      await stopKeepingQueue(player, guard);
  }
}
