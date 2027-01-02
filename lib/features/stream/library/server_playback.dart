import 'package:material_ui/material_ui.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../ui/widgets/studio_snack.dart';
import '../favorites_controller.dart';
import '../media_server.dart';
import '../stream_actions.dart';
import 'track_rows.dart';

/// Plays a server's tracks with the picked [StreamOptions]: what the song
/// list and the album detail call when a row is tapped or its menu used.
class ServerPlayback {
  const ServerPlayback({
    required this.server,
    required this.actions,
    required this.favorites,
    required this.options,
    required this.onFailure,
  });

  final MediaServer server;
  final StreamActions actions;
  final FavoritesController favorites;
  final StreamOptions options;

  /// Gets what stopped the queue entries from being built (no session,
  /// most often); nothing reaches the player then.
  final ValueChanged<Object> onFailure;

  /// How many tracks of a list read page by page follow the ones on show
  /// into the queue, a page at a time.
  static const followed = 1000;
  static const _page = 200;

  /// The queue entries for [tracks], or null (after [onFailure]) when the
  /// server cannot build them.
  List<Media>? _medias(Iterable<ServerTrack> tracks) {
    try {
      return [
        for (final t in tracks)
          serverMedia(
            server,
            t,
            options,
            isFavorite: favorites.resolved(server.kind, t.id, t.isFavorite),
          ),
      ];
    } catch (e) {
      onFailure(e);
      return null;
    }
  }

  /// Replaces the queue with [tracks] and plays the one at [index].
  ///
  /// [more] reads the tracks that come after those on show, from a place on
  /// and so many at most: they join the queue while it stays as it was left.
  Future<void> playFrom(
    List<ServerTrack> tracks,
    int index, {
    Future<List<ServerTrack>> Function(int start, int count)? more,
  }) async {
    if (index < 0 || index >= tracks.length) return;
    final medias = _medias(tracks);
    if (medias == null) return;
    await actions.playAll(medias, index: index);
    if (more == null) return;
    var last = medias;
    var start = tracks.length;
    final end = start + followed;
    while (start < end) {
      final List<ServerTrack> page;
      try {
        page = await more(start, _page);
      } on Object {
        return; // The tracks that came play; the list says what is wrong.
      }
      if (page.isEmpty) return;
      final next = _medias(page);
      if (next == null || !await actions.follow(last, next)) return;
      last = next;
      start += page.length;
    }
  }

  /// Runs [action] on [tracks] from a row's menu or star. A favourite the
  /// server refuses is undone and reported under [context].
  Future<void> run(
    BuildContext context,
    RowAction action,
    List<ServerTrack> tracks,
  ) async {
    switch (action) {
      case RowAction.favorite || RowAction.unfavorite:
        final messenger = ScaffoldMessenger.maybeOf(context);
        final value = action == RowAction.favorite;
        for (final t in tracks) {
          final ok = await favorites.setFavorite(server.kind, t.id, value);
          if (!ok) {
            messenger?.showStudioSnack(
              '${server.name} did not save the favorite for "${t.title}".',
              replace: false,
            );
          }
        }
      default:
        final medias = _medias(tracks);
        if (medias != null) await actions.run(action, medias);
    }
  }
}
