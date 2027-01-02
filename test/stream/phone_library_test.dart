import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_studio/features/stream/favorites_controller.dart';
import 'package:mpv_studio/features/stream/library/album_tiles.dart';
import 'package:mpv_studio/features/stream/library/library_board.dart';
import 'package:mpv_studio/features/stream/library/library_source.dart';
import 'package:mpv_studio/features/stream/library/phone_library.dart';
import 'package:mpv_studio/features/stream/library/sources_column.dart';
import 'package:mpv_studio/features/stream/media_server.dart';
import 'package:mpv_studio/features/stream/signed_url_resolver.dart';
import 'package:mpv_studio/features/stream/stream_actions.dart';
import 'package:mpv_studio/features/stream/stream_page.dart';
import 'package:mpv_studio/shell/ui_memory.dart';
import 'package:mpv_studio/studio/playback_issues.dart';
import 'package:mpv_studio/ui/layout/layout.dart';

import '../support/layout_harness.dart';
import 'stream_fakes.dart';

/// The Library on a phone, as the design board draws it: the search with
/// the server, the row of sources, the row of views, the head with the
/// order, the quality and grid or rows, two columns of covers.
void main() {
  setUpAll(loadStudioFonts);

  FakeServer jellyfin() => FakeServer(
    connected: true,
    host: 'http://jf.test:8096',
    albums: const [
      ServerAlbum(id: 'a0', title: 'Field Lines', artist: 'Tessellate'),
      ServerAlbum(id: 'a1', title: 'Tidal Clocks', artist: 'Juniper'),
      ServerAlbum(id: 'a2', title: 'Nordlys', artist: 'Aurora Lind'),
    ],
    artists: const [ServerArtist(id: 'ar0', name: 'Tessellate')],
    formats: const {
      'a0': ServerFormat(codec: 'flac', sampleRate: 48000, bitDepth: 24),
    },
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
    Size size = const Size(412, 915),
    InputMode input = InputMode.touch,
    LibrarySource? requested,
    Object? request,
    bool stacked = false,
  }) async {
    memory = {};
    final jf = jellyfin();
    final plex = FakeServer(kind: ServerKind.plex, host: 'http://mini:32400');
    await pumpStudio(
      tester,
      MapUiMemory(
        values: memory,
        child: Scaffold(
          body: LibraryBoard(
            lab: ({required stacked, urlRequest}) => const SizedBox(),
            jellyfin: jf,
            plex: plex,
            actions: StreamActions(player: StreamPlayer(), guard: unguarded),
            favorites: FavoritesController(const {}),
            samba: const Text('share page'),
            requested: requested,
            request: request,
            stacked: stacked,
          ),
        ),
      ),
      size: size,
      input: input,
    );
    await tester.pumpAndSettle();
    return (jf, plex);
  }

  testWidgets('a phone has the board page: search, sources, views', (
    tester,
  ) async {
    await pump(tester);
    expect(find.byType(PhoneSearchBar), findsOneWidget);
    expect(find.text('Search library'), findsOneWidget);
    expect(find.bySemanticsLabel('home-server account'), findsOneWidget);
    for (final s in ['Lab', 'Jellyfin', 'Plex', 'Samba', 'Add']) {
      expect(find.widgetWithText(PhoneSourceChip, s), findsOneWidget);
    }
    for (final v in ['Songs', 'Albums', 'Artists', 'Playlists']) {
      expect(find.widgetWithText(PhoneViewTab, v), findsOneWidget);
    }
    expect(find.text('Recently added'), findsOneWidget);
    expect(find.text('412'), findsOneWidget);
    // No column of sources.
    expect(find.byType(SourceRow), findsNothing);
  });

  testWidgets("a search shows no library total over its results", (
    tester,
  ) async {
    await pump(tester);
    expect(find.text('412'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, 'orch');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(find.text('412'), findsNothing);
    await tester.enterText(find.byType(TextField).first, '');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(find.text('412'), findsOneWidget);
  });

  testWidgets('a wider window keeps the column of sources', (tester) async {
    await pump(tester, size: const Size(1024, 700), input: InputMode.pointer);
    expect(find.byType(SourceRow), findsWidgets);
    expect(find.byType(PhoneSearchBar), findsNothing);
  });

  testWidgets('Plex asks to sign in with a dot, and opens its sign in', (
    tester,
  ) async {
    await pump(tester);
    final plex = tester.widget<PhoneSourceChip>(
      find.widgetWithText(PhoneSourceChip, 'Plex'),
    );
    expect(plex.dot, isNotNull);
    await tester.tap(find.text('Plex'));
    await tester.pumpAndSettle();
    expect(memory['librarySource'], 'plex');
    // The sources stay on top of the sign in.
    expect(find.byType(PhoneSourceChip), findsNWidgets(5));
    expect(find.byType(PhoneSearchBar), findsNothing);
  });

  testWidgets('two columns of covers, 184 wide at 412', (tester) async {
    await pump(tester);
    final tile = find.ancestor(
      of: find.text('Field Lines'),
      matching: find.byType(AlbumTile),
    );
    expect(tester.getSize(tile).width, 184);
    final a = tester.getTopLeft(find.text('Field Lines'));
    final b = tester.getTopLeft(find.text('Tidal Clocks'));
    expect(b.dx - a.dx, 184 + 12);
    expect(a.dx, 16);
  });

  testWidgets('two columns on the narrowest phone too', (tester) async {
    await pump(tester, size: const Size(320, 568));
    final a = tester.getTopLeft(find.text('Field Lines'));
    final b = tester.getTopLeft(find.text('Tidal Clocks'));
    expect(b.dy, a.dy);
    expect(b.dx, greaterThan(a.dx));
  });

  testWidgets('a view tab opens that view and remembers it', (tester) async {
    await pump(tester);
    await tester.tap(find.widgetWithText(PhoneViewTab, 'Artists'));
    await tester.pumpAndSettle();
    expect(memory['libraryView.jellyfin'], 'artists');
    expect(find.text('Tessellate'), findsOneWidget);
    expect(
      tester
          .widget<PhoneViewTab>(find.widgetWithText(PhoneViewTab, 'Artists'))
          .on,
      isTrue,
    );
  });

  testWidgets('the order goes to the server and names the head', (
    tester,
  ) async {
    final (jf, _) = await pump(tester);
    await tester.tap(find.bySemanticsLabel('Order: Recently added'));
    await tester.pumpAndSettle();
    await tester.tap(menuItem('Year'));
    await tester.pumpAndSettle();
    expect(jf.lastSort, AlbumSort.year);
    expect(find.text('Year'), findsOneWidget);
  });

  testWidgets('grid or rows', (tester) async {
    await pump(tester);
    expect(find.byType(AlbumRow), findsNothing);
    await tester.tap(find.bySemanticsLabel('Show as rows'));
    await tester.pumpAndSettle();
    expect(find.byType(AlbumRow), findsWidgets);
    expect(find.byType(AlbumTile), findsNothing);
  });

  testWidgets('the server pill opens the account', (tester) async {
    await pump(tester);
    await tester.tap(find.bySemanticsLabel('home-server account'));
    await tester.pumpAndSettle();
    expect(find.text('Sign out'), findsOneWidget);
  });

  testWidgets('a long press on a cover opens its menu', (tester) async {
    await pump(tester);
    await tester.longPress(find.text('Nordlys'));
    await tester.pumpAndSettle();
    expect(find.byWidgetPredicate((w) => w is PopupMenuItem), findsWidgets);
  });

  testWidgets('an album opens over the grid; Back leaves it', (tester) async {
    await pump(tester);
    await tester.tap(find.text('Field Lines'));
    await tester.pumpAndSettle();
    expect(find.byType(AlbumTile), findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(AlbumTile), findsWidgets);
  });

  testWidgets('a route asking for a source opens it, now and again', (
    tester,
  ) async {
    await pump(tester, requested: LibrarySource.plex, request: Object());
    expect(memory['librarySource'], isNull);
    expect(
      tester
          .widget<PhoneSourceChip>(find.widgetWithText(PhoneSourceChip, 'Plex'))
          .on,
      isTrue,
    );
  });

  for (final size in const [Size(320, 568), Size(360, 640), Size(412, 915)]) {
    testWidgets('no overflow at $size', (tester) async {
      await pump(tester, size: size);
      expectNoOverflow(tester);
      await tester.tap(find.text('Plex'));
      await tester.pumpAndSettle();
      expectNoOverflow(tester);
    });
  }

  testWidgets('a later route asks for another source', (tester) async {
    memory = {};
    final jf = jellyfin();
    final plex = FakeServer(kind: ServerKind.plex, host: 'http://mini:32400');
    final ask = ValueNotifier<(LibrarySource, Object)?>(null);
    addTearDown(ask.dispose);
    await pumpStudio(
      tester,
      MapUiMemory(
        values: memory,
        child: Scaffold(
          body: ValueListenableBuilder(
            valueListenable: ask,
            builder: (context, a, _) => LibraryBoard(
              lab: ({required stacked, urlRequest}) => const SizedBox(),
              jellyfin: jf,
              plex: plex,
              actions: StreamActions(player: StreamPlayer(), guard: unguarded),
              favorites: FavoritesController(const {}),
              samba: const Text('share page'),
              requested: a?.$1,
              request: a?.$2,
            ),
          ),
        ),
      ),
      size: const Size(412, 915),
      input: InputMode.touch,
    );
    await tester.pumpAndSettle();
    expect(find.byType(PhoneSearchBar), findsOneWidget);
    ask.value = (LibrarySource.samba, Object());
    await tester.pumpAndSettle();
    expect(find.text('share page'), findsOneWidget);
    expect(memory['librarySource'], 'samba');
  });

  testWidgets("the Library page is the board's on a phone", (tester) async {
    await pumpStudio(
      tester,
      MapUiMemory(
        values: {},
        child: Scaffold(
          body: StreamView(
            actions: StreamActions(player: StreamPlayer(), guard: unguarded),
            jellyfin: jellyfin(),
            plex: FakeServer(kind: ServerKind.plex),
            favorites: FavoritesController(const {}),
            resolver: SignedUrlResolver.shared,
            samba: const Text('share page'),
            initialTab: StreamTab.jellyfin,
          ),
        ),
      ),
      size: const Size(412, 915),
      input: InputMode.touch,
    );
    await tester.pumpAndSettle();
    expect(find.byType(LibraryBoard), findsOneWidget);
    expect(find.byType(PhoneSearchBar), findsOneWidget);
  });

  testWidgets('the sign in sits inset as the row of sources above it', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(find.text('Plex'));
    await tester.pumpAndSettle();
    final chip = tester.getRect(find.byType(PhoneSourceChip).first);
    final card = tester.getRect(
      find
          .ancestor(
            of: find.text('Connect to Plex'),
            matching: find.byType(ConstrainedBox),
          )
          .first,
    );
    expect(chip.left, 16);
    expect(card.left, chip.left);
    expect(card.right, 412 - 16);
  });

  testWidgets('the search pill draws no ring of its own inside it', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(find.text('Search library'));
    await tester.pump();
    final field = tester.widget<InputDecorator>(
      find.descendant(
        of: find.byType(PhoneSearchBar),
        matching: find.byType(InputDecorator),
      ),
    );
    expect(field.isFocused, isTrue);
    expect(field.decoration.focusedBorder, InputBorder.none);
  });

  testWidgets('a tablet has the row of sources and more covers across', (
    tester,
  ) async {
    await pump(tester, size: const Size(800, 1280), stacked: true);
    expect(find.byType(PhoneSearchBar), findsOneWidget);
    expect(find.byType(PhoneSourceChip), findsNWidgets(5));
    final first = tester.getRect(find.text('Field Lines'));
    final third = tester.getRect(find.text('Nordlys'));
    expect(third.top, first.top, reason: 'three on a row');
    expect(tester.takeException(), isNull);
  });
}
