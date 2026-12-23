import '../../../ui/studio_icon.dart';
import 'package:flutter/material.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../ui/tokens.dart';
import '../../../ui/widgets/empty_state.dart';
import '../../../util/media_labels.dart';
import '../../../util/network_wait.dart';
import '../../../util/reactive.dart';
import '../playback_scope.dart';
import '../transport_actions.dart';

/// The Playback page with no current track: what to do to start one.
/// [onPlayQueue] is given when the queue has entries but none is playing.
class EmptyPlayback extends StatelessWidget {
  const EmptyPlayback({
    super.key,
    required this.onOpenFiles,
    required this.onOpenStream,
    this.onPlayQueue,
  });

  final VoidCallback onOpenFiles;
  final VoidCallback onOpenStream;
  final VoidCallback? onPlayQueue;

  @override
  Widget build(BuildContext context) {
    final queued = onPlayQueue != null;
    return EmptyState(
      icon: Icons.graphic_eq_rounded,
      title: 'Nothing playing',
      message: queued
          ? 'The queue is ready. Play it, or add more to listen to.'
          : 'Open audio files from this device, or go to the Library for a '
                'folder or a media server.',
      // One filled primary: playing the queue when it has entries, else
      // opening files.
      actions: [
        if (queued) ...[
          FilledButton.icon(
            onPressed: onPlayQueue,
            icon: const StudioIcon(Icons.play_arrow_rounded),
            label: const Text('Play the queue'),
          ),
          OutlinedButton.icon(
            onPressed: onOpenFiles,
            icon: const StudioIcon(Icons.folder_open_rounded),
            label: const Text('Open files'),
          ),
        ] else
          FilledButton.icon(
            onPressed: onOpenFiles,
            icon: const StudioIcon(Icons.folder_open_rounded),
            label: const Text('Open files'),
          ),
        OutlinedButton.icon(
          onPressed: onOpenStream,
          icon: const StudioIcon(Icons.library_music_outlined),
          label: const Text('Go to Library'),
        ),
      ],
    );
  }
}

/// A banner over the player when the current track failed to play, with
/// Retry and Next. Shows nothing otherwise.
class FailedTrackBanner extends StatelessWidget {
  const FailedTrackBanner({super.key});

