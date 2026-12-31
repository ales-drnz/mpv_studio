import 'package:dart_jellyfin/dart_jellyfin.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:mpv_audio_kit/mpv_audio_kit.dart'
    show LogLevel, SourceResolveRequest;
import 'package:shared_preferences/shared_preferences.dart';

import '../../studio/studio_log.dart';
import 'device_identity.dart';
import 'media_server.dart';
import 'server_loudness.dart';
import 'server_token_store.dart';

/// A Jellyfin library through `dart_jellyfin`.
class JellyfinServer extends MediaServer {
  JellyfinServer({ServerTokenStore? tokens})
    : _tokens = tokens ?? ServerTokenStore.shared;

  /// A server already signed in through [client], for tests that answer
  /// its requests with a fake.
  @visibleForTesting
  JellyfinServer.withClient(JellyfinClient client, {ServerTokenStore? tokens})
    : _client = client,
      _tokens = tokens ?? ServerTokenStore.shared;

  final ServerTokenStore _tokens;

  JellyfinClient? _client;

  // Built per access so it picks up the resolved device name. `client` is
  // the app (shown as the Jellyfin "Client"); `device` is the machine name
  // (shown as the "Device").
  JellyfinCredentials get _credentials => JellyfinCredentials(
    client: DeviceIdentity.product,
    device: DeviceIdentity.deviceName,
    deviceId: DeviceIdentity.deviceId,
    version: DeviceIdentity.version,
  );

  static const _kBase = 'jellyfin.base';
  static const _kToken = 'jellyfin.token';
  static const _kUserId = 'jellyfin.userId';
  static const _kUserName = 'jellyfin.userName';

  /// The user signed in, as the server names them.
  String? _userName;

  // The PlaySessionId minted for each track's transcode (itemId to
  // session), captured when [streamUrl] builds the URL so the playback
  // reports carry the SAME id. That link is what lets Jellyfin reap a
  // track's transcode the moment we report it stopped: without it the
  // server keeps old transcodes alive across track changes and the pile-up
  // fails the next track's first segment with a 500. Bounded so a long
  // queue cannot grow it without limit. An item is here only while its
  // latest URL is a transcode, which the reports also tell.
  final Map<String, String> _playSessionByItem = {};

  /// The item that plays, and the session of its transcode, read from the
  /// address it plays: null for a direct play.
  ({String item, String? session})? _playing;

  @override
  void playing(String itemId, String url) => _playing = (
    item: itemId,
    session: Uri.tryParse(url)?.queryParameters.entries
        .where((e) => e.key.toLowerCase() == 'playsessionid')
        .firstOrNull
        ?.value,
  );

  /// The transcode session the reports of [itemId] are about.
  String? _sessionOf(String itemId) => switch (_playing) {
    (:final item, :final session) when item == itemId => session,
    _ => _playSessionByItem[itemId],
  };

  int _sessionSeq = 0;
  String _nextSession() =>
      'mpv-${DateTime.now().microsecondsSinceEpoch}-${_sessionSeq++}';

  @override
  String get name => 'Jellyfin';

  @override
  ServerKind get kind => ServerKind.jellyfin;

  @override
  bool get isConnected => _client?.token != null;

  /// Jellyfin transcodes over HLS only.
  @override
  List<StreamProtocol> get protocols => const [StreamProtocol.hls];

  @override
  String get hostHint => '192.168.1.10:8096';

  @override
  Future<void> connect({
    required String host,
    required String username,
    required String password,
  }) async {
    await _ending;
    final base = normalizeServerBase(host, 8096);
    final client = JellyfinClient(baseUrl: base, credentials: _credentials);
    final JellyfinAuthResult auth;
    try {
      auth = await client.user.authenticateByName(
        username: username,
        password: password,
      );
    } catch (_) {
      client.close();
      rethrow;
    }
    ServerLoudnessStore.shared.clear(kind);
    client.setSession(token: auth.accessToken, userId: auth.user.id);
    _client = client;
    final p = await SharedPreferences.getInstance();
    _host = base;
    await p.setString(_kBase, base);
    await _tokens.write(_kToken, auth.accessToken);
    await p.setString(_kUserId, auth.user.id);
    _userName = auth.user.name;
    await p.setString(_kUserName, auth.user.name);
  }

