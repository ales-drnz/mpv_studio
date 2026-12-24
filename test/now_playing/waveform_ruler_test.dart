import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_studio/features/now_playing/widgets/waveform/waveform_ruler.dart';
import 'package:mpv_studio/features/now_playing/widgets/waveform/waveform_viewport.dart';

const _s = Duration.microsecondsPerSecond;

/// The labelled times of [scale], in seconds.
List<double> _labels(RulerScale scale, double from, double to) => [
  for (final (t, rank) in scale.marks((from * _s).round(), (to * _s).round()))
    if (rank == RulerRank.major) t / _s,
];

RulerFrame _frame(
  double secs,
  double width, {
  double window = double.infinity,
}) => RulerFrame.of(
  WaveformViewport(
    duration: Duration(microseconds: (secs * _s).round()),
    windowSeconds: window,
  ),
  width,
)!;

void main() {
  test('a mark before the view is left out, one on its edge is kept', () {
    const minute = RulerScale(60 * _s);
    expect(_labels(minute, 118, 230), [120, 180]);
    expect(_labels(minute, 120, 240), [120, 180, 240]);
    expect(_labels(minute, -30, 200), [0, 60, 120, 180]);
    expect(_labels(minute, 121, 179), isEmpty);
  });

  test('labels keep their distance at every zoom and width', () {
    for (final width in [280.0, 348.0, 740.0, 1144.0, 2300.0]) {
      for (final secs in [3.0, 61.0, 292.0, 1500.0, 9000.0, 90000.0]) {
        for (var window = secs; window > 5; window *= 0.6) {
          final frame = _frame(secs, width, window: window);
          final marks = frame.scale.marks(frame.from, frame.to).toList();
          double? mark, label;
          for (final (t, rank) in marks) {
            final x = frame.x(t);
            if (mark != null) expect(x - mark, greaterThan(5.99));
            mark = x;
            if (rank != RulerRank.major) continue;
            if (label != null) expect(x - label, greaterThan(57.99));
            label = x;
          }
        }
      }
    }
  });

  test('every step parts evenly', () {
    for (var px = 0.001; px < 2000; px *= 1.3) {
      final scale = RulerScale.of(px, 58);
      if (scale.minor case final minor?) {
        expect(scale.major % minor, 0);
        expect((scale.medium ?? scale.major) % minor, 0);
      }
      if (scale.medium case final medium?) expect(scale.major % medium, 0);
    }
  });

  test('a mark far into a long track is where it says', () {
    const tenth = RulerScale(_s, minor: _s ~/ 10);
    final (last, rank) = tenth.marks(86399 * _s, 86400 * _s).last;
    expect(last, 86400 * _s);
    expect(rank, RulerRank.major);
  });

  test('labels under a second apart say the tenths', () {
    expect(const RulerScale(_s ~/ 2).label(61 * _s + _s ~/ 2), '1:01.5');
    expect(const RulerScale(_s).label(61 * _s), '1:01');
  });

  test('a view with no room has no ruler', () {
    expect(
      RulerFrame.of(const WaveformViewport(duration: Duration(minutes: 1)), 0),
      isNull,
    );
  });

  test('a label is laid out once', () {
    final labels = RulerLabels();
    addTearDown(labels.dispose);
    const ink = Color(0xFFFFFFFF);
    expect(labels.of('0:10', ink), same(labels.of('0:10', ink)));
  });
}
