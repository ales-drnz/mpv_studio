@Tags(['showcase'])
library;

import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/features/effects/board/effects_board.dart';
import 'package:mpv_studio/features/effects/chain_library.dart';
import 'package:mpv_studio/features/effects/effects_page.dart';
import 'package:mpv_studio/features/effects/level_match.dart';
import 'package:mpv_studio/features/effects/rack_catalog.dart';
import 'package:mpv_studio/features/effects/rack_controller.dart';
import 'package:mpv_studio/features/effects/rack_environment.dart';
import 'package:mpv_studio/shell/sections.dart';
import 'package:mpv_studio/studio/loudness_normalizer.dart';

import '../../tool/showcase/showcase.dart';
import '../settings/studio_fakes.dart';
import '../support/layout_harness.dart';
import 'showcase_app.dart';
import 'showcase_covers.dart';
import 'showcase_library.dart';
import 'showcase_player.dart';

/// The Effects page as the app wires it, on [player] and [rack]; the
/// desktop board also gets the named [chains] and the [signal] around
/// the chain (the ports, the file's scan).
Widget effectsPage(
  ShowcasePlayer player,
  RackController rack,
  LoudnessNormalizer normalizer, {
  ChainLibrary? chains,
  BoardSignal signal = const BoardSignal(),
}) {
  return RackEnvironment(
    taps: (f, instance, side) =>
        player.stream.tap(f, instance: instance, side: side),
    pcm: player.stream.pcm,
    spectrum: player.state.settings.spectrum,
    loudness: player.stream.loudnessMeter,
    child: SignalChainView(
      rack: rack,
      chains: chains,
      signal: signal,
      match: _matches[rack] ??= LevelMatch(
        rack,
        (filter, instance, side) =>
            player.stream.tap(filter, instance: instance, side: side),
      ),
    ),
  );
}

/// The match of each scene's rack, made with its first page.
final _matches = Expando<LevelMatch>();

/// A chain to start from: an equalizer, a compressor and the meter.
const List<AudioEffect> showcaseChain = [
  SuperequalizerEffect(
    params: {
      '1b': 1.5,
      '2b': 1.8,
      '3b': 1.4,
      '9b': 0.8,
      '15b': 1.3,
      '16b': 1.5,
    },
  ),
  AcompressorEffect(ratio: 4, threshold: 0.125, attack: 12, release: 180),
  kMeterStage,
];

/// The desktop board's chain: a bass shelf, a compressor, the meter tap
/// and a touch less treble.
const List<AudioEffect> _boardChain = [
  BassEffect(gain: 4.5, frequency: 120, width: 0.71),
  AcompressorEffect(ratio: 4, threshold: 0.125, attack: 12, release: 180),
  kMeterStage,
  TrebleEffect(gain: -1.5, frequency: 8000),
];

/// The scene's length: an A-B loop as long replays the same stretch of
/// the song, so the meters on the last frame run into the first's.
const Duration _loop = Duration(milliseconds: 21400);