  @override
  Future<bool> tryRestore() async {
    final p = await SharedPreferences.getInstance();
    final base = p.getString(_kBase);
    final userId = p.getString(_kUserId);
    _userName = p.getString(_kUserName);
    _host = base;
    if (base == null || userId == null) return false;
    final token = await _tokens.read(_kToken);
    if (token == null) return false;
    final client = JellyfinClient(baseUrl: base, credentials: _credentials);
    client.setSession(token: token, userId: userId);
    _client = client;
    return true;
  }

  String? _host;

  @override
  String? get host => _host;

  /// A [SourceResolver]: an entry of this server that carries no token, as a
  /// saved playlist holds it, gets the one of the session.
  String? signSource(SourceResolveRequest request) {
    final uri = request.media.uri, token = _client?.token, base = _host;
    if (token == null || base == null || !uri.startsWith('$base/')) return null;
    if (_carriesToken.hasMatch(uri)) return null;
    final sep = uri.contains('?') ? '&' : '?';
    return '$uri${sep}ApiKey=${Uri.encodeQueryComponent(token)}';
  }

  static final _carriesToken = RegExp(r'[?&](api_?key)=', caseSensitive: false);

  @override
  Future<void> logout() async {
    final client = _client;
    _client = null;
    if (client != null) {
      _ending = endSession(
        name,
        goodbye: client.sessions.reportSessionEnded,
        close: client.close,
      );
    }
    _playSessionByItem.clear();
    final p = await SharedPreferences.getInstance();
    await p.remove(_kBase);
    await p.remove(_kUserId);
    await p.remove(_kUserName);
    _userName = null;
    _formats = null;
    await _tokens.delete(_kToken);
  }

  /// The last sign out reaching the server: a new sign in waits for it.
  Future<void>? _ending;

  @override
  FailureKind classify(Object error) {
    if (error is JellyfinException) {
      if (error.isForbidden) return FailureKind.forbidden;
      if (error.type.isAuthError) return FailureKind.auth;
      if (error.isNetworkFailure) return FailureKind.network;
    }
    return commonFailureKind(error) ?? FailureKind.other;
  }

  JellyfinClient get _connected {
    final c = _client;
    if (c == null) throw NotConnectedException(name);
    return c;
  }

  final _trackSearch = MergedSearch<ServerTrack>((t) => t.id);
  final _albumSearch = MergedSearch<ServerAlbum>((a) => a.id);

  @override
  Future<LibraryPage<ServerTrack>> fetchTracks({
    required int startIndex,
    required int pageSize,
    String query = '',
    bool favourites = false,
  }) async {
    // A search among the favourites stays one filtered server query, on
    // the name alone: the merged search would bring every song back.
    if (query.isNotEmpty && !favourites) {
      return _trackSearch.page(
        query,
        startIndex: startIndex,
        pageSize: pageSize,
        load: () => _searchTracks(query),
      );
    }
    // `fields` stays at its default (the server's own projection): the
    // music field set is opt-in since dart_jellyfin 0.1.1 and none of it is
    // used here. Title, Artists, Album, AlbumArtist and RunTimeTicks are
    // always sent, and the favourite flag rides on UserData.
    final res = await _connected.items.list(
      includeItemTypes: const [JellyfinItemKind.audio],
      recursive: true,
      sortBy: const [JellyfinSortField.sortName],
      startIndex: startIndex,
      limit: pageSize,
      isFavorite: favourites ? true : null,
      searchTerm: query.isEmpty ? null : query,
    );
    return LibraryPage([
      for (final it in res.items) _track(it),
    ], res.totalRecordCount);
  }

