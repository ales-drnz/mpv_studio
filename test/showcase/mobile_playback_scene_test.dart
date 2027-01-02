@Tags(['showcase'])
library;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart' show Media, Playlist;
import 'package:mpv_studio/features/now_playing/phone/phone_now_playing.dart';
import 'package:mpv_studio/features/queue/queue_page.dart';
import 'package:mpv_studio/features/stream/media_server.dart';
import 'package:mpv_studio/shell/mini_player.dart';
import 'package:mpv_studio/shell/sections.dart';
import 'package:mpv_studio/studio/playback_issues.dart';

import '../../tool/showcase/showcase.dart';
import '../support/layout_harness.dart';
import 'showcase_app.dart';
import 'showcase_covers.dart';
import 'showcase_library.dart';
import 'showcase_player.dart';
import 'showcase_samples.dart';
import 'showcase_servers.dart';

/// The phone Now Playing showcase (imgs/mobile-playback.gif): from the
/// Queue a finger draws the mini player up into the full-screen page,
/// with its cookie cover and wavy seek line; the line is scrubbed ahead;
/// a pause lays the wave down and morphs the button, play again; the
/// waveform closes up on the playhead, goes down to its samples and shows
/// the whole track again;
/// a tap on the line seeks so the last frame runs into the first, and
/// the arrow closes the page to the Queue.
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
    player.samples = await ShowcaseSamples.render(tester);
    // Every row with its cover, as the Library queues them.
    final shelf = [
      showcaseAlbum('Night Ferry'),
      showcaseAlbum('Glass Orchard'),
    ];
    await cacheThumbs(
      tester,
      await paintServerCovers(tester, ServerKind.jellyfin, shelf),
    );
    player.emit(
      (s) => s.copyWith(
        playlist: Playlist([
          for (final t in album)
            Media(
              t.media.uri,
              extras: {
                ...?t.media.extras,
                'art': ShowcaseServer.artUrl(
                  ServerKind.jellyfin,
                  showcaseAlbum(t.album),
                ),
              },
            ),
        ], index: 2),
      ),
    );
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
    await scene.wait(300);

    // A finger draws the mini player up into Now Playing.
    final mini = tester.getRect(find.byType(MiniPlayer));
    final grip = Offset(mini.left + mini.width * 0.42, mini.center.dy);
    await scene.fingerDrag(grip, grip - const Offset(0, 430), ms: 650);
    await scene.wait(500);
    await scene.settleImages();
    await scene.wait(400);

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

    // The waveform closes up on the playhead, then the whole track.
    for (var i = 0; i < 4; i++) {
      await scene.tapOn(find.byTooltip('Zoom in'));
      await scene.wait(260);
    }
    await scene.wait(900);
    await scene.tapOn(find.byTooltip('To the samples'));
    await scene.wait(2400);
    await scene.tapOn(find.byTooltip('The whole track'));
    await scene.wait(1400);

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
