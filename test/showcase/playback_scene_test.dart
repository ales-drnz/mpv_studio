@Tags(['showcase'])
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_studio/features/effects/rack_catalog.dart';
import 'package:mpv_studio/features/now_playing/widgets/waveform/board_wave_painter.dart';

import '../../tool/showcase/showcase.dart';
import '../support/layout_harness.dart';
import 'showcase_app.dart';
import 'showcase_covers.dart';
import 'showcase_player.dart';
import 'showcase_samples.dart';

/// The Now Playing showcase (imgs/playback.gif), on the design board's
/// page: the waveform is the seek bar. A click on it seeks, a chapter
/// jumps from its lane, four clicks close up on the playhead, and an A-B
/// loop of three seconds is set around it, short enough to see the
/// playhead come round, while the stereo view is opened
/// under it. Then the loop goes and the wheel closes in on the playhead,
/// through the oscilloscope and down to the single samples; a pause holds
/// them still and the pointer reads one. The whole track is back, and a
/// seek runs the last frame into the first.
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
    player.samples = await ShowcaseSamples.render(tester);
    // The loudness meters read from this stage.
    player.emit((s) => s.copyWith(audioEffects: const [kMeterStage]));
    await pumpShowcaseApp(
      tester,
      player,
      scene: scene,
      size: desktopShowcaseSize,
    );
    drivePlayer(scene, player);
    // Beside the title, clear of the buttons and of the waveform.
    scene.keyAlignment = const Alignment(0.32, -0.94);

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
    await scene.wait(300);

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
    await scene.wait(500);

    // Close up on the playhead.
    await scene.moveOnto(find.byTooltip('Zoom in'));
    for (var i = 0; i < 4; i++) {
      await scene.click(settleMs: i == 0 ? 140 : 60);
      await scene.wait(200);
    }
    await scene.wait(250);

    // Loop A from the toolbar at the playhead, B from the waveform's
    // menu three seconds on: the playhead comes round.
    await scene.moveOnto(find.byTooltip('Loop from here'));
    await scene.click();
    final a = player.state.playback.abLoopA!;
    await scene.moveTo(waveAt(a + const Duration(seconds: 3), dy: -20));
    await scene.rightClick();
    await scene.wait(200);
    await scene.moveOnto(find.textContaining('Set loop B at'));
    await scene.click();
    final b = player.state.playback.abLoopB!;
    expect(b - a, greaterThan(const Duration(seconds: 2)));
    await scene.wait(500);
    // Meanwhile the picture of the stereo, and back.
    for (final view in ['Stereo', 'Spectrum']) {
      await scene.moveOnto(find.text(view));
      await scene.click();
      await scene.wait(view == 'Spectrum' ? 300 : 1700);
    }

    // L again clears the loop.
    await scene.press(LogicalKeyboardKey.keyL, label: 'L');
    await scene.wait(300);

    // Ctrl and the wheel, from here down to the samples.
    await scene.moveTo(Offset(wave.center.dx + 90, wave.center.dy + 40));
    await scene.hold(LogicalKeyboardKey.controlLeft, label: 'Ctrl', () async {
      await scene.scroll(const Offset(0, -2300), steps: 23, ms: 4200);
    });
    await scene.wait(1500);

    // Paused, they stand still: the pointer reads one, then another.
    await scene.press(LogicalKeyboardKey.space, label: 'Space');
    await scene.wait(500);
    await scene.moveTo(Offset(wave.center.dx + 210, wave.center.dy + 20));
    await scene.wait(700);
    await scene.moveTo(
      Offset(wave.center.dx + 318, wave.center.dy + 14),
      ms: 500,
    );
    await scene.wait(900);
    await scene.press(LogicalKeyboardKey.space, label: 'Space');
    await scene.wait(300);

    // The whole track again.
    await scene.moveOnto(find.byTooltip('The whole track'));
    await scene.click();
    await scene.wait(1200);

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