  // `searchTerm` on /Items matches the item's own name only, so a song
  // search asks three things at once: songs by title, the artists and the
  // albums whose name matches. Then the songs of those artists (ArtistIds
  // covers artist and album artist) and albums (AlbumIds). Title matches
  // come first; [MergedSearch] drops repeats.
  Future<List<Iterable<ServerTrack>>> _searchTracks(String query) async {
    final c = _connected;
    final found = await Future.wait([
      c.items.list(
        includeItemTypes: const [JellyfinItemKind.audio],
        recursive: true,
        sortBy: const [JellyfinSortField.sortName],
        limit: MergedSearch.maxResults,
        searchTerm: query,
      ),
      _matchingArtists(query),
      _matchingAlbums(query),
    ]);
    final artistIds = [for (final a in found[1].items) a.id];
    final albumIds = [for (final a in found[2].items) a.id];
    const order = [
      JellyfinSortField.album,
      JellyfinSortField.parentIndexNumber,
      JellyfinSortField.indexNumber,
      JellyfinSortField.sortName,
    ];
    final owned = await Future.wait([
      if (artistIds.isNotEmpty)
        c.items.list(
          includeItemTypes: const [JellyfinItemKind.audio],
          recursive: true,
          artistIds: artistIds,
          sortBy: order,
          limit: MergedSearch.maxResults,
        ),
      if (albumIds.isNotEmpty)
        c.items.list(
          includeItemTypes: const [JellyfinItemKind.audio],
          recursive: true,
          albumIds: albumIds,
          sortBy: order,
          limit: MergedSearch.maxResults,
        ),
    ]);
    return [
      for (final res in [found[0], ...owned]) res.items.map(_track),
    ];
  }

  Future<JellyfinQueryResult<JellyfinItem>> _matchingArtists(String query) =>
      _connected.artists.list(searchTerm: query, limit: MergedSearch.maxOwners);

  Future<JellyfinQueryResult<JellyfinItem>> _matchingAlbums(String query) =>
      _connected.items.list(
        includeItemTypes: const [JellyfinItemKind.musicAlbum],
        recursive: true,
        sortBy: const [JellyfinSortField.sortName],
        limit: MergedSearch.maxOwners,
        searchTerm: query,
      );

  @override
  Future<LibraryPage<ServerAlbum>> fetchAlbums({
    required int startIndex,
    required int pageSize,
    String query = '',
    AlbumSort sort = AlbumSort.name,
    AlbumFilter filter = AlbumFilter.none,
  }) async {
    // With a filter on, a search stays one filtered server query, on the
    // name alone: the merged search knows no filters.
    if (query.isNotEmpty && filter == AlbumFilter.none) {
      return _albumSearch.page(
        query,
        startIndex: startIndex,
        pageSize: pageSize,
        load: () => _searchAlbums(query),
      );
    }
    final res = await _connected.items.list(
      includeItemTypes: const [JellyfinItemKind.musicAlbum],
      recursive: true,
      sortBy: switch (sort) {
        AlbumSort.name => const [JellyfinSortField.sortName],
        AlbumSort.artist => const [
          JellyfinSortField.albumArtist,
          JellyfinSortField.sortName,
        ],
        AlbumSort.year => const [
          JellyfinSortField.productionYear,
          JellyfinSortField.sortName,
        ],
        AlbumSort.recentlyAdded => const [JellyfinSortField.dateCreated],
      },
      descending: sort == AlbumSort.year || sort == AlbumSort.recentlyAdded,
      startIndex: startIndex,
      limit: pageSize,
      fields: const [JellyfinItemField.childCount],
      isFavorite: filter.favourites ? true : null,
      genres: [?filter.genre?.name],
      years: [?filter.year],
      searchTerm: query.isEmpty ? null : query,
    );
    return LibraryPage([
      for (final it in res.items) _album(it),
    ], res.totalRecordCount);
  }

  @override
  Future<LibraryPage<ServerArtist>> fetchArtists({
    required int startIndex,
    required int pageSize,
    String query = '',
  }) async {
    final res = await _connected.artists.musicAlbumArtists(
      searchTerm: query.isEmpty ? null : query,
      sortBy: const [JellyfinSortField.sortName],
      startIndex: startIndex,
      limit: pageSize,
    );
    return LibraryPage([
      for (final it in res.items)
        ServerArtist(id: it.id, name: it.name, artUrl: _imageUrl(it)),
    ], res.totalRecordCount);
  }

