@Tags(['showcase'])
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_studio/features/now_playing/widgets/waveform/waveform_board_painter.dart';

import '../../tool/showcase/showcase.dart';
import '../support/layout_harness.dart';
import 'showcase_app.dart';
import 'showcase_covers.dart';
import 'showcase_player.dart';

/// The Now Playing showcase (imgs/playback.gif), on the design board's
/// page with the side panel open: the song plays with its waveform,
/// spectrum, PPM and loudness; the pointer seeks on the waveform, jumps
/// to a chapter from the lane, zooms in, sets an A-B loop (A from the
/// toolbar, B with the L key), looks at the side panel's Info, then
/// clears the loop, fits the whole track and seeks so the last frame
/// runs into the first.
///
/// Rendered by `tool/showcase/render.sh playback`; skipped otherwise.
void main() {
  setUpAll(loadStudioFonts);

  testWidgets('playback scene', (tester) async {
    late final Uint8List cover;
    await tester.runAsync(() async => cover = await paintShowcaseCover());
    final scene = Scene(tester, outDir: showcaseOut);
    final step = scene.step;
    // The warm-up runs the meters in, so the first frame looks like the
    // middle of a song and the last one can match it.
    const warmUp = Duration(milliseconds: 1500);
    final start = onGrid(const Duration(minutes: 1, seconds: 52), step);
    final grid = showcaseUpdateInterval() ?? step;
    final player = ShowcasePlayer.playing(at: start - warmUp, cover: cover)
      ..pcmBlocks = true;
    addTearDown(player.close);
    await pumpShowcaseApp(
      tester,
      player,
      scene: scene,
      size: desktopShowcaseSize,
      dock: true,
    );
    drivePlayer(scene, player);

    // Places on the waveform's bars, from their painter's view.
    final bars = find.byWidgetPredicate(
      (w) => w is CustomPaint && w.painter is BoardWavePainter,
    );
    final wave = scene.rectOf(bars);
    BoardWavePainter painter() =>
        tester.widget<CustomPaint>(bars).painter! as BoardWavePainter;
    Offset waveAt(Duration t, {double dy = 0}) => Offset(
      wave.left + painter().view.xOf(t, wave.width),
      wave.center.dy + dy,
    );

    // Home: over the spectrum's title, where nothing reacts.
    final rest = Offset(wave.left + wave.width * 0.42, wave.bottom + 60);
    await scene.showPointer(rest);
    await scene.wait(warmUp.inMilliseconds);

    scene.record();
    final first = player.playhead + step;
    await scene.wait(500);

    // Hover the waveform (the cursor's time shows), click to seek.
    await scene.moveTo(
      waveAt(const Duration(minutes: 2, seconds: 52), dy: -30),
    );
    await scene.moveTo(
      waveAt(const Duration(minutes: 2, seconds: 46), dy: -24),
      ms: 300,
    );
    await scene.click();
    await scene.wait(500);

    // A chapter from the lane.
    await scene.moveOnto(find.textContaining('Final chorus'));
    await scene.click();
    await scene.wait(600);

    // Zoom in twice around the playhead.
    await scene.moveOnto(find.byTooltip('Zoom in'));
    await scene.click();
    await scene.wait(260);
    await scene.click();
    await scene.wait(500);

    // Loop A from the toolbar at the playhead, then B from the
    // waveform's menu well after it: a loop wide enough to see, the
    // playback running inside it.
    await scene.moveOnto(find.byTooltip('Loop from here'));
    await scene.click();
    await scene.wait(500);
    final a = player.state.playback.abLoopA!;
    await scene.moveTo(waveAt(a + const Duration(seconds: 14), dy: -20));
    await scene.rightClick();
    await scene.wait(450);
    await scene.moveOnto(find.textContaining('Set loop B at'));
    await scene.click();
    await scene.wait(1400);

    // The side panel's Info, then back to Up next.
    await scene.moveOnto(find.text('Info'));
    await scene.click();
    await scene.wait(1400);
    await scene.moveOnto(find.text('Up next'));
    await scene.click();
    await scene.wait(300);

    // L again clears the loop; the whole track again.
    await scene.press(LogicalKeyboardKey.keyL, label: 'L');
    await scene.wait(200);
    await scene.moveOnto(find.byTooltip('The whole track'));
    await scene.click();
    await scene.wait(400);

    // Seek so that, once the pointer is home, the playhead reaches the
    // first frame's position on the frame after the last one.
    const home = 560;
    const settle = 300;
    final lead = step * (scene.framesFor(home) + scene.framesFor(settle) + 1);
    final target = onGrid(first - lead - grid ~/ 2, grid);
    await scene.moveTo(waveAt(target, dy: -10));
    await scene.click();
    await scene.moveTo(rest, ms: home);
    await playUntilLoop(scene, player, first);

    final frames = scene.written;
    await scene.finish();
    debugPrint('showcase playback: $frames frames at ${scene.fps} fps');
  });
}
