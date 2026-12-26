import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:infinite_scroll_pagination/infinite_scroll_pagination.dart';

import '../../../ui/widgets/meta_line.dart' show metaSeparator;
import '../media_server.dart';
import 'board_view.dart';
import 'server_library_state.dart';

/// Browsing one signed-in library: the view, the search, the order and the
/// filters, the lists they give, read a page at a time, and the artist,
/// playlist or album open over them.
class LibraryBrowse extends ChangeNotifier {
  LibraryBrowse({
    required MediaServer server,
    required ServerLibraryState state,
    required BoardView view,
    required this.onExpired,
  }) : _server = server,
       _state = state,
       _view = view {
    _state.addListener(_onState);
  }

  /// Told when a reading finds the session expired.
  final VoidCallback onExpired;

  /// How many items a page asks for.
  static const pageSize = 50;

  /// How long the search waits for the next letter.
  static const searchDelay = Duration(milliseconds: 350);

  // ---- the server ----

  MediaServer _server;
  ServerLibraryState _state;

  /// Reads from [server] from now on, with the formats of [state].
  void attach(MediaServer server, ServerLibraryState state) {
    _server = server;
    if (identical(state, _state)) return;
    _state.removeListener(_onState);
    _state = state..addListener(_onState);
    // Another server's formats: a filter waiting reads with them.
    _checkFormats();
  }

  void _onState() {
    // The formats index arrives late: a format filter waiting for it
    // goes on, and the tiles learn their formats.
    _checkFormats();
    notifyListeners();
  }

  // ---- what is asked for ----

  BoardView _view;
  BoardView get view => _view;
  set view(BoardView view) {
    if (view == _view) return;
    _change(() {
      _view = view;
      _album = null;
      _artist = null;
      _playlist = null;
    });
  }

  String _query = '';

  /// The search the lists show, trimmed.
  String get query => _query;

  Timer? _debounce;

  /// Searches [text] once the typing rests. The results show: an artist or
  /// a playlist open closes over them, and so does an album that covers
  /// the list, as on a phone ([albumCovers]).
  void search(String text, {required bool albumCovers}) {
    _debounce?.cancel();
    _debounce = Timer(searchDelay, () {
      if (text.trim() == _query) return;
      _change(() {
        _query = text.trim();
        _artist = null;
        _playlist = null;
        if (albumCovers || _view == BoardView.artists) _album = null;
      });
    });
  }

  AlbumSort _sort = AlbumSort.recentlyAdded;

  /// The order picked for the albums.
  AlbumSort get sort => _sort;
  set sort(AlbumSort v) => _change(() => _sort = v);

  /// The order the albums are in: Recently added has its own.
  AlbumSort get albumSort =>
      _view == BoardView.recent ? AlbumSort.recentlyAdded : _sort;

  bool _lossless = false;
  bool get lossless => _lossless;
  set lossless(bool v) => _change(() => _lossless = v);

  bool _hiRes = false;
  bool get hiRes => _hiRes;
  set hiRes(bool v) => _change(() => _hiRes = v);

  bool _favouritesOnly = false;
  bool get favouritesOnly => _favouritesOnly;
  set favouritesOnly(bool v) => _change(() => _favouritesOnly = v);

  ServerGenre? _genre;
  ServerGenre? get genre => _genre;
  set genre(ServerGenre? v) => _change(() => _genre = v);

  int? _year;
  int? get year => _year;
  set year(int? v) => _change(() => _year = v);

  void _change(VoidCallback change) {
    // A menu can answer after its page is gone.
    if (_disposed) return;
    change();
    refresh();
    notifyListeners();
  }

  /// Reads the lists again.
  void refresh() {
    _albums.refresh();
    _songs.refresh();
    _artists.refresh();
    _playlists.refresh();
  }

  /// "398 of 412" and "lossless", joined with [metaSeparator], while a
  /// filter keeps some albums out. How many is known once they load.
  String? get summary {
    final on = [
      if (_lossless) 'lossless',
      if (_hiRes) 'hi-res',
      if (_favouritesOnly) 'favourites',
      ?_genre?.name,
      if (_year != null) '$_year',
    ];
    if (on.isEmpty) return null;
    final total = _state.counts?.albums;
    final kept = _albums.total;
    if (kept == null) return on.join(metaSeparator);
    return [
      total == null ? '$kept' : '$kept of $total',
      ...on,
    ].join(metaSeparator);
  }

  // ---- the lists ----

