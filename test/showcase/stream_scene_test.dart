@Tags(['showcase'])
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart' show Format;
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
/// from a server's whole shelf to its best masters in two clicks. The
/// lossless filter thins the covers out, the hi-res one leaves a handful;
/// one of them opens beside the grid and plays, its cover and its 192 kHz
/// in the transport. Then the filters go and the shelf is whole again,
/// with the album it began with.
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
                  sampleRate: _formats[a.title]!.$2,
                  format: _formats[a.title]!.$3 > 16 ? Format.s32 : Format.s16,
                  bitrate: _formats[a.title]!.$2 * 26.0,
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

    // Home: under the sources, where nothing reacts.
    const rest = Offset(360, 690);
    await scene.showPointer(rest);

    // Opens [album] beside the grid, plays it and goes back.
    Future<void> play(String album) async {
      await scene.moveOnto(tile(album), nudge: const Offset(0, -90));
      await scene.click();
      await scene.wait(500);
      await scene.settleImages();
      await scene.moveOnto(find.text('Play').last);
      await scene.click();
      knowQueue();
      await startedOver();
    }

    Future<void> filter(String name) async {
      await scene.moveOnto(find.textContaining(name).first);
      await scene.click();
      await scene.settleImages();
    }

    /// The scene, from the whole shelf to the whole shelf.
    Future<void> round() async {
      await scene.wait(250);
      // Lossless, then hi-res: a handful of covers left.
      await filter('Lossless');
      await scene.wait(900);
      await filter('Hi-res');
      await scene.wait(1000);

      // One of them, played.
      await play('Fjord Sessions');
      await scene.wait(1700);
      await scene.moveOnto(find.byTooltip('Back to albums'));
      await scene.click();
      await scene.wait(300);

      // The whole shelf, and the album it began with.
      await filter('Hi-res');
      await scene.wait(250);
      await filter('Lossless');
      await scene.wait(350);
      await play('Glass Orchard');
      await scene.wait(500);
      await scene.moveOnto(find.byTooltip('Back to albums'));
      await scene.click();
      await scene.moveTo(rest);
      await scene.wait(700);
      await scene.settleImages();
    }

    await round();
    final from = player.playhead;
    scene.record();
    await round();
    expect(player.playhead, from, reason: 'the loop must close');

    final frames = scene.written;
    await scene.finish();
    debugPrint('showcase stream: $frames frames at ${scene.fps} fps');
  });
}
