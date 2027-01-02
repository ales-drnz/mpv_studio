@Tags(['showcase'])
library;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_studio/features/settings/settings_page.dart';
import 'package:mpv_studio/shell/sections.dart';
import 'package:mpv_studio/ui/widgets/controls/board_rows.dart';

import '../../tool/showcase/showcase.dart';
import '../settings/studio_fakes.dart';
import '../support/layout_harness.dart';
import 'showcase_app.dart';
import 'showcase_covers.dart';
import 'showcase_library.dart';
import 'showcase_player.dart';

/// The scene's length: an A-B loop as long replays the same stretch of
/// the track under it, so the last frame runs into the first.
const Duration _loop = Duration(seconds: 17);

/// The Settings showcase (imgs/settings.gif), on the design board's
/// page: the Network group opens and the timeout is dragged down (the
/// status bar says so); the Modified filter shows what differs from the
/// defaults; a search finds the prefetch, lit up, and turns it on;
/// the header's undo takes both changes back, and the General group
/// opens again, where the scene began.
///
/// Rendered by `tool/showcase/render.sh settings`; skipped otherwise.
void main() {
  setUpAll(loadStudioFonts);

  testWidgets('settings scene', (tester) async {
    late final Uint8List cover;
    await tester.runAsync(() async => cover = await paintCover(5));
    final scene = Scene(tester, outDir: showcaseOut);
    const a = Duration(minutes: 1, seconds: 4);
    final player = ShowcasePlayer.queue(
      showcaseAlbum('Glass Orchard').files,
      covers: {5: cover},
      index: 1,
      at: a,
    );
    addTearDown(player.close);
    player.emit((s) => s.copyWith(abLoopA: a, abLoopB: a + _loop));

    // The Settings services on their own live fake, a few settings
    // already the user's own.
    final h = await SettingsHarness.create(live: true);
    h.settings
      ..recordDemuxerCacheDir('/home/user/.cache/mpv-studio')
      ..recordThemeMode(ThemeMode.dark);
    await h.player.setAudioBuffer(const Duration(milliseconds: 250));

    await pumpShowcaseApp(
      tester,
      player,
      scene: scene,
      size: desktopShowcaseSize,
      section: Section.settings,
      page: (s) => h.wrap(const SettingsPage()),
    );
    drivePlayer(scene, player);

    const rest = Offset(900, 560);
    await scene.showPointer(rest);
    // A change taken back in the warm-up lights the redo arrow, as the
    // scene's own undo leaves it at the end.
    await scene.wait(300);
    final volumeMax = h.player.state.settings.volumeMax;
    await h.player.setVolumeMax(150);
    await scene.wait(1500);
    await tester.tap(find.bySemanticsLabel(RegExp('^Undo')).first);
    await scene.wait(1500);
    expect(h.player.state.settings.volumeMax, volumeMax);
    // The board holds an undone row a couple of real seconds before it
    // counts it again; then a visit elsewhere and back recounts.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(seconds: 3)),
    );
    await tester.tap(find.text('Playback').first);
    await scene.wait(500);
    await tester.tap(find.text('General').first);
    await scene.wait(800);
    while (player.playhead != a) {
      await scene.frame();
    }
    final frames = (_loop.inMicroseconds / scene.step.inMicroseconds).round();

    scene.record();
    await scene.wait(400);

    // Network: the timeout dragged down on its track.
    await scene.moveOnto(find.text('Network').first);
    await scene.click();
    await scene.wait(500);
    final track = find
        .descendant(
          of: find.ancestor(
            of: find.text('Network timeout'),
            matching: find.byType(BoardSettingRow),
          ),
          matching: find.byWidgetPredicate(
            (w) => w.runtimeType.toString() == '_MiniTrack',
          ),
        )
        .first;
    final bar = scene.rectOf(track);
    final at = (tester.widget(track) as dynamic).at as double;
    Offset onBar(double t) => Offset(bar.left + bar.width * t, bar.center.dy);
    await scene.moveTo(onBar(at) + const Offset(0, -14));
    await scene.moveTo(onBar(at), ms: 220);
    await scene.drag(onBar(at * 0.45), ms: 700);
    await scene.wait(600);

    // The Modified filter: what differs from the defaults, and back.
    await scene.moveOnto(find.text('Modified'));
    await scene.click();
    await scene.wait(1400);
    await scene.click();
    await scene.wait(400);

    // A search lights a setting up.
    final search = find.byType(TextField).first;
    await scene.moveOnto(search, alignment: const Alignment(-0.6, 0));
    await scene.click();
    await scene.type('prefetch', msPerChar: 80);
    await scene.wait(600);
    final prefetch = find.descendant(
      of: find.ancestor(
        of: find.text('Prefetch next track'),
        matching: find.byType(BoardSettingRow),
      ),
      matching: find.byType(BoardSwitch),
    );
    await scene.moveOnto(prefetch);
    await scene.click();
    await scene.wait(700);
    await scene.moveOnto(find.bySemanticsLabel('Clear the search'));
    await scene.click();
    await scene.wait(400);

    // Undo takes both back, the prefetch, then the timeout.
    await scene.moveOnto(find.bySemanticsLabel(RegExp('^Undo')).first);
    await scene.click();
    await scene.wait(500);
    await scene.click();
    await scene.wait(600);

    // General again.
    await scene.moveOnto(find.text('General').first);
    await scene.click();
    await scene.wait(300);
    await scene.moveTo(rest);
    expect(scene.written, lessThan(frames));
    while (scene.written < frames) {
      await scene.frame();
    }
    expect(player.playhead, a, reason: 'the loop must close');

    await scene.finish();
    debugPrint('showcase settings: $frames frames at ${scene.fps} fps');
  });
}
