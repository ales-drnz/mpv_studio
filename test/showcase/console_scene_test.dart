@Tags(['showcase'])
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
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

/// One round of the scene, and the A-B loop under it: every round plays
/// the same stretch of the track, so the clock read from the playhead
/// stamps each round's lines alike.
const Duration _loop = Duration(seconds: 16);

/// Where in the round the GIF starts and ends: the log full, the search
/// lit up. The round's start (the log cleared) falls in the middle.
const Duration _cut = Duration(milliseconds: 12200);

/// The Console showcase (imgs/console.gif), on the design board's page.
/// One round: a warning picked in the log, Ctrl+L clears the log (the status bar offers it back); the
/// engine logs the track starting, a warning among the lines; the
/// volume is read with completion and set, the side panel's Reference
/// saying what it is; the live Watches open; a search lights up the
/// PipeWire lines and steps through them, then goes, and the Reference
/// is back. The GIF starts
/// mid-round, with the search lit, and ends there one round later.
///
/// Rendered by `tool/showcase/render.sh console`; skipped otherwise.
void main() {
  setUpAll(loadStudioFonts);

  testWidgets('console scene', (tester) async {
    late final Uint8List cover;
    await tester.runAsync(() async => cover = await paintCover(3));
    final scene = Scene(tester, outDir: showcaseOut);
    final album = showcaseAlbum('Quiet Machines').files;
    const a = Duration(minutes: 1, seconds: 12);
    final player = ShowcasePlayer.queue(
      album,
      covers: {3: cover},
      index: 1,
      at: a,
    );
    addTearDown(player.close);
    player
      ..emit((s) => s.copyWith(abLoopA: a, abLoopB: a + _loop))
      ..rawProperties.addAll({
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

    // The time of day, from the playhead: each round's lines get the same
    // times, one round after the other.
    final base = DateTime(2026, 12, 14, 21, 14, 3, 120);
    DateTime clock() => base.add(player.playhead - a);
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

    // Types [text] on a steady, uneven rhythm: the same every round, so
    // every round lasts the same.
    Future<void> type(String text, {int ms = 70}) async {
      const rhythm = [1.0, 0.7, 1.3, 0.9, 1.2, 0.8, 1.4, 0.75];
      var typed = tester.testTextInput.editingState?['text'] as String? ?? '';
      var i = 0;
      for (final rune in text.runes) {
        typed += String.fromCharCode(rune);
        tester.testTextInput.updateEditingValue(
          TextEditingValue(
            text: typed,
            selection: TextSelection.collapsed(offset: typed.length),
          ),
        );
        await scene.wait((ms * rhythm[i++ % rhythm.length]).round());
      }
    }

    // Waits until the playhead is [at] into the round.
    Future<void> until(Duration at) async {
      while (player.playhead != a + at) {
        await scene.frame();
      }
    }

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

    // The first part of a round: from the log cleared to the search lit.
    Future<void> head() async {
      // The warning picked in the log, then Ctrl+L clears it all.
      final warning = find.textContaining('Could not set buffer size');
      if (warning.evaluate().isNotEmpty) {
        await scene.moveOnto(warning.last, alignment: const Alignment(-0.6, 0));
        await scene.click();
        await scene.wait(300);
      }
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await scene.press(LogicalKeyboardKey.keyL, label: 'Ctrl L');
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      player.rawProperties['volume'] = '80.000000';
      await scene.wait(400);

      // The engine reports the track starting, a line every few frames.
      for (final (level, prefix, text) in lines) {
        engine(level, prefix, text);
        await scene.wait(50);
      }
      await scene.wait(100);

      // Read the volume: completion offers it after "get vol"; the
      // Reference beside says what it is.
      await scene.moveOnto(input, alignment: const Alignment(-0.6, 0));
      await scene.click();
      await type('get vol');
      await scene.wait(300);
      await scene.press(LogicalKeyboardKey.tab, label: 'Tab');
      await scene.wait(200);
      await scene.submit();
      await scene.wait(300);

      // Set it.
      await type('set volume 70', ms: 55);
      player.rawProperties['volume'] = '70.000000';
      await scene.wait(150);
      await scene.submit();
      await scene.wait(300);

      // The live Watches.
      await scene.moveOnto(find.bySemanticsLabel(RegExp('^Watches')));
      await scene.click();
      await scene.wait(300);

      // A search lights up the PipeWire lines; F3 steps to the next.
      await scene.moveOnto(find.byType(TextField).first);
      await scene.click();
      await type('pipewire', ms: 75);
      await scene.wait(300);
      await scene.press(LogicalKeyboardKey.f3, label: 'F3');
      await scene.wait(200);
      await scene.moveTo(rest);
    }

    // The rest of the round: the search goes, the Reference again.
    Future<void> tail() async {
      await scene.wait(600);
      await scene.press(LogicalKeyboardKey.escape, label: 'Esc');
      await scene.wait(400);
      await scene.moveOnto(find.bySemanticsLabel(RegExp('^Reference')));
      await scene.click();
      await scene.wait(300);
      await scene.moveTo(rest);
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
    for (var i = 0; i < ConsoleView.historyMax - 2; i++) {
      await tester.enterText(field, earlier[i % earlier.length]);
      await tester.testTextInput.receiveAction(TextInputAction.send);
      await tester.pump();
    }
    await scene.wait(100);

    await scene.showPointer(rest);
    // Two rounds in the warm-up (the history, the log, the notes as
    // every round leaves them), then the third up to the cut.
    for (var round = 0; round < 2; round++) {
      await until(Duration.zero);
      await head();
      expect(player.playhead - a, lessThan(_cut));
      await until(_cut);
      await tail();
    }
    await until(Duration.zero);
    await head();
    await until(_cut);
    final frames = (_loop.inMicroseconds / scene.step.inMicroseconds).round();

    scene.record();
    await tail();
    await until(Duration.zero);
    await head();
    expect(scene.written, lessThanOrEqualTo(frames));
    while (scene.written < frames) {
      await scene.frame();
    }
    expect(player.playhead, a + _cut, reason: 'the loop must close');

    await scene.finish();
    debugPrint('showcase console: $frames frames at ${scene.fps} fps');
  });
}
