import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/features/stream/favorites_controller.dart';
import 'package:mpv_studio/features/stream/media_server.dart';
import 'package:mpv_studio/features/stream/playback_reporter.dart';

import '../support/fake_player.dart';
import 'stream_fakes.dart';

/// A server that records its playback reports.
class _ReportingServer extends FakeServer {
  _ReportingServer(ServerKind kind) : super(kind: kind, connected: true);

  final reports = <String>[];

  @override
  Future<void> reportStart(
    String itemId, {
    required Duration duration,
    Duration position = Duration.zero,
  }) async {
    reports.add('start $itemId ${duration.inSeconds}');
    startedAt.add(position);
  }

  /// Where each track started.
  final startedAt = <Duration>[];

  @override
  Future<void> reportStopped(
    String itemId, {
    required Duration position,
    required Duration duration,
    bool continuing = false,
  }) async {
    reports.add('stop $itemId ${position.inSeconds} ${duration.inSeconds}');
    if (continuing) continued.add(itemId);
  }

  /// The tracks whose stop said that another follows.
  final continued = <String>[];

  /// The entries the server was last told to keep.
  List<String> kept = [];

  @override
  void keepEntries(List<Media> inUse) =>
      kept = [for (final m in inUse) m.uri.split('/').last];
}

class _Player extends FakePlayer {
  @override
  late final PlayerStream stream = _Stream(this);
}

class _Stream extends FakePlayerStream {
  _Stream(super.p);

  @override
  Stream<MediaSessionCommand> get mediaSessionCommands => const Stream.empty();
}

const _samba = Media('smb://nas/music/a.m4a');

Media _track(ServerKind kind, String id) =>
    Media('https://server/$id', extras: {'server': kind.name, 'serverId': id});

void main() {
  for (final kind in [ServerKind.plex, ServerKind.jellyfin]) {
    test('${kind.name} stops at the last position it reached', () async {
      final server = _ReportingServer(kind);
      final servers = {kind: server};
      final player = _Player();
      final reporter = PlaybackReporter(
        player,
        servers,
        FavoritesController(servers),
      )..start();

      player.emit(
        (s) => s.copyWith(
          playlist: Playlist([_track(kind, '3217'), _samba], index: 0),
          playing: true,
          playWhenReady: true,
        ),
      );
      await pumpEventQueue();
      player.emit((s) => s.copyWith(position: const Duration(seconds: 48)));
      await pumpEventQueue();

      // The user plays another track: the position resets before the
      // playlist moves on, then the next entry starts counting.
      player.emit((s) => s.copyWith(position: Duration.zero));
      await pumpEventQueue();
      player.emit(
        (s) => s.copyWith(
          playlist: Playlist([_track(kind, '3217'), _samba], index: 1),
          position: const Duration(seconds: 2),
        ),
      );
      await pumpEventQueue();

      await reporter.dispose();
      expect(server.reports, ['start 3217 0', 'stop 3217 48 0']);
    });

    test('${kind.name} is told where a track goes on from', () async {
      final server = _ReportingServer(kind);
      final servers = {kind: server};
      final player = _Player();
      final reporter = PlaybackReporter(
        player,
        servers,
        FavoritesController(servers),
      )..start();
      player.emit(
        (s) => s.copyWith(
          playlist: Playlist([_track(kind, 'a')], index: 0),
          position: const Duration(seconds: 90),
          playing: true,
          playWhenReady: true,
        ),
      );
      await pumpEventQueue();
      await reporter.dispose();
      expect(server.startedAt, [const Duration(seconds: 90)]);
    });

    test('${kind.name} reports each track with its own length', () async {
      final server = _ReportingServer(kind);
      final servers = {kind: server};
      final player = _Player();
      final reporter = PlaybackReporter(
        player,
        servers,
        FavoritesController(servers),
      )..start();
      final tracks = [_track(kind, 'a'), _track(kind, 'b')];

      player.emit(
        (s) => s.copyWith(
          playlist: Playlist(tracks, index: 0),
          duration: const Duration(seconds: 200),
          playing: true,
          playWhenReady: true,
        ),
      );
      await pumpEventQueue();
      player.emit((s) => s.copyWith(position: const Duration(seconds: 48)));
      await pumpEventQueue();

      // The next track's length is not known yet: the previous one stops
      // with its own, and the next one starts without one.
      player.emit(
        (s) => s.copyWith(
          playlist: Playlist(tracks, index: 1),
          duration: Duration.zero,
          position: Duration.zero,
        ),
      );
      await pumpEventQueue();

      await reporter.dispose();
      expect(server.reports, ['start a 200', 'stop a 48 200', 'start b 0']);
    });
  }

  group('what follows', () {
    late _ReportingServer plex;
    late _Player player;

    setUp(() async {
      plex = _ReportingServer(ServerKind.plex);
      final servers = {ServerKind.plex: plex};
      player = _Player();
      final reporter = PlaybackReporter(
        player,
        servers,
        FavoritesController(servers),
      )..start();
      addTearDown(reporter.dispose);
      await pumpEventQueue(); // The streams listen from here.
    });

    Future<void> play(List<Media> items, int index, {Loop? loop}) async {
      player.emit(
        (s) => s.copyWith(
          playlist: Playlist(items, index: index),
          playing: true,
          playWhenReady: true,
          loop: loop ?? Loop.off,
        ),
      );
      await pumpEventQueue();
    }

    final a = _track(ServerKind.plex, 'a'), b = _track(ServerKind.plex, 'b');

    test('a stop says so only when the server plays on', () async {
      await play([a, b, _samba], 0);
      await play([a, b, _samba], 1);
      expect(plex.continued, ['a']);
      await play([a, b, _samba], 2);
      expect(plex.reports.last, 'stop b 0 0');
      expect(plex.continued, ['a']);
    });

    test('the playing entry and the next are kept, at the end none', () async {
      await play([a, b, _samba], 0);
      expect(plex.kept, ['a', 'b']);
      await play([a, b], 1);
      expect(plex.kept, ['b']);
      await play([a, b], 1, loop: Loop.playlist);
      player.emit((s) => s.copyWith(playlist: Playlist([a, b], index: 1)));
      await pumpEventQueue();
      expect(plex.kept, ['b', 'a']);
      player.emit((s) => s.copyWith(completed: true));
      await pumpEventQueue();
      expect(plex.kept, isEmpty);
      expect(plex.continued, ['a']);
    });

    test('a stop that keeps the queue lets go too', () async {
      player.playbackState = MpvPlaybackState.playing;
      await play([a, b], 0);
      // Between two tracks, still asked to play: nothing stops.
      player.emitExtra((p) => p.playbackState = MpvPlaybackState.idle);
      await Future<void>.delayed(const Duration(milliseconds: 1100));
      expect(plex.kept, ['a', 'b']);

      player.emit((s) => s.copyWith(playing: false, playWhenReady: false));
      await Future<void>.delayed(const Duration(milliseconds: 1100));
      expect(plex.kept, isEmpty);
      expect(plex.reports.last, startsWith('stop a'));
    });
  });
}
