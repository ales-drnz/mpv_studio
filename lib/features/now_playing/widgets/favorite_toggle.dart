import 'package:flutter/widgets.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../stream/favorites_controller.dart';
import '../../stream/media_server.dart' show ServerKind;

/// Whether the server track [media] is in its favourites, and the call
/// that turns it; nothing for a track that is no server's.
class FavoriteToggle extends StatelessWidget {
  const FavoriteToggle({
    super.key,
    required this.media,
    required this.favorites,
    required this.builder,
  });

  final Media? media;
  final FavoritesController favorites;
  final Widget Function(BuildContext context, bool on, VoidCallback flip)
  builder;

  @override
  Widget build(BuildContext context) {
    final extras = media?.extras;
    final id = extras?['serverId'];
    final kind = ServerKind.values
        .where((k) => k.name == extras?['server'])
        .firstOrNull;
    if (id is! String || kind == null) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: favorites,
      builder: (context, _) {
        final on = favorites.resolved(kind, id, extras?['isFavorite'] == true);
        return builder(context, on, () => favorites.setFavorite(kind, id, !on));
      },
    );
  }
}
