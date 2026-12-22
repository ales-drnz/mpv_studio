@Tags(['showcase'])
library;

import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/features/effects/rack_catalog.dart';
import 'package:mpv_studio/features/effects/rack_controller.dart';
import 'package:mpv_studio/features/effects/board/board_graph.dart';
import 'package:mpv_studio/features/effects/board/effects_board.dart';
import 'package:mpv_studio/shell/sections.dart';
import 'package:mpv_studio/studio/loudness_normalizer.dart';

import '../../tool/showcase/showcase.dart';
import '../settings/studio_fakes.dart';
import '../support/layout_harness.dart';
import 'effects_scene_test.dart' show effectsPage;
import 'showcase_app.dart';
import 'showcase_covers.dart';
import 'showcase_library.dart';
import 'showcase_player.dart';
import 'showcase_track.dart';

/// The phone board's chain: a bass shelf, a compressor, a crossfeed
/// switched off, the meter tap and a touch less treble.
const List<AudioEffect> _chain = [
  BassEffect(gain: 4.5, frequency: 120, width: 0.71),
  AcompressorEffect(ratio: 4, threshold: 0.125, attack: 12, release: 180),
  CrossfeedEffect(enabled: false, strength: 0.2),
  kMeterStage,
  TrebleEffect(gain: -1.5, frequency: 8000),
];

/// The scene's length, and of the A-B loop under it.
const Duration _loop = Duration(milliseconds: 14500);

/// The phone Effects showcase (imgs/mobile-effects.gif), on the design
/// board's page: the rack column with its live meters; the LUFS chip
/// opens the meter bridge and closes it; the bass shelf's page, where a
/// tap moves its node on the live curve, and a swipe to the compressor's
/// page with its transfer curve; back on the chain the inline stage
/// browser searches "sub" and closes; the crossfeed is switched on, and
/// the toolbar's undo takes both edits back.
///
/// Under the hood an A-B loop as long as the scene replays the same
/// stretch of the track, so the last frame runs into the first.
///
/// Rendered by `tool/showcase/render.sh mobile_effects`; skipped
/// otherwise.
void main() {
  setUpAll(loadStudioFonts);

  testWidgets('mobile effects scene', (tester) async {
    late final Uint8List cover;
    await tester.runAsync(() async => cover = await paintCover(9));
    final scene = Scene(tester, outDir: showcaseOut, touch: true);
    const a = Duration(minutes: 1, seconds: 2);
    final player = ShowcasePlayer.queue(
      showcaseAlbum('Casa Azul').files,
      covers: {9: cover},
      // The warm-up plays the loop's last stretch, as the scene's end
      // does, so the meters on the first frame match the last's.
      at: a + _loop - const Duration(milliseconds: 1500),
    )..pcmBlocks = true;
    addTearDown(player.close);
    player
      ..emit(
        (s) => s.copyWith(abLoopA: a, abLoopB: a + _loop, audioEffects: _chain),
      )
      ..stageTone[AudioFilter.bass] = (1.15, 0.8)
      ..stageTone[AudioFilter.acompressor] = (0.72, 0.95)
      ..stageTone[AudioFilter.treble] = (0.97, 0.92)
      ..stageTone[AudioFilter.ebur128] = (0.97, 0.92);
    final rack = RackController(PlayerEffectsEngine(player));
    addTearDown(rack.dispose);
    final normalizer = LoudnessNormalizer(player, await loadSettings())
      ..restore();
    addTearDown(normalizer.dispose);

    await pumpShowcaseApp(
      tester,
      player,
      scene: scene,
      size: phoneShowcaseSize,
      section: Section.effects,
      rack: rack,
      page: (s) => effectsPage(
        player,
        rack,
        normalizer,
        signal: BoardSignal(
          ports: rackPortsOf(player.state),
          scan: ShowcaseSong.loudness,
        ),
      ),
    );
    drivePlayer(scene, player);
    await scene.settleImages();

    // Starts where the loop does.
    while (player.playhead != a) {
      await scene.frame();
    }
    final frames = (_loop.inMicroseconds / scene.step.inMicroseconds).round();
    scene.record();
    await scene.wait(500);

    // The meter bridge under the toolbar, from the LUFS chip.
    await scene.tapOn(find.bySemanticsLabel('Loudness meters'));
    await scene.wait(1500);
    await scene.tapOn(find.bySemanticsLabel('Loudness meters'));
    await scene.wait(500);

    // The bass shelf's page: a tap moves its node on the live curve.
    await scene.tapOn(find.text('Bass').first);
    await scene.wait(900);
    final graph = tester.getRect(find.byType(BoardEqGraph).first);
    Offset node(double hz, double db) {
      final left = graph.left + 34, right = graph.right - 32;
      final top = graph.top + 10, bottom = graph.bottom - 20;
      final t = math.log(hz / 20) / math.log(1000);
      return Offset(
        left + (right - left) * t,
        top + (bottom - top) * (0.5 - db / 24),
      );
    }

    // A tap puts the node there; a held finger would scroll the page.
    await scene.tap(node(80, 8.5));
    await scene.wait(1000);

    // A swipe to the next stage, the compressor, and back to the chain.
    final pages = tester.getRect(find.byType(PageView).first);
    final y = pages.top + pages.height * 0.62;
    await scene.swipe(Offset(330, y), Offset(70, y), ms: 260);
    await scene.wait(1300);
    await scene.tapOn(find.byTooltip('Back to the chain'));
    await scene.wait(600);

    // The inline stage browser, searching.
    await scene.tapOn(find.text('Add stage…'));
    await scene.wait(600);
    await scene.tapOn(find.textContaining('Search 87'));
    await scene.wait(200);
    await scene.type('sub');
    await scene.wait(1300);
    await scene.tapOn(find.byTooltip('Clear'));
    await scene.wait(300);
    await scene.tapOn(find.byTooltip('Close the browser'));
    await scene.wait(600);

    // The crossfeed switched on in the rack; the toolbar's undo takes
    // both edits back, the crossfeed, then the bass shelf.
    await scene.tapOn(find.byTooltip('Switch Crossfeed on'));
    await scene.wait(1000);
    final undo = find.byWidgetPredicate(
      (w) => w is Tooltip && (w.message?.startsWith('Undo') ?? false),
    );
    await scene.tapOn(undo);
    await scene.wait(700);
    await scene.tapOn(undo);
    await scene.wait(500);

    debugPrint('frames so far ${scene.written} of $frames');
    expect(scene.written, lessThan(frames));
    while (scene.written < frames) {
      await scene.frame();
    }
    expect(player.playhead, a, reason: 'the loop must close');
    await scene.finish();
    debugPrint('showcase mobile effects: $frames frames at ${scene.fps} fps');
  });
}
