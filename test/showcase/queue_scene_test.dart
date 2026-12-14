@Tags(['showcase'])
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_studio/features/queue/queue_page.dart';
import 'package:mpv_studio/shell/sections.dart';
import 'package:mpv_studio/studio/playback_issues.dart';

import '../../tool/showcase/showcase.dart';
import '../support/layout_harness.dart';
import 'showcase_app.dart';
import 'showcase_covers.dart';
import 'showcase_library.dart';
import 'showcase_player.dart';

/// The Queue showcase (imgs/queue.gif), on the design board's dense
/// table: an album plays among four others. Ctrl+F finds the tracks of
/// one artist and Esc lets the whole queue back; a click, a Shift click
/// and a Ctrl click pick five tracks, and the floating toolbar moves them
/// after the playing one; the status bar says so, with its Undo, which
/// puts them back. A double click starts the playing track over, which
/// brings the scene back to its first frame.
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
      matching: find.text(title),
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

    // Find in queue: Ctrl+F, an artist, then Esc.
    await holding(
      LogicalKeyboardKey.controlLeft,
      LogicalKeyboardKey.keyF,
      'Ctrl F',
      () async {},
    );
    await scene.wait(250);
    await scene.type('okafor', msPerChar: 85);
    await scene.wait(900);
    await scene.press(LogicalKeyboardKey.escape, label: 'Esc');
    await scene.wait(450);

    // A click, a Shift click, a Ctrl click: five tracks picked.
    await scene.moveOnto(row('Sundial'), alignment: const Alignment(-0.4, 0));
    await scene.click();
    await scene.wait(250);
    await scene.moveOnto(
      row('Glasshouse'),
      alignment: const Alignment(-0.4, 0),
    );
    await holding(
      LogicalKeyboardKey.shiftLeft,
      LogicalKeyboardKey.shiftRight,
      'Shift',
      scene.click,
    );
    await scene.wait(250);
    await scene.moveOnto(
      row('Neon Psalm'),
      alignment: const Alignment(-0.4, 0),
    );
    await holding(
      LogicalKeyboardKey.controlLeft,
      LogicalKeyboardKey.controlRight,
      'Ctrl',
      scene.click,
    );
    await scene.wait(500);

    // The toolbar moves them after the playing track.
    await scene.moveOnto(find.text('Move').last);
    await scene.click();
    await scene.wait(380);
    await scene.moveOnto(find.text('After the playing track').last);
    await scene.click();
    await scene.wait(1100);

    // The status bar's Undo puts them back.
    await scene.moveOnto(find.text('Undo').last);
    await scene.click();
    await scene.wait(900);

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
