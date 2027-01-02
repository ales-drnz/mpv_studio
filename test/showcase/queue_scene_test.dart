@Tags(['showcase'])
library;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/features/queue/queue_page.dart';
import 'package:mpv_studio/features/stream/media_server.dart';
import 'package:mpv_studio/shell/sections.dart';
import 'package:mpv_studio/studio/playback_issues.dart';
import 'package:mpv_studio/ui/glyphs.dart';

import '../../tool/showcase/showcase.dart';
import '../support/layout_harness.dart';
import 'showcase_app.dart';
import 'showcase_covers.dart';
import 'showcase_library.dart';
import 'showcase_player.dart';
import 'showcase_servers.dart';

/// The Queue showcase (imgs/queue.gif), on the design board's dense
/// table: a long queue reshaped in seconds. A track is dragged up past
/// three others; a click and a Shift click pick a whole album, and the
/// floating toolbar brings it under the playing track; Ctrl+Z puts it
/// back, and the track is dragged back too. A double click starts the
/// playing track over, which brings the scene back to its first frame.
///
/// Rendered by `tool/showcase/render.sh queue`; skipped otherwise.
void main() {
  setUpAll(loadStudioFonts);

  testWidgets('queue scene', (tester) async {
    final shelf = [
      'Night Ferry',
      'Glass Orchard',
      'Static Bloom',
      'Fjord Sessions',
      'Quiet Machines',
    ].map(showcaseAlbum).toList();
    final covers = <int, Uint8List>{};
    await tester.runAsync(() async {
      for (final a in shelf) {
        covers[a.cover] = await paintCover(a.cover);
      }
    });
    final scene = Scene(tester, outDir: showcaseOut);
    await cacheThumbs(
      tester,
      await paintServerCovers(tester, ServerKind.jellyfin, shelf),
    );
    // Most of it FLAC, a few other formats, as a real queue has.
    const formats = {'Static Bloom': 'mp3', 'Quiet Machines': 'opus'};
    final queue = [
      for (final a in shelf)
        for (final t in a.files)
          switch (formats[a.title]) {
            final ext? => t.streamedFrom(
              'file://${t.path.replaceFirst(RegExp(r'\.flac$'), '.$ext')}',
            ),
            null => t,
          },
    ];
    final player = ShowcasePlayer.queue(queue, covers: covers, index: 2);
    addTearDown(player.close);
    // Every row with its cover, as the Library queues them.
    player.emit(
      (s) => s.copyWith(
        playlist: Playlist([
          for (final t in queue)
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
      size: desktopShowcaseSize,
      section: Section.queue,
      page: (s) =>
          QueueView(player: player, guard: unguarded, details: details),
    );
    drivePlayer(scene, player);
    scene.keyAlignment = Alignment.topCenter;

    // A row of the queue table (the title also shows in the mini-player).
    Finder row(String title) => find.descendant(
      of: find.byType(ReorderableListView),
      matching: find.text(title).first,
    );

    // Holds [key] down, its cap showing, while [body] runs.
    Future<void> holding(
      LogicalKeyboardKey key,
      LogicalKeyboardKey twin,
      String label,
      Future<void> Function() body,
    ) async {
      await tester.sendKeyDownEvent(key);
      await scene.press(twin, label: label, holdMs: 900);
      await body();
      await tester.sendKeyUpEvent(key);
    }

    // The warm-up ends the way the scene does: a double click starts the
    // playing track over, then the pointer goes home.
    // Home: the toolbar's empty middle, where nothing reacts.
    const rest = Offset(800, 40);
    await scene.showPointer(rest);
    await scene.settleImages();
    await scene.moveOnto(row('Harbour Lights'));
    await scene.doubleClick();
    await scene.moveTo(rest, ms: 600);
    await scene.wait(900);
    await scene.settleImages();

    scene.record();
    final first = player.playhead + scene.step;
    await scene.wait(400);

    // A track by its handle, up past three others.
    List<String> titles() => [
      for (final m in player.state.playback.playlist.items)
        m.extras!['title']! as String,
    ];
    final order = titles();
    Offset handle(String title) => Offset(
      tester
          .getCenter(
            find
                .descendant(
                  of: find.byType(ReorderableListView),
                  matching: find.byWidgetPredicate(
                    (w) => w is GlyphIcon && w.glyph == Glyphs.drag,
                  ),
                )
                .first,
          )
          .dx,
      tester.getCenter(row(title)).dy,
    );
    final low = handle('Glasshouse');
    final high = handle('Sundial');
    await scene.moveTo(low);
    await scene.wait(120);
    await scene.drag(high - const Offset(0, 14), ms: 750);
    await scene.wait(650);
    expect(titles().indexOf('Glasshouse'), order.indexOf('Sundial'));

    // A click and a Shift click: an album picked.
    await scene.moveOnto(
      row('Satellite Hymn'),
      alignment: const Alignment(-0.4, 0),
    );
    await scene.click();
    await scene.wait(150);
    await scene.moveOnto(
      row('Neon Psalm'),
      alignment: const Alignment(-0.4, 0),
    );
    await holding(
      LogicalKeyboardKey.shiftLeft,
      LogicalKeyboardKey.shiftRight,
      'Shift',
      scene.click,
    );
    await scene.wait(450);

    // The toolbar brings it under the playing track; Ctrl+Z puts it back.
    await scene.moveOnto(find.text('Play next').last);
    await scene.click();
    await scene.wait(1500);
    expect(titles().indexOf('Satellite Hymn'), 3);
    await holding(
      LogicalKeyboardKey.controlLeft,
      LogicalKeyboardKey.keyZ,
      'Ctrl Z',
      () async {},
    );
    await scene.wait(900);

    // The dragged track back in its place.
    await scene.moveTo(high);
    await scene.wait(120);
    await scene.drag(low + const Offset(0, 14), ms: 600);
    await scene.wait(300);
    expect(titles(), order);

    // A double click starts the playing track over.
    await scene.moveOnto(row('Harbour Lights'));
    await scene.doubleClick();
    await scene.moveTo(rest, ms: 600);
    await playUntilLoop(scene, player, first);

    final frames = scene.written;
    await scene.finish();
    debugPrint('showcase queue: $frames frames at ${scene.fps} fps');
  });
}
