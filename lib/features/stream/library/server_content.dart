import 'package:material_ui/material_ui.dart';
import 'package:infinite_scroll_pagination/infinite_scroll_pagination.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart' show Playlist;

import '../../../ui/layout/layout.dart';
import '../../../ui/widgets/meta_line.dart';
import '../../../util/duration_format.dart';
import '../media_server.dart';
import '../stream_actions.dart';
import '../widgets/playlist_builder.dart' show PlaylistBuilder;
import '../widgets/stream_row.dart';
import '../widgets/stream_states.dart';
import 'album_detail.dart' show AlbumDetail;
import 'album_tiles.dart';
import 'board_lists.dart';
import 'board_view.dart';
import 'filling_grid.dart';
import 'library_browse.dart';
import 'server_library_state.dart';
import 'server_playback.dart';
import 'track_rows.dart';

/// What the view of a library holds, under its head: the albums as a grid
/// or as rows, the songs, the artists and one's albums, the playlists and
/// one's tracks, with the open album beside them or over them.
class ServerContent extends StatelessWidget {
  const ServerContent({
    super.key,
    required this.browse,
    required this.state,
    required this.playback,
    required this.grid,
    required this.phone,
    required this.onSessionExpired,
  });

  final LibraryBrowse browse;
  final ServerLibraryState state;
  final ServerPlayback playback;

  /// The albums as a grid, else as rows.
  final bool grid;

  /// The open album covers the list instead of standing beside it.
  final bool phone;
  final VoidCallback onSessionExpired;

  MediaServer get _server => playback.server;

  @override
  Widget build(BuildContext context) => switch (browse.view) {
    BoardView.albums || BoardView.recent => _withAlbum(_albums(context)),
    BoardView.songs || BoardView.favourites => _songs(),
    BoardView.artists => switch (browse.artist) {
      null => _artists(),
      final artist => _withAlbum(_artistAlbums(context, artist)),
    },
    BoardView.playlists => switch (browse.playlist) {
      null => _playlists(),
      final playlist => _playlistTracks(playlist),
    },
  };

  Future<void> _albumAction(
    BuildContext context,
    ServerAlbum album,
    RowAction action,
  ) async {
    try {
      final tracks = await browse.tracksOf(album);
      if (!context.mounted) return;
      if (action == RowAction.playNow) {
        await playback.playFrom(tracks, 0);
      } else {
        await playback.run(context, action, tracks);
      }
    } catch (e) {
      if (context.mounted) playback.onFailure(e);
    }
  }

  Widget _error(Object error, VoidCallback retry) {
    final kind = _server.classify(error);
    return StreamMessage(
      icon: kind == FailureKind.network
          ? Icons.wifi_off_rounded
          : Icons.error_outline_rounded,
      error: true,
      title: kind == FailureKind.network
          ? '${_server.name} is not reachable'
          : 'Could not load the library',
      message: kind == FailureKind.other
          ? 'The server could not answer. Try again in a moment.'
          : describeFailure(kind, error),
      details: kind == FailureKind.other ? failureDetail(error) : null,
      actionLabel: kind == FailureKind.auth ? 'Sign in again' : 'Retry',
      onAction: kind == FailureKind.auth ? onSessionExpired : retry,
    );
  }

  Widget _albumTile(BuildContext context, ServerAlbum a) => AlbumTile(
    album: a,
    format: state.formats[a.id],
    selected: a.id == browse.album?.id,
    onOpen: () => browse.openAlbum(a),
    onPlay: () => _albumAction(context, a, RowAction.playNow),
    onAction: (act) => _albumAction(context, a, act),
  );

  Widget _albums(BuildContext context) => grid
      ? BoardGrid<ServerAlbum>(
          paging: browse.albums,
          empty: 'No albums',
          error: (e) => _error(e, browse.refresh),
          tile: (a) => _albumTile(context, a),
        )
      : BoardRows<ServerAlbum>(
          paging: browse.albums,
          empty: 'No albums',
          error: (e) => _error(e, browse.refresh),
          row: (a) => AlbumRow(
            album: a,
            format: state.formats[a.id],
            selected: a.id == browse.album?.id,
            onOpen: () => browse.openAlbum(a),
            onAction: (act) => _albumAction(context, a, act),
          ),
        );

