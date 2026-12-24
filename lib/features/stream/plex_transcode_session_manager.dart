import 'dart:async';

import 'package:dart_plex/dart_plex.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../studio/studio_log.dart';
import 'media_server.dart' show ServerKind;
import 'server_loudness.dart';

/// Owns the lifecycle of Plex audio transcode sessions.
///
/// Unlike Jellyfin (whose `/Audio/.../universal` URL is self-contained and
/// can be handed straight to mpv), Plex's transcode pipeline needs three
/// steps the client must drive itself:
///
///   1. **register** a logical session up-front and hand mpv a
///      `plex-transcode://{id}` *marker* URL (synchronous, happens in
///      [PlexServer.streamUrl]);
///   2. call `/transcode/universal/decision` **lazily**, when mpv actually
///      opens the track, through the player's source resolver
///      ([resolveSource]). This tells Plex to spin up the transcoder and
///      turns the marker into a real `start.mpd` URL;
///   3. **ping** the session every ~20 s so Plex doesn't reap it while the
///      player is paused or buffering. A reaped session makes every later
///      segment fetch 404;
///   4. **stop** the session once the queue has left its entry
///      ([keepEntries]): the server ignores the bitrate asked for while
///      older sessions are open.
///
/// When an open fails (an expired or reaped session), the resolver runs again
/// with `isRetry` set: the manager then opens a fresh Plex session for the
/// same track and hands mpv its new URL.
class PlexTranscodeSessionManager {
  PlexTranscodeSessionManager(this._client);

  final PlexClient _client;

  /// `'dash'` → `start.mpd` + fMP4 segments (sample-accurate timestamps;
  /// the path Plex documents for audio). `'hls'` → `start.m3u8` + MPEG-TS.
  static const _defaultProtocol = 'dash';

  static const _markerPrefix = 'plex-transcode://';

  /// marker id → pending entry.
  final Map<String, _PendingTranscode> _pending = {};

  /// The marker resolved last, which the queue may not name yet.
  String? _latest;

  /// Pings the open sessions every 20 s, while there are any.
  Timer? _heartbeat;

  bool _disposed = false;

  int _seq = 0;

  String _newSessionId() =>
      'mpv-${DateTime.now().microsecondsSinceEpoch}-${_seq++}';

  // ─── Registration (sync, from streamUrl) ─────────────────────────────

  /// Register a transcode session for [ratingKey] and return the
  /// `plex-transcode://{id}` marker URL to hand to mpv. The real
  /// `/decision` call is deferred to [resolveSource]. [protocol] (`dash` → start.mpd,
  /// `hls` → start.m3u8) defaults to DASH; [container]
  /// (`mp4` → fMP4, `mpegts`) defaults to the protocol's natural one
  /// (DASH→mp4, HLS→mpegts). Both are captured per-session so different
  /// tracks can use different transports.
  String register({
    required String ratingKey,
    required String codec,
    int? bitrateKbps,
    bool transcode = true,
    String? protocol,
    String? container,
  }) {
    final marker = _newSessionId();
    _add(
      marker,
      ratingKey: ratingKey,
      codec: codec,
      bitrateKbps: bitrateKbps,
      transcode: transcode,
      protocol: protocol,
      container: container,
    );
    return '$_markerPrefix$marker';
  }

  /// The [Media.extras] key under which a Plex entry carries what
  /// [register] was given (see [sessionExtras]), so a session manager that
  /// never saw the marker (a new one, after the in-app player restart
  /// rebuilt the Plex client) can rebuild the session.
  static const extrasKey = 'plexSession';

  /// The extras value describing a [register] call, for [extrasKey].
  static Map<String, Object?> sessionExtras({
    required String ratingKey,
    required String codec,
    int? bitrateKbps,
    bool transcode = true,
    String? protocol,
    String? container,
  }) => {
    'ratingKey': ratingKey,
    'codec': codec,
    'bitrateKbps': ?bitrateKbps,
    'transcode': transcode,
    'protocol': ?protocol,
    'container': ?container,
  };

