import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_studio/audio/level_follower.dart';
import 'package:mpv_studio/audio/pcm_analysis.dart';

void main() {
  // One loud frame, whatever the screen's refresh rate.
  for (final hz in [30, 60, 144, 240]) {
    test('a transient reads its true peak at $hz Hz', () {
      final f = LevelFollower(minDb: -60);
      f.push(0.5);
      f.tick(1 / hz, const Duration(milliseconds: 10));
      expect(f.db, closeTo(amplitudeToDb(0.5), 1e-9));
      expect(f.holdDb, closeTo(amplitudeToDb(0.5), 1e-9));
      f.tick(1 / hz, const Duration(milliseconds: 20));
      expect(f.db, lessThan(amplitudeToDb(0.5)));
      expect(f.holdDb, closeTo(amplitudeToDb(0.5), 1e-9));
    });
  }

  for (final floor in [-60.0, -120.0]) {
    test('falls 20 dB in 1.7 s, then rests, over a floor of $floor', () {
      final f = LevelFollower(minDb: floor)..push(1);
      var t = 0.0;
      void step() {
        t += 1 / 60;
        f.tick(1 / 60, Duration(microseconds: (t * 1e6).round()));
      }

      step();
      while (t < 1.7) {
        step();
      }
      expect(f.db, closeTo(-20, 0.3));
      while (t < 13 && (f.db > floor || f.holdDb > floor)) {
        step();
      }
      expect(f.db, floor);
      expect(f.holdDb, floor);
    });
  }

  test('reset goes back to the floor at once', () {
    final f = LevelFollower(minDb: -60)
      ..push(1)
      ..tick(1 / 60, Duration.zero);
    expect((f.db, f.holdDb), (0, 0));
    f.reset();
    expect((f.db, f.holdDb), (-60, -60));
  });
}
