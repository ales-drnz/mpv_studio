import 'dart:async';

import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../studio/studio_log.dart';
import 'favorites_controller.dart';
import 'media_server.dart';

/// App-level service that reports playback of media-server tracks back to
/// their server (Jellyfin / Plex): start, periodic progress, and stop. This
/// drives the server's "Now Playing", play progress and on-deck, and scrobble.
///
/// It listens to the single app [Player] and routes each report to the right
/// connected [MediaServer] using the `'server'` and `'serverId'` keys
/// embedded in the playing [Media]'s extras (see `serverMedia`). Tracks
/// without those extras (the Lab tab, local files) are ignored. All
/// reporting is best effort: the servers log their own errors.
class PlaybackReporter {
  PlaybackReporter(this._player, this._servers, this._favorites);

  final PlayerApi _player;
  final Map<ServerKind, MediaServer> _servers;
  final FavoritesController _favorites;

  /// How often a still-playing track re-reports its position.
  static const _progressInterval = Duration(seconds: 15);

  ServerKind? _kind;
  String? _itemId;
  bool _started = false;

  /// The last position the current track reached, for its stop report:
  /// by the time the playlist moves on, the player's position can already
  /// be the next entry's (or reset to zero).
  Duration _lastPosition = Duration.zero;

  /// The current track's length, kept for the same reason: zero until the
  /// player knows it.
  Duration _duration = Duration.zero;

  Timer? _progressTimer;
  final List<StreamSubscription<dynamic>> _subs = [];

  /// Begin listening. Safe to call once at app start.
  void start() {
    _subs.add(_player.stream.playlist.listen((_) => _onPlaylist()));
    _subs.add(_player.stream.position.listen(_onPosition));
    // Actual-output axis: only to detect that real playback has begun.
    _subs.add(_player.stream.playing.listen(_onPlaying));
    // Intent axis (stable across seeks/buffering): drives the server
    // pause/resume report. Binding pause to `playing` would emit a spurious
    // paused→resumed pair to Jellyfin/Plex on every scrub, since `playing`
    // toggles transiently false→true while mpv reinitializes after a seek.
    _subs.add(_player.stream.playWhenReady.listen(_onIntent));
    _subs.add(
      _player.stream.completed.listen((done) {
        if (!done) return;
        _reportStop();
        _tellEntries(stopped: true);
      }),
    );
    _subs.add(_player.stream.playbackState.listen(_onPlaybackState));
    // OS lock-screen "like" → toggle the current server track's favourite.
    _subs.add(_player.stream.mediaSessionCommands.listen(_onSessionCommand));
    // Keep the lock-screen star in sync with in-app favourite toggles.
    _favorites.addListener(_syncSessionFavorite);
  }

  Future<void> dispose() async {
    _favorites.removeListener(_syncSessionFavorite);
    _progressTimer?.cancel();
    _idleTimer?.cancel();
    for (final s in _subs) {
      await s.cancel();
    }
    _subs.clear();
  }

  // ─── Stream handlers ──────────────────────────────────────────────────

  void _onPlaylist() {
    _reportTrackChange();
    _tellEntries();
  }

  void _reportTrackChange() {
    final (kind, id) = _currentTrack();
    if (id == _itemId && kind == _kind) return; // same track: nothing new
    // Stop the previous track (no-op if none or not started).
    _reportStop(continuing: kind != null && kind == _kind);
    _kind = kind;
    _itemId = id;
    _started = false;
    _lastPosition = Duration.zero;
    _duration = Duration.zero;
    _maybeStart();
    _syncSessionFavorite(); // reflect the new track's favourite on the OS star
  }

  /// Tells the servers which entries they still serve (see
  /// [MediaServer.keepEntries]): none once playback [stopped].
  void _tellEntries({bool stopped = false}) {
    final playback = _player.state.playback;
    final Playlist(:items, :index) = playback.playlist;
    final inUse = <Media>[];
    if (!stopped && index >= 0 && index < items.length) {
      inUse.add(items[index]);
      if (index + 1 < items.length) {
        inUse.add(items[index + 1]);
      } else if (playback.loop == Loop.playlist) {
        inUse.add(items.first);
      }
    }
    for (final server in _servers.values) {
      server.keepEntries(inUse);
    }
  }

  Timer? _idleTimer;

  /// A stop that keeps the queue changes no entry: it shows as a player
  /// with nothing loaded that is not asked to play. It has to last, as a
  /// track change may pass through the same state.
  void _onPlaybackState(MpvPlaybackState state) {
    _idleTimer?.cancel();
    if (state != MpvPlaybackState.idle) return;
    _idleTimer = Timer(const Duration(seconds: 1), () {
      if (_player.state.playback.playWhenReady) return;
      _reportStop();
      _lastPosition = Duration.zero;
      _tellEntries(stopped: true);
    });
  }

  // ─── Favourites / OS lock-screen "like" ───────────────────────────────

  /// The favourite flag the current [Media] carried in its extras (set by
  /// the Stream tab at play time), the fallback before any live toggle.
  bool _currentFavoriteFallback() {
    final playlist = _player.state.playback.playlist;
    final items = playlist.items;
    final i = playlist.index;
    if (i < 0 || i >= items.length) return false;
    return items[i].extras?['isFavorite'] == true;
  }

