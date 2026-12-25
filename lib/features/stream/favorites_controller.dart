import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart' show LogLevel;

import '../../studio/studio_log.dart';
import 'media_server.dart';

/// App-level store of favourite (like) state for media-server tracks, shared
/// by the song lists (the star button) and the [PlaybackReporter] (the OS
/// lock-screen like command). Holds optimistic overrides keyed by
/// `"<kind>:<trackId>"` so a toggle from either surface reflects in the other
/// without a refetch, and writes through to the server.
class FavoritesController extends ChangeNotifier {
  FavoritesController(this._servers);

  final Map<ServerKind, MediaServer> _servers;
  final Map<String, bool> _overrides = {};

  /// The latest write per key: a failure rolls back only its own toggle,
  /// never a newer one made while it was in flight.
  final Map<String, int> _writes = {};

  /// What the server last took, by key: what a refusal goes back to.
  final Map<String, bool> _taken = {};

  /// The last write of each key still on its way: the next one waits, so
  /// they reach the server in order.
  final Map<String, Future<void>> _sending = {};

  static String _key(ServerKind kind, String id) => '${kind.name}:$id';

  /// The favourite state for a track if it's been toggled this session,
  /// otherwise [fallback] (the value the server returned for the list).
  bool resolved(ServerKind kind, String id, bool fallback) =>
      _overrides[_key(kind, id)] ?? fallback;

  /// Sets the favourite state for [id] on [kind]: shows it at once
  /// (optimistic), then writes it to the server. When the server refuses,
  /// the state it last took comes back (unless a newer toggle came since) and
  /// this returns false; it never throws.
  Future<bool> setFavorite(ServerKind kind, String id, bool value) async {
    final key = _key(kind, id);
    final write = _writes[key] = (_writes[key] ?? 0) + 1;
    _overrides[key] = value;
    notifyListeners();
    try {
      final before = _sending[key];
      Future<void> send() async => _servers[kind]?.setFavorite(id, value);
      final sent = before == null ? send() : before.then((_) => send());
      final settled = sent.then((_) {}, onError: (_) {});
      _sending[key] = settled;
      try {
        await sent;
      } finally {
        if (_sending[key] == settled) unawaited(_sending.remove(key));
      }
      _taken[key] = value;
      return true;
    } catch (e) {
      StudioLog.write(
        'FavoritesController: ${kind.name} refused $id: $e',
        level: LogLevel.warn,
      );
      if (_writes[key] != write) return false;
      if (_taken[key] case final taken?) {
        _overrides[key] = taken;
      } else {
        _overrides.remove(key);
      }
      notifyListeners();
      return false;
    }
  }
}
