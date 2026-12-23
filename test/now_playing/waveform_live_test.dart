import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/features/now_playing/playback_scope.dart';
import 'package:mpv_studio/features/now_playing/widgets/waveform/waveform_controls.dart';
import 'package:mpv_studio/features/now_playing/widgets/waveform/waveform_meter.dart';

import '../support/layout_harness.dart';
import 'playback_fake.dart';
import 'playback_harness.dart';

/// A live stream's waveform follows its newest end; scrolled back, a Live
/// chip brings it there again.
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
    expect(find.text('Live'), findsNothing);

    // Drag the scrollbar back to the start of the cached window.
    final bar = find.byType(WaveformScrollBar);
    await tester.dragFrom(
      tester.getRect(bar).centerRight - const Offset(4, 0),
      Offset(-tester.getSize(bar).width, 0),
    );
    await tester.pumpAndSettle();
    expect(find.text('Live'), findsOneWidget);

    await tester.tap(find.text('Live'));
    await tester.pumpAndSettle();
    expect(find.text('Live'), findsNothing);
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
    await tester.tap(find.text('Live'));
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

  // Too narrow for the zoom pill, the meter still offers the way back to
  // the live end.
  testWidgets('a narrow meter keeps a way back to live', (tester) async {
    final player = playingTrack()
      ..waveform = live(100, 120)
      ..emit((s) => s.copyWith(duration: Duration.zero));
    await pumpStudio(
      tester,
      Scaffold(
        body: Center(
          child: SizedBox(
            width: 180,
            height: 160,
            child: PlaybackScope(player: player, child: const WaveformMeter()),
          ),
        ),
      ),
    );
    await tester.pump();
    final bar = find.byType(WaveformScrollBar);
    await tester.dragFrom(
      tester.getRect(bar).centerRight - const Offset(4, 0),
      Offset(-tester.getSize(bar).width, 0),
    );
    await tester.pumpAndSettle();
    final back = find.byTooltip('Follow the live end');
    expect(back, findsOneWidget);

    await tester.tap(back);
    await tester.pumpAndSettle();
    expect(back, findsNothing);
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
    await tester.tap(find.text('Live'));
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
}