  /// Push the current track's favourite state onto the OS media session so the
  /// like control shows filled/empty (no-op when nothing changed, the session
  /// is disabled, or the current item isn't a server track).
  void _syncSessionFavorite() {
    final session = _player.state.settings.mediaSession;
    if (session == null) return;
    final fav = (_kind != null && _itemId != null)
        ? _favorites.resolved(_kind!, _itemId!, _currentFavoriteFallback())
        : false;
    if (session.isFavorite == fav) return;
    unawaited(_pushSessionFavorite(session.copyWith(isFavorite: fav)));
  }

  Future<void> _pushSessionFavorite(MediaSession session) async {
    try {
      await _player.setMediaSession(session);
    } catch (e) {
      // The lock-screen star is cosmetic: a refused update leaves it stale
      // until the next track, never breaks playback.
      StudioLog.write(
        'PlaybackReporter: media session update failed: $e',
        level: LogLevel.warn,
      );
    }
  }

  void _onSessionCommand(MediaSessionCommand command) {
    if (command is! MediaSessionCommandLike) return;
    final kind = _kind, id = _itemId;
    if (kind == null || id == null) return; // not a server track
    final current = _favorites.resolved(kind, id, _currentFavoriteFallback());
    // Flip it; the controller notifies → _syncSessionFavorite updates the star.
    unawaited(_favorites.setFavorite(kind, id, !current));
  }

  void _onPosition(Duration position) {
    // A zero is a reset (the entry ending or the next one loading), not
    // where the track stopped; a position read while the playlist already
    // points elsewhere belongs to the next entry.
    if (_itemId == null || position <= Duration.zero) return;
    final (kind, id) = _currentTrack();
    if (kind != _kind || id != _itemId) return;
    _lastPosition = position;
    _readDuration();
  }

  void _readDuration() {
    final d = _player.state.playback.duration;
    if (d > Duration.zero) _duration = d;
  }

  void _onPlaying(bool playing) {
    if (_itemId == null) return;
    // First real output → start the session. Pause/resume reporting is driven
    // by the intent axis in [_onIntent], not here.
    if (!_started && playing) _maybeStart();
  }

  void _onIntent(bool playWhenReady) {
    if (_itemId == null || !_started) return;
    // Reflect the user's intent on the server's Now Playing, and keep the
    // progress timer in sync, stable across the seek and buffer transients of
    // the actual-output axis.
    _reportProgress(paused: !playWhenReady);
    if (playWhenReady) {
      _restartTimer();
    } else {
      _progressTimer?.cancel();
    }
  }

  // ─── Reporting ────────────────────────────────────────────────────────

  void _maybeStart() {
    if (_started || _itemId == null) return;
    if (!_player.state.playback.playing) return; // wait for actual playback
    final server = _servers[_kind];
    if (server == null) return;
    _started = true;
    StudioLog.write(
      'PlaybackReporter: start ${_kind!.name} $_itemId',
      level: LogLevel.v,
    );
    _readDuration();
    final Playlist(:items, :index) = _player.state.playback.playlist;
    if (index >= 0 && index < items.length) {
      server.playing(_itemId!, items[index].uri);
    }
    server.reportStart(
      _itemId!,
      duration: _duration,
      position: _player.state.playback.position,
    );
    _restartTimer();
  }

  void _reportProgress({required bool paused}) {
    if (!_started || _itemId == null) return;
    _readDuration();
    _servers[_kind]?.reportProgress(
      _itemId!,
      position: _player.state.playback.position,
      duration: _duration,
      paused: paused,
    );
  }

  void _reportStop({bool continuing = false}) {
    if (!_started || _itemId == null) return;
    StudioLog.write(
      'PlaybackReporter: stop ${_kind!.name} $_itemId '
      '@ $_lastPosition',
      level: LogLevel.v,
    );
    _servers[_kind]?.reportStopped(
      _itemId!,
      position: _lastPosition,
      duration: _duration,
      continuing: continuing,
    );
    _started = false;
    _progressTimer?.cancel();
  }

  void _restartTimer() {
    _progressTimer?.cancel();
    _progressTimer = Timer.periodic(_progressInterval, (_) {
      if (_started && _player.state.playback.playing) {
        _reportProgress(paused: false);
      }
    });
  }

  // ─── Current track resolution ─────────────────────────────────────────

  /// The currently-playing track's (server kind, server item id), or
  /// (null, null) when there is no current item or it isn't a server track.
  (ServerKind?, String?) _currentTrack() {
    final playlist = _player.state.playback.playlist;
    final items = playlist.items;
    final i = playlist.index;
    if (i < 0 || i >= items.length) return (null, null);
    final extras = items[i].extras;
    if (extras == null) return (null, null);
    final id = extras['serverId'];
    final serverName = extras['server'];
    if (id is! String || serverName is! String) return (null, null);
    final kind = ServerKind.values
        .where((k) => k.name == serverName)
        .firstOrNull;
    if (kind == null) {
      StudioLog.write(
        'PlaybackReporter: unknown server "$serverName"',
        level: LogLevel.warn,
      );
      return (null, null);
    }
    return (kind, id);
  }
}