  @override
  Future<List<ServerAlbum>> fetchArtistAlbums(ServerArtist artist) async {
    final res = await _connected.items.list(
      includeItemTypes: const [JellyfinItemKind.musicAlbum],
      recursive: true,
      albumArtistIds: [artist.id],
      sortBy: const [
        JellyfinSortField.productionYear,
        JellyfinSortField.sortName,
      ],
      descending: true,
    );
    return [for (final it in res.items) _album(it)];
  }

  @override
  Future<LibraryPage<ServerPlaylist>> fetchPlaylists({
    required int startIndex,
    required int pageSize,
  }) async {
    final res = await _connected.items.list(
      includeItemTypes: const [JellyfinItemKind.playlist],
      mediaTypes: const [JellyfinMediaType.audio],
      recursive: true,
      sortBy: const [JellyfinSortField.sortName],
      fields: const [
        JellyfinItemField.childCount,
        JellyfinItemField.cumulativeRunTimeTicks,
      ],
      startIndex: startIndex,
      limit: pageSize,
    );
    return LibraryPage([
      for (final it in res.items)
        ServerPlaylist(
          id: it.id,
          name: it.name,
          trackCount: it.childCount,
          duration: it.runTimeTicks == null
              ? null
              : Duration(microseconds: it.runTimeTicks! ~/ 10),
          artUrl: _imageUrl(it),
        ),
    ], res.totalRecordCount);
  }

  @override
  Future<List<ServerTrack>> fetchPlaylistTracks(ServerPlaylist playlist) async {
    final res = await _connected.playlists.items(playlistId: playlist.id);
    return [for (final it in res.items) _track(it)];
  }

  @override
  Future<List<ServerGenre>> fetchGenres() async {
    final res = await _connected.genres.list(
      includeItemTypes: const [JellyfinItemKind.musicAlbum],
      sortBy: const [JellyfinSortField.sortName],
    );
    return [for (final it in res.items) ServerGenre(it.name)];
  }

  @override
  Future<List<int>> fetchYears() async {
    final res = await _connected.years.list(
      includeItemTypes: const [JellyfinItemKind.musicAlbum],
      sortBy: const [JellyfinSortField.sortName],
      descending: true,
    );
    return [for (final it in res.items) ?int.tryParse(it.name)];
  }

  @override
  Future<LibraryCounts> fetchCounts() async {
    final c = _connected;
    final found = await Future.wait([
      c.items.count(includeItemTypes: const [JellyfinItemKind.audio]),
      c.items.count(includeItemTypes: const [JellyfinItemKind.musicAlbum]),
      c.artists.musicAlbumArtists(limit: 0).then((r) => r.totalRecordCount),
      c.items.count(
        includeItemTypes: const [JellyfinItemKind.playlist],
        mediaTypes: const [JellyfinMediaType.audio],
      ),
      c.items.count(
        includeItemTypes: const [JellyfinItemKind.audio],
        isFavorite: true,
      ),
    ]);
    return LibraryCounts(
      songs: found[0],
      albums: found[1],
      artists: found[2],
      playlists: found[3],
      favourites: found[4],
    );
  }

  @override
  Future<ServerInfo> fetchInfo() async {
    final c = _connected;
    final info = await c.system.publicInfo();
    final tracks = await c.items.count(
      includeItemTypes: const [JellyfinItemKind.audio],
    );
    return ServerInfo(
      serverName: info.serverName,
      version: info.version,
      user: _userName,
      library: 'Music',
      tracks: tracks,
    );
  }

  @override
  Future<void> pingOnce() => _connected.system.publicInfo();

  Map<String, ServerFormat>? _formats;

  @override
  Future<Map<String, ServerFormat>> fetchAlbumFormats() async {
    final known = _formats;
    if (known != null) return known;
    final c = _connected;
    final formats = await readAlbumFormats((start, size) async {
      final res = await c.items.list(
        includeItemTypes: const [JellyfinItemKind.audio],
        recursive: true,
        sortBy: const [JellyfinSortField.sortName],
        fields: const [JellyfinItemField.mediaStreams],
        startIndex: start,
        limit: size,
        enableImages: false,
        enableUserData: false,
      );
      return LibraryPage([
        for (final it in res.items) _format(it),
      ], res.totalRecordCount);
    });
    // Signed out meanwhile: they are not the next account's.
    if (identical(c, _client)) _formats = formats;
    return formats;
  }

