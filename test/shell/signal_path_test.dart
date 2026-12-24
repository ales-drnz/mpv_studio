import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/shell/signal_path.dart';

/// What the status bar says of the engine, read from a state.
void main() {
  test('a rate in thousands, with its decimals only when it has them', () {
    expect(rateInK(48000), '48k');
    expect(rateInK(44100), '44.1k');
    expect(rateInK(0), '');
    expect(rateInK(null), '');
  });

  test('the path goes from the codec to the output', () {
    const state = PlayerState(
      file: FileState(
        audioParams: AudioParams(
          codec: 'flac',
          sampleRate: 44100,
          format: Format.s16,
        ),
      ),
      output: OutputState(
        currentAo: 'pipewire',
        audioOutParams: AudioParams(sampleRate: 48000),
      ),
    );
    expect(hasSignal(state), isTrue);
    expect(signalPath(state, 2), [
      'FLAC 44.1k',
      '${Format.s16.mpvValue} 44.1k',
      '2 filters',
      'PipeWire 48k',
    ]);
  });

  test('with no file there is the output, or nothing', () {
    expect(hasSignal(const PlayerState()), isFalse);
    expect(openOutput(const PlayerState()), isNull);
    expect(
      openOutput(
        const PlayerState(
          output: OutputState(
            currentAo: 'pipewire',
            audioOutParams: AudioParams(
              sampleRate: 48000,
              format: Format.float32,
            ),
          ),
        ),
      ),
      'PipeWire 48k ${Format.float32.mpvValue}',
    );
  });

  group('the cache', () {
    PlayerState at(int seconds, DemuxerCacheState cache) => PlayerState(
      playback: PlaybackState(position: Duration(seconds: seconds)),
      network: NetworkState(demuxerCacheState: cache),
    );
    const range = CacheRange(Duration.zero, Duration(seconds: 30));

    test('is not said of a local file', () {
      expect(
        cacheAhead(at(5, const DemuxerCacheState(seekableRanges: [range]))),
        isNull,
      );
    });

    test('counts from the playhead, to the end when it is all there', () {
      expect(
        cacheAhead(
          at(
            5,
            const DemuxerCacheState(seekableRanges: [range], rawInputRate: 1),
          ),
        ),
        startsWith('cache 25'),
      );
      expect(
        cacheAhead(
          at(
            5,
            const DemuxerCacheState(
              seekableRanges: [range],
              rawInputRate: 1,
              eofCached: true,
            ),
          ),
        ),
        'cached to the end',
      );
    });

    test('empty, and a connection lost', () {
      expect(
        cacheAhead(
          at(40, const DemuxerCacheState(rawInputRate: 1, underrun: true)),
        ),
        'cache empty',
      );
      expect(
        cacheAhead(
          const PlayerState(
            network: NetworkState(
              wait: NetworkWait(phase: NetworkWaitPhase.givenUp),
            ),
          ),
        ),
        'connection lost',
      );
    });
  });
}
