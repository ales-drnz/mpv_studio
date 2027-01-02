@Tags(['showcase'])
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_studio/features/stream/favorites_controller.dart';
import 'package:mpv_studio/features/stream/library/library_board.dart';
import 'package:mpv_studio/features/stream/media_server.dart';
import 'package:mpv_studio/features/stream/stream_actions.dart';
import 'package:mpv_studio/shell/sections.dart';
import 'package:mpv_studio/studio/playback_issues.dart';

import '../../tool/showcase/showcase.dart';
import '../support/layout_harness.dart';
import 'showcase_app.dart';
import 'showcase_library.dart';
import 'showcase_player.dart';
import 'showcase_servers.dart';

/// More made-up albums beside the showcase shelf, so the grid fills.
const _moreAlbums = [
  ShowcaseAlbum('Harbour Signals', 'Lumen Hollow', 2023, 1, [
    ('Beacon', Duration(minutes: 3, seconds: 40)),
    ('Shortwave', Duration(minutes: 4, seconds: 2)),
  ]),
  ShowcaseAlbum('Paper Atlas', 'Halvorsen Trio', 2019, 4, [
    ('Meridian', Duration(minutes: 6, seconds: 1)),
    ('Contour', Duration(minutes: 5, seconds: 12)),
  ]),
  ShowcaseAlbum('Saltwater Hymns', 'Nadia Ferreira', 2024, 8, [
    ('Maresia', Duration(minutes: 4, seconds: 6)),
    ('Cais', Duration(minutes: 3, seconds: 33)),
  ]),
  ShowcaseAlbum('Long Exposure', 'The Velvet Parallels', 2019, 11, [
    ('Shutter', Duration(minutes: 3, seconds: 58)),
    ('Halation', Duration(minutes: 4, seconds: 27)),
  ]),
  ShowcaseAlbum('Winter Garden', 'Mira Okafor', 2021, 12, [
    ('Frost Fern', Duration(minutes: 3, seconds: 12)),
    ('Greenhouse Glow', Duration(minutes: 4, seconds: 50)),
  ]),
  ShowcaseAlbum('Northern Grid', 'Lumen Hollow', 2022, 13, [
    ('Pylon', Duration(minutes: 4, seconds: 18)),
    ('Substation', Duration(minutes: 5, seconds: 2)),
  ]),
  ShowcaseAlbum('Driftwood', 'Juniper Avenue', 2019, 14, [
    ('Tidemark', Duration(minutes: 3, seconds: 36)),
    ('Breakwater', Duration(minutes: 4, seconds: 4)),
  ]),
];

/// The shelf of the scene.
const _shelf = [...showcaseAlbums, ..._moreAlbums];

/// Plex holds other albums, so turning to it changes the page.
final _plexShelf = [..._moreAlbums.reversed, ...showcaseAlbums.skip(4)];

/// How each album is encoded on the server, by title: codec, rate, bits.
const _formats = {
  'Night Ferry': ('flac', 44100, 16),
  'Glass Orchard': ('flac', 96000, 24),
  'Static Bloom': ('mp3', 0, 320),
  'Fjord Sessions': ('flac', 192000, 24),
  'Quiet Machines': ('flac', 48000, 24),
  'Casa Azul': ('alac', 44100, 16),
  'Field Notes': ('flac', 44100, 16),
  'Slow Light': ('flac', 96000, 24),
  'Harbour Signals': ('aac', 0, 256),
  'Paper Atlas': ('flac', 88200, 24),
  'Saltwater Hymns': ('flac', 44100, 24),
  'Long Exposure': ('mp3', 0, 320),
  'Winter Garden': ('flac', 96000, 24),
  'Northern Grid': ('flac', 48000, 24),
  'Driftwood': ('flac', 44100, 16),
};

String _id(ShowcaseAlbum a) => a.title.toLowerCase().replaceAll(' ', '-');

/// A showcase server that also tells its counts, its name, its artists
/// and how each album is encoded, as the Library's chips and badges show
/// them.
class _LibraryServer extends ShowcaseServer {
  _LibraryServer(super.kind, super.shelf, this._server) {
    host = 'https://${kind.name}.example.test';
  }

  final String _server;

  @override
  LibraryCounts get counts => const LibraryCounts(
    songs: 1846,
    albums: 214,
    artists: 97,
    playlists: 12,
    favourites: 38,
  );

  @override
  ServerInfo get info => ServerInfo(
    serverName: _server,
    version: '10.11.2',
    user: 'sam',
    library: 'Music',
    tracks: 1846,
  );

  @override
  Map<String, ServerFormat> get formats => {
    for (final a in _shelf)
      if (_formats[a.title] case (final codec, final rate, final n))
        _id(a): ServerFormat(
          codec: codec,
          sampleRate: rate == 0 ? null : rate,
          bitDepth: rate == 0 ? null : n,
          bitrateKbps: rate == 0 ? n : null,
        ),
  };

