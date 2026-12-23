import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/util/track_length.dart';

import '../support/fake_player.dart';

/// mpv's duration of a radio is the end of its cache: no length.
void main() {
  PlayerState source({
    required Duration duration,
    bool estimated = true,
    bool network = true,
    bool seekable = false,
    int size = 0,
    String format = 'ogg',
  }) => const PlayerState().copyWith(
    duration: duration,
    durationEstimated: estimated,
    demuxerViaNetwork: network,
    seekable: seekable,
    fileSize: size,
    fileFormat: format,
  );
  const hours = Duration(hours: 17, minutes: 32);

  test('a radio has no length, whatever clock it starts on', () {
    expect(source(duration: hours).length, Duration.zero);
    expect(
      source(duration: const Duration(seconds: 8), format: 'mp3').length,
      Duration.zero,
    );
  });

  test('neither has a live HLS, whose size is the playlist', () {
    expect(
      source(duration: hours, size: 142, format: 'hls').length,
      Duration.zero,
    );
  });

  test('a track keeps its length', () {
    // A server's transcode, with the length the server knows.
    expect(source(duration: hours, estimated: false).length, hours);
    // A download with a size and no length in its header.
    expect(source(duration: hours, size: 4096, format: 'aac').length, hours);
    // An HLS with an end.
    expect(
      source(
        duration: hours,
        estimated: false,
        seekable: true,
        size: 6903,
        format: 'hls',
      ).length,
      hours,
    );
    // A local file.
    expect(source(duration: hours, network: false).length, hours);
  });

  test('the changes stay quiet while the cache of a radio grows', () async {
    final player = FakePlayer(source(duration: hours));
    final seen = <Duration>[];
    final sub = player.lengthChanges.listen(seen.add);
    await pumpEventQueue();
    for (var i = 1; i < 5; i++) {
      player.emit((s) => s.copyWith(duration: hours + Duration(seconds: i)));
      await pumpEventQueue();
    }
    expect(seen, [Duration.zero]);
    player.emit((s) => s.copyWith(duration: hours, durationEstimated: false));
    await pumpEventQueue();
    expect(seen.last, hours);
    await sub.cancel();
  });
}
