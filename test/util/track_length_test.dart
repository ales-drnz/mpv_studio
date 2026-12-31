import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/util/track_length.dart';

import '../support/fake_player.dart';

/// mpv's duration of a radio is the end of its cache: no length. The engine
/// tells which entries are live.
void main() {
  PlayerState source(Duration duration, {bool live = false}) =>
      const PlayerState().copyWith(
        playback: PlaybackState(duration: duration, live: live),
      );
  const hours = Duration(hours: 17, minutes: 32);

  test('a radio has no length, whatever clock it starts on', () {
    expect(source(hours, live: true).length, Duration.zero);
    expect(
      source(const Duration(seconds: 8), live: true).length,
      Duration.zero,
    );
  });

  test('a track keeps its length, an estimated one too', () {
    expect(source(hours).length, hours);
    // Its size is not known, and its length a guess: a track all the same.
    expect(
      const PlayerState()
          .copyWith(
            duration: hours,
            durationEstimated: true,
            demuxerViaNetwork: true,
          )
          .length,
      hours,
    );
  });

  test('the changes stay quiet while the cache of a radio grows', () async {
    final player = FakePlayer(source(hours, live: true));
    final seen = <Duration>[];
    final sub = player.lengthChanges.listen(seen.add);
    await pumpEventQueue();
    for (var i = 1; i < 5; i++) {
      player.emit((s) => s.copyWith(duration: hours + Duration(seconds: i)));
      await pumpEventQueue();
    }
    expect(seen, [Duration.zero]);
    player.emit((_) => source(hours));
    await pumpEventQueue();
    expect(seen.last, hours);
    await sub.cancel();
  });
}
