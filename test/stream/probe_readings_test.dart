import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/features/stream/lab/lab_streams.dart';
import 'package:mpv_studio/features/stream/lab/probe_readings.dart';

/// What the Probe writes of the engine's readings.
void main() {
  test('the bitrates start over with another entry', () {
    final h = BitrateHistory();
    h
      ..add('a', 128000)
      ..add('a', null)
      ..add('a', 0)
      ..add('a', 130000);
    expect(h.of('a'), [128000, 130000]);
    h.add('b', 96000);
    expect(h.of('b'), [96000]);
    expect(h.of('c'), isEmpty);
    expect(h.of('b'), isEmpty, reason: 'played again, it starts again');
  });

  test('the bitrates kept are the last ones', () {
    final h = BitrateHistory();
    for (var i = 1; i <= BitrateHistory.most + 5; i++) {
      h.add('a', i * 1000);
    }
    expect(h.of('a'), hasLength(BitrateHistory.most));
    expect(h.of('a').first, 6000);
  });

  test('the codec has its rate and channels when known', () {
    expect(probeCodec(null, const AudioParams()), '—');
    expect(
      probeCodec(
        null,
        const AudioParams(codec: 'flac', sampleRate: 44100, channelCount: 2),
      ),
      'flac 44.1 kHz 2ch',
    );
  });

  test('the decoded format goes to the one put out', () {
    const none = AudioParams();
    const s16 = AudioParams(format: Format.s16);
    expect(probeDecoded(none, s16), '—');
    expect(probeDecoded(s16, none), 's16');
    expect(
      probeDecoded(
        s16,
        const AudioParams(format: Format.float32Planar, sampleRate: 48000),
      ),
      's16 → floatp 48 kHz',
    );
  });

  test('rates and the cache in short', () {
    expect(probeBitrate(null), '—');
    expect(probeBitrate(127960), '128.0 kbps');
    expect(probeSpeed(0), '—');
    expect(probeSpeed(300 * 1024), '300 KB/s');
    expect(probeSpeed(1.5 * (1 << 20)), '1.5 MB/s');
    const cached = Duration(milliseconds: 3240);
    expect(probeCache(cached, Duration.zero), '3.2 s');
    expect(probeCache(cached, const Duration(seconds: 10)), '3.2 s of 10 s');
    expect(
      probeCache(cached, const Duration(milliseconds: 2500)),
      '3.2 s of 2.5 s',
    );
  });

  test('what is sent beyond the defaults', () {
    expect(probeSent(const Media('https://radio.test/live')), isEmpty);
    expect(
      probeSent(
        const Media(
          'https://radio.test/live',
          httpHeaders: {'Accept': 'audio/*'},
          streamLavfOptions: {
            'reconnect_streamed': '1',
            'reconnect_on_network_error': '0',
          },
        ),
      ),
      [('Accept', 'audio/*'), ('Reconnect', 'on'), ('Fail fast', 'on')],
    );
  });

  test('a stream is found by its name, its codec or its address', () {
    final item = labCatalog.first.items.first;
    for (final typed in ['', '  ', item.label, item.codec, item.host]) {
      expect(streamMatches(item, ' ${typed.toUpperCase()} '), isTrue);
    }
    expect(streamMatches(item, 'no such stream'), isFalse);
  });
}