  /// Registers [marker] from the [sessionExtras] in [extras]; null when they
  /// do not describe a session.
  _PendingTranscode? _restore(String marker, Map<String, Object?>? extras) {
    final e = extras?[extrasKey];
    if (e is! Map) return null;
    final ratingKey = e['ratingKey'], codec = e['codec'];
    if (ratingKey is! String || codec is! String) return null;
    StudioLog.write(
      'PlexTranscode: rebuilding session $marker from its entry',
      level: LogLevel.v,
    );
    return _add(
      marker,
      ratingKey: ratingKey,
      codec: codec,
      bitrateKbps: e['bitrateKbps'] as int?,
      transcode: e['transcode'] as bool? ?? true,
      protocol: e['protocol'] as String?,
      container: e['container'] as String?,
      // The manager before may still be stopping the session called after
      // the marker.
      session: _newSessionId(),
    );
  }

  _PendingTranscode _add(
    String marker, {
    required String ratingKey,
    required String codec,
    int? bitrateKbps,
    required bool transcode,
    String? protocol,
    String? container,
    String? session,
  }) {
    final sessionProtocol = protocol ?? _defaultProtocol;
    final sessionContainer =
        container ?? (sessionProtocol == 'hls' ? 'mpegts' : 'mp4');
    if (_pending.length >= 200) {
      final oldest = _pending.entries.where((e) => !e.value.open).firstOrNull;
      _pending.remove(oldest?.key);
    }
    return _pending[marker] = _PendingTranscode(
      ratingKey: ratingKey,
      transcode: transcode,
      protocol: sessionProtocol,
      container: sessionContainer,
      session: session ?? marker,
      params: <String, dynamic>{
        'path': '/library/metadata/$ratingKey',
        'mediaIndex': 0,
        'partIndex': 0,
        'protocol': sessionProtocol,
        'directPlay': 0,
        'directStream': 0,
        'audioCodec': codec,
        if (bitrateKbps != null) ...{
          'maxAudioBitrate': bitrateKbps,
          'musicBitrate': bitrateKbps,
        },
      },
    );
  }

  /// The last resort when the media Part of [pending] cannot be found: an
  /// AAC transcode over HLS with a decision of its own, under [session].
  /// dart_plex 0.3 dropped the universal direct-play URL this used to be,
  /// which a recent PMS refuses without a decision. Throws when the server
  /// cannot be asked: the player then reports the track as not loaded.
  Future<String> _lastResort(_PendingTranscode pending, String session) async {
    _mark(pending, session, open: true);
    try {
      final transcode = await _client.streaming.startAudioTranscode(
        ratingKey: pending.ratingKey,
        session: session,
      );
      return transcode.url;
    } catch (_) {
      _mark(pending, session, open: false);
      rethrow;
    }
  }

  // ─── Source resolver ─────────────────────────────────────────────────

  /// The player's source resolver for Plex entries. Returns the URL to open
  /// for a `plex-transcode://` entry, or null for any other entry (Jellyfin,
  /// files, streams), which keeps its URL as is.
  ///
  /// On a retry (`request.isRetry`, the first open failed) the transcode is
  /// renewed: a fresh Plex session id and a new `/decision`, so mpv gets a
  /// different, live URL instead of the expired one.
  Future<String?> resolveSource(SourceResolveRequest request) async {
    final marker = extractMarker(request.media.uri);
    if (marker == null) return null;
    final pending = _pending[marker] ?? _restore(marker, request.media.extras);
    if (pending == null) {
      StudioLog.write(
        'PlexTranscode: no pending session for $marker',
        level: LogLevel.v,
      );
      return null;
    }
    if (request.isRetry) {
      StudioLog.write(
        'PlexTranscode: open failed, renewing session for $marker',
        level: LogLevel.v,
      );
      unawaited(_leave(pending));
    }
    _latest = marker;
    return _resolve(pending);
  }

