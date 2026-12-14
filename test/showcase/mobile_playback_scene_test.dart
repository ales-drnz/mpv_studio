@Tags(['showcase'])
library;

import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_studio/features/now_playing/phone/phone_now_playing.dart';
import 'package:mpv_studio/features/queue/queue_page.dart';
import 'package:mpv_studio/shell/mini_player.dart';
import 'package:mpv_studio/shell/sections.dart';
import 'package:mpv_studio/studio/playback_issues.dart';

import '../../tool/showcase/showcase.dart';
import '../support/layout_harness.dart';
import 'showcase_app.dart';
import 'showcase_covers.dart';
import 'showcase_library.dart';
import 'showcase_player.dart';

/// The phone Now Playing showcase (imgs/mobile-playback.gif): from the
/// Queue a tap on the mini player opens the full-screen page, with its
/// cookie cover and wavy seek line; a finger scrubs the line ahead; a
/// pause lays the wave down and morphs the button, play again; the
/// speed panel opens under the modes, a preset and the speed track speed
/// the song up and it goes back to normal; the track info page comes up
/// from the menu and goes back; a tap on the line seeks so the last frame
/// runs into the first, and the arrow closes the page to the Queue.
///
/// Rendered by `tool/showcase/render.sh mobile_playback`; skipped
/// otherwise.
void main() {
  setUpAll(loadStudioFonts);

  testWidgets('mobile playback scene', (tester) async {
    final covers = <int, Uint8List>{};
    await tester.runAsync(() async {
      for (final c in [0, 5]) {
        covers[c] = await paintCover(c);
      }
    });
    final scene = Scene(tester, outDir: showcaseOut, touch: true);
    final step = scene.step;
    final grid = showcaseUpdateInterval() ?? step;
    final album = [
      ...showcaseAlbum('Night Ferry').files,
      ...showcaseAlbum('Glass Orchard').files,
    ];
    final start = onGrid(const Duration(seconds: 41), grid);
    final player = ShowcasePlayer.queue(
      album,
      covers: covers,
      index: 2,
      at: start,
    );
    addTearDown(player.close);
    final details = player.details();
    addTearDown(details.dispose);

    await pumpShowcaseApp(
      tester,
      player,
      scene: scene,
      size: phoneShowcaseSize,
      section: Section.queue,
      page: (s) =>
          QueueView(player: player, guard: unguarded, details: details),
    );
    drivePlayer(scene, player);
    await scene.wait(600);
    await scene.settleImages();

    scene.record();
    final first = player.playhead + step;
    await scene.wait(700);

    // The mini player opens Now Playing.
    final mini = tester.getRect(find.byType(MiniPlayer));
    await scene.tap(Offset(mini.left + mini.width * 0.42, mini.center.dy));
    await scene.wait(500);
    await scene.settleImages();
    await scene.wait(700);

    // The wavy seek line: a finger scrubs it ahead.
    final seek = find.byType(WavySeek);
    Rect line() {
      final r = tester.getRect(seek);
      return Rect.fromLTWH(r.left, r.top, r.width, 24);
    }

    Offset lineAt(Duration t) {
      final total = player.state.playback.duration;
      final r = line();
      return Offset(
        r.left + r.width * t.inMicroseconds / total.inMicroseconds,
        r.center.dy,
      );
    }

    final from = lineAt(player.playhead);
    await scene.fingerDrag(
      from,
      lineAt(player.playhead + const Duration(seconds: 70)),
      ms: 700,
    );
    await scene.wait(700);

    // Pause: the button morphs and the wave lies down; play again.
    await scene.tapOn(find.bySemanticsLabel('Pause').first);
    await scene.wait(1100);
    await scene.tapOn(find.bySemanticsLabel('Play').first);
    await scene.wait(700);

    // The speed panel opens under the modes: a preset, the pitch, then
    // back to normal.
    await scene.tapOn(find.bySemanticsLabel('Speed and pitch'));
    await scene.wait(900);
    await scene.tapOn(find.bySemanticsLabel('1.25x'));
    await scene.wait(700);
    // The speed track runs on a log scale from 0.25× to 4×.
    final speed = tester.getRect(
      find.byWidgetPredicate((w) => w is PhoneTrack && w.label == 'Speed'),
    );
    Offset speedAt(double rate) => Offset(
      speed.left + speed.width * math.log(rate / 0.25) / math.log(16),
      speed.center.dy,
    );
    await scene.fingerDrag(speedAt(1.25), speedAt(1.6), ms: 600);
    await scene.wait(900);
    await scene.tapOn(find.bySemanticsLabel('1.0x'));
    await scene.wait(500);
    await scene.tapOn(find.bySemanticsLabel('Speed and pitch'));
    await scene.wait(700);

    // The track info, from the menu.
    await scene.tapOn(find.byTooltip('More actions').first);
    await scene.wait(600);
    await scene.tapOn(find.text('Track info').last);
    await scene.wait(1600);
    await scene.tapOn(find.byTooltip('Back').last);
    await scene.wait(600);

    // A tap on the line seeks so that, after the page closes, the
    // playhead reaches the first frame's position on the frame after the
    // last one.
    const tail = 500 + 120 + 900;
    final lead = step * (scene.framesFor(tail) + 2);
    final target = onGrid(first - lead, grid);
    await scene.tap(lineAt(target));
    await scene.wait(500);
    await scene.tapOn(find.byTooltip('Close Now Playing'));
    await playUntilLoop(scene, player, first);

    final frames = scene.written;
    await scene.finish();
    debugPrint('showcase mobile playback: $frames frames at ${scene.fps} fps');
  });
}
