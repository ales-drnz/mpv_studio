import 'dart:math' as math;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:infinite_scroll_pagination/infinite_scroll_pagination.dart';

import '../../../ui/glyphs.dart';
import '../../../ui/layout/layout.dart';
import '../../../ui/tokens.dart';
import '../widgets/stream_row.dart';
import '../../../ui/widgets/focus_ring.dart';
import '../../../ui/widgets/studio_snack.dart';
import '../../../util/duration_format.dart';
import '../../../shell/ui_memory.dart';
import '../favorites_controller.dart';
import '../media_server.dart';
import '../stream_actions.dart';
import '../widgets/reference_list.dart' show PlaylistBuilder;
import '../widgets/stream_states.dart';
import 'album_views.dart' show AlbumDetail;
import 'board_chips.dart';
import 'phone_library.dart';
import '../../now_playing/phone/phone_now_playing.dart' show PhoneIconButton;
import 'server_cover.dart';
import 'server_playback.dart';
import 'server_state.dart';
import 'server_quality.dart';
import 'stream_options.dart';
import 'track_rows.dart';
import '../../../ui/widgets/meta_line.dart';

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

/// A signed-in library on a desktop, as the design board draws it: a 64
/// high toolbar (where you are and how many, the search, the order, grid
/// or rows, the quality, the account), a row of quick filters, then the
/// albums as a grid of 168 covers or as rows; the songs, the artists, the
/// playlists and the favourites in their own views.
class ServerBoard extends StatefulWidget {
  const ServerBoard({
    super.key,
    required this.server,
    required this.state,
    required this.actions,
    required this.favorites,
    required this.view,
    required this.onSignOut,
    required this.onSessionExpired,
    this.onManage,
    this.phone = false,
    this.sources,
    this.onView,
  });

  /// A phone's library, as the board draws it: the search pill with the
  /// server, [sources], the views, the head over two columns of covers.
  final bool phone;

  /// The row of sources a phone shows under the search.
  final Widget? sources;

  /// Opens another view (the phone's row of views).
  final ValueChanged<BoardView>? onView;

  final MediaServer server;
  final ServerLibraryState state;
  final StreamActions actions;
  final FavoritesController favorites;
  final BoardView view;
  final VoidCallback onSignOut;
  final VoidCallback onSessionExpired;

  /// Opens the server's settings.
  final VoidCallback? onManage;

  @override
  State<ServerBoard> createState() => _ServerBoardState();
}

class _ServerBoardState extends State<ServerBoard> {
  static const _pageSize = 50;

  final _search = TextEditingController();
  Timer? _debounce;
  String _query = '';
  AlbumSort _sort = AlbumSort.recentlyAdded;
  bool _grid = true;
  bool _lossless = false;
  bool _hiRes = false;
  bool _favouritesOnly = false;
  ServerGenre? _genre;
  int? _year;

  /// The quality the user chose for this server last, else the default.
  late StreamOptions _options = _keptOptions;

  StreamOptions get _keptOptions => ServerQuality.read(
    widget.server.kind,
    UiMemory.recall<String>(context, ServerQuality.key(widget.server.kind)),
  );

  /// Settings changed the quality of a server.
  void _onQuality() => setState(() => _options = _keptOptions);

  void _setOptions(StreamOptions o) {
    setState(() => _options = o);
    UiMemory.keep(
      context,
      ServerQuality.key(widget.server.kind),
      encodeStreamOptions(o),
    );
  }

  ServerAlbum? _openAlbum;
  ServerArtist? _openArtist;
  ServerPlaylist? _openPlaylist;
  final _albumTracks = <String, Future<List<ServerTrack>>>{};

  MediaServer get _server => widget.server;

  ServerPlayback get _playback => ServerPlayback(
    server: _server,
    actions: widget.actions,
    favorites: widget.favorites,
    options: _options,
    onFailure: _onFailure,
  );

  void _onFailure(Object error) {
    if (!mounted) return;
    final kind = _server.classify(error);
    if (kind == FailureKind.auth) {
      widget.onSessionExpired();
      return;
    }
    showStudioSnack(
      context,
      describeFailure(kind, error),
      replace: false,
      tone: ToastTone.error,
    );
  }

  // ---- paging ----

  int? _albumTotal;

  /// Which reading the lists are on: a refresh starts another, and what
  /// an older one brings back late is not kept.
  int _reading = 0;

  /// All the albums the server keeps for the order and filter, read whole
  /// when lossless or hi-res keep them on this side.
  List<ServerAlbum>? _kept;

  bool get _formatFilter => _lossless || _hiRes;

  bool _passes(ServerAlbum a) {
    final f = widget.state.formats[a.id];
    if (_lossless && !(f?.lossless ?? false)) return false;
    if (_hiRes && !(f?.hiRes ?? false)) return false;
    return true;
  }

  AlbumFilter get _filter =>
      AlbumFilter(favourites: _favouritesOnly, genre: _genre, year: _year);

  AlbumSort get _albumSort =>
      widget.view == BoardView.recent ? AlbumSort.recentlyAdded : _sort;

  late final _albums = PagingController<int, ServerAlbum>(
    getNextPageKey: (s) {
      final have = s.items.length;
      if (s.lastPageIsEmpty) return null;
      final total = _formatFilter ? _kept?.length : _albumTotal;
      if (total != null && have >= total) return null;
      return have;
    },
    fetchPage: (start) => _guarded(() async {
      final reading = _reading;
      if (_formatFilter) {
        // Lossless and hi-res need the formats index: until it is read
        // the albums stay loading, not empty.
        await _formatsRead();
        final all = _kept ?? await _allAlbums();
        if (reading == _reading) _kept ??= all;
        return all.skip(start).take(_pageSize).toList();
      }
      final page = await _server.fetchAlbums(
        startIndex: start,
        pageSize: _pageSize,
        query: _query,
        sort: _albumSort,
        filter: _filter,
      );
      if (reading == _reading) _albumTotal = page.total;
      return page.items;
    }),
  );

