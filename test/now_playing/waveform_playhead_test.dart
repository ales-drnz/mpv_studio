import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_studio/features/now_playing/widgets/waveform/waveform_playhead.dart';

/// A stopwatch that says what the test tells it.
class _Clock implements Stopwatch {
  Duration time = Duration.zero;

  @override
  bool isRunning = false;

  @override
  int get elapsedMicroseconds => time.inMicroseconds;

  @override
  void start() => isRunning = true;

  @override
  void stop() => isRunning = false;

  @override
  void reset() => time = Duration.zero;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  const length = Duration(minutes: 3);

  test('a pause leaves the playhead where it is drawn', () {
    final clock = _Clock();
    final head = WaveformPlayhead(clock)
      ..begin(position: const Duration(seconds: 10), rate: 1, playing: true);
    clock.time = const Duration(milliseconds: 180);
    final drawn = head.at(length);
    expect(drawn, const Duration(milliseconds: 10180));

    head.setPlaying(false);
    expect(head.at(length), drawn);

    head.setPlaying(true);
    expect(head.at(length), drawn);
  });

  test('a pause at the very end stays within the track', () {
    final clock = _Clock();
    final head = WaveformPlayhead(clock)
      ..begin(position: length, rate: 1, playing: true);
    clock.time = const Duration(milliseconds: 180);
    head.setPlaying(false);
    expect(head.at(length), length);
  });
}