/// The Effects showcase (imgs/effects.gif), on the design board's page:
/// the sound is dragged while it plays. The bass shelf's node sweeps in
/// an arc over the live spectrum; the compressor's threshold comes down
/// and the level bends under it; the chain and its bypass are compared
/// at one loudness; a
/// stage is found by name and goes in with Enter. Undo takes it all back,
/// where the scene began.
///
/// Rendered by `tool/showcase/render.sh effects`; skipped otherwise.
void main() {
  setUpAll(loadStudioFonts);

  testWidgets('effects scene', (tester) async {
    late final Uint8List cover;
    await tester.runAsync(() async => cover = await paintCover(2));
    final scene = Scene(tester, outDir: showcaseOut);
    const a = Duration(minutes: 1, seconds: 40);
    final player = ShowcasePlayer.queue(
      showcaseAlbum('Static Bloom').files,
      covers: {2: cover},
      at: a,
    )..pcmBlocks = true;
    addTearDown(player.close);
    player.emit(
      (s) =>
          s.copyWith(audioEffects: _boardChain, abLoopA: a, abLoopB: a + _loop),
    );
    final rack = RackController(PlayerEffectsEngine(player));
    addTearDown(rack.dispose);
    final settings = await loadSettings();
    final normalizer = LoudnessNormalizer(player, settings)..restore();
    addTearDown(normalizer.dispose);
    final chains = MemoryChainLibrary(
      initial: {
        'Night listening': _boardChain,
        'Vinyl warmth': const [BassEffect(gain: 3)],
        'Podcast': const [AcompressorEffect(ratio: 3)],
      },
    );
    final signal = BoardSignal(
      ports: const RackPorts(
        input: 'FLAC 44.1k/16',
        inputDetail: '2 ch · float',
        output: '→ volume → PipeWire 48k',
        rate: 44100,
      ),
      target: -16,
      scan: LoudnessScan(
        state: LoudnessScanState.ready,
        integrated: -10.8,
        range: 6.9,
        truePeak: math.pow(10, -0.3 / 20).toDouble(),
      ),
      onResetIntegrated: () {},
    );

    await pumpShowcaseApp(
      tester,
      player,
      scene: scene,
      size: desktopShowcaseSize,
      section: Section.effects,
      rack: rack,
      page: (s) =>
          effectsPage(player, rack, normalizer, chains: chains, signal: signal),
    );
    drivePlayer(scene, player);
    rack.open(rack.chain.stages.first.id, only: true);
    await scene.settleImages();

    // A stage's tile in the rack column, by its title.
    Finder tile(String title) {
      final hits = find.text(title);
      var best = 0;
      for (var i = 1; i < hits.evaluate().length; i++) {
        if (tester.getCenter(hits.at(i)).dx <
            tester.getCenter(hits.at(best)).dx) {
          best = i;
        }
      }
      return hits.at(best);
    }

    // The EQ graph's plot, as BoardEqGraph lays it out.
    Offset eqAt(double hz, double db) {
      final r = scene.rectOf(find.bySemanticsLabel('Frequency response'));
      final left = r.left + 34, right = r.right - 32;
      final top = r.top + 10, bottom = r.bottom - 20;
      final t = math.log(hz / 20) / math.log(1000);
      return Offset(
        left + (right - left) * t,
        top + (bottom - top) * (0.5 - db / 24),
      );
    }

    // The compressor's transfer graph, as BoardCompGraph lays it out.
    Offset compAt(double inDb, double outDb) {
      final r = scene.rectOf(find.bySemanticsLabel('Transfer curve'));
      final left = r.left + 34, right = r.right - 12;
      final top = r.top + 12, bottom = r.bottom - 22;
      return Offset(
        left + (right - left) * (inDb + 60) / 60,
        bottom - (bottom - top) * (outDb + 60) / 60,
      );
    }

    final rest = eqAt(120, 4.5) + const Offset(-60, 60);
    scene.keyAlignment = const Alignment(0.4, -0.55);
    await scene.showPointer(rest);

    // The warm-up runs the meters in and stops where the loop starts over.
    // An edit taken back in it lights the redo arrow, as the scene's own
    // undo leaves it at the end.
    rack.setEnabled(rack.chain.stages.last.id, false);
    await scene.wait(1000);
    await tester.tap(find.byKey(const ValueKey('rack-undo')));
    await scene.wait(1500);
    while (player.playhead != a) {
      await scene.frame();
    }
    final frames = (_loop.inMicroseconds / scene.step.inMicroseconds).round();

    scene.record();
    await scene.wait(300);

    // The bass shelf's node, swept in an arc.
    await scene.moveTo(eqAt(120, 4.5), ms: 260);
    await scene.dragThrough([
      (eqAt(260, 10.5), 700),
      (eqAt(420, -7), 800),
      (eqAt(150, 8), 700),
    ]);
    await scene.wait(450);

    // The compressor: the threshold down, the level bends under it.
    // Low on its tile: at the top the wire offers to insert a stage.
    await scene.moveOnto(tile('Compressor'), nudge: const Offset(20, 14));
    await scene.click();
    await scene.wait(450);
    await scene.moveTo(compAt(-18, -30));
    await scene.drag(compAt(-30, -30), ms: 900);
    await scene.wait(300);

    // The chain and its bypass at one loudness: measured, then compared.
    final match = find.byKey(const ValueKey('rack-match'));
    await scene.moveOnto(match);
    await scene.click();
    await scene.wait(3900);
    await scene.moveOnto(find.byKey(const ValueKey('rack-bypass')));
    await scene.click();
    await scene.wait(900);
    await scene.click();
    await scene.wait(500);
    await scene.moveOnto(match);
    await scene.click();

    // A stage by its name, in with Enter.
    await scene.moveOnto(find.bySemanticsLabel('Add stage'));
    await scene.click();
    await scene.wait(150);
    await scene.moveOnto(
      find.widgetWithText(TextField, 'Search 87 stages'),
      alignment: const Alignment(-0.5, 0),
    );
    await scene.click();
    await scene.type('crossf', msPerChar: 75, steady: true);
    await scene.wait(450);
    final stages = rack.chain.stages.length;
    await scene.submit();
    expect(rack.chain.stages, hasLength(stages + 1));
    await scene.wait(800);

    // Undo takes it all back.
    await scene.moveOnto(find.byKey(const ValueKey('rack-undo')));
    for (var i = 0; i < 6 && !_same(rack.chain.effects); i++) {
      await scene.click();
      await scene.wait(180);
    }
    await scene.moveOnto(tile('Bass'), nudge: const Offset(20, 10));
    await scene.click();
    await scene.moveTo(rest);
    expect(scene.written, lessThan(frames));
    while (scene.written < frames) {
      await scene.frame();
    }
    expect(player.playhead, a, reason: 'the loop must close');
    expect(rack.chain.effects, _boardChain);

    await scene.finish();
    debugPrint('showcase effects: $frames frames at ${scene.fps} fps');
  });
}

bool _same(List<AudioEffect> effects) => listEquals(effects, _boardChain);
