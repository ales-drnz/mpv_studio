@Tags(['showcase'])
library;

import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/features/effects/board/effects_board.dart';
import 'package:mpv_studio/features/effects/effects_page.dart';
import 'package:mpv_studio/features/effects/rack_catalog.dart';
import 'package:mpv_studio/features/effects/rack_controller.dart';
import 'package:mpv_studio/features/effects/rack_environment.dart';
import 'package:mpv_studio/features/effects/saved_chains.dart';
import 'package:mpv_studio/features/effects/widgets/loudness_panel.dart';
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
      footer: ListenableBuilder(
        listenable: Listenable.merge([rack, normalizer]),
        builder: (context, _) => LoudnessPanel(
          meterOn: rack.meterOn,
          onMeterChanged: rack.setMeter,
          readings: player.stream.loudnessMeter,
          scan: normalizer.lastScan,
          normalizationOn: normalizer.enabled,
          appliedGainDb: normalizer.appliedGainDb,
          targetLufs: normalizer.targetLufs,
          bypassed: rack.bypass,
        ),
      ),
    ),
  );
}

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
const Duration _loop = Duration(milliseconds: 17500);

/// The Effects showcase (imgs/effects.gif), on the design board's page:
/// the stage browser finds a stage and closes; the bass shelf's node is
/// dragged on its live curve; the compressor's transfer curve shows the
/// level coming in, its threshold dragged down; the bypass goes on and
/// off; the toolbar's undo takes both edits back, the threshold on the
/// compressor, then the gain on the bass stage, where the scene began.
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
    player
      ..emit(
        (s) => s.copyWith(
          audioEffects: _boardChain,
          abLoopA: a,
          abLoopB: a + _loop,
        ),
      )
      ..stageTone[AudioFilter.bass] = (1.15, 0.8)
      ..stageTone[AudioFilter.acompressor] = (0.72, 0.95)
      ..stageTone[AudioFilter.treble] = (0.97, 0.92)
      ..stageTone[AudioFilter.ebur128] = (0.97, 0.92);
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

    const rest = Offset(880, 560);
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

    // The stage browser: a search, then Esc.
    await scene.moveOnto(find.bySemanticsLabel('Add stage'));
    await scene.click();
    await scene.wait(300);
    final query = find.widgetWithText(TextField, 'Search 87 stages');
    await scene.moveOnto(query, alignment: const Alignment(-0.5, 0));
    await scene.click();
    await scene.type('cross', msPerChar: 85);
    await scene.wait(700);
    await scene.press(LogicalKeyboardKey.escape, label: 'Esc');
    await scene.wait(300);

    // The bass shelf's node, dragged up and a little higher on its curve.
    await scene.moveTo(eqAt(120, 4.5) + const Offset(0, -18));
    await scene.moveTo(eqAt(120, 4.5), ms: 260);
    await scene.drag(eqAt(170, 7.5), ms: 900);
    await scene.wait(500);

    // The compressor: the input now on its curve; the threshold down.
    await scene.moveOnto(tile('Compressor'));
    await scene.click();
    await scene.wait(600);
    await scene.moveTo(compAt(-18, -30));
    await scene.drag(compAt(-26, -30), ms: 800);
    await scene.wait(500);

    // The bypass, on and off.
    await scene.moveOnto(find.byKey(const ValueKey('rack-bypass')));
    await scene.click();
    await scene.wait(800);
    await scene.click();
    await scene.wait(300);

    // Undo: the threshold goes back; on the bass stage, its gain too.
    final undo = find.byKey(const ValueKey('rack-undo'));
    await scene.moveOnto(undo);
    await scene.click();
    await scene.wait(600);
    await scene.moveOnto(tile('Bass'));
    await scene.click();
    await scene.wait(400);
    await scene.moveOnto(undo);
    await scene.click();
    await scene.wait(700);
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