  // ─── Letting go ──────────────────────────────────────────────────────

  /// Stops the sessions of the entries that are not [inUse] (see
  /// [MediaServer.keepEntries]). mpv can open an entry before the queue
  /// names it: the one resolved last stays until it has been in use.
  void keepEntries(List<Media> inUse) {
    final markers = {for (final m in inUse) ?extractMarker(m.uri)};
    for (final MapEntry(key: marker, value: pending)
        in _pending.entries.toList()) {
      if (markers.contains(marker)) {
        pending.placed = true;
      } else if (pending.open &&
          (pending.placed || marker != _latest || inUse.isEmpty)) {
        unawaited(_leave(pending));
      }
    }
  }

  /// Notes whether the server may hold [session], unless [pending] has left
  /// it meanwhile.
  void _mark(_PendingTranscode pending, String session, {required bool open}) {
    if (_disposed || pending.session != session) return;
    pending.open = open;
    if (!open) return;
    _heartbeat ??= Timer.periodic(
      const Duration(seconds: 20),
      (_) => _pingOpen(),
    );
  }

  /// Stops [pending]'s session; the entry gets a fresh one if it opens
  /// again.
  Future<void> _leave(_PendingTranscode pending) async {
    final open = pending.open, session = pending.session;
    pending.renew(_newSessionId());
    if (open) await _stop(session);
  }

  Future<void> _stop(String session) async {
    try {
      await _client.streaming.stopUniversal(session: session);
    } catch (e) {
      // The server reaps it by itself, a little later.
      StudioLog.write(
        'PlexTranscode: session $session not stopped: $e',
        level: LogLevel.v,
      );
    }
  }

  // ─── Lazy resolution ─────────────────────────────────────────────────

  /// The URL to open for [pending]. Memoised so a re-open (prefetch + play)
  /// doesn't re-hit `/decision`; [_PendingTranscode.renew] clears the memo
  /// for a retry.
  Future<String> _resolve(_PendingTranscode pending) async {
    final cached = pending.resolved;
    if (cached != null) return cached;
    final session = pending.session;
    final url = await _urlFor(pending);
    if (pending.session == session && !_disposed) {
      return pending.resolved = url;
    }
    // Left while the server was starting it: that stop may have come first.
    unawaited(_stop(session));
    return url;
  }

