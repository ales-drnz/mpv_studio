@Tags(['showcase'])
library;

import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/features/queue/queue_page.dart';
import 'package:mpv_studio/ui/glyphs.dart';

import 'package:mpv_studio/features/stream/media_server.dart';
import 'package:mpv_studio/shell/sections.dart';
import 'package:mpv_studio/studio/playback_issues.dart';

import '../../tool/showcase/showcase.dart';
import '../support/layout_harness.dart';
import 'showcase_app.dart';
import 'showcase_covers.dart';
import 'showcase_library.dart';
import 'showcase_player.dart';
import 'showcase_servers.dart';

/// Puts [covers] (PNG bytes by URL) in the image cache as the queue's
/// rows ask for them, a network image resized to their 40 pixels, so
/// they draw from the first frame and nothing reaches the network.
Future<void> _cacheThumbs(
  WidgetTester tester,
  Map<String, Uint8List> covers,
) async {
  for (final MapEntry(key: url, value: bytes) in covers.entries) {
    late final ui.Image image;
    await tester.runAsync(() async {
      final codec = await ui.instantiateImageCodec(bytes, targetWidth: 40);
      image = (await codec.getNextFrame()).image;
      codec.dispose();
    });
    final provider = ResizeImage(NetworkImage(url), width: 40);
    final key = await provider.obtainKey(ImageConfiguration.empty);
    PaintingBinding.instance.imageCache.putIfAbsent(
      key,
      () => OneFrameImageStreamCompleter(
        SynchronousFuture(ImageInfo(image: image)),
      ),
    );
  }
}

/// The phone Queue showcase (imgs/mobile-queue.gif), a queue of albums
/// from Jellyfin and Plex with their covers: the list flicks by
/// behind the mini-player and back; a long press opens a track's actions;
/// a swipe removes a track and Undo brings it back; a track held by its
/// handle moves up a place and back; a tap starts the
/// playing track over, which is where the scene began.
///
/// Rendered by `tool/showcase/render.sh mobile_queue`; skipped otherwise.
void main() {
  setUpAll(loadStudioFonts);

  testWidgets('mobile queue scene', (tester) async {
    final covers = <int, Uint8List>{};
    await tester.runAsync(() async {
      for (final c in [0, 5, 2]) {
        covers[c] = await paintCover(c);
      }
    });
    final scene = Scene(tester, outDir: showcaseOut, touch: true);
    // Two albums from Jellyfin and one from Plex, with their covers.
    final from = [
      (showcaseAlbum('Night Ferry'), ServerKind.jellyfin),
      (showcaseAlbum('Glass Orchard'), ServerKind.jellyfin),
      (showcaseAlbum('Static Bloom'), ServerKind.plex),
    ];
    for (final kind in [ServerKind.jellyfin, ServerKind.plex]) {
      await _cacheThumbs(
        tester,
        await paintServerCovers(tester, kind, [
          for (final (a, k) in from)
            if (k == kind) a,
        ]),
      );
    }
    final queue = [
      for (final (a, kind) in from)
        for (final t in a.files)
          (
            t.streamedFrom(
              'https://${kind.name}.example.test/Audio/'
              '${a.title.toLowerCase().replaceAll(' ', '-')}-${t.number}'
              '/stream',
            ),
            kind,
            ShowcaseServer.artUrl(kind, a),
          ),
    ];
    final player = ShowcasePlayer.queue(
      [for (final (t, _, _) in queue) t],
      covers: covers,
      index: 1,
    );
    addTearDown(player.close);
    // The entries as the Library queues them: their server and cover.
    player.emit(
      (s) => s.copyWith(
        playlist: Playlist([
          for (final (t, kind, art) in queue)
            Media(
              t.media.uri,
              extras: {...?t.media.extras, 'server': kind.name, 'art': art},
            ),
        ], index: 1),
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

    Finder row(String title) => find.descendant(
      of: find.byType(ReorderableListView),
      matching: find.text(title),
    );

    // The warm-up starts the playing track as the scene's end does.
    await scene.wait(300);
    await scene.tapOn(row('Paper Lanterns'));
    await scene.wait(900);
    await scene.settleImages();

    scene.record();
    final first = player.playhead + scene.step;
    await scene.wait(500);

    // A flick down the list, behind the mini-player, and back up.
    final list = tester.getRect(find.byType(ReorderableListView));
    await scene.swipe(
      list.center + const Offset(40, 160),
      list.center + const Offset(40, -120),
      ms: 220,
    );
    await scene.wait(1300);
    await scene.swipe(
      list.center + const Offset(40, -160),
      list.center + const Offset(40, 160),
      ms: 220,
    );
    await scene.wait(1300);

    // A long press opens a track's actions; the scrim closes them.
    await scene.longPress(tester.getCenter(row('Salt and Cedar')));
    await scene.wait(1200);
    await scene.tap(const Offset(206, 120));
    await scene.wait(600);

    // A swipe removes a track; Undo brings it back.
    final lowtide = tester.getCenter(row('Lowtide'));
    await scene.swipe(
      lowtide + const Offset(80, 0),
      lowtide - const Offset(260, 0),
      ms: 260,
    );
    await scene.wait(900);
    await scene.tapOn(find.text('Undo'));
    await scene.wait(900);

    // Held by its handle, Sundial moves up past Northbound, then back.
    Offset handle(String title) => Offset(
      tester
          .getCenter(
            find
                .byWidgetPredicate(
                  (w) => w is GlyphIcon && w.glyph == Glyphs.drag,
                )
                .first,
          )
          .dx,
      tester.getCenter(row(title)).dy,
    );
    final sundial = handle('Sundial');
    final northbound = handle('Northbound');
    await scene.longPress(
      sundial,
      holdMs: 550,
      then: northbound - const Offset(0, 12),
      ms: 500,
    );
    await scene.wait(700);
    await scene.longPress(
      northbound,
      holdMs: 550,
      then: sundial + const Offset(0, 12),
      ms: 500,
    );
    await scene.wait(600);

    // A tap starts the playing track over.
    await scene.tapOn(row('Paper Lanterns'));
    await playUntilLoop(scene, player, first);

    final frames = scene.written;
    await scene.finish();
    debugPrint('showcase mobile queue: $frames frames at ${scene.fps} fps');
  });
}
