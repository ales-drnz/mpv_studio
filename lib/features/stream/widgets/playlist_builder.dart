import 'package:material_ui/material_ui.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

/// The key that lights up the row that started the current track: the
/// `origin` extra when set, else the media URI. Empty when nothing plays.
String playingOrigin(Playlist pl) {
  final m = pl.current;
  if (m == null) return '';
  return (m.extras?['origin'] as String?) ?? m.uri;
}

/// Rebuilds with the queue of [player].
class PlaylistBuilder extends StatelessWidget {
  const PlaylistBuilder({
    super.key,
    required this.player,
    required this.builder,
  });

  final PlayerApi player;
  final Widget Function(BuildContext context, Playlist playlist) builder;

  @override
  Widget build(BuildContext context) => StreamBuilder<Playlist>(
    stream: player.stream.playlist,
    initialData: player.state.playback.playlist,
    builder: (context, snap) =>
        builder(context, snap.data ?? player.state.playback.playlist),
  );
}