  /// Completes when [ServerLibraryState.formats] covers the library.
  Completer<void>? _formatsWait;

  Future<void> _formatsRead() {
    final s = widget.state;
    if (s.formatsReady) return Future.value();
    if (s.formatsFailed) {
      return Future.error(const _FormatsUnread());
    }
    return (_formatsWait ??= Completer<void>()).future;
  }

  /// Lets a reading waiting in [_formatsRead] go on, once it can.
  void _checkFormats() {
    final wait = _formatsWait;
    if (wait == null) return;
    final s = widget.state;
    if (s.formatsReady) {
      _formatsWait = null;
      wait.complete();
    } else if (s.formatsFailed) {
      _formatsWait = null;
      wait.completeError(const _FormatsUnread());
    }
  }

  Future<List<ServerAlbum>> _allAlbums() async {
    // The search as it was asked, not as it is when a page comes back.
    final (query, sort, filter) = (_query, _albumSort, _filter);
    final all = <ServerAlbum>[];
    for (var start = 0; ; start += 500) {
      final page = await _server.fetchAlbums(
        startIndex: start,
        pageSize: 500,
        query: query,
        sort: sort,
        filter: filter,
      );
      all.addAll(page.items);
      if (page.items.isEmpty || all.length >= page.total) break;
    }
    return [
      for (final a in all)
        if (_passes(a)) a,
    ];
  }

  int? _songTotal;
  late final _songs = PagingController<int, ServerTrack>(
    getNextPageKey: (s) {
      final have = s.items.length;
      if (s.lastPageIsEmpty) return null;
      if (_songTotal != null && have >= _songTotal!) return null;
      return have;
    },
    fetchPage: (start) => _guarded(() async {
      final reading = _reading;
      final page = await _server.fetchTracks(
        startIndex: start,
        pageSize: _pageSize,
        query: _query,
        favourites: widget.view == BoardView.favourites,
      );
      if (reading == _reading) _songTotal = page.total;
      return page.items;
    }),
  );

  int? _artistTotal;
  late final _artists = PagingController<int, ServerArtist>(
    getNextPageKey: (s) {
      final have = s.items.length;
      if (s.lastPageIsEmpty) return null;
      if (_artistTotal != null && have >= _artistTotal!) return null;
      return have;
    },
    fetchPage: (start) => _guarded(() async {
      final reading = _reading;
      final page = await _server.fetchArtists(
        startIndex: start,
        pageSize: _pageSize,
        query: _query,
      );
      if (reading == _reading) _artistTotal = page.total;
      return page.items;
    }),
  );

  int? _playlistTotal;
  late final _playlists = PagingController<int, ServerPlaylist>(
    getNextPageKey: (s) {
      final have = s.items.length;
      if (s.lastPageIsEmpty) return null;
      if (_playlistTotal != null && have >= _playlistTotal!) return null;
      return have;
    },
    fetchPage: (start) => _guarded(() async {
      final reading = _reading;
      if (_query.isNotEmpty) {
        final all = _keptPlaylists ?? await _matchingPlaylists();
        if (reading == _reading) {
          _keptPlaylists ??= all;
          _playlistTotal = all.length;
        }
        return all.skip(start).take(_pageSize).toList();
      }
      final page = await _server.fetchPlaylists(
        startIndex: start,
        pageSize: _pageSize,
      );
      if (reading == _reading) _playlistTotal = page.total;
      return page.items;
    }),
  );

  /// The playlists whose name holds the search, read whole: the servers
  /// do not search playlists, so the name is matched on this side.
  List<ServerPlaylist>? _keptPlaylists;

  Future<List<ServerPlaylist>> _matchingPlaylists() async {
    final query = _query.toLowerCase();
    final all = <ServerPlaylist>[];
    for (var start = 0; ; start += 500) {
      final page = await _server.fetchPlaylists(
        startIndex: start,
        pageSize: 500,
      );
      all.addAll(page.items);
      if (page.items.isEmpty || all.length >= page.total) break;
    }
    return [
      for (final p in all)
        if (p.name.toLowerCase().contains(query)) p,
    ];
  }

  Future<T> _guarded<T>(Future<T> Function() load) async {
    try {
      return await load();
    } catch (e) {
      if (_server.classify(e) == FailureKind.auth && mounted) {
        WidgetsBinding.instance.addPostFrameCallback(
          (_) => widget.onSessionExpired(),
        );
      }
      rethrow;
    }
  }

  void _refresh() {
    _reading++;
    _albumTotal = null;
    _songTotal = null;
    _artistTotal = null;
    _playlistTotal = null;
    _kept = null;
    _keptPlaylists = null;
    _albums.refresh();
    _songs.refresh();
    _artists.refresh();
    _playlists.refresh();
  }

  @override
  void initState() {
    super.initState();
    ServerQuality.changed.addListener(_onQuality);
    widget.state.addListener(_onState);
  }

  void _onState() {
    // The formats index arrives late: a format filter waiting for it
    // goes on, and the tiles learn their formats.
    _checkFormats();
    if (mounted) setState(() {});
  }

  @override
  void didUpdateWidget(ServerBoard old) {
    super.didUpdateWidget(old);
    if (old.state != widget.state) {
      old.state.removeListener(_onState);
      widget.state.addListener(_onState);
      // Another server's formats: a filter waiting reads with them.
      _checkFormats();
    }
    if (old.view != widget.view) {
      _openAlbum = null;
      _openArtist = null;
      _openPlaylist = null;
      _refresh();
    }
  }