  PagingController<int, ServerAlbum> get albums => _albums.paging;
  PagingController<int, ServerTrack> get songs => _songs.paging;
  PagingController<int, ServerArtist> get artists => _artists.paging;
  PagingController<int, ServerPlaylist> get playlists => _playlists.paging;

  late final _albums = _PagedList<ServerAlbum>(
    page: (start) => _guarded(
      () => _server.fetchAlbums(
        startIndex: start,
        pageSize: pageSize,
        query: _query,
        sort: albumSort,
        filter: _filter,
      ),
    ),
    // The servers do not filter by format: the albums are read whole and
    // kept on this side.
    whole: () => _lossless || _hiRes ? _guarded(_albumsByFormat) : null,
  );

  late final _songs = _PagedList<ServerTrack>(
    page: (start) => _guarded(
      () => _server.fetchTracks(
        startIndex: start,
        pageSize: pageSize,
        query: _query,
        favourites: _view == BoardView.favourites,
      ),
    ),
  );

  /// Reads the songs that come after those on show, as they are asked for
  /// now: the list may show others by then.
  Future<List<ServerTrack>> Function(int start, int count) songsAfter() {
    final query = _query, favourites = _view == BoardView.favourites;
    return (start, count) async {
      final page = await _server.fetchTracks(
        startIndex: start,
        pageSize: count,
        query: query,
        favourites: favourites,
      );
      return page.items;
    };
  }

  late final _artists = _PagedList<ServerArtist>(
    page: (start) => _guarded(
      () => _server.fetchArtists(
        startIndex: start,
        pageSize: pageSize,
        query: _query,
      ),
    ),
  );

  late final _playlists = _PagedList<ServerPlaylist>(
    page: (start) => _guarded(
      () => _server.fetchPlaylists(startIndex: start, pageSize: pageSize),
    ),
    // The servers do not search playlists: they are read whole and the
    // name is matched on this side.
    whole: () => _query.isEmpty ? null : _guarded(_playlistsByName),
  );

  AlbumFilter get _filter =>
      AlbumFilter(favourites: _favouritesOnly, genre: _genre, year: _year);

  bool _passes(ServerAlbum a) {
    final f = _state.formats[a.id];
    if (_lossless && !(f?.lossless ?? false)) return false;
    if (_hiRes && !(f?.hiRes ?? false)) return false;
    return true;
  }

  Future<List<ServerAlbum>> _albumsByFormat() async {
    // Lossless and hi-res need the formats index: until it is read the
    // albums stay loading, not empty.
    await _formatsRead();
    // The search as it was asked, not as it is when a page comes back.
    final (query, sort, filter) = (_query, albumSort, _filter);
    final all = await _readAll(
      (start, size) => _server.fetchAlbums(
        startIndex: start,
        pageSize: size,
        query: query,
        sort: sort,
        filter: filter,
      ),
    );
    return all.where(_passes).toList();
  }

  Future<List<ServerPlaylist>> _playlistsByName() async {
    final query = _query.toLowerCase();
    final all = await _readAll(
      (start, size) =>
          _server.fetchPlaylists(startIndex: start, pageSize: size),
    );
    return all.where((p) => p.name.toLowerCase().contains(query)).toList();
  }

  static Future<List<T>> _readAll<T>(
    Future<LibraryPage<T>> Function(int start, int size) fetch,
  ) async {
    const size = 500;
    final all = <T>[];
    for (var start = 0; ; start += size) {
      final page = await fetch(start, size);
      all.addAll(page.items);
      if (page.items.isEmpty || all.length >= page.total) return all;
    }
  }

  /// Completes when [ServerLibraryState.formats] covers the library.
  Completer<void>? _formatsWait;

  Future<void> _formatsRead() {
    if (_state.formatsReady) return Future.value();
    // Asked for again (Retry): so are the formats.
    _state.retryFormats();
    if (_state.formatsFailed) return Future.error(const _FormatsUnread());
    return (_formatsWait ??= Completer<void>()).future;
  }

  /// Lets a reading waiting in [_formatsRead] go on, once it can.
  void _checkFormats() {
    final wait = _formatsWait;
    if (wait == null) return;
    if (_state.formatsReady) {
      _formatsWait = null;
      wait.complete();
    } else if (_state.formatsFailed) {
      _formatsWait = null;
      wait.completeError(const _FormatsUnread());
    }
  }

  bool _disposed = false;