  @override
  Widget build(BuildContext context) {
    final scope = PlaybackScope.of(context);
    final failed = scope.failed;
    if (failed == null) return const SizedBox.shrink();
    final player = scope.player;
    return ValueListenableBuilder<Set<Media>>(
      valueListenable: failed,
      builder: (context, set, _) => Live<Playlist>(
        stream: player.stream.playlist,
        initial: player.state.playback.playlist,
        builder: (context, pl) {
          final media = pl.current;
          if (media == null || !set.contains(media)) {
            return const SizedBox.shrink();
          }
          return Padding(
            padding: const EdgeInsets.only(bottom: Tokens.s12),
            child: _Banner(
              icon: Icons.error_outline_rounded,
              color: Tokens.red,
              message: 'Could not play "${titleOf(media)}".',
              actions: [
                TextButton(
                  onPressed: () => scope.guard(() => player.jump(pl.index)),
                  child: const Text('Retry'),
                ),
                TextButton(
                  onPressed: () => skipTrack(
                    player,
                    scope.guard,
                    forward: true,
                    notify: feedbackFor(context),
                  ),
                  child: const Text('Next'),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// A banner while the current track is held by the network: why, when the
/// next attempt is due, and a way to try now. Red once the player gave up.
/// Nothing while the cache still plays.
class NetworkWaitBanner extends StatelessWidget {
  const NetworkWaitBanner({super.key});

  @override
  Widget build(BuildContext context) {
    final scope = PlaybackScope.of(context);
    final player = scope.player;
    return NetworkWaitBuilder(
      player: player,
      builder: (context, wait) {
        if (!wait.holds) return const SizedBox.shrink();
        final gaveUp = wait.phase == NetworkWaitPhase.givenUp;
        return Padding(
          padding: const EdgeInsets.only(bottom: Tokens.s12),
          child: _Banner(
            icon: gaveUp ? Icons.error_outline_rounded : Icons.wifi_off_rounded,
            color: gaveUp ? Tokens.red : Tokens.amber,
            // Read once, not at each second of the countdown.
            spoken: networkCauseText(wait.cause),
            message: networkWaitText(
              wait,
              DateTime.now(),
              paused: !player.state.playback.playWhenReady,
            ),
            actions: [
              TextButton(
                onPressed: () => scope.guard(player.retry),
                child: const Text('Try now'),
              ),
              TextButton(
                onPressed: () => skipTrack(
                  player,
                  scope.guard,
                  forward: true,
                  notify: feedbackFor(context),
                ),
                child: const Text('Next'),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// The banners over the player: a track that failed or waits for the
/// network, a silent output.
class PlaybackBanners extends StatelessWidget {
  const PlaybackBanners({super.key});

  @override
  Widget build(BuildContext context) => const Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      FailedTrackBanner(),
      NetworkWaitBanner(),
      MutedOutputBanner(),
      SoundGestureBanner(),
    ],
  );
}

/// In a browser, a banner while the page's sound waits for the user's
/// first click or key (MpvAudioKit.needsUserGesture); the next one
/// starts it. Never on the other platforms.
class SoundGestureBanner extends StatelessWidget {
  const SoundGestureBanner({super.key, this.stream, this.initial});

  /// Whether the sound waits; the kit's by default.
  final Stream<bool>? stream;
  final bool? initial;

  @override
  Widget build(BuildContext context) {
    return Live<bool>(
      stream: stream ?? MpvAudioKit.needsUserGestureStream,
      initial: initial ?? MpvAudioKit.needsUserGesture,
      builder: (context, waits) => !waits
          ? const SizedBox.shrink()
          : Padding(
              padding: const EdgeInsets.only(bottom: Tokens.s12),
              child: _Banner(
                icon: Icons.touch_app_rounded,
                color: Tokens.fg,
                message:
                    'Click or press a key: the browser holds the sound '
                    'until you do.',
                actions: const [],
              ),
            ),
    );
  }
}

/// A banner while the engine plays on its null output because no device
/// opened: the position runs and nothing is heard. Not when the null
/// driver was chosen. Reopen output asks the engine to try the device
/// again.
class MutedOutputBanner extends StatelessWidget {
  const MutedOutputBanner({super.key});

  @override
  Widget build(BuildContext context) {
    final scope = PlaybackScope.of(context);
    final player = scope.player;
    return Live<String>(
      stream: player.stream.currentAo,
      initial: player.state.output.currentAo,
      builder: (context, ao) => Live<String>(
        stream: player.stream.audioDriver,
        initial: player.state.settings.audioDriver,
        builder: (context, driver) {
          if (ao != 'null' || chosenNullOutput(driver)) {
            return const SizedBox.shrink();
          }
          return Padding(
            padding: const EdgeInsets.only(bottom: Tokens.s12),
            child: _Banner(
              icon: Icons.volume_off_rounded,
              color: Tokens.amber,
              message: 'No audio device: playing silently on the null output.',
              actions: [
                TextButton(
                  onPressed: () => scope.guard(player.reloadAudio),
                  child: const Text('Reopen output'),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// Whether the driver setting asks for the null output itself: `null`,
/// a list with `null` in it (`pipewire,null`), or `null` with options
/// (`null=untimed`), as mpv reads it.
bool chosenNullOutput(String driver) => driver
    .split(',')
    .map((d) => d.trim())
    .any((d) => d == 'null' || d.startsWith('null='));

/// A tinted banner: an icon and a message in [color], then [actions].
class _Banner extends StatelessWidget {
  const _Banner({
    required this.icon,
    required this.color,
    required this.message,
    required this.actions,
    this.spoken,
  });

  final IconData icon;
  final Color color;
  final String message;

  /// What a screen reader says for [message], when it keeps changing.
  final String? spoken;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      liveRegion: true,
      container: true,
      child: Container(
        padding: const EdgeInsets.fromLTRB(
          Tokens.s16,
          Tokens.s4,
          Tokens.s8,
          Tokens.s4,
        ),
        decoration: ShapeDecoration(
          color: color.withValues(alpha: Tokens.semanticWash),
          shape: Tokens.shape(Tokens.rMd),
        ),
        child: Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          alignment: WrapAlignment.spaceBetween,
          spacing: Tokens.s8,
          runSpacing: Tokens.s4,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                StudioIcon(icon, size: Tokens.iconMd, color: color),
                const SizedBox(width: Tokens.s8),
                Flexible(
                  child: Text(
                    message,
                    semanticsLabel: spoken,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    // The body colour: the tone's own on its wash sits
                    // near 4.5:1; the icon carries the tone.
                    style: Tokens.body,
                  ),
                ),
              ],
            ),
            Row(mainAxisSize: MainAxisSize.min, children: actions),
          ],
        ),
      ),
    );
  }
}
