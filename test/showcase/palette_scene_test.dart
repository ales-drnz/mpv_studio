@Tags(['showcase'])
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/features/effects/board/effects_board.dart';
import 'package:mpv_studio/features/effects/rack_catalog.dart';
import 'package:mpv_studio/features/effects/rack_controller.dart';
import 'package:mpv_studio/features/now_playing/now_playing_page.dart';
import 'package:mpv_studio/features/stream/media_server.dart';
import 'package:mpv_studio/shell/palette_sources.dart';
import 'package:mpv_studio/shell/shell_commands.dart';
import 'package:mpv_studio/studio/loudness_normalizer.dart';
import 'package:mpv_studio/studio/playback_issues.dart';

import '../../tool/showcase/showcase.dart';
import '../settings/studio_fakes.dart';
import '../support/layout_harness.dart';
import 'effects_scene_test.dart' show effectsPage;
import 'showcase_app.dart';
import 'showcase_library.dart';
import 'showcase_player.dart';
import 'showcase_samples.dart';
import 'showcase_servers.dart';

/// What the engine runs: a bass shelf, a compressor and the meter.
const List<AudioEffect> _chain = [
  BassEffect(gain: 4.5, frequency: 120, width: 0.71),
  AcompressorEffect(ratio: 4, threshold: 0.125, attack: 12, release: 180),
  kMeterStage,
];

/// The command palette's showcase (imgs/palette.gif): everything from the
/// keyboard. Ctrl+K and a few letters of an album's name play it, and the
/// whole page is its own; a few more open the Effects; then a track is
/// found and played from there, and Now Playing again, where the scene
/// began.
///
/// The scene plays twice, the first time unrecorded, so both ends of the
/// recording are the same.
///
/// Rendered by `tool/showcase/render.sh palette`; skipped otherwise.
void main() {
  setUpAll(loadStudioFonts);

  testWidgets('palette scene', (tester) async {
    final scene = Scene(tester, outDir: showcaseOut);
    final covers = await paintServerCovers(
      tester,
      ServerKind.jellyfin,
      showcaseAlbums,
    );
    await cacheNetworkCovers(tester, covers);
    final server = ShowcaseServer(ServerKind.jellyfin, showcaseAlbums)
      ..host = 'https://jellyfin.example.test';
    final player = ShowcasePlayer.queue(
      showcaseAlbum('Night Ferry').files,
      covers: {
        0:
            covers[ShowcaseServer.artUrl(
              ServerKind.jellyfin,
              showcaseAlbum('Night Ferry'),
            )]!,
      },
      index: 2,
    )..pcmBlocks = true;
    addTearDown(player.close);
    player.samples = await ShowcaseSamples.render(tester);
    player.emit((s) => s.copyWith(audioEffects: _chain));
    final rack = RackController(PlayerEffectsEngine(player));
    addTearDown(rack.dispose);
    final normalizer = LoudnessNormalizer(player, await loadSettings())
      ..restore();
    addTearDown(normalizer.dispose);

    // Plays [album] from its track [index], as the Library would.
    void play(String album, int index) {
      final a = showcaseAlbum(album);
      final url = ShowcaseServer.artUrl(ServerKind.jellyfin, a);
      final tracks = [
        for (final t in a.files)
          t.streamedFrom(
            'https://jellyfin.example.test/audio/${a.title}-${t.number}'
            '?static=true',
          ),
      ];
      player.know([
        for (final t in tracks) ShowcaseEntry(t, cover: covers[url]),
      ]);
      player.openAll(
        [
          for (final t in tracks)
            Media(
              t.media.uri,
              extras: {...?t.media.extras, 'server': 'jellyfin', 'art': url},
            ),
        ],
        play: true,
        index: index,
      );
    }

    await pumpShowcaseApp(
      tester,
      player,
      scene: scene,
      size: desktopShowcaseSize,
      rack: rack,
      commands: (context) =>
          playbackCommands(player: player, guard: unguarded, rack: rack),
      paletteSources: (context) => [
        LibraryPaletteSource(
          servers: [server],
          playAlbum: (_, a) => play(a.title, 0),
          queueAlbum: (_, _) {},
          playTrack: (_, t) => play(
            t.album,
            showcaseAlbum(t.album).files.indexWhere((f) => f.title == t.title),
          ),
          queueTrack: (_, _) {},
        ),
      ],
      page: (s) => effectsPage(
        player,
        rack,
        normalizer,
        signal: BoardSignal(
          ports: const RackPorts(
            input: 'FLAC 44.1k/16',
            inputDetail: '2 ch · float',
            output: '→ volume → PipeWire 48k',
            rate: 44100,
          ),
        ),
      ),
    );
    drivePlayer(scene, player);
    rack.open(rack.chain.stages.first.id, only: true);
    scene.keyAlignment = const Alignment(0, 0.72);

    // Ctrl+K, [query], Enter.
    Future<void> run(String query) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await scene.press(LogicalKeyboardKey.keyK, label: 'Ctrl K', holdMs: 500);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await scene.wait(250);
      await scene.type(query, msPerChar: 75, steady: true);
      await scene.wait(650);
      await scene.submit(action: TextInputAction.go);
      await scene.wait(100);
      await scene.settleImages();
    }

    Future<void> round() async {
      await scene.wait(300);
      await run('orchard');
      expect(player.state.playback.playlist.items, hasLength(4));
      expect(find.text('Sundial'), findsWidgets);
      await scene.wait(1500);
      await run('effects');
      expect(find.byType(NowPlayingPage), findsNothing);
      await scene.wait(1500);
      await run('harbour');
      expect(player.state.playback.playlist.items, hasLength(6));
      await scene.wait(700);
      await run('now');
      expect(find.byType(NowPlayingPage), findsOneWidget);
      await scene.wait(900);
    }

    await round();
    final from = player.playhead;
    scene.record();
    await round();
    expect(player.playhead, from, reason: 'the loop must close');

    final frames = scene.written;
    await scene.finish();
    debugPrint('showcase palette: $frames frames at ${scene.fps} fps');
  });
}