  Future<T> _guarded<T>(Future<T> Function() load) async {
    try {
      return await load();
    } catch (e) {
      if (!_disposed && _server.classify(e) == FailureKind.auth) onExpired();
      rethrow;
    }
  }

  // ---- what is open ----

  ServerAlbum? _album;
  ServerArtist? _artist;
  ServerPlaylist? _playlist;

  /// The album open, beside its list or over it.
  ServerAlbum? get album => _album;

  /// The artist whose albums show instead of the artists.
  ServerArtist? get artist => _artist;

  /// The playlist whose tracks show instead of the playlists.
  ServerPlaylist? get playlist => _playlist;

  /// Whether [up] goes somewhere.
  bool get canGoUp => _artist != null || _playlist != null;

  void openAlbum(ServerAlbum album) {
    _album = album;
    notifyListeners();
  }

  void closeAlbum() {
    _album = null;
    notifyListeners();
  }

  void openArtist(ServerArtist artist) {
    _artist = artist;
    notifyListeners();
  }

  void openPlaylist(ServerPlaylist playlist) {
    _playlist = playlist;
    notifyListeners();
  }

  /// Back to the artists or the playlists.
  void up() {
    _artist = null;
    _playlist = null;
    _album = null;
    notifyListeners();
  }

  final _albumTracks = <String, Future<List<ServerTrack>>>{};
  final _artistAlbums = <String, Future<List<ServerAlbum>>>{};
  final _playlistTracks = <String, Future<List<ServerTrack>>>{};

  /// The tracks of [album], read once; a failure is not kept.
  Future<List<ServerTrack>> tracksOf(ServerAlbum album) =>
      _albumTracks.putIfAbsent(album.id, () async {
        try {
          return await _guarded(() => _server.fetchAlbumTracks(album));
        } catch (_) {
          _albumTracks.remove(album.id);
          rethrow;
        }
      });

  /// The albums of [artist], read once until [retryArtist].
  Future<List<ServerAlbum>> albumsOf(ServerArtist artist) =>
      _artistAlbums[artist.id] ??= _server.fetchArtistAlbums(artist);

  void retryArtist(ServerArtist artist) {
    _artistAlbums.remove(artist.id);
    notifyListeners();
  }

  /// The tracks of [playlist], read once until [retryPlaylist].
  Future<List<ServerTrack>> tracksIn(ServerPlaylist playlist) =>
      _playlistTracks[playlist.id] ??= _server.fetchPlaylistTracks(playlist);

  void retryPlaylist(ServerPlaylist playlist) {
    _playlistTracks.remove(playlist.id);
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _debounce?.cancel();
    _state.removeListener(_onState);
    _albums.dispose();
    _songs.dispose();
    _artists.dispose();
    _playlists.dispose();
    super.dispose();
  }
}

/// A list read a page at a time from the server or, where only this side
/// can tell what belongs in it, read whole once and paged from there.
class _PagedList<T> {
  _PagedList({required this.page, this.whole});

  final Future<LibraryPage<T>> Function(int start) page;

  /// Reads the list whole; null while the server pages it.
  final Future<List<T>>? Function()? whole;

  /// How many items the list has, once a page came.
  int? total;

  List<T>? _kept;

  /// Which reading the list is on: a refresh starts another, and what an
  /// older one brings back late is not kept.
  int _reading = 0;

  late final paging = PagingController<int, T>(
    getNextPageKey: (s) {
      final have = s.items.length;
      if (s.lastPageIsEmpty) return null;
      if (total case final total? when have >= total) return null;
      return have;
    },
    fetchPage: _fetch,
  );

  Future<List<T>> _fetch(int start) async {
    final reading = _reading;
    if (_kept case final kept?) return _slice(kept, start);
    if (whole?.call() case final whole?) {
      final all = await whole;
      if (reading == _reading) {
        _kept = all;
        total = all.length;
      }
      return _slice(all, start);
    }
    final page = await this.page(start);
    if (reading == _reading) total = page.total;
    return page.items;
  }

  static List<T> _slice<T>(List<T> all, int start) =>
      all.skip(start).take(LibraryBrowse.pageSize).toList();

  void refresh() {
    _reading++;
    total = null;
    _kept = null;
    paging.refresh();
  }

  void dispose() => paging.dispose();
}

/// The formats index could not be read, so Lossless and Hi-res cannot
/// filter. An [Exception], so the list shows it as its error.
class _FormatsUnread implements Exception {
  const _FormatsUnread();

  @override
  String toString() => 'The album formats could not be read';
}
