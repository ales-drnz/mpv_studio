import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/features/engine/board/buffers_timeline.dart';
import 'package:mpv_studio/features/engine/engine_session.dart';

/// What the buffers' chart draws from the session: the waits for the
/// cache and the prefetch's states.
void main() {
  SessionSample at(double t, {bool paused = false}) =>
      (t: t, ahead: 1, paused: paused, speed: 0, cpu: null);

  test('a wait runs from its first sample to the first that plays', () {
    expect(
      cacheWaits([
        at(0),
        at(1, paused: true),
        at(2, paused: true),
        at(3),
        at(4),
        at(5, paused: true),
      ], 6),
      [(from: 1.0, to: 3.0), (from: 5.0, to: 6.0)],
    );
    expect(cacheWaits([at(0), at(1)], 2), isEmpty);
    expect(cacheWaits(const [], 2), isEmpty);
  });

  test('a ready that a track change took is "used"', () {
    const marks = [
      (t: 0.0, state: PrefetchState.idle),
      (t: 10.0, state: PrefetchState.loading),
      (t: 12.0, state: PrefetchState.ready),
      (t: 30.0, state: PrefetchState.idle),
      (t: 40.0, state: PrefetchState.ready),
    ];
    expect(prefetchRuns(marks, const [31], from: 11, now: 50), [
      (from: 11.0, to: 12.0, label: 'loading'),
      (from: 12.0, to: 30.0, label: 'used'),
      (from: 30.0, to: 40.0, label: 'idle'),
      (from: 40.0, to: 50.0, label: 'ready'),
    ]);
  });
}