  @override
  void dispose() {
    ServerQuality.changed.removeListener(_onQuality);
    widget.state.removeListener(_onState);
    _debounce?.cancel();
    _search.dispose();
    _albums.dispose();
    _songs.dispose();
    _artists.dispose();
    _playlists.dispose();
    super.dispose();
  }

  void _onSearch(String text) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () {
      if (!mounted || text.trim() == _query) return;
      setState(() {
        _query = text.trim();
        // The results show: an artist or a playlist open (or an album
        // that covers the list) closes over them.
        _openArtist = null;
        _openPlaylist = null;
        if (widget.phone || widget.view == BoardView.artists) {
          _openAlbum = null;
        }
      });
      _refresh();
    });
  }

  void _set(VoidCallback change) {
    setState(change);
    _refresh();
  }

  Future<List<ServerTrack>> _tracksOf(ServerAlbum album) =>
      _albumTracks.putIfAbsent(album.id, () async {
        try {
          return await _guarded(() => _server.fetchAlbumTracks(album));
        } catch (_) {
          _albumTracks.remove(album.id);
          rethrow;
        }
      });

  Future<void> _albumAction(ServerAlbum album, RowAction action) async {
    try {
      final tracks = await _tracksOf(album);
      if (!mounted) return;
      if (action == RowAction.playNow) {
        await _playback.playFrom(tracks, 0);
      } else {
        await _playback.run(context, action, tracks);
      }
    } catch (e) {
      if (mounted) _onFailure(e);
    }
  }

  Widget _errorView(Object error, VoidCallback retry) {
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
      onAction: kind == FailureKind.auth ? widget.onSessionExpired : retry,
    );
  }

  // ---- what is shown ----

  String get _hostName {
    final host = _server.host;
    if (host == null) return _server.name;
    final uri = Uri.tryParse(host);
    final h = uri?.host ?? host;
    return widget.state.info?.serverName ?? (h.isEmpty ? host : h);
  }

  @override
  Widget build(BuildContext context) {
    final view = widget.view;
    final albumsView = view == BoardView.albums || view == BoardView.recent;
    // The library's total, not the search's: none while a search shows.
    final count = _query.isEmpty ? view.countIn(widget.state.counts) : null;
    final crumbs = [
      _server.name,
      if (_openArtist != null) ...[
        BoardView.artists.label,
        _openArtist!.name,
      ] else if (_openPlaylist != null) ...[
        BoardView.playlists.label,
        _openPlaylist!.name,
      ] else
        view.label,
    ];
    final content = switch (view) {
      BoardView.albums || BoardView.recent => _albumPane(),
      BoardView.songs || BoardView.favourites => _songList(),
      BoardView.artists =>
        _openArtist == null
            ? _artistGrid()
            : _withAlbum(_artistAlbums(_openArtist!)),
      BoardView.playlists =>
        _openPlaylist == null
            ? _playlistGrid()
            : _playlistTracks(_openPlaylist!),
    };
    if (widget.phone) return _phoneLayout(content, albumsView, count);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        BoardToolbar(
          crumbs: crumbs,
          count: _openArtist == null && _openPlaylist == null ? count : null,
          onBack: _openArtist != null || _openPlaylist != null
              ? () => setState(() {
                  _openArtist = null;
                  _openPlaylist = null;
                  _openAlbum = null;
                })
              : null,
          search: _search,
          searchHint: 'Search $_hostName',
          onSearch: _onSearch,
          trailing: [
            if (albumsView && view != BoardView.recent)
              SortDropdown(
                value: _sort,
                onChanged: (s) => _set(() => _sort = s),
              ),
            if (albumsView)
              GridRowsToggle(
                grid: _grid,
                onChanged: (g) => setState(() => _grid = g),
              ),
            QualityChip(
              server: _server,
              options: _options,
              onChanged: _setOptions,
            ),
            AccountChip(
              server: _server,
              state: widget.state,
              name: _hostName,
              quality: describeStreamOptions(_options),
              onManage: widget.onManage,
              onSignOut: widget.onSignOut,
            ),
          ],
        ),
        if (albumsView)
          // The count the filters keep is known once the albums load.
          ListenableBuilder(
            listenable: _albums,
            builder: (context, _) => FilterRow(
              lossless: _lossless,
              hiRes: _hiRes,
              favourites: _favouritesOnly,
              genre: _genre,
              year: _year,
              server: _server,
              onLossless: (v) => _set(() => _lossless = v),
              onHiRes: (v) => _set(() => _hiRes = v),
              onFavourites: (v) => _set(() => _favouritesOnly = v),
              onGenre: (g) => _set(() => _genre = g),
              onYear: (y) => _set(() => _year = y),
              onFailure: _onFailure,
              summary: _summary(),
            ),
          ),
        Expanded(child: content),
      ],
    );
  }

  /// The views a phone's row offers: Recently added is the albums' order.
  static const _phoneViews = [
    BoardView.songs,
    BoardView.albums,
    BoardView.artists,
    BoardView.playlists,
    BoardView.favourites,
  ];

  Widget _phoneLayout(Widget content, bool albumsView, int? count) {
    final view = widget.view;
    final up = _openArtist != null || _openPlaylist != null;
    final title =
        _openArtist?.name ??
        _openPlaylist?.name ??
        (albumsView ? _albumSort.label : view.label);
    final shown = view == BoardView.recent ? BoardView.albums : view;
    final dim = Tokens.fgDim;
    return PhoneTiles(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: PhoneSearchBar(
              controller: _search,
              onChanged: _onSearch,
              hint: 'Search library',
              trailing: AccountChip(
                server: _server,
                state: widget.state,
                name: _hostName,
                quality: describeStreamOptions(_options),
                onManage: widget.onManage,
                onSignOut: widget.onSignOut,
                trigger: (open, toggle) => PhoneServerPill(
                  name: _hostName,
                  dot: widget.state.unreachable ? Tokens.red : Tokens.green,
                  open: open,
                  onTap: toggle,
                ),
              ),
            ),
          ),
          ?widget.sources,
          PhoneChipRow(
            spacing: 4,
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
            children: [
              for (final v in _phoneViews)
                PhoneViewTab(
                  label: v.label,
                  on: v == shown,
                  onTap: () => widget.onView?.call(v),
                ),
            ],
          ),
          PhoneLibraryHead(
            title: title,
            count: up ? null : count,
            back: up
                ? PhoneIconButton(
                    glyph: Glyphs.back,
                    tooltip: 'Back',
                    diameter: 40,
                    onTap: () => setState(() {
                      _openArtist = null;
                      _openPlaylist = null;
                      _openAlbum = null;
                    }),
                  )
                : null,
            actions: [
              if (albumsView && view != BoardView.recent)
                Builder(
                  builder: (context) => PhoneIconButton(
                    glyph: Glyphs.sort,
                    tooltip: 'Order: ${_sort.label}',
                    diameter: 40,
                    color: dim,
                    onTap: () async {
                      final box = context.findRenderObject() as RenderBox?;
                      final picked = await showStudioMenu<AlbumSort>(
                        context,
                        position:
                            box?.localToGlobal(
                              box.size.bottomLeft(Offset.zero),
                            ) ??
                            Offset.zero,
                        title: 'Order',
                        items: [
                          for (final s in AlbumSort.values)
                            StudioMenuItem(
                              value: s,
                              label: s.label,
                              icon: s == _sort ? Icons.check_rounded : null,
                            ),
                        ],
                      );
                      if (picked != null) _set(() => _sort = picked);
                    },
                  ),
                ),
              StreamOptionsButton(
                name: _server.name,
                protocols: _server.protocols,
                options: _options,
                onChanged: _setOptions,
                trigger: (open, toggle) => PhoneIconButton(
                  glyph: Glyphs.hd,
                  tooltip: 'Quality: ${describeStreamOptions(_options)}',
                  diameter: 40,
                  color: open ? Tokens.accent : dim,
                  onTap: toggle,
                ),
              ),
              if (albumsView)
                PhoneIconButton(
                  glyph: _grid ? Glyphs.grid : Glyphs.rows,
                  tooltip: _grid ? 'Show as rows' : 'Show as a grid',
                  diameter: 40,
                  color: dim,
                  onTap: () => setState(() => _grid = !_grid),
                ),
            ],
          ),
          Expanded(child: content),
        ],
      ),
    );
  }

  /// "398 of 412" and "lossless", joined with [metaSeparator], while a
  /// filter keeps some albums out.
  String? _summary() {
    final on = [
      if (_lossless) 'lossless',
      if (_hiRes) 'hi-res',
      if (_favouritesOnly) 'favourites',
      ?_genre?.name,
      if (_year != null) '$_year',
    ];
    if (on.isEmpty) return null;
    final total = widget.state.counts?.albums;
    final kept = _formatFilter ? _kept?.length : _albumTotal;
    if (kept == null) return on.join(metaSeparator);
    return [
      total == null ? '$kept' : '$kept of $total',
      ...on,
    ].join(metaSeparator);
  }

  Widget _albumPane() {
    final album = _openAlbum;
    final grid = _grid
        ? BoardGrid<ServerAlbum>(
            paging: _albums,
            empty: 'No albums',
            error: (e) => _errorView(e, _refresh),
            tile: (a) => AlbumTile(
              album: a,
              format: widget.state.formats[a.id],
              selected: a.id == album?.id,
              onOpen: () => setState(() => _openAlbum = a),
              onPlay: () => _albumAction(a, RowAction.playNow),
              onAction: (act) => _albumAction(a, act),
            ),
          )
        : BoardRows<ServerAlbum>(
            paging: _albums,
            empty: 'No albums',
            error: (e) => _errorView(e, _refresh),
            row: (a) => AlbumRow(
              album: a,
              format: widget.state.formats[a.id],
              selected: a.id == album?.id,
              onOpen: () => setState(() => _openAlbum = a),
              onAction: (act) => _albumAction(a, act),
            ),
          );
    return _withAlbum(grid);
  }

  /// [list] with the open album: beside it on a desktop, over it on a
  /// phone (its arrow or Back goes back to [list]).
  Widget _withAlbum(Widget list) {
    final album = _openAlbum;
    if (album == null) return list;
    if (widget.phone) {
      return PopScope(
        canPop: false,
        onPopInvokedWithResult: (popped, _) {
          if (!popped) setState(() => _openAlbum = null);
        },
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
          child: AlbumDetail(
            key: ValueKey(album.id),
            album: album,
            load: _tracksOf,
            playback: _playback,
            errorView: _errorView,
            onBack: () => setState(() => _openAlbum = null),
          ),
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
            child: AlbumDetail(
              key: ValueKey(album.id),
              album: album,
              load: _tracksOf,
              playback: _playback,
              errorView: _errorView,
              onBack: () => setState(() => _openAlbum = null),
            ),
          ),
        ),
      ],
    );
  }

  Widget _songList() => PlaylistBuilder(
    player: widget.actions.player,
    builder: (context, pl) {
      final (id, server) = currentServerTrack(pl);
      return PagingListener<int, ServerTrack>(
        controller: _songs,
        builder: (context, state, fetchNextPage) =>
            PagedListView<int, ServerTrack>.separated(
              state: state,
              fetchNextPage: fetchNextPage,
              padding: EdgeInsets.fromLTRB(16, 4, 16, PageEnd.of(context)),
              separatorBuilder: (_, _) => const SizedBox(height: StreamRow.gap),
              builderDelegate: PagedChildBuilderDelegate<ServerTrack>(
                itemBuilder: (context, track, index) => ServerTrackRow(
                  track: track,
                  kind: _server.kind,
                  favorites: widget.favorites,
                  current: server == _server.kind.name && id == track.id,
                  onTap: () => _playback.playFrom(state.items, index),
                  onAction: (a) => _playback.run(context, a, [track]),
                ),
                firstPageProgressIndicatorBuilder: (_) =>
                    const StreamLoading(label: 'Loading songs'),
                newPageProgressIndicatorBuilder: (_) => const StreamLoading(),
                firstPageErrorIndicatorBuilder: (_, e) =>
                    _errorView(e, _refresh),
                noItemsFoundIndicatorBuilder: (_) => StreamMessage(
                  icon: Icons.library_music_outlined,
                  title: widget.view == BoardView.favourites
                      ? 'No favourites yet'
                      : 'No songs',
                  message: widget.view == BoardView.favourites
                      ? 'Songs you mark as favourites gather here.'
                      : 'The ${_server.name} library has no music yet.',
                ),
              ),
            ),
      );
    },
  );

  Widget _artistGrid() => BoardGrid<ServerArtist>(
    paging: _artists,
    empty: 'No artists',
    error: (e) => _errorView(e, _refresh),
    tile: (a) => NamedTile(
      title: a.name,
      artUrl: a.artUrl,
      seed: a.name,
      round: true,
      onOpen: () => setState(() => _openArtist = a),
    ),
  );

  Widget _artistAlbums(ServerArtist artist) => FutureBuilder(
    future: _artistFuture[artist.id] ??= _server.fetchArtistAlbums(artist),
    builder: (context, snap) {
      if (snap.hasError) {
        return _errorView(snap.error!, () {
          setState(() => _artistFuture.remove(artist.id));
        });
      }
      final albums = snap.data;
      if (albums == null) return const StreamLoading(label: 'Loading albums');
      return SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(24, 12, 24, PageEnd.of(context)),
        child: FillingGrid(
          children: [
            for (final a in albums)
              AlbumTile(
                album: a,
                format: widget.state.formats[a.id],
                selected: a.id == _openAlbum?.id,
                onOpen: () => setState(() => _openAlbum = a),
                onPlay: () => _albumAction(a, RowAction.playNow),
                onAction: (act) => _albumAction(a, act),
              ),
          ],
        ),
      );
    },
  );

  final _artistFuture = <String, Future<List<ServerAlbum>>>{};
  final _playlistFuture = <String, Future<List<ServerTrack>>>{};

  Widget _playlistGrid() => BoardGrid<ServerPlaylist>(
    paging: _playlists,
    empty: 'No playlists',
    error: (e) => _errorView(e, _refresh),
    tile: (p) => NamedTile(
      title: p.name,
      artUrl: p.artUrl,
      seed: p.name,
      subtitle: [
        if (p.trackCount case final n?) n == 1 ? '1 track' : '$n tracks',
        if (p.duration case final d?) formatDuration(d),
      ].join(metaSeparator),
      onOpen: () => setState(() => _openPlaylist = p),
    ),
  );

  Widget _playlistTracks(ServerPlaylist playlist) => FutureBuilder(
    future: _playlistFuture[playlist.id] ??= _server.fetchPlaylistTracks(
      playlist,
    ),
    builder: (context, snap) {
      if (snap.hasError) {
        return _errorView(snap.error!, () {
          setState(() => _playlistFuture.remove(playlist.id));
        });
      }
      final tracks = snap.data;
      if (tracks == null) return const StreamLoading(label: 'Loading tracks');
      return PlaylistBuilder(
        player: widget.actions.player,
        builder: (context, pl) {
          final (id, server) = currentServerTrack(pl);
          return ListView(
            padding: EdgeInsets.fromLTRB(16, 4, 16, PageEnd.of(context)),
            children: [
              for (final (i, t) in tracks.indexed) ...[
                if (i > 0) const SizedBox(height: StreamRow.gap),
                ServerTrackRow(
                  track: t,
                  kind: _server.kind,
                  favorites: widget.favorites,
                  current: server == _server.kind.name && id == t.id,
                  onTap: () => _playback.playFrom(tracks, i),
                  onAction: (a) => _playback.run(context, a, [t]),
                ),
              ],
            ],
          );
        },
      );
    },
  );
}