  /// [list] with the open album: beside it on a desktop, over it on a
  /// phone (its arrow or Back goes back to [list]).
  Widget _withAlbum(Widget list) {
    final album = browse.album;
    if (album == null) return list;
    final detail = AlbumDetail(
      key: ValueKey(album.id),
      album: album,
      load: browse.tracksOf,
      playback: playback,
      errorView: _error,
      onBack: browse.closeAlbum,
    );
    if (phone) {
      return PopScope(
        canPop: false,
        onPopInvokedWithResult: (popped, _) {
          if (!popped) browse.closeAlbum();
        },
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
          child: detail,
        ),
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(child: list),
        SizedBox(
          width: 380,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(0, 12, 16, 0),
            child: detail,
          ),
        ),
      ],
    );
  }

  /// Track [index] of [tracks], marked while [queue] plays it.
  Widget _trackRow(
    BuildContext context,
    Playlist queue,
    List<ServerTrack> tracks,
    int index, {
    Future<List<ServerTrack>> Function(int start, int count)? more,
  }) {
    final track = tracks[index];
    final (id, server) = currentServerTrack(queue);
    return ServerTrackRow(
      track: track,
      kind: _server.kind,
      favorites: playback.favorites,
      current: server == _server.kind.name && id == track.id,
      onTap: () => playback.playFrom(tracks, index, more: more),
      onAction: (a) => playback.run(context, a, [track]),
    );
  }

  Widget _songs() => PlaylistBuilder(
    player: playback.actions.player,
    builder: (context, queue) => PagingListener<int, ServerTrack>(
      controller: browse.songs,
      builder: (context, songs, fetchNextPage) {
        final tracks = songs.items;
        return PagedListView<int, ServerTrack>.separated(
          state: songs,
          fetchNextPage: fetchNextPage,
          padding: EdgeInsets.fromLTRB(16, 4, 16, PageEnd.of(context)),
          separatorBuilder: (_, _) => const SizedBox(height: StreamRow.gap),
          builderDelegate: PagedChildBuilderDelegate<ServerTrack>(
            itemBuilder: (context, _, index) => _trackRow(
              context,
              queue,
              tracks,
              index,
              more: browse.songsAfter(),
            ),
            firstPageProgressIndicatorBuilder: (_) =>
                const StreamLoading(label: 'Loading songs'),
            newPageProgressIndicatorBuilder: (_) => const StreamLoading(),
            firstPageErrorIndicatorBuilder: (_, e) => _error(e, browse.refresh),
            noItemsFoundIndicatorBuilder: (_) => StreamMessage(
              icon: Icons.library_music_outlined,
              title: browse.view == BoardView.favourites
                  ? 'No favourites yet'
                  : 'No songs',
              message: browse.view == BoardView.favourites
                  ? 'Songs you mark as favourites gather here.'
                  : 'The ${_server.name} library has no music yet.',
            ),
          ),
        );
      },
    ),
  );

  Widget _artists() => BoardGrid<ServerArtist>(
    paging: browse.artists,
    empty: 'No artists',
    error: (e) => _error(e, browse.refresh),
    tile: (a) => NamedTile(
      title: a.name,
      artUrl: a.artUrl,
      seed: a.name,
      round: true,
      onOpen: () => browse.openArtist(a),
    ),
  );

  Widget _artistAlbums(BuildContext context, ServerArtist artist) =>
      FutureBuilder(
        future: browse.albumsOf(artist),
        builder: (_, snap) {
          if (snap.hasError) {
            return _error(snap.error!, () => browse.retryArtist(artist));
          }
          final albums = snap.data;
          if (albums == null) {
            return const StreamLoading(label: 'Loading albums');
          }
          return SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(24, 12, 24, PageEnd.of(context)),
            child: FillingGrid(
              children: [for (final a in albums) _albumTile(context, a)],
            ),
          );
        },
      );

  Widget _playlists() => BoardGrid<ServerPlaylist>(
    paging: browse.playlists,
    empty: 'No playlists',
    error: (e) => _error(e, browse.refresh),
    tile: (p) => NamedTile(
      title: p.name,
      artUrl: p.artUrl,
      seed: p.name,
      subtitle: [
        if (p.trackCount case final n?) n == 1 ? '1 track' : '$n tracks',
        if (p.duration case final d?) formatDuration(d),
      ].join(metaSeparator),
      onOpen: () => browse.openPlaylist(p),
    ),
  );

  Widget _playlistTracks(ServerPlaylist playlist) => FutureBuilder(
    future: browse.tracksIn(playlist),
    builder: (context, snap) {
      if (snap.hasError) {
        return _error(snap.error!, () => browse.retryPlaylist(playlist));
      }
      final tracks = snap.data;
      if (tracks == null) return const StreamLoading(label: 'Loading tracks');
      return PlaylistBuilder(
        player: playback.actions.player,
        builder: (context, queue) => ListView(
          padding: EdgeInsets.fromLTRB(16, 4, 16, PageEnd.of(context)),
          children: [
            for (final i in Iterable<int>.generate(tracks.length)) ...[
              if (i > 0) const SizedBox(height: StreamRow.gap),
              _trackRow(context, queue, tracks, i),
            ],
          ],
        ),
      );
    },
  );
}
