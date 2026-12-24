@Tags(['showcase'])
library;

import 'package:flutter/material.dart';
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

/// The shelf of the Library scene.
const _shelf = [...showcaseAlbums, ..._moreAlbums];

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
/// and how each album is encoded, as the Library's column and badges
/// show them.
class _LibraryServer extends ShowcaseServer {
  _LibraryServer(super.kind, super.shelf, this._server) {
    host = 'https://${kind.name}.example.test';
  }

  final String _server;

  @override
  LibraryCounts get counts => LibraryCounts(
    songs: tracks.length,
    albums: albums.length,
    artists: artists.length,
  );

  @override
  ServerInfo get info => ServerInfo(
    serverName: _server,
    version: '10.11.2',
    user: 'sam',
    library: 'Music',
    tracks: tracks.length,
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
      ServerArtist(
        id: name,
        name: name,
        artUrl: ShowcaseServer.artUrl(
          kind,
          _shelf.firstWhere((a) => a.artist == name),
        ),
      ),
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

/// The Library showcase (imgs/stream.gif), on the design board's page:
/// the column of sources (each server with its state, its views and
/// their counts), Jellyfin's albums in a grid with their format badges,
/// an album of the shelf playing. The quick filters keep the lossless
/// albums, then the hi-res ones; one opens beside the grid and plays
/// from the top; the artists, one artist's albums, then back to every
/// album with the filters off, where the scene began.
///
/// Rendered by `tool/showcase/render.sh stream`; skipped otherwise.
void main() {
  setUpAll(loadStudioFonts);

  testWidgets('stream scene', (tester) async {
    final scene = Scene(tester, outDir: showcaseOut);
    final covers = await paintServerCovers(tester, ServerKind.jellyfin, _shelf);
    await cacheNetworkCovers(tester, covers);
    final player = ShowcasePlayer.queue(
      const [],
      covers: const {},
      playing: false,
    );
    addTearDown(player.close);
    final jellyfin = _LibraryServer(ServerKind.jellyfin, _shelf, 'home-server');
    final plex = _LibraryServer(ServerKind.plex, _shelf, 'studio-mini');
    final actions = StreamActions(player: player, guard: unguarded);

    await pumpShowcaseApp(
      tester,
      player,
      scene: scene,
      size: desktopShowcaseSize,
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
        'libraryQuality.jellyfin': 'direct|aac|256|fmp4|hls',
      },
    );
    drivePlayer(scene, player);
    await scene.settleImages();

    // What the queue's server tracks are, so they play with their
    // lengths and covers.
    void knowQueue() {
      for (final m in player.state.playback.playlist.items) {
        for (final a in _shelf) {
          for (final t in a.files) {
            if (m.uri.contains('/${_id(a)}-${t.number}/')) {
              player.know([
                ShowcaseEntry(
                  t.streamedFrom(m.uri),
                  cover: covers[ShowcaseServer.artUrl(ServerKind.jellyfin, a)],
                ),
              ]);
            }
          }
        }
      }
    }

    // Like mpv, a queue replaced by the same album starts it over; the
    // fake keeps playing what it already loaded, so it is told.
    Future<void> startedOver() => player.jump(0);

    // The cover of an album tile in the grid (its title is also in the
    // detail beside it).
    Finder tile(String title) => find.text(title).first;

    // [text] on the Library page, not in the mini-player.
    Finder onPage(String text) => find
        .descendant(of: find.byType(LibraryBoard), matching: find.text(text))
        .first;

    // Home: under the sources, where nothing reacts.
    const rest = Offset(360, 690);
    await scene.showPointer(rest);

    // The warm-up plays the album the scene plays, then shows the grid.
    await tester.tap(tile('Glass Orchard'));
    await scene.wait(400);
    await scene.settleImages();
    await tester.tap(find.text('Play').last);
    await scene.wait(100);
    knowQueue();
    await startedOver();
    await tester.tap(find.byTooltip('Back to albums'));
    await scene.wait(8000);
    await scene.settleImages();

    scene.record();
    final first = player.playhead + scene.step;
    await scene.wait(400);

    // A tile under the pointer, then the quick filters.
    await scene.moveOnto(
      find.text('Night Ferry').first,
      nudge: const Offset(0, -110),
    );
    await scene.wait(250);
    await scene.moveOnto(find.text('Lossless').first);
    await scene.click();
    await scene.wait(650);
    await scene.moveOnto(find.textContaining('Hi-res').first);
    await scene.click();
    await scene.wait(750);

    // An album beside the grid, played from the top.
    await scene.moveOnto(tile('Glass Orchard'), nudge: const Offset(0, -90));
    await scene.click();
    await scene.wait(600);
    await scene.settleImages();
    await scene.moveOnto(find.text('Play').last);
    await scene.click();
    await startedOver();
    await scene.wait(800);

    // The artists, and one artist's albums.
    await scene.moveOnto(find.text('Artists').first);
    await scene.click();
    await scene.wait(500);
    await scene.settleImages();
    await scene.moveOnto(onPage('Mira Okafor'));
    await scene.click();
    await scene.wait(900);
    await scene.settleImages();

    // Every album again, the filters off.
    await scene.moveOnto(find.text('Albums').first);
    await scene.click();
    await scene.wait(500);
    await scene.settleImages();
    await scene.moveOnto(find.textContaining('Hi-res').first);
    await scene.click();
    await scene.wait(300);
    await scene.moveOnto(find.text('Lossless').first);
    await scene.click();
    await scene.wait(300);
    await scene.settleImages();
    await scene.moveTo(rest);
    await playUntilLoop(scene, player, first);

    final frames = scene.written;
    await scene.finish();
    debugPrint('showcase stream: $frames frames at ${scene.fps} fps');
  });
}
