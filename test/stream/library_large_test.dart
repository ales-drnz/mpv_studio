import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_studio/features/stream/favorites_controller.dart';
import 'package:mpv_studio/features/stream/library/board_view.dart';
import 'package:mpv_studio/features/stream/library/server_board.dart';
import 'package:mpv_studio/features/stream/library/server_library_state.dart';
import 'package:mpv_studio/features/stream/media_server.dart';
import 'package:mpv_studio/features/stream/stream_actions.dart';
import 'package:mpv_studio/shell/ui_memory.dart';
import 'package:mpv_studio/studio/playback_issues.dart';

import 'stream_fakes.dart';
import '../support/layout_harness.dart';

/// A server that can be switched off, for all or for the later pages.
class _Server extends FakeServer {
  _Server()
    : super(
        connected: true,
        host: 'http://jf.test:8096',
        counts: const LibraryCounts(albums: 200),
        albums: [
          for (var i = 0; i < 200; i++)
            ServerAlbum(id: 'a$i', title: 'Album $i', artist: 'Artist'),
        ],
      );
  bool off = false, offLater = false;
  final starts = <int>[];

  void _check() {
    if (off) throw const SocketException('no route to host');
  }

  @override
  Future<LibraryPage<ServerAlbum>> fetchAlbums({
    required int startIndex,
    required int pageSize,
    String query = '',
    AlbumSort sort = AlbumSort.name,
    AlbumFilter filter = AlbumFilter.none,
  }) async {
    starts.add(startIndex);
    _check();
    if (offLater && startIndex > 0) throw const SocketException('gone');
    return super.fetchAlbums(
      startIndex: startIndex,
      pageSize: pageSize,
      query: query,
      sort: sort,
      filter: filter,
    );
  }

  @override
  Future<LibraryCounts> fetchCounts() async {
    _check();
    return counts;
  }

  @override
  Future<Map<String, ServerFormat>> fetchAlbumFormats() async {
    _check();
    return const {};
  }

  @override
  Future<Duration> ping() async {
    _check();
    return const Duration(milliseconds: 5);
  }
}

void main() {
  setUpAll(loadStudioFonts);

  Future<ServerLibraryState> pump(
    WidgetTester tester,
    _Server server,
    Size size,
  ) async {
    final state = ServerLibraryState(server, every: const Duration(hours: 1));
    await pumpStudio(
      tester,
      MapUiMemory(
        values: {},
        child: Scaffold(
          body: ServerBoard(
            server: server,
            state: state,
            actions: StreamActions(player: StreamPlayer(), guard: unguarded),
            favorites: FavoritesController(const {}),
            view: BoardView.albums,
            onSignOut: () {},
            onSessionExpired: () {},
          ),
        ),
      ),
      size: size,
    );
    return state;
  }

  for (final size in const [
    Size(1280, 800),
    Size(2560, 1440),
    Size(3440, 1440),
    Size(3840, 2160),
  ]) {
    testWidgets('every album can be reached in a window of $size', (t) async {
      final server = _Server();
      final state = await pump(t, server, size);
      for (var i = 0; i < 30; i++) {
        await t.dragFrom(
          Offset(size.width / 2, size.height * .7),
          const Offset(0, -900),
        );
        await t.pumpAndSettle();
      }
      state.dispose();
      expect(server.starts, [0, 50, 100, 150]);
    });
  }

  testWidgets('a page that fails is said, and not asked for on every scroll', (
    t,
  ) async {
    final server = _Server()..offLater = true;
    final state = await pump(t, server, const Size(1280, 800));
    for (var i = 0; i < 40; i++) {
      await t.dragFrom(const Offset(640, 500), const Offset(0, -60));
      await t.pump(const Duration(milliseconds: 50));
    }
    await t.pumpAndSettle();
    state.dispose();
    expect(server.starts.where((s) => s == 50).length, lessThan(5));
  });

  testWidgets('a server off at the launch is read once it is back', (t) async {
    final server = _Server()..off = true;
    final state = ServerLibraryState(server, every: const Duration(seconds: 30))
      ..start();
    await t.pump(const Duration(seconds: 1));
    expect(state.unreachable, isTrue);
    server.off = false;
    await t.pump(const Duration(minutes: 10));
    final (unreachable, counts, failed) = (
      state.unreachable,
      state.counts,
      state.formatsFailed,
    );
    state.dispose();
    expect(unreachable, isFalse);
    expect(counts?.albums, 200);
    expect(failed, isFalse);
  });
}