  /// Runs `/decision` for [pending], then builds the real manifest URL.
  Future<String> _urlFor(_PendingTranscode pending) async {
    final session = pending.session;

    // Direct-play session: skip /decision entirely and stream the original
    // media Part (the universal-transcoder start.* URL isn't openable by mpv).
    if (!pending.transcode) {
      final direct = await _directPlayUrl(pending, session);
      StudioLog.write(
        'PlexTranscode: direct play $session → ${redactUri(direct)}',
        level: LogLevel.v,
      );
      return direct;
    }

    unawaited(_readLoudness(pending.ratingKey));
    final params = pending.sessionParams(_client.credentials.clientIdentifier);
    final codec = params['audioCodec'] as String? ?? 'aac';
    final token = _client.token ?? '';
    final isHls = pending.protocol == 'hls';
    final container = pending.container;
    final manifestExt = isHls ? 'm3u8' : 'mpd';

    // Bitrate, when requested, must be enforced via add-limitation: the
    // maxAudioBitrate query param alone is ignored by Plex for music.
    final bitrate = params['maxAudioBitrate'] as int?;
    // Override the global client profile so Plex emits the codec/container
    // we want instead of the profile's first target.
    final profileValue = PlexStreamingApi.musicProfileExtra(
      protocol: pending.protocol,
      container: container,
      audioCodec: codec,
      maxAudioBitrateKbps: bitrate,
    );

    _mark(pending, session, open: true);
    try {
      final decision = await _client.streaming.decisionUniversal(
        params: params,
        extraHeaders: {'X-Plex-Client-Profile-Extra': profileValue},
      );
      // Accept any playable decision. With directPlay=0 and directStream=0
      // Plex can't direct-play, so a successful decision comes back as a
      // 1xxx code (e.g. 1001 "Direct play not available; Conversion OK"),
      // which spins up a transcode session and a valid start.mpd.
      // isPlayable is true for any 1xxx decision; only a genuinely
      // non-playable decision (an error code) falls through to
      // the direct part URL.
      if (!decision.isPlayable) {
        StudioLog.write(
          'PlexTranscode: decision=${decision.code} not playable '
          '→ direct play',
          level: LogLevel.v,
        );
        _mark(pending, session, open: false);
        return await _directPlayUrl(pending, session);
      }
      StudioLog.write(
        'PlexTranscode: decision=${decision.code} → transcode',
        level: LogLevel.v,
      );

      // ffmpeg/lavf opens the manifest directly and does NOT inherit the
      // X-Plex-* headers of dart_plex's own requests, so we embed the full
      // client identity + profile in the query string, otherwise Plex
      // returns 400 "Unable to find client profile for device".
      final queryString = params.entries
          .map(
            (e) =>
                '${Uri.encodeQueryComponent(e.key)}=${Uri.encodeQueryComponent(e.value.toString())}',
          )
          .join('&');
      final creds = _client.credentials;
      final manifestUrl =
          '${_client.baseUrl}/music/:/transcode/universal/start.$manifestExt?$queryString'
          '&X-Plex-Token=${Uri.encodeQueryComponent(token)}'
          '&X-Plex-Client-Profile-Extra=${Uri.encodeQueryComponent(profileValue)}'
          '&X-Plex-Platform=${Uri.encodeQueryComponent(creds.platform)}'
          '&X-Plex-Device=${Uri.encodeQueryComponent(creds.deviceName)}'
          '&X-Plex-Device-Name=${Uri.encodeQueryComponent(creds.deviceName)}'
          '&X-Plex-Product=${Uri.encodeQueryComponent(creds.product)}'
          '&X-Plex-Version=${Uri.encodeQueryComponent(creds.version)}';
      StudioLog.write(
        'PlexTranscode: resolved $session (decision=${decision.code})',
        level: LogLevel.v,
      );
      return manifestUrl;
    } catch (e) {
      // Network/auth failure: degrade to direct play, memoised by the
      // caller so we don't hammer /decision on every re-open.
      StudioLog.write(
        'PlexTranscode: resolve error for $session: $e → direct play',
        level: LogLevel.warn,
      );
      _mark(pending, session, open: false);
      return _directPlayUrl(pending, session);
    }
  }

  /// Resolve a track to a *direct-play* URL mpv can actually open.
  ///
  /// On a direct-play or direct-stream decision (or any /decision failure)
  /// the universal-transcoder `start.*` URL is not openable by mpv: Plex
  /// serves the original file from its media Part instead. So we fetch the
  /// item metadata and take the first media Part. When no part can be
  /// resolved the track is transcoded under [session] ([_lastResort]).
  Future<String> _directPlayUrl(
    _PendingTranscode pending,
    String session,
  ) async {
    final ratingKey = pending.ratingKey;
    try {
      final meta = await _client.library.item(ratingKey: ratingKey);
      _noteLoudness(ratingKey, meta);
      final partKey = meta?.media.firstOrNull?.parts.firstOrNull?.key;
      if (partKey != null) {
        return _client.streaming
            .directFileUrl(partKey: partKey, download: false)
            .$1;
      }
    } catch (e) {
      StudioLog.write(
        'PlexTranscode: directPlayUrl fetch failed for $ratingKey: $e',
        level: LogLevel.warn,
      );
    }
    return _lastResort(pending, session);
  }

  // ─── Loudness ────────────────────────────────────────────────────────

