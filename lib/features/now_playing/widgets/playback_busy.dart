import 'package:material_ui/material_ui.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../util/reactive.dart';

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

  /// Whether a play button turns its glyph into a spinner. A seek is over
  /// before one could be read: it would only flicker.
  bool get spins => this != seeking;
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
