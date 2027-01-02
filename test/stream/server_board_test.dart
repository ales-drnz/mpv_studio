import 'dart:async';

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
import 'package:mpv_studio/ui/layout/layout.dart';

import '../support/layout_harness.dart';
import 'stream_fakes.dart';

/// One signed-in library on its own: an album opened from an artist, the
/// search in every view, the filters that wait for the formats, the
/// totals a late reply must not change.
void main() {
  setUpAll(loadStudioFonts);

  const fieldLines = ServerAlbum(
    id: 'a0',
    title: 'Field Lines',
    artist: 'Tessellate',
  );

  FakeServer server() => FakeServer(
    connected: true,
    host: 'http://jf.test:8096',
    albums: const [
      fieldLines,
      ServerAlbum(id: 'a1', title: 'Tidal Clocks', artist: 'Juniper'),
    ],
    artists: const [ServerArtist(id: 'ar0', name: 'Tessellate')],
    artistAlbums: const {
      'ar0': [fieldLines],
    },
    albumTracks: const {
      'a0': [
        ServerTrack(
          id: 't0',
          title: 'Grid Song',
          artist: 'Tessellate',
          album: 'Field Lines',
          duration: Duration(minutes: 3),
        ),
      ],
    },
    tracks: const [
      ServerTrack(
        id: 's0',
        title: 'Amber',
        artist: 'Juniper',
        album: 'Tidal Clocks',
        duration: Duration(minutes: 3),
      ),
      ServerTrack(
        id: 's1',
        title: 'Low Tide',
        artist: 'Juniper',
        album: 'Tidal Clocks',
        duration: Duration(minutes: 3),
      ),
      ServerTrack(
        id: 's2',
        title: 'Harbour',
        artist: 'Juniper',
        album: 'Tidal Clocks',
        duration: Duration(minutes: 3),
      ),
    ],
    playlists: const [
      ServerPlaylist(id: 'p0', name: 'Morning run'),
      ServerPlaylist(id: 'p1', name: 'Late night'),
    ],
    playlistTracks: const {
      'p0': [
        ServerTrack(
          id: 'r0',
          title: 'Run Song',
          artist: 'Juniper',
          album: 'Tidal Clocks',
          duration: Duration(minutes: 3),
        ),
      ],
    },
    formats: const {
      'a0': ServerFormat(codec: 'flac', sampleRate: 44100, bitDepth: 16),
      'a1': ServerFormat(codec: 'mp3', bitrateKbps: 320),
    },
  );

  final states = <ServerLibraryState>[];

  /// A test whose states stop their pings before the timers are checked.
  void boardTest(String name, Future<void> Function(WidgetTester) body) =>
      testWidgets(name, (tester) async {
        await body(tester);
        for (final s in states) {
          s.dispose();
        }
        states.clear();
      });

  Future<(FakeServer, ServerLibraryState)> pump(
    WidgetTester tester,
    BoardView view, {
    bool phone = false,
    FakeServer? fake,
    bool formatsFirst = false,
  }) async {
    final jf = fake ?? server();
    final state = ServerLibraryState(jf, every: const Duration(hours: 1));
    states.add(state);
    state.start();
    if (formatsFirst) {
      while (!state.formatsReady) {
        await tester.pump();
      }
    }
    await pumpStudio(
      tester,
      MapUiMemory(
        values: {},
        child: Scaffold(
          body: ServerBoard(
            server: jf,
            state: state,
            actions: StreamActions(player: StreamPlayer(), guard: unguarded),
            favorites: FavoritesController(const {}),
            view: view,
            phone: phone,
            onSignOut: () {},
            onSessionExpired: () {},
          ),
        ),
      ),
      size: phone ? const Size(412, 915) : const Size(1280, 800),
      input: phone ? InputMode.touch : InputMode.pointer,
    );
    return (jf, state);
  }

  Future<void> search(WidgetTester tester, String text) async {
    await tester.enterText(find.byType(TextField).first, text);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
  }

  for (final phone in [false, true]) {
    boardTest('an album opened from an artist opens '
        '(${phone ? 'phone' : 'desktop'})', (tester) async {
      await pump(tester, BoardView.artists, phone: phone);
      await tester.tap(find.text('Tessellate'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Field Lines').first);
      await tester.pumpAndSettle();
      expect(find.text('Grid Song'), findsOneWidget);
      // The album's own Back goes to the artist's albums.
      await tester.tap(find.byTooltip('Back to albums'));
      await tester.pumpAndSettle();
      expect(find.text('Grid Song'), findsNothing);
      expect(find.text('Field Lines'), findsOneWidget);
      // Then up to the artists.
      await tester.tap(
        phone ? find.bySemanticsLabel('Back') : find.text('Artists'),
      );
      await tester.pumpAndSettle();
      expect(find.text('Field Lines'), findsNothing);
      expect(find.text('Tessellate'), findsOneWidget);
    });
  }

  boardTest('the search keeps the playlists whose name holds it', (
    tester,
  ) async {
    await pump(tester, BoardView.playlists);
    expect(find.text('Late night'), findsOneWidget);
    await search(tester, 'morn');
    expect(find.text('Morning run'), findsOneWidget);
    expect(find.text('Late night'), findsNothing);
  });

  boardTest('a search with a playlist open shows its results', (tester) async {
    await pump(tester, BoardView.playlists);
    await tester.tap(find.text('Morning run'));
    await tester.pumpAndSettle();
    expect(find.text('Run Song'), findsOneWidget);
    await search(tester, 'late');
    expect(find.text('Run Song'), findsNothing);
    expect(find.text('Late night'), findsOneWidget);
  });

  boardTest('Lossless waits for the formats instead of showing none', (
    tester,
  ) async {
    final fake = server()..formatsGate = Completer<void>();
    await pump(tester, BoardView.albums, fake: fake);
    await tester.tap(find.text('Lossless'));
    await tester.pump();
    await tester.pump();
    expect(find.text('No albums'), findsNothing);
    fake.formatsGate!.complete();
    await tester.pumpAndSettle();
    expect(find.text('Field Lines'), findsOneWidget);
    expect(find.text('Tidal Clocks'), findsNothing);
  });

  boardTest('formats that cannot be read show as an error', (tester) async {
    final fake = server()..formatsError = Exception('offline');
    await pump(tester, BoardView.albums, fake: fake);
    await tester.tap(find.text('Lossless'));
    await tester.pumpAndSettle();
    expect(find.text('Could not load the library'), findsOneWidget);
  });

  boardTest('a ping does not read a format filter again', (tester) async {
    // The formats are in before the board is built.
    final fake = server();
    final (_, state) = await pump(
      tester,
      BoardView.albums,
      fake: fake,
      formatsFirst: true,
    );
    await tester.tap(find.text('Lossless'));
    await tester.pumpAndSettle();
    final reads = fake.albumReads;
    await state.measure();
    await tester.pumpAndSettle();
    expect(fake.albumReads, reads);
  });

  boardTest('a genre list that fails says so', (tester) async {
    final fake = server()..genresError = Exception('offline');
    await pump(tester, BoardView.albums, fake: fake);
    await tester.tap(find.text('Genre'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.textContaining('offline'), findsOneWidget);
  });

  boardTest('a late reply does not change the songs total', (tester) async {
    final (fake, _) = await pump(tester, BoardView.songs);
    fake.holdTracks = true;
    Future<void> type(String text) async {
      await tester.enterText(find.byType(TextField).first, text);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
    }

    await type('a'); // Amber and Harbour
    await type('amber'); // Amber alone
    expect(fake.trackGates, hasLength(2));
    fake.holdTracks = false;
    // The newer reply first (1 song), the older one after (2).
    fake.trackGates[1].complete();
    fake.trackGates[0].complete();
    await tester.pumpAndSettle();
    expect(find.text('Amber'), findsOneWidget);
    expect(fake.trackStarts, [0, 0, 0], reason: 'no page past the one song');
  });
}
