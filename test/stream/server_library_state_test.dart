import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_studio/features/stream/library/server_library_state.dart';
import 'package:mpv_studio/features/stream/media_server.dart';

import 'stream_fakes.dart';

/// A server whose counts wait until the test answers them.
class _SlowServer extends FakeServer {
  _SlowServer() : super(connected: true);

  final asked = <Completer<LibraryCounts>>[];

  @override
  Future<LibraryCounts> fetchCounts() {
    final c = Completer<LibraryCounts>();
    asked.add(c);
    return c.future;
  }
}

void main() {
  test(
    'what the last session brings back after a restart is dropped',
    () async {
      final server = _SlowServer();
      final state = ServerLibraryState(server, every: const Duration(hours: 1));
      addTearDown(state.dispose);
      state.start();
      await Future<void>.delayed(Duration.zero);
      // Signed out and in again while the first reading waits.
      state.restart();
      await Future<void>.delayed(Duration.zero);
      expect(server.asked, hasLength(2));
      server.asked[1].complete(const LibraryCounts(albums: 2));
      await Future<void>.delayed(Duration.zero);
      server.asked[0].complete(const LibraryCounts(albums: 1));
      await Future<void>.delayed(Duration.zero);
      expect(state.counts?.albums, 2);
    },
  );
}
