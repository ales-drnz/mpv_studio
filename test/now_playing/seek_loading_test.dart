import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/features/now_playing/widgets/waveform/board_wave_painter.dart';
import 'package:mpv_studio/features/now_playing/widgets/waveform/waveform_meter.dart';
import 'package:mpv_studio/shell/transport_seek_row.dart';
import 'package:mpv_studio/studio/playback_issues.dart';

import 'playback_fake.dart';
import 'playback_harness.dart';
import '../support/layout_harness.dart';

class _HandClock implements Stopwatch {
  Duration at = Duration.zero;
  @override
  bool isRunning = false;
  @override
  void start() => isRunning = true;
  @override
  void stop() => isRunning = false;
  @override
  void reset() => at = Duration.zero;
  @override
  int get elapsedMicroseconds => at.inMicroseconds;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void _unload(PlaybackFake p) => p.emit(
  (s) => s.copyWith(
    duration: Duration.zero,
    position: Duration.zero,
    seekable: false,
  ),
);

void _load(PlaybackFake p) => p.emit(
  (s) => s.copyWith(
    duration: const Duration(minutes: 4),
    position: const Duration(seconds: 1),
    seekable: true,
  ),
);

void main() {
  Duration head(WidgetTester tester) => tester
      .widgetList<CustomPaint>(find.byType(CustomPaint))
      .map((w) => w.painter)
      .whereType<BoardWavePainter>()
      .single
      .position;

  testWidgets('the seek line follows again after a drag let go while the '
      'next track loads', (tester) async {
    final player = playingTrack();
    await pumpStudio(
      tester,
      Scaffold(
        body: Center(
          child: SizedBox(
            width: 600,
            child: TransportSeekRow(player: player, guard: unguarded),
          ),
        ),
      ),
      size: const Size(800, 400),
    );
    final line = find.byWidgetPredicate(
      (w) => w is CustomPaint && w.painter is SeekLinePainter,
    );
    double played() =>
        (tester.widget<CustomPaint>(line).painter! as SeekLinePainter).played;
    final g = await tester.startGesture(
      tester.getCenter(line),
      kind: PointerDeviceKind.mouse,
    );
    await g.moveBy(const Offset(40, 0));
    await g.moveBy(const Offset(40, 0));
    await tester.pump();
    _unload(player);
    await tester.pump();
    await tester.pump();
    await g.up();
    await tester.pump();
    _load(player);
    await tester.pump();
    await tester.pump();
    expect(played(), closeTo(1 / 240, 0.01));
  });

  testWidgets('the waveform playhead follows again after such a drag', (
    tester,
  ) async {
    final clock = _HandClock();
    WaveformMeter.debugStopwatch = () => clock;
    addTearDown(() => WaveformMeter.debugStopwatch = Stopwatch.new);
    final player = playingTrack();
    await pumpPlayback(tester, player, size: studioSize('1440x900'));
    final wave = find.byWidgetPredicate(
      (w) => w is CustomPaint && w.painter is BoardWavePainter,
    );
    final g = await tester.startGesture(
      tester.getCenter(wave),
      kind: PointerDeviceKind.mouse,
    );
    await g.moveBy(const Offset(40, 0));
    await g.moveBy(const Offset(40, 0));
    await tester.pump();
    _unload(player);
    await tester.pump();
    await tester.pump();
    await g.up();
    await tester.pump();
    _load(player);
    await tester.pump();
    await tester.pump();
    expect(head(tester), const Duration(seconds: 1));
  });

  testWidgets('the playhead stands while the engine opens its output or '
      'seeks (playback intent on, core idle)', (tester) async {
    final clock = _HandClock();
    WaveformMeter.debugStopwatch = () => clock;
    addTearDown(() => WaveformMeter.debugStopwatch = Stopwatch.new);
    final player = playingTrack()..emit((s) => s.copyWith(playWhenReady: true));
    await pumpPlayback(tester, player, size: studioSize('1440x900'));
    final at = player.state.playback.position;
    // What deriveMpvPlaybackState gives for playing false, buffering false.
    player.emitExtra((p) => p.playbackState = MpvPlaybackState.paused);
    await tester.pump();
    clock.at = const Duration(seconds: 3);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 600));
    final shown = head(tester);
    await tester.pumpWidget(const SizedBox());
    expect(shown, at);
  });
}