  static (String, ServerFormat)? _format(JellyfinItem track) {
    final album = track.albumId;
    final audio = track.mediaStreams
        .where((m) => m.type == 'Audio')
        .firstOrNull;
    final codec = audio?.codec;
    if (album == null || audio == null || codec == null) return null;
    return (
      album,
      ServerFormat(
        codec: codec,
        sampleRate: audio.sampleRate,
        bitDepth: audio.bitDepth,
        bitrateKbps: audio.bitRate == null
            ? null
            : (audio.bitRate! / 1000).round(),
      ),
    );
  }

  // Albums by title, then the albums of the artists whose name matches.
  Future<List<Iterable<ServerAlbum>>> _searchAlbums(String query) async {
    final c = _connected;
    final found = await Future.wait([
      c.items.list(
        includeItemTypes: const [JellyfinItemKind.musicAlbum],
        recursive: true,
        sortBy: const [JellyfinSortField.sortName],
        limit: MergedSearch.maxResults,
        searchTerm: query,
      ),
      _matchingArtists(query),
    ]);
    final artistIds = [for (final a in found[1].items) a.id];
    final byArtist = artistIds.isEmpty
        ? null
        : await c.items.list(
            includeItemTypes: const [JellyfinItemKind.musicAlbum],
            recursive: true,
            artistIds: artistIds,
            sortBy: const [
              JellyfinSortField.albumArtist,
              JellyfinSortField.productionYear,
              JellyfinSortField.sortName,
            ],
            limit: MergedSearch.maxResults,
          );
    return [
      for (final res in [found[0], ?byArtist]) res.items.map(_album),
    ];
  }

  ServerAlbum _album(JellyfinItem it) => ServerAlbum(
    id: it.id,
    title: it.name,
    artist: it.albumArtist ?? it.artists.join(', '),
    year: it.productionYear,
    artUrl: _imageUrl(it),
    trackCount: it.childCount,
  );

  @override
  Future<List<ServerTrack>> fetchAlbumTracks(ServerAlbum album) async {
    final res = await _connected.items.list(
      parentId: album.id,
      includeItemTypes: const [JellyfinItemKind.audio],
      recursive: true,
      sortBy: const [
        JellyfinSortField.parentIndexNumber,
        JellyfinSortField.indexNumber,
        JellyfinSortField.sortName,
      ],
    );
    return [for (final it in res.items) _track(it)];
  }

  ServerTrack _track(JellyfinItem it) {
    if (it.normalizationGain case final gain?) {
      ServerLoudnessStore.shared.put(
        kind,
        it.id,
        ServerLoudness.fromJellyfinGain(gain),
      );
    }
    return ServerTrack(
      id: it.id,
      title: it.name,
      artist: it.artists.isNotEmpty
          ? it.artists.join(', ')
          : (it.albumArtist ?? ''),
      album: it.album ?? '',
      // runTimeTicks are 100 ns units: microseconds = ticks / 10.
      duration: Duration(microseconds: (it.runTimeTicks ?? 0) ~/ 10),
      artUrl: _imageUrl(it),
      isFavorite: it.isFavorite,
    );
  }

  // The cover of [item]: its own, or its album's for a track without one.
  // It carries no token, which the server does not ask for (see
  // [JellyfinImagesApi.url]) and the queue would keep with the address. The
  // tag changes with the picture, so a new one is not hidden by a cache.
  String? _imageUrl(JellyfinItem item) {
    final id = item.artworkItemId;
    if (id == null) return null;
    return _connected.images.url(
      itemId: id,
      tag: item.artworkVersion,
      fillWidth: 400,
      fillHeight: 400,
    );
  }

  @override
  Future<void> setFavorite(String trackId, bool isFavorite) async {
    await _connected.userData.setFavorite(
      itemId: trackId,
      isFavorite: isFavorite,
    );
  }

