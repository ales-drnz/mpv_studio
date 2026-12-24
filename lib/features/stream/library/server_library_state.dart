import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart' show LogLevel;

import '../../../studio/studio_log.dart';
import '../media_server.dart';

/// What the Library shows of one server beyond its lists, read while it
/// is signed in: how many of each it holds, who and where the session
/// is, how fast it answers (measured every [every]), and the format of
/// each album. Shared by the sources column and the browser.
class ServerLibraryState extends ChangeNotifier {
  ServerLibraryState(this.server, {this.every = const Duration(seconds: 30)});

  final MediaServer server;
  final Duration every;

  LibraryCounts? counts;
  ServerInfo? info;

  /// The last answer time, and when it was measured.
  Duration? latency;
  DateTime? checkedAt;

  /// Whether the last ping failed.
  bool unreachable = false;

  Map<String, ServerFormat> formats = const {};

  /// Whether [formats] covers the whole library.
  bool formatsReady = false;

  /// Whether reading [formats] failed (they stay empty until a restart).
  bool formatsFailed = false;

  Timer? _timer;
  bool _started = false;
  bool _disposed = false;

  /// Starts reading, once the server is signed in; again after a new
  /// sign in ([restart]).
  void start() {
    if (_started || !server.isConnected) return;
    _started = true;
    unawaited(_load());
    unawaited(measure());
    _timer = Timer.periodic(every, (_) => unawaited(measure()));
  }

  /// Which session the readings belong to: a restart starts another,
  /// and what the last one brings back late is dropped.
  int _session = 0;

  /// Forgets everything (a sign out) and starts over when signed in.
  void restart() {
    _session++;
    _timer?.cancel();
    _started = false;
    counts = null;
    info = null;
    latency = null;
    checkedAt = null;
    unreachable = false;
    formats = const {};
    formatsReady = false;
    formatsFailed = false;
    _notify();
    start();
  }

  Future<void> _load() async {
    final session = _session;
    bool still() => session == _session;
    try {
      final c = await server.fetchCounts();
      if (!still()) return;
      counts = c;
      _notify();
    } catch (e) {
      _log('counts', e);
    }
    try {
      final i = await server.fetchInfo();
      if (!still()) return;
      info = i;
      _notify();
    } catch (e) {
      _log('info', e);
    }
    try {
      final f = await server.fetchAlbumFormats();
      if (!still()) return;
      formats = f;
      formatsReady = true;
      _notify();
    } catch (e) {
      _log('formats', e);
      if (!still()) return;
      formatsFailed = true;
      _notify();
    }
  }

  /// Measures how fast the server answers.
  Future<void> measure() async {
    if (!server.isConnected) return;
    final session = _session;
    try {
      final l = await server.ping();
      if (session != _session) return;
      latency = l;
      unreachable = false;
    } catch (_) {
      if (session != _session) return;
      unreachable = true;
    }
    checkedAt = DateTime.now();
    _notify();
  }

  void _log(String what, Object e) => StudioLog.write(
    '${server.name}: could not read the $what: $e',
    level: LogLevel.warn,
  );

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    super.dispose();
  }
}
