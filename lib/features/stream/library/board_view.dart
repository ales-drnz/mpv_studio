import '../media_server.dart';

/// The views of a signed-in library, as the sources column lists them.
enum BoardView {
  songs('Songs'),
  albums('Albums'),
  artists('Artists'),
  playlists('Playlists'),
  favourites('Favourites'),
  recent('Recently added');

  final String label;
  const BoardView(this.label);

  /// Its count in [c], when the view has one.
  int? countIn(LibraryCounts? c) => switch (this) {
    songs => c?.songs,
    albums => c?.albums,
    artists => c?.artists,
    playlists => c?.playlists,
    favourites => c?.favourites,
    recent => null,
  };
}
