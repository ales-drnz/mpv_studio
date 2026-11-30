import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../util/redact.dart';

/// Always-on capture of the engine and library log, started at app launch.
///
/// The Console page (and its `player.stream.log` subscriptions) is built
/// lazily by the shell's keep-alive `IndexedStack`, only when you first
/// open the Console section. Without this service every log line emitted
/// before that first visit (mpv/ffmpeg init, the `ao=help` driver scan, the
/// Plex source resolver, the first file load…) would be lost, because the log
/// streams are live broadcasts with no replay.
///
/// This buffers the most recent [maxLines] entries from `player.stream.log`
/// and `player.stream.internalLog` from boot, and re-broadcasts each new
/// entry so the live Console appends it. The Console seeds itself from
/// [backlog] on open, then follows [entries]. Credentials in URLs are taken
/// out of every line on the way in.
class ConsoleLog {
  ConsoleLog({this.maxLines = 2000, DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final DateTime Function() _clock;

  /// Backlog cap, matches the Console's own scrollback limit.
  final int maxLines;

  final Queue<LoggedEntry> _buffer = Queue<LoggedEntry>();
  final StreamController<LoggedEntry> _controller =
      StreamController<LoggedEntry>.broadcast();
  final List<StreamSubscription<MpvLogEntry>> _subs = [];

  /// A snapshot of the buffered backlog, oldest first.
  List<LoggedEntry> get backlog => List.unmodifiable(_buffer);

  /// New entries as they arrive. Does not replay the backlog, pair it with
  /// [backlog] when seeding a fresh view.
  Stream<LoggedEntry> get entries => _controller.stream;

  /// Begin capturing from [player]. Call once, as early as possible after
  /// the player is created so the earliest startup logs are retained.
  void attach(PlayerApi player) {
    if (_subs.isNotEmpty) return; // already attached
    for (final s in [player.stream.log, player.stream.internalLog]) {
      _subs.add(s.listen((e) => _onEntry(e)));
    }
  }

  /// Appends a line the app logs itself (a refused setting, an uncaught
  /// error) to the backlog and the live Console, at [at] (now when not
  /// given).
  void add(MpvLogEntry entry, {DateTime? at}) => _onEntry(entry, at);

  void _onEntry(MpvLogEntry raw, [DateTime? at]) {
    // mpv logs the URLs it opens, credentials and tokens included (an SMB
    // share's smb2://user:password@host, a Jellyfin ApiKey, a Plex
    // X-Plex-Token): the Console never shows them.
    final text = redactSecrets(raw.text);
    final entry = text == raw.text
        ? raw
        : MpvLogEntry(prefix: raw.prefix, level: raw.level, text: text);
    final logged = LoggedEntry(entry, at ?? _clock());
    _buffer.addLast(logged);
    while (_buffer.length > maxLines) {
      _buffer.removeFirst();
    }
    if (!_controller.isClosed) _controller.add(logged);
  }

  Future<void> dispose() async {
    for (final s in _subs) {
      await s.cancel();
    }
    _subs.clear();
    await _controller.close();
  }
}

/// A log entry and the time it reached the app.
@immutable
class LoggedEntry {
  const LoggedEntry(this.entry, this.at);

  final MpvLogEntry entry;
  final DateTime at;
}
