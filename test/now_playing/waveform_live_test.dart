import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/features/now_playing/widgets/waveform/board_wave_painter.dart';
import 'package:mpv_studio/features/now_playing/widgets/waveform/waveform_controls.dart';

import '../support/layout_harness.dart';
import 'playback_fake.dart';
import 'playback_harness.dart';

/// A live stream's waveform runs under a playhead that stands still;
/// scrolled back, a Live chip brings it there again.
void main() {
  WaveformData live(int startSecs, int spanSecs) {
    const n = 400;
    return WaveformData(
      start: Duration(seconds: startSecs),
      duration: Duration(seconds: spanSecs),
      min: Float32List(n)..fillRange(0, n, -0.4),
      max: Float32List(n)..fillRange(0, n, 0.4),
      filled: Uint8List(n)..fillRange(0, n, 1),
      live: true,
    );
  }

  testWidgets('scrolled back, Live follows the end again', (tester) async {
    final player = playingTrack()
      ..waveform = live(100, 120)
      ..emit((s) => s.copyWith(duration: Duration.zero));
    await pumpPlayback(tester, player, size: studioSize('1440x900'));
    await tester.pump();
    expect(find.text('Go live'), findsNothing);

    // Drag the scrollbar back to the start of the cached window.
    final bar = find.byType(WaveformScrollBar);
    await tester.dragFrom(
      tester.getRect(bar).centerRight - const Offset(4, 0),
      Offset(-tester.getSize(bar).width, 0),
    );
    await tester.pumpAndSettle();
    expect(find.text('Go live'), findsOneWidget);

    await tester.tap(find.text('Go live'));
    await tester.pumpAndSettle();
    expect(find.text('Go live'), findsNothing);
  });

  testWidgets('a track scrolled off its playhead stays there as it plays', (
    tester,
  ) async {
    final player = playingTrack();
    await pumpPlayback(tester, player, size: studioSize('1440x900'));
    await tester.pump();
    for (var i = 0; i < 4; i++) {
      await tester.tap(find.byTooltip('Zoom in').first);
      await tester.pump();
    }
    final bar = find.byType(WaveformScrollBar);
    double start() => tester.widget<WaveformScrollBar>(bar).viewStart;
    // Held at the end of the track, then let go.
    final box = tester.getRect(bar);
    final drag = await tester.startGesture(box.center);
    await drag.moveTo(box.centerRight - const Offset(60, 0));
    await tester.pump();
    await drag.moveTo(box.centerRight - const Offset(2, 0));
    await tester.pump();
    final end = tester.widget<WaveformScrollBar>(bar).maxStart;
    expect(start(), closeTo(end, 1e-6));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 300));
      expect(start(), closeTo(end, 1e-6), reason: 'held');
    }
    await drag.up();
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 300));
      expect(start(), closeTo(end, 1e-6), reason: 'let go');
    }
    // The playhead is one press away: Follow off and on.
    for (var i = 0; i < 2; i++) {
      await tester.tap(find.byTooltip('Follow the playhead'));
      await tester.pump();
    }
    expect(start(), lessThan(end - 1));
  });

  testWidgets('Live also brings the playback to the newest audio', (
    tester,
  ) async {
    final player = playingTrack()
      ..waveform = live(100, 120)
      ..emit((s) => s.copyWith(duration: Duration.zero));
    await pumpPlayback(tester, player, size: studioSize('1440x900'));
    await tester.pump();
    final bar = find.byType(WaveformScrollBar);
    await tester.dragFrom(
      tester.getRect(bar).centerRight - const Offset(4, 0),
      Offset(-tester.getSize(bar).width, 0),
    );
    await tester.pumpAndSettle();
    player.calls.clear();
    await tester.tap(find.text('Go live'));
    await tester.pumpAndSettle();
    expect(player.calls, ['seek 219000']);
  });

  testWidgets('a live stream says LIVE where a track shows its length', (
    tester,
  ) async {
    final player = playingTrack()
      ..waveform = live(100, 120)
      ..emit(
        (s) => s.copyWith(
          duration: Duration.zero,
          position: const Duration(seconds: 142),
        ),
      );
    await pumpPlayback(tester, player, size: studioSize('1440x900'));
    await tester.pump();
    // On the waveform and at the end of the seek line.
    expect(find.text('LIVE'), findsNWidgets(2));
    expect(find.text('-:--'), findsNothing);
  });

  testWidgets('a screen reader hears where in the live stream it plays', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final player = playingTrack()
      ..waveform = live(100, 120)
      ..emit(
        (s) => s.copyWith(
          duration: Duration.zero,
          position: const Duration(seconds: 142),
        ),
      );
    await pumpPlayback(tester, player, size: studioSize('1440x900'));
    await tester.pump();
    final node = tester.getSemantics(
      find.bySemanticsLabel('Waveform and position'),
    );
    expect(node.value, contains('2:22'));
    expect(node.value, contains('live'));
    handle.dispose();
  });

  testWidgets('Live at the edge moves only the view', (tester) async {
    final player = playingTrack()
      ..waveform = live(100, 120)
      ..emit(
        (s) => s.copyWith(
          duration: Duration.zero,
          position: const Duration(seconds: 219, milliseconds: 500),
        ),
      );
    await pumpPlayback(tester, player, size: studioSize('1440x900'));
    await tester.pump();
    final bar = find.byType(WaveformScrollBar);
    await tester.dragFrom(
      tester.getRect(bar).centerRight - const Offset(4, 0),
      Offset(-tester.getSize(bar).width, 0),
    );
    await tester.pumpAndSettle();
    player.calls.clear();
    await tester.tap(find.text('Go live'));
    await tester.pumpAndSettle();
    expect(player.calls, isEmpty);
  });

  testWidgets('a radio that starts from idle turns to LIVE', (tester) async {
    final player = playingTrack()
      ..waveform = live(100, 120)
      ..emit(
        (s) => s.copyWith(duration: Duration.zero, position: Duration.zero),
      );
    await pumpPlayback(tester, player, size: studioSize('1440x900'));
    await tester.pump();
    expect(find.text('-:--'), findsOneWidget);
    player.emit((s) => s.copyWith(position: const Duration(seconds: 3)));
    await tester.pump();
    // On the waveform and at the end of the seek line.
    expect(find.text('LIVE'), findsNWidgets(2));
  });

  // An Ogg radio starts at its server's clock, and mpv's duration of it is
  // the end of the cache: it grows for as long as it plays.
  PlaybackFake oggRadio() => playingTrack()
    ..waveform = live(63000, 120)
    ..emit(
      (s) => s.copyWith(
        duration: const Duration(seconds: 63150),
        durationEstimated: true,
        live: true,
        demuxerViaNetwork: true,
        seekable: false,
        position: const Duration(seconds: 63110),
        chapters: const [],
        currentChapter: null,
      ),
    );

  testWidgets('a radio hours into its clock is LIVE, with no length', (
    tester,
  ) async {
    await pumpPlayback(tester, oggRadio(), size: studioSize('1440x900'));
    await tester.pump();
    expect(find.text('LIVE'), findsNWidgets(2));
    expect(find.textContaining('17:31:50.000'), findsOneWidget);
    expect(find.textContaining('17:32:30'), findsNothing);
    expect(find.textContaining('~'), findsNothing);
  });

  testWidgets('a zoom holds while the cache of a radio grows', (tester) async {
    final player = oggRadio();
    await pumpPlayback(tester, player, size: studioSize('1440x900'));
    await tester.pump();
    double seen() => tester
        .widget<WaveformScrollBar>(find.byType(WaveformScrollBar))
        .visibleSecs;
    final before = seen();
    await tester.tap(find.byTooltip('Zoom in').first);
    await tester.pump();
    final zoomed = seen();
    expect(zoomed, lessThan(before));
    player.emit((s) => s.copyWith(duration: const Duration(seconds: 63160)));
    await tester.pump();
    await tester.pump();
    expect(seen(), zoomed);
  });

  // What the user saw: with each burst of a radio's audio the playhead
  // jumped back, then ran forward to the next one.
  testWidgets('bursts of audio do not move the playhead of a radio', (
    tester,
  ) async {
    final player = playingTrack()
      ..waveform = live(0, 60)
      ..emit(
        (s) => s.copyWith(
          duration: Duration.zero,
          position: const Duration(seconds: 50),
        ),
      );
    await pumpPlayback(tester, player, size: studioSize('1440x900'));
    await tester.pump();
    double playhead() {
      final paint = find.byWidgetPredicate(
        (w) => w is CustomPaint && w.painter is BoardWavePainter,
      );
      final p = tester.widget<CustomPaint>(paint).painter! as BoardWavePainter;
      return p.view.xOf(p.position, tester.getSize(paint).width);
    }

    final at = playhead();
    var held = 60;
    for (var i = 1; i <= 40; i++) {
      // Two seconds of audio land at once, every other second.
      if (i % 20 == 0) player.waveform = live(0, held += 2);
      player.emit(
        (s) => s.copyWith(position: Duration(milliseconds: 50000 + i * 100)),
      );
      await tester.pump(const Duration(milliseconds: 100));
      expect(playhead(), moreOrLessEquals(at, epsilon: 0.5), reason: '$i');
    }
  });

  // Received a little ahead only, the audio still reaches the right edge,
  // and the bursts land past it.
  testWidgets('the audio of a radio reaches the right edge', (tester) async {
    final player = playingTrack()
      ..waveform = live(0, 60)
      ..emit(
        (s) => s.copyWith(
          duration: Duration.zero,
          position: const Duration(seconds: 57),
        ),
      );
    await pumpPlayback(tester, player, size: studioSize('1440x900'));
    await tester.pump();
    (double, double) seen() {
      final paint = find.byWidgetPredicate(
        (w) => w is CustomPaint && w.painter is BoardWavePainter,
      );
      final p = tester.widget<CustomPaint>(paint).painter! as BoardWavePainter;
      final width = tester.getSize(paint).width;
      return (
        p.view.xOf(p.position, width),
        p.view.xOf(p.view.wave!.end, width) - width,
      );
    }

    var held = 60;
    double? at;
    for (var i = 1; i <= 80; i++) {
      if (i % 20 == 0) player.waveform = live(0, held += 2);
      player.emit(
        (s) => s.copyWith(position: Duration(milliseconds: 57000 + i * 100)),
      );
      await tester.pump(const Duration(milliseconds: 100));
      final (head, gap) = seen();
      expect(gap, greaterThan(-0.5), reason: 'no gap at $i');
      // One burst tells how low the audio runs; from there it stands.
      if (i == 20) at = head;
      if (at != null) {
        expect(head, moreOrLessEquals(at, epsilon: 1), reason: '$i');
      }
    }
  });
}