/// The toolbar of a library view: 64 high, where it is ("Jellyfin ›
/// Albums 412"), then the search and [trailing].
class BoardToolbar extends StatelessWidget {
  const BoardToolbar({
    super.key,
    required this.crumbs,
    required this.count,
    required this.search,
    required this.searchHint,
    required this.onSearch,
    required this.trailing,
    this.onBack,
  });

  final List<String> crumbs;
  final int? count;
  final TextEditingController search;
  final String searchHint;
  final ValueChanged<String> onSearch;
  final List<Widget> trailing;

  /// Goes up a level (an artist's albums back to the artists).
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final up = Tokens.body.copyWith(
      fontSize: 14,
      fontWeight: FontWeight.w500,
      color: Tokens.fgDim,
    );
    return LayoutBuilder(builder: (context, c) => _bar(c.maxWidth, up));
  }

  /// The narrowest pane that has it all on one line; below it the crumbs
  /// and the account take a line, the search and the rest the next.
  static const double oneLine = 800;

  static final _title = Tokens.heading.copyWith(
    fontSize: 20,
    fontWeight: FontWeight.w600,
  );

  /// Each crumb's width as written.
  List<double> _widths(BuildContext context, TextStyle up) {
    final scaler = MediaQuery.textScalerOf(context);
    return [
      for (final (i, c) in crumbs.indexed)
        () {
          final p = TextPainter(
            text: TextSpan(
              text: c,
              style: i == crumbs.length - 1 ? _title : up,
            ),
            textDirection: TextDirection.ltr,
            textScaler: scaler,
            maxLines: 1,
          )..layout();
          final w = p.width;
          p.dispose();
          return w;
        }(),
    ];
  }

  Widget _bar(double width, TextStyle up) {
    final crumbRow = Builder(
      builder: (context) => _crumbs(up, _widths(context, up)),
    );
    return _layout(width, crumbRow);
  }

  /// The crumbs share the room as their text does: a row's loose flexes
  /// share it equally, which cut "Albums" beside a short "Jellyfin" though
  /// both fit. Weighted by width, each is whole when all fit and each
  /// gives way as much as the others when they do not.
  Widget _crumbs(TextStyle up, List<double> widths) {
    Widget give(int i, Widget child) =>
        Flexible(flex: math.max(1, (widths[i] * 10).round()), child: child);
    return Row(
      spacing: 4,
      children: [
        for (final (i, c) in crumbs.indexed) ...[
          if (i > 0)
            GlyphIcon(Glyphs.chevronRight, size: 16, color: Tokens.fgFaint),
          // Every crumb gives way on a narrow pane, the last
          // one too, each with an ellipsis.
          if (i < crumbs.length - 1)
            give(
              i,
              i == crumbs.length - 2 && onBack != null
                  ? InkWell(
                      onTap: onBack,
                      customBorder: Tokens.shape(Tokens.rXs),
                      child: Text(
                        c,
                        style: up,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    )
                  : Text(
                      c,
                      style: up,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
            )
          else
            give(
              i,
              Semantics(
                header: true,
                child: Text(
                  c,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: _title,
                ),
              ),
            ),
        ],
        if (count != null)
          Padding(
            padding: const EdgeInsets.only(left: 8),
            child: Text(
              '$count',
              maxLines: 1,
              style: Tokens.numeric.copyWith(
                fontSize: 12,
                color: Tokens.fgFaint,
              ),
            ),
          ),
      ],
    );
  }

  Widget _layout(double width, Widget crumbRow) {
    Widget searchBox(double? searchWidth) => Container(
      width: searchWidth,
      height: 36,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: ShapeDecoration(color: Tokens.surface3, shape: Tokens.pill),
      child: Row(
        spacing: 8,
        children: [
          GlyphIcon(Glyphs.search, size: 18, color: Tokens.fgFaint),
          Expanded(
            child: TextField(
              controller: search,
              onChanged: onSearch,
              style: Tokens.body.copyWith(fontSize: 13),
              decoration:
                  InputDecoration.collapsed(
                    hintText: searchHint,
                    hintStyle: Tokens.body.copyWith(
                      fontSize: 13,
                      color: Tokens.fgFaint,
                    ),
                  ).copyWith(
                    // Not the theme's focus ring: the box is the field.
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                  ),
            ),
          ),
        ],
      ),
    );
    if (width >= oneLine) {
      return SizedBox(
        height: 64,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Row(
            spacing: 8,
            children: [
              Expanded(child: crumbRow),
              // 208 as the board draws it, narrower on a tight pane.
              searchBox(math.min(208, math.max(120, width * 0.235))),
              ...trailing,
            ],
          ),
        ),
      );
    }
    return NarrowToolbar(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: 52,
              child: Row(
                spacing: 8,
                children: [
                  Expanded(child: crumbRow),
                  if (trailing.isNotEmpty) trailing.last,
                ],
              ),
            ),
            SizedBox(
              height: 48,
              child: Row(
                spacing: 8,
                children: [
                  Expanded(child: searchBox(null)),
                  ...trailing.take(trailing.length - 1),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A paged grid of 168 wide tiles, 16 apart and 20 between rows, that
/// asks for the next page as its end comes near.
class BoardGrid<T> extends StatelessWidget {
  const BoardGrid({
    super.key,
    required this.paging,
    required this.tile,
    required this.empty,
    required this.error,
  });

  final PagingController<int, T> paging;
  final Widget Function(T item) tile;
  final String empty;
  final Widget Function(Object error) error;

  @override
  Widget build(BuildContext context) => PagingListener<int, T>(
    controller: paging,
    builder: (context, state, fetchNextPage) {
      final items = state.items;
      if (state.error != null && items.isEmpty) return error(state.error!);
      if (items.isEmpty && state.hasNextPage) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!state.isLoading) fetchNextPage();
        });
        return const StreamLoading();
      }
      if (items.isEmpty) {
        return StreamMessage(icon: Icons.album_outlined, title: empty);
      }
      return NotificationListener<ScrollUpdateNotification>(
        onNotification: (n) {
          if (n.metrics.extentAfter < 600 &&
              state.hasNextPage &&
              !state.isLoading) {
            fetchNextPage();
          }
          return false;
        },
        child: SingleChildScrollView(
          padding: PhoneTiles.of(context)
              ? PageEnd.padding(context, top: 8).copyWith(left: 16, right: 16)
              : PageEnd.padding(context, top: 12).copyWith(left: 24, right: 24),
          child: FillingGrid(children: [for (final i in items) tile(i)]),
        ),
      );
    },
  );
}

/// [BoardGrid] as rows.
class BoardRows<T> extends StatelessWidget {
  const BoardRows({
    super.key,
    required this.paging,
    required this.row,
    required this.empty,
    required this.error,
  });

  final PagingController<int, T> paging;
  final Widget Function(T item) row;
  final String empty;
  final Widget Function(Object error) error;

  @override
  Widget build(BuildContext context) => PagingListener<int, T>(
    controller: paging,
    builder: (context, state, fetchNextPage) => PagedListView<int, T>(
      state: state,
      fetchNextPage: fetchNextPage,
      padding: EdgeInsets.fromLTRB(16, 4, 16, PageEnd.of(context)),
      builderDelegate: PagedChildBuilderDelegate<T>(
        itemBuilder: (context, item, _) => row(item),
        firstPageProgressIndicatorBuilder: (_) => const StreamLoading(),
        newPageProgressIndicatorBuilder: (_) => const StreamLoading(),
        firstPageErrorIndicatorBuilder: (_, e) => error(e),
        noItemsFoundIndicatorBuilder: (_) =>
            StreamMessage(icon: Icons.album_outlined, title: empty),
      ),
    ),
  );
}

/// An album as the board draws it: the 168 cover in its 16 corner, the
/// title, the artist and year, the format in mono; under the pointer a
/// play square and a menu over the cover.
class AlbumTile extends StatefulWidget {
  const AlbumTile({
    super.key,
    required this.album,
    required this.format,
    required this.selected,
    required this.onOpen,
    required this.onPlay,
    required this.onAction,
  });

  final ServerAlbum album;
  final ServerFormat? format;
  final bool selected;
  final VoidCallback onOpen;
  final VoidCallback onPlay;
  final ValueChanged<RowAction> onAction;

  static const double size = 168;

  /// The corner of a phone's cover.
  static const double phoneRadius = 20;

  /// The narrowest cover of a phone's two columns.
  static const double phoneSize = 130;

  /// The tile's width where it is: the grid's, which fills its row, or
  /// [size].
  static double widthOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<TileWidth>()?.width ?? size;

  @override
  State<AlbumTile> createState() => _AlbumTileState();
}

class _AlbumTileState extends State<AlbumTile> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final a = widget.album;
    // A phone's tile: the board's 20 corner, the artist alone under the
    // title, the menu on a long press.
    final phone = PhoneTiles.of(context);
    final sub = [
      if (a.artist.isNotEmpty) a.artist,
      if (a.year != null && !phone) '${a.year}',
    ];
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: SizedBox(
        width: AlbumTile.widthOf(context),
        child: Semantics(
          button: true,
          selected: widget.selected,
          label: [a.title, ...sub, ?widget.format?.label].join(', '),
          onTap: widget.onOpen,
          child: GestureDetector(
            onTap: widget.onOpen,
            onSecondaryTapUp: (d) => _menu(context, d.globalPosition),
            onLongPressStart: phone
                ? (d) => _menu(context, d.globalPosition)
                : null,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                // Picked, it stands on a tone of its own.
                if (widget.selected)
                  Positioned(
                    left: -8,
                    top: -8,
                    right: -8,
                    bottom: -8,
                    child: DecoratedBox(
                      decoration: ShapeDecoration(
                        color: Tokens.selected,
                        shape: Tokens.shape(Tokens.rLg),
                      ),
                    ),
                  ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: phone ? 0 : 2,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Stack(
                        children: [
                          SizedBox.square(
                            dimension: AlbumTile.widthOf(context),
                            child: ServerCover(
                              url: a.artUrl,
                              radius: phone
                                  ? AlbumTile.phoneRadius
                                  : Tokens.rMd,
                              seed: a.title,
                            ),
                          ),
                          if (_hover) ...[
                            Positioned(
                              right: 10,
                              bottom: 10,
                              child: _CoverButton(
                                size: 48,
                                radius: 16,
                                glyph: Glyphs.play,
                                glyphSize: 22,
                                tooltip: 'Play',
                                filled: true,
                                onTap: widget.onPlay,
                              ),
                            ),
                            Positioned(
                              right: 10,
                              top: 10,
                              child: Builder(
                                builder: (context) => _CoverButton(
                                  size: 32,
                                  radius: 16,
                                  glyph: Glyphs.more,
                                  glyphSize: 18,
                                  tooltip: 'More',
                                  onTap: () {
                                    final box =
                                        context.findRenderObject()
                                            as RenderBox?;
                                    _menu(
                                      context,
                                      box?.localToGlobal(
                                            box.size.bottomLeft(Offset.zero),
                                          ) ??
                                          Offset.zero,
                                    );
                                  },
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    Text(
                      a.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Tokens.body.copyWith(
                        fontSize: phone ? 14 : 13.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    MetaLine(
                      sub,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Tokens.body.copyWith(
                        fontSize: 12.5,
                        color: Tokens.fgDim,
                      ),
                    ),
                    Text(
                      widget.format?.label ?? '',
                      style: Tokens.numeric.copyWith(
                        fontSize: 11,
                        fontWeight: FontWeight.w500,
                        color: Tokens.fgFaint,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _menu(BuildContext context, Offset at) async {
    final picked = await showStudioMenu<RowAction>(
      context,
      position: at,
      title: widget.album.title,
      items: [for (final a in RowAction.queueActions) a.item],
    );
    if (picked != null) widget.onAction(picked);
  }
}

class _CoverButton extends StatelessWidget {
  const _CoverButton({
    required this.size,
    required this.radius,
    required this.glyph,
    required this.glyphSize,
    required this.tooltip,
    required this.onTap,
    this.filled = false,
  });

  final double size, radius, glyphSize;
  final Glyph glyph;
  final String tooltip;
  final VoidCallback onTap;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final shape = Tokens.shape(radius);
    return Semantics(
      button: true,
      label: tooltip,
      excludeSemantics: true,
      onTap: onTap,
      child: Tooltip(
        message: tooltip,
        child: FocusRing(
          shape: shape,
          child: Material(
            color: filled ? Tokens.accent : Tokens.coverScrim,
            shape: shape,
            child: InkWell(
              onTap: onTap,
              customBorder: shape,
              child: SizedBox.square(
                dimension: size,
                child: Center(
                  child: GlyphIcon(
                    glyph,
                    size: glyphSize,
                    color: filled ? Tokens.onAccent : Tokens.onScrim,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// An artist or a playlist tile: the cover (round for an artist), the
/// name, a line under it.
class NamedTile extends StatelessWidget {
  const NamedTile({
    super.key,
    required this.title,
    required this.artUrl,
    required this.seed,
    required this.onOpen,
    this.subtitle = '',
    this.round = false,
  });

  final String title;
  final String? artUrl;
  final String seed;
  final String subtitle;
  final bool round;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: AlbumTile.widthOf(context),
    child: Semantics(
      button: true,
      label: subtitle.isEmpty ? title : '$title, ${metaSpoken(subtitle)}',
      excludeSemantics: true,
      onTap: onOpen,
      child: InkWell(
        onTap: onOpen,
        customBorder: Tokens.shape(Tokens.rMd),
        child: Column(
          crossAxisAlignment: round
              ? CrossAxisAlignment.center
              : CrossAxisAlignment.start,
          spacing: 2,
          children: [
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: SizedBox.square(
                dimension: AlbumTile.widthOf(context),
                child: ServerCover(
                  url: artUrl,
                  radius: round
                      ? AlbumTile.widthOf(context) / 2
                      : PhoneTiles.of(context)
                      ? AlbumTile.phoneRadius
                      : Tokens.rMd,
                  seed: seed,
                ),
              ),
            ),
            Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Tokens.body.copyWith(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
              ),
            ),
            if (subtitle.isNotEmpty)
              MetaLine.text(
                subtitle,
                maxLines: null,
                overflow: TextOverflow.clip,
                style: Tokens.numeric.copyWith(
                  fontSize: 11,
                  color: Tokens.fgFaint,
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

/// An album as a row: the cover, the title over the artist, the year,
/// the format, the menu.
class AlbumRow extends StatelessWidget {
  const AlbumRow({
    super.key,
    required this.album,
    required this.format,
    required this.selected,
    required this.onOpen,
    required this.onAction,
  });

  final ServerAlbum album;
  final ServerFormat? format;
  final bool selected;
  final VoidCallback onOpen;
  final ValueChanged<RowAction> onAction;

  @override
  Widget build(BuildContext context) {
    final shape = Tokens.shape(Tokens.rSm);
    return Semantics(
      button: true,
      selected: selected,
      label: [album.title, album.artist, ?format?.label].join(', '),
      excludeSemantics: true,
      onTap: onOpen,
      child: Material(
        color: selected ? Tokens.accentWash : Colors.transparent,
        shape: shape,
        child: InkWell(
          onTap: onOpen,
          customBorder: shape,
          child: SizedBox(
            height: 56,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Row(
                spacing: 12,
                children: [
                  SizedBox.square(
                    dimension: 40,
                    child: ServerCover(
                      url: album.artUrl,
                      radius: Tokens.rXs,
                      seed: album.title,
                    ),
                  ),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          album.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Tokens.body.copyWith(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          album.artist,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Tokens.body.copyWith(
                            fontSize: 12.5,
                            color: Tokens.fgDim,
                          ),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(
                    width: 56,
                    child: Text(
                      album.year == null ? '' : '${album.year}',
                      style: Tokens.numeric.copyWith(
                        fontSize: 12,
                        color: Tokens.fgDim,
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 112,
                    child: Text(
                      format?.label ?? '',
                      style: Tokens.numeric.copyWith(
                        fontSize: 11.5,
                        color: Tokens.fgDim,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The width the tiles of a [FillingGrid] take.
class TileWidth extends InheritedWidget {
  const TileWidth({super.key, required this.width, required super.child});

  final double width;

  @override
  bool updateShouldNotify(TileWidth old) => old.width != width;
}

/// The tiles in as many columns of at least [AlbumTile.size] as the
/// width holds, 16 apart, each stretched so the row fills the width: no
/// gap left on the right.
class FillingGrid extends StatelessWidget {
  const FillingGrid({super.key, required this.children});

  final List<Widget> children;

  static const double gap = 16;

  /// A phone's columns are 12 apart, its rows 16.
  static const double phoneGap = 12;

  /// How far under [min] a tile may go so the grid is not one column: a
  /// lone cover would stretch to the whole width (348 beside an open
  /// album at 1024), two a little smaller still read as a grid.
  static const double pairShrink = 0.85;

  /// The width of a tile in a grid [width] wide, at least [min] wide and
  /// [gap] apart; two columns of at least [pairShrink] × [min] rather than
  /// one.
  static double tileFor(
    double width, {
    double min = AlbumTile.size,
    double gap = gap,
  }) {
    var columns = ((width + gap) / (min + gap)).floor().clamp(1, 1 << 20);
    if (columns == 1 && width >= 2 * min * pairShrink + gap) columns = 2;
    return (width - gap * (columns - 1)) / columns;
  }

  @override
  Widget build(BuildContext context) {
    final phone = PhoneTiles.of(context);
    final across = phone ? phoneGap : gap;
    return LayoutBuilder(
      builder: (context, c) => TileWidth(
        width: tileFor(
          c.maxWidth,
          min: phone ? AlbumTile.phoneSize : AlbumTile.size,
          gap: across,
        ).floorToDouble(),
        child: SizedBox(
          width: c.maxWidth,
          child: Wrap(
            spacing: across,
            runSpacing: phone ? 16 : 20,
            children: children,
          ),
        ),
      ),
    );
  }
}

/// The formats index could not be read, so Lossless and Hi-res cannot
/// filter. An [Exception], so the list shows it as its error.
class _FormatsUnread implements Exception {
  const _FormatsUnread();

  @override
  String toString() => 'The album formats could not be read';
}