  /// Asks for the loudness of a track to be transcoded, which the engine
  /// cannot scan; the lists leave it out.
  Future<void> _readLoudness(String ratingKey) async {
    if (ServerLoudnessStore.shared.knows(ServerKind.plex, ratingKey)) return;
    try {
      _noteLoudness(
        ratingKey,
        await _client.library.item(ratingKey: ratingKey),
      );
    } catch (e) {
      StudioLog.write(
        'PlexTranscode: loudness of $ratingKey not read: $e',
        level: LogLevel.v,
      );
    }
  }

  void _noteLoudness(String ratingKey, PlexMetadata? item) {
    final audio = item?.audioStream;
    final loudness = audio?.loudness;
    if (loudness == null || _disposed) return;
    ServerLoudnessStore.shared.put(
      ServerKind.plex,
      ratingKey,
      ServerLoudness.fromPlex(loudness, audio?.peak),
    );
  }

  /// Keeps the open sessions alive, the paused one and the next (Plex reaps
  /// stagnant ones in ~2 min).
  Future<void> _pingOpen() async {
    final sessions = [
      for (final p in _pending.values)
        if (p.open) p.session,
    ];
    if (sessions.isEmpty) {
      _heartbeat?.cancel();
      _heartbeat = null;
    }
    for (final session in sessions) {
      try {
        await _client.streaming.pingUniversal(session: session);
      } catch (_) {
        // Silent: the next tick retries; logging would spam on hiccups.
      }
    }
  }

  /// Stops the heartbeat and every session. The manager is not used again
  /// afterwards.
  Future<void> dispose() async {
    _disposed = true;
    _heartbeat?.cancel();
    _heartbeat = null;
    final open = [
      for (final p in _pending.values)
        if (p.open) p.session,
    ];
    _pending.clear();
    _latest = null;
    await Future.wait(open.map(_stop));
  }

  /// Parse the marker id out of a `plex-transcode://…` URL, or null if
  /// [url] isn't a marker (plain http or file URLs).
  static String? extractMarker(String url) {
    if (!url.startsWith(_markerPrefix)) return null;
    final id = url.substring(_markerPrefix.length);
    return id.isEmpty ? null : id;
  }
}

class _PendingTranscode {
  _PendingTranscode({
    required this.ratingKey,
    required this.params,
    required this.transcode,
    required this.protocol,
    required this.container,
    required this.session,
  });

  final String ratingKey;

  /// The `/decision` parameters, without the session identifiers (see
  /// [sessionParams]).
  final Map<String, dynamic> params;

  /// Plex transcode protocol for this session: `dash` (start.mpd) or `hls`
  /// (start.m3u8).
  final String protocol;

  /// Segment container Plex packages each chunk in: `mp4` (fMP4) or `mpegts`.
  /// Independent of [protocol] except that DASH only carries fMP4.
  final String container;

  /// Whether this session should transcode (`/decision` → `start.mpd`) or
  /// just direct-play the original media Part. Direct play skips `/decision`
  /// (the universal-transcoder `start.*` URL is not openable by mpv, so we
  /// always resolve to the Part URL instead).
  final bool transcode;

  /// The Plex session id currently in use. Starts as the marker id and
  /// changes on [renew].
  String session;

  /// Whether the server may hold a transcode under [session].
  bool open = false;

  /// Whether the queue has named the entry since it was opened.
  bool placed = false;

  /// The memoised URL for [session].
  String? resolved;

  /// [params] with this entry's session identifiers.
  Map<String, dynamic> sessionParams(String clientId) => {
    ...params,
    'session': session,
    'X-Plex-Client-Identifier': clientId,
    'X-Plex-Session-Identifier': session,
  };

  /// Switches to a fresh Plex session and drops the memoised URL, so the
  /// next resolution runs `/decision` again.
  void renew(String newSession) {
    session = newSession;
    resolved = null;
    open = false;
    placed = false;
  }
}