  @override
  String streamUrl(ServerTrack track, StreamOptions options) {
    final c = _connected;
    _playSessionByItem.remove(track.id);
    if (!options.transcodes) {
      return c.audio.directStreamUrl(itemId: track.id).$1;
    }
    // Transcode over HLS; the container follows the picker: fMP4 ('mp4') by
    // default, MPEG-TS ('ts') only for MP3. fMP4 is safe: the bundled
    // libmpv's waveform analyzer no longer opens the stream a second time
    // to classify it, and it was that concurrent open of the fMP4 init
    // section that used to make Jellyfin fail the first segment. A
    // per-track PlaySessionId is captured so the playback reports can reap
    // THIS transcode on stop instead of leaving it warm.
    final session = _nextSession();
    _playSessionByItem[track.id] = session;
    if (_playSessionByItem.length > 200) {
      _playSessionByItem.remove(_playSessionByItem.keys.first);
    }
    final transport = _hls(options).effectiveTransport;
    return c.audio.universalStreamUrl(
      itemId: track.id,
      audioCodec: options.codec.value,
      containers: const ['aac', 'mp3', 'flac', 'ogg', 'opus'],
      transcodingProtocol: 'hls',
      transcodingContainer: transport == StreamTransport.mpegts ? 'ts' : 'mp4',
      maxStreamingBitrate: options.bitrateKbps * 1000,
      audioBitRate: options.bitrateKbps * 1000,
      playSessionId: session,
    );
  }

  /// [options] on the only protocol Jellyfin transcodes over.
  static StreamOptions _hls(StreamOptions options) =>
      options.copyWith(protocol: StreamProtocol.hls);

  @override
  String? segmentContainer(StreamOptions options) =>
      super.segmentContainer(_hls(options));

  // `seg_max_retry=5` on the HLS demuxer (through mpv `demuxer-lavf-o`).
  // libav defaults it to 0: a single segment error aborts the whole open. A
  // live Jellyfin transcode can briefly fail a segment with a 500 under
  // load (a just-started transcode that has not produced it yet); a few
  // retries let the demuxer request it again a moment later instead of
  // failing the track. Transcode only: direct play needs nothing.
  @override
  Map<String, String>? demuxerLavfOptions(StreamOptions options) =>
      options.transcodes ? const {'seg_max_retry': '5'} : null;

  final _reports = ReportQueue();

  @override
  Future<void> reportStart(
    String itemId, {
    required Duration duration,
    Duration position = Duration.zero,
  }) {
    final session = _sessionOf(itemId);
    return _report(
      'reportStart',
      (c) => c.playback.start(
        itemId: itemId,
        position: position,
        playSessionId: session,
        method: _method(session),
      ),
    );
  }

  @override
  Future<void> reportProgress(
    String itemId, {
    required Duration position,
    required Duration duration,
    required bool paused,
  }) {
    final session = _sessionOf(itemId);
    return _report(
      'reportProgress',
      (c) => c.playback.progress(
        itemId: itemId,
        position: position,
        isPaused: paused,
        playSessionId: session,
        method: _method(session),
      ),
      passing: true,
    );
  }

  static JellyfinPlayMethod _method(String? session) => session != null
      ? JellyfinPlayMethod.transcode
      : JellyfinPlayMethod.directPlay;

  // Carries the track's PlaySessionId so Jellyfin reaps THIS transcode now,
  // instead of leaving it warm to pile up against the next track's. The id
  // stays: the queue entry keeps it in its URL and may play again.
  @override
  Future<void> reportStopped(
    String itemId, {
    required Duration position,
    required Duration duration,
    bool continuing = false,
  }) {
    final session = _sessionOf(itemId);
    return _report(
      'reportStopped',
      (c) => c.playback.stopped(
        itemId: itemId,
        position: position,
        playSessionId: session,
      ),
    );
  }

  Future<void> _report(
    String what,
    Future<void> Function(JellyfinClient c) call, {
    bool passing = false,
  }) async {
    final c = _client;
    if (c == null) return;
    await _reports.add(passing: passing, () async {
      // Signed out while it waited.
      if (!identical(c, _client)) return;
      try {
        await call(c);
      } catch (e) {
        StudioLog.write(
          'JellyfinServer: $what failed: $e',
          level: LogLevel.warn,
        );
      }
    });
  }

  /// Closes the connections. Called on app shutdown.
  void dispose() {
    _client?.close();
    _client = null;
  }
}
