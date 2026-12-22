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
}
