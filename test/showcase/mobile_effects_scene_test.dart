@Tags(['showcase'])
library;

import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/features/effects/board/board_eq_graph.dart';
import 'package:mpv_studio/features/effects/board/effects_board.dart';
import 'package:mpv_studio/features/effects/rack_catalog.dart';
import 'package:mpv_studio/features/effects/rack_controller.dart';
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
const Duration _loop = Duration(milliseconds: 9500);

/// The phone Effects showcase (imgs/mobile-effects.gif), on the design
/// board's page: the sound shaped with a thumb. On the bass shelf's page
/// two taps put its node where they land, the live spectrum following;
/// a swipe turns to the compressor and its transfer curve; back on the
/// chain the crossfeed goes on. The toolbar's undo takes it all back and
/// the bass shelf opens again, where the scene began.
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
      at: a + _loop - const Duration(milliseconds: 3000),
    )..pcmBlocks = true;
    addTearDown(player.close);
    player.emit(
      (s) => s.copyWith(abLoopA: a, abLoopB: a + _loop, audioEffects: _chain),
    );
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

    final undo = find.byWidgetPredicate(
      (w) => w is Tooltip && (w.message?.startsWith('Undo') ?? false),
    );

    // An edit taken back lights the redo arrow, as the scene leaves it;
    // then the bass shelf's page, where the loop starts.
    rack.setEnabled(rack.chain.stages.last.id, false);
    await scene.wait(1000);
    await scene.tapOn(undo);
    await scene.wait(300);
    await scene.tapOn(find.text('Bass').first);
    while (player.playhead != a) {
      await scene.frame();
    }
    final frames = (_loop.inMicroseconds / scene.step.inMicroseconds).round();
    scene.record();
    await scene.wait(400);

    // A tap puts the bass shelf's node where it lands; a held finger
    // would scroll the page.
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

    await scene.tap(node(260, 9.5));
    await scene.wait(1100);
    await scene.tap(node(420, -7));
    await scene.wait(1100);

    // A swipe to the next stage, the compressor, and back to the chain.
    final pages = tester.getRect(find.byType(PageView).first);
    final y = pages.top + pages.height * 0.62;
    await scene.swipe(Offset(330, y), Offset(70, y), ms: 260);
    await scene.wait(1300);
    await scene.tapOn(find.byTooltip('Back to the chain'));
    await scene.wait(600);

    // The crossfeed on; the toolbar's undo takes every edit back.
    await scene.tapOn(find.byTooltip('Switch Crossfeed on'));
    await scene.wait(1000);
    for (var i = 0; i < 6 && !listEquals(rack.chain.effects, _chain); i++) {
      await scene.tapOn(undo);
      await scene.wait(350);
    }
    expect(rack.chain.effects, _chain);
    await scene.wait(200);
    await scene.tapOn(find.text('Bass').first);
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