  @override
  List<ServerArtist> get artists => [
    for (final name in {for (final a in _shelf) a.artist}.toList()..sort())
      ServerArtist(id: name, name: name),
  ];

  @override
  Map<String, List<ServerAlbum>> get artistAlbums => {
    for (final artist in artists)
      artist.id: [
        for (final a in albums)
          if (a.artist == artist.name) a,
      ],
  };
}

/// The phone Library showcase (imgs/mobile-stream.gif), on the design
/// board's page: every server on one shelf. The covers flick by and
/// back; a source chip turns to Plex and its own albums, where one is
/// played, then back to Jellyfin; "orch" finds an album, its page opens over the grid and Play
/// starts it from the top, the same album the scene began with, so the
/// last frame runs into the first.
///
/// Rendered by `tool/showcase/render.sh mobile_stream`; skipped
/// otherwise.
void main() {
  setUpAll(loadStudioFonts);

  testWidgets('mobile stream scene', (tester) async {
    final scene = Scene(tester, outDir: showcaseOut, touch: true);
    for (final kind in [ServerKind.jellyfin, ServerKind.plex]) {
      await cacheNetworkCovers(
        tester,
        await paintServerCovers(tester, kind, _shelf),
      );
    }
    final player = ShowcasePlayer.queue(
      const [],
      covers: const {},
      playing: false,
    );
    addTearDown(player.close);
    final jellyfin = _LibraryServer(ServerKind.jellyfin, _shelf, 'home-server');
    final plex = _LibraryServer(ServerKind.plex, _plexShelf, 'studio-mini');
    final actions = StreamActions(player: player, guard: unguarded);

    await pumpShowcaseApp(
      tester,
      player,
      scene: scene,
      size: phoneShowcaseSize,
      section: Section.stream,
      page: (s) => LibraryBoard(
        lab: ({required stacked, urlRequest}) => const SizedBox(),
        jellyfin: jellyfin,
        plex: plex,
        actions: actions,
        favorites: FavoritesController({
          ServerKind.jellyfin: jellyfin,
          ServerKind.plex: plex,
        }),
        samba: const SizedBox(),
        sambaPlace: () async => 'smb://nas.example.test/music',
      ),
      memory: const {
        'librarySource': 'jellyfin',
        'libraryView.jellyfin': 'albums',
      },
    );
    drivePlayer(scene, player);
    await scene.settleImages();

    // Plays an album from its page and goes back to the grid: the
    // warm-up does it as the scene's end does, so they match.
    const played = 900;
    Future<void> playAlbum() async {
      await scene.tapOn(find.text('Play').last);
      // As mpv does, the album starts from its top again even when it
      // was the queue already.
      await player.jump(0);
      await scene.wait(played);
      await scene.settleImages();
      await scene.tapOn(find.byTooltip('Back to albums').last);
    }

    await scene.tapOn(find.text('Glass Orchard').first);
    await scene.wait(600);
    await scene.settleImages();
    await playAlbum();
    await scene.wait(2200);
    await scene.settleImages();

    scene.record();
    final first = player.playhead + scene.step;
    await scene.wait(350);

    // A flick down the grid and back.
    final grid = tester.getRect(find.text('Night Ferry').first);
    final mid = Offset(206, grid.center.dy + 200);
    await scene.swipe(mid, mid - const Offset(0, 320), ms: 240);
    await scene.wait(1000);
    await scene.swipe(
      mid - const Offset(0, 200),
      mid + const Offset(0, 260),
      ms: 240,
    );
    await scene.wait(800);

    // Plex and its own albums, one of them played; then Jellyfin again.
    await scene.tapOn(find.text('Plex').first);
    await scene.wait(700);
    await scene.settleImages();
    await scene.tapOn(find.text('Northern Grid').first);
    await scene.wait(500);
    await scene.settleImages();
    await playAlbum();
    await scene.wait(250);
    await scene.tapOn(find.text('Jellyfin').first);
    await scene.wait(700);
    await scene.settleImages();

    // A search, the album it finds and its page, then Play.
    await scene.tapOn(find.text('Search library'));
    await scene.wait(200);
    await scene.type('orch', msPerChar: 80, steady: true);
    await scene.wait(700);
    await scene.settleImages();
    await scene.tapOn(find.text('Glass Orchard').first);
    await scene.wait(700);
    await scene.settleImages();
    await playAlbum();
    await scene.wait(250);
    await scene.tapOn(find.widgetWithText(TextField, 'orch'));
    await scene.erase();
    FocusManager.instance.primaryFocus?.unfocus();
    await scene.settleImages();
    await playUntilLoop(scene, player, first);

    final frames = scene.written;
    await scene.finish();
    debugPrint('showcase mobile stream: $frames frames at ${scene.fps} fps');
  });
}
