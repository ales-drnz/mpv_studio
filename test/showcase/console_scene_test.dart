@Tags(['showcase'])
library;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/features/console/console_log.dart';
import 'package:mpv_studio/features/console/console_page.dart';
import 'package:mpv_studio/shell/sections.dart';

import '../../tool/showcase/showcase.dart';
import '../support/layout_harness.dart';
import 'showcase_app.dart';
import 'showcase_covers.dart';
import 'showcase_library.dart';
import 'showcase_player.dart';

/// The Console showcase (imgs/console.gif), on the design board's page:
/// type a command and the player obeys. The volume is set, with
/// completion, and the transport's slider drops; a seek moves the
/// playhead; the Watches beside read both live. A search lights up the
/// PipeWire lines and steps through them. Then the volume goes back, the
/// log is cleared and the track starts over, the engine telling of it line
/// by line, which is where the scene began.
///
/// The scene plays three rounds, the last one recorded: the log, the
/// history and the notes are then the same at both ends.
///
/// Rendered by `tool/showcase/render.sh console`; skipped otherwise.
void main() {
  setUpAll(loadStudioFonts);

  testWidgets('console scene', (tester) async {
    late final Uint8List cover;
    await tester.runAsync(() async => cover = await paintCover(3));
    final scene = Scene(tester, outDir: showcaseOut);
    final album = showcaseAlbum('Quiet Machines').files;
    final player = ShowcasePlayer.queue(album, covers: {3: cover}, index: 1);
    addTearDown(player.close);
    player.rawProperties.addAll({
      'property-list':
          'volume,volume-max,pause,playlist-pos,playlist-count,'
          'audio-device,audio-params,demuxer-cache-duration,speed,mute',
      'options': 'volume,audio-device,cache,cache-secs,gapless-audio',
      'option-info/mute/type': 'Flag',
      'volume': '80.000000',
      'audio-params':
          '{"format":"floatp","samplerate":44100,"channel-count":2}',
      'demuxer-cache-duration': '12.400000',
      'cache-buffering-state': '100',
    });

    // The time of day, counted from the last time the log was cleared:
    // every round's lines get the same times.
    final base = DateTime(2026, 12, 14, 21, 14, 3, 120);
    var cleared = Duration.zero;
    DateTime clock() => base.add(scene.time - cleared);
    final log = ConsoleLog(clock: clock)..attach(player);
    addTearDown(log.dispose);

    await pumpShowcaseApp(
      tester,
      player,
      scene: scene,
      size: desktopShowcaseSize,
      section: Section.console,
      page: (s) => ConsoleView(player: player, log: log, clock: clock),
    );
    drivePlayer(scene, player);
    final drive = scene.onFrame!;
    scene.onFrame = (t, dt) {
      drive(t, dt);
      final secs = player.playhead.inMicroseconds / 1e6;
      player.rawProperties['time-pos'] = secs.toStringAsFixed(6);
    };

    void engine(LogLevel level, String prefix, String text) =>
        player.log.add(MpvLogEntry(prefix: prefix, level: level, text: text));
    final input = find.byType(TextField).last;
    final rest = Offset(tester.getRect(input).center.dx + 120, 560);
    scene.keyAlignment = const Alignment(0.55, 0.55);
    Future<void> type(String text, {int ms = 60}) =>
        scene.type(text, msPerChar: ms, steady: true);

    final track = album[1];
    final lines = [
      (
        LogLevel.info,
        'cplayer',
        'Playing: /music/${track.artist}/${track.album}/${track.fileName}',
      ),
      (LogLevel.v, 'demux', 'Trying demuxers for level=normal.'),
      (
        LogLevel.info,
        'demux',
        'Detected file format: flac (FLAC (Free Lossless Audio Codec))',
      ),
      (
        LogLevel.info,
        'cplayer',
        " (+) Audio --aid=1 '${track.title}' (flac 2ch 44100Hz)",
      ),
      (LogLevel.info, 'cplayer', 'File tags:'),
      (LogLevel.info, 'cplayer', ' Artist: ${track.artist}'),
      (LogLevel.info, 'cplayer', ' Album: ${track.album}'),
      (LogLevel.info, 'cplayer', ' Title: ${track.title}'),
      (
        LogLevel.v,
        'ad',
        'Selected decoder: flac - FLAC (Free Lossless Audio Codec)',
      ),
      (
        LogLevel.warn,
        'ao/pipewire',
        'Could not set buffer size to 0.200 s, using 0.170 s',
      ),
      (LogLevel.info, 'cplayer', 'AO: [pipewire] 48000Hz stereo 2ch float'),
      (LogLevel.v, 'af', 'User filter list: lavfi-bass, lavfi-acompressor'),
      (
        LogLevel.info,
        'ao/pipewire',
        'Stream started: Studio Interface 2x2, quantum 1024',
      ),
    ];

    /// The scene, from the track just started to the track just started.
    Future<void> round() async {
      await scene.wait(200);

      // The volume, with completion: the transport's slider follows.
      await type('set vol');
      await scene.wait(350);
      await scene.press(LogicalKeyboardKey.tab, label: 'Tab');
      await scene.wait(150);
      await type('40');
      await scene.wait(150);
      await scene.submit();
      expect(player.state.settings.volume, 40);
      await scene.wait(1000);

      // A seek: the playhead jumps.
      final before = player.playhead;
      await type('seek 120');
      await scene.wait(150);
      await scene.submit();
      expect(player.playhead - before, greaterThan(const Duration(minutes: 1)));
      await scene.wait(1000);

      // A search lights up the PipeWire lines; F3 steps to the next.
      await scene.moveOnto(find.byType(TextField).first);
      await scene.click();
      await type('pipewire');
      await scene.wait(500);
      await scene.press(LogicalKeyboardKey.f3, label: 'F3');
      await scene.wait(600);
      await scene.press(LogicalKeyboardKey.escape, label: 'Esc');
      await scene.wait(250);

      // The volume back, the log cleared, the track from its start.
      await scene.moveOnto(input, alignment: const Alignment(-0.6, 0));
      await scene.click();
      await type('set volume 80', ms: 40);
      await scene.submit();
      await scene.wait(300);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await scene.press(LogicalKeyboardKey.keyL, label: 'Ctrl L');
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      cleared = scene.time;
      await scene.wait(200);
      await type('playlist-play-index 1', ms: 40);
      await scene.submit();
      for (final (level, prefix, text) in lines) {
        engine(level, prefix, text);
        await scene.wait(50);
      }
      await scene.moveTo(rest);
      await scene.wait(300);
    }

    // The session's earlier commands, up to the most the History keeps
    // but the two each round adds: its count stays put from then on.
    final field = find.byType(EditableText).last;
    const earlier = [
      'get audio-device',
      'set speed 1.0',
      'get demuxer-cache-duration',
      'get current-ao',
      'get audio-params',
      'set mute no',
      'get media-title',
      'get playlist-pos',
      'get time-pos',
      'get volume-max',
    ];
    for (var i = 0; i < ConsoleView.historyMax; i++) {
      await tester.enterText(field, earlier[i % earlier.length]);
      await tester.testTextInput.receiveAction(TextInputAction.send);
      await tester.pump();
    }
    await scene.wait(100);

    await scene.showPointer(rest);
    // The live Watches stay open beside the log.
    await scene.moveOnto(find.bySemanticsLabel(RegExp('^Watches')));
    await scene.click();
    await scene.moveOnto(input, alignment: const Alignment(-0.6, 0));
    await scene.click();
    await round();
    await round();
    final from = player.playhead;

    scene.record();
    await round();
    expect(player.playhead, from, reason: 'the loop must close');
    final frames = scene.written;

    await scene.finish();
    debugPrint('showcase console: $frames frames at ${scene.fps} fps');
  });
}
