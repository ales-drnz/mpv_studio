import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_studio/features/stream/favorites_controller.dart';
import 'package:mpv_studio/features/stream/widgets/url_entry.dart'
    show UrlEntry;
import 'package:mpv_studio/features/stream/library/library_board.dart';
import 'package:mpv_studio/features/stream/library/server_board.dart';
import 'package:mpv_studio/features/stream/library/server_cover.dart';
import 'package:mpv_studio/features/stream/library/stream_options.dart';
import 'package:mpv_studio/features/stream/media_server.dart';
import 'package:mpv_studio/features/stream/stream_actions.dart';
import 'package:mpv_studio/features/stream/widgets/stream_states.dart';
import 'package:mpv_studio/shell/ui_memory.dart';
import 'package:mpv_studio/ui/layout/page_frame.dart' show ScrollRoom;
import 'package:mpv_studio/studio/playback_issues.dart';

import '../support/layout_harness.dart';
import 'stream_fakes.dart';
import '../support/finders.dart';

/// The desktop Library of the design board: the sources column with the
/// open server's views and counts, the order, the quick filters, the
/// quality kept between launches, the account and its sign out, Open URL.
void main() {
  setUpAll(loadStudioFonts);

  const formats = {
    'a0': ServerFormat(codec: 'flac', sampleRate: 96000, bitDepth: 24),
    'a1': ServerFormat(codec: 'mp3', bitrateKbps: 320),
    'a2': ServerFormat(codec: 'flac', sampleRate: 44100, bitDepth: 16),
  };

  FakeServer jellyfin() => FakeServer(
    connected: true,
    host: 'http://jf.test:8096',
    albums: const [
      ServerAlbum(id: 'a0', title: 'Field Lines', artist: 'Tessellate'),
      ServerAlbum(id: 'a1', title: 'Tidal Clocks', artist: 'Juniper'),
      ServerAlbum(id: 'a2', title: 'Nordlys', artist: 'Aurora Lind'),
    ],
    artists: const [ServerArtist(id: 'ar0', name: 'Tessellate')],
    formats: formats,
    favouriteIds: const {'a2'},
    counts: const LibraryCounts(
      songs: 2418,
      albums: 412,
      artists: 186,
      playlists: 23,
      favourites: 57,
    ),
    info: const ServerInfo(
      serverName: 'home-server',
      version: '10.11.2',
      user: 'marta',
      tracks: 2418,
    ),
  );

  late Map<String, Object?> memory;

  /// The item [label] of the menu that shows.
  Finder menuItem(String label) => find.descendant(
    of: find.byWidgetPredicate((w) => w is PopupMenuItem),
    matching: find.text(label),
  );

  Future<(FakeServer, FakeServer)> pump(
    WidgetTester tester, {
    Size size = const Size(1440, 900),
  }) async {
    memory = {};
    final jf = jellyfin();
    final plex = FakeServer(kind: ServerKind.plex, host: 'http://mini:32400');
    final player = StreamPlayer();
    await pumpStudio(
      tester,
      MapUiMemory(
        values: memory,
        child: Scaffold(
          body: LibraryBoard(
            jellyfin: jf,
            plex: plex,
            actions: StreamActions(player: player, guard: unguarded),
            favorites: FavoritesController(const {}),
            samba: const Text('share page'),
          ),
        ),
      ),
      size: size,
    );
    return (jf, plex);
  }

  testWidgets('the open server lists its views with their counts', (
    tester,
  ) async {
    await pump(tester);
    expect(find.text('2 418'), findsOneWidget);
    expect(find.text('412'), findsWidgets);
    expect(find.text('18 ms'), findsOneWidget);
    // Plex was signed in once: its row asks to sign in again.
    expect(find.text('Sign in'), findsOneWidget);
    await tester.tap(find.text('Artists'));
    await tester.pumpAndSettle();
    expect(find.text('Tessellate'), findsOneWidget);
    expect(memory['libraryView.jellyfin'], 'artists');
  });

  testWidgets('Lossless keeps the lossless albums, and says how many', (
    tester,
  ) async {
    await pump(tester);
    expect(find.text('Tidal Clocks'), findsOneWidget);
    await tester.tap(find.text('Lossless'));
    await tester.pumpAndSettle();
    expect(find.text('Tidal Clocks'), findsNothing);
    expect(find.text('Field Lines'), findsOneWidget);
    expect(findMeta(['2 of 412', 'lossless']), findsOneWidget);
  });

  testWidgets('a reading that lands after a newer search is not kept', (
    tester,
  ) async {
    final (jf, _) = await pump(tester);
    jf.holdAlbums = true;
    await tester.tap(find.text('Lossless'));
    await tester.pump();
    await tester.enterText(find.byType(TextField).first, 'nord');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(jf.albumGates, hasLength(2));
    // The search's reading first, the one before it after.
    jf.albumGates[1].complete();
    await tester.pump();
    jf.albumGates[0].complete();
    await tester.pumpAndSettle();
    // Anything that builds the page again (here the rows) shows what it
    // keeps.
    await tester.tap(find.bySemanticsLabel('Rows'));
    await tester.pumpAndSettle();
    expect(find.text('Nordlys'), findsOneWidget);
    expect(find.text('Field Lines'), findsNothing);
    expect(find.textContaining('1 of 412'), findsOneWidget);
  });

  testWidgets('the order and Favourites go to the server', (tester) async {
    final (jf, _) = await pump(tester);
    await tester.tap(find.bySemanticsLabel('Order: Recently added'));
    await tester.pumpAndSettle();
    await tester.tap(menuItem('Year'));
    await tester.pumpAndSettle();
    expect(jf.lastSort, AlbumSort.year);
    await tester.tap(find.text('Favourites').last);
    await tester.pumpAndSettle();
    expect(jf.lastFilter?.favourites, isTrue);
    expect(find.text('Nordlys'), findsOneWidget);
    expect(find.text('Field Lines'), findsNothing);
  });

  testWidgets('the quality chosen is kept for the next launch', (tester) async {
    await pump(tester);
    await tester.tap(find.bySemanticsLabel(RegExp('^Quality')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Direct').last);
    await tester.pumpAndSettle();
    expect(
      decodeStreamOptions(memory['libraryQuality.jellyfin'] as String?)?.mode,
      PlaybackMode.direct,
    );
  });

  testWidgets('the account says who and where; Sign out signs out', (
    tester,
  ) async {
    final (jf, _) = await pump(tester);
    await tester.tap(find.bySemanticsLabel('home-server account'));
    await tester.pumpAndSettle();
    expect(
      findMeta(['Jellyfin 10.11.2', 'signed in as marta']),
      findsOneWidget,
    );
    expect(findMeta(['Music', '2 418 tracks']), findsOneWidget);
    await tester.tap(find.text('Sign out'));
    await tester.pumpAndSettle();
    expect(jf.log, contains('logout'));
    expect(find.text('Connect to Jellyfin'), findsOneWidget);
  });

  testWidgets('the sign-in card stands in the middle of its panel', (
    tester,
  ) async {
    final (jf, _) = await pump(tester);
    await tester.tap(find.bySemanticsLabel('home-server account'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sign out'));
    await tester.pumpAndSettle();
    final card = tester.getRect(
      find
          .ancestor(
            of: find.text('Connect to Jellyfin'),
            matching: find.byType(ConstrainedBox),
          )
          .first,
    );
    final panel = tester.getRect(
      find
          .ancestor(
            of: find.text('Connect to Jellyfin'),
            matching: find.byType(Align),
          )
          .last,
    );
    expect(jf.log, contains('logout'));
    expect((card.center.dx - panel.center.dx).abs(), lessThan(1));
    expect((card.center.dy - panel.center.dy).abs(), lessThan(1));
  });

  testWidgets('Ctrl+U opens the address bar', (tester) async {
    await pump(tester);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyU);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(find.text('Open URL'), findsOneWidget);
    expect(memory['librarySource'], 'url');
  });

  test('the quality round-trips through its memory line', () {
    const o = StreamOptions(
      mode: PlaybackMode.transcode,
      codec: TranscodeCodec.opus,
      bitrateKbps: 160,
      transport: StreamTransport.fmp4,
      protocol: StreamProtocol.dash,
    );
    final back = decodeStreamOptions(encodeStreamOptions(o))!;
    expect(
      [back.mode, back.codec, back.bitrateKbps, back.protocol],
      [o.mode, o.codec, 160, o.protocol],
    );
    expect(decodeStreamOptions('nonsense'), isNull);
  });

  testWidgets('the share sits inset in its pane, off the divider', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(find.text('Samba share'));
    await tester.pumpAndSettle();
    final page = find.text('share page');
    final pad = find.ancestor(of: page, matching: find.byType(Padding)).first;
    // 24 on the right too: 12 outside, 12 the folder list keeps inside
    // for its scroll bar.
    expect(
      tester.widget<Padding>(pad).padding,
      const EdgeInsets.fromLTRB(24, 12, 12, 0),
    );
    final room = find.ancestor(of: page, matching: find.byType(ScrollRoom));
    expect(tester.widget<ScrollRoom>(room.first).right, 12);
  });

  // A window of 1000 leaves the library a pane of about 500 beside the
  // sidebar and the sources.
  for (final width in const [1100.0, 1024.0, 1000.0, 760.0, 700.0]) {
    testWidgets('no overflow at $width wide, the crumbs kept', (tester) async {
      await pump(tester, size: Size(width, 700));
      expectNoOverflow(tester);
      expect(find.text('Albums'), findsWidgets);
      expect(find.text('Lossless'), findsOneWidget);
    });
  }

  testWidgets('a narrow pane puts the search on a line of its own', (
    tester,
  ) async {
    await pump(tester, size: const Size(760, 700));
    final crumb = tester.getCenter(find.text('Jellyfin').last);
    final search = tester.getCenter(find.text('Search home-server'));
    expect(search.dy, greaterThan(crumb.dy + 30));
    // The order says itself by its glyph alone.
    expect(
      find.descendant(
        of: find.byType(BoardToolbar),
        matching: find.text('Recently added'),
      ),
      findsNothing,
    );
    expect(find.bySemanticsLabel('Order: Recently added'), findsOneWidget);
  });

  testWidgets('the search pill draws no ring of its own inside it', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(find.text('Search home-server'));
    await tester.pump();
    final field = tester.widget<InputDecorator>(
      find.descendant(
        of: find.byType(BoardToolbar),
        matching: find.byType(InputDecorator),
      ),
    );
    expect(field.isFocused, isTrue);
    expect(field.decoration.focusedBorder, InputBorder.none);
    expect(field.decoration.enabledBorder, InputBorder.none);
  });

  testWidgets("an album's actions share one line, under its cover", (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(find.text('Field Lines'));
    await tester.pumpAndSettle();
    final play = tester.getRect(find.widgetWithText(StreamButton, 'Play'));
    final next = tester.getRect(find.byTooltip('Play next'));
    final add = tester.getRect(find.byTooltip('Add to queue'));
    // None left alone on a second line.
    expect(next.center.dy, moreOrLessEquals(play.center.dy, epsilon: 0.5));
    expect(add.center.dy, moreOrLessEquals(play.center.dy, epsilon: 0.5));
    expect(add.left - next.right, next.left - play.right);
    // The side panel is too narrow beside the cover: under it, from its
    // edge.
    final cover = tester.getRect(find.byType(ServerCover).last);
    expect(play.top, greaterThan(cover.bottom));
    expect(play.left, cover.left);
  });

  testWidgets('Open URL heads its page level with Sources', (tester) async {
    await pump(tester);
    await tester.tap(find.text('Open URL…'));
    await tester.pumpAndSettle();
    final title = tester.getCenter(find.text('Open URL'));
    final sources = tester.getCenter(find.text('Sources'));
    expect(title.dy, moreOrLessEquals(sources.dy, epsilon: 0.5));
    // The field where a server's filters start, under its 64 toolbar.
    final field = tester.getRect(find.byType(UrlEntry));
    expect(field.top, 68);
  });
}
