import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../support/fake_analysis.dart';
import 'showcase_track.dart';

/// The samples of the showcase song, for the waveform: those its spectrum
/// and its meters are worked out from, mixed to mono, so the close views
/// show the sound that plays. The overview comes from them too.
class ShowcaseSamples {
  ShowcaseSamples._(this._values);

  static const int rate = 44100;

  /// The swing of the quiet mix of [ShowcaseSong.block], brought up to that
  /// of a master.
  static const double _gain = 1.2;

  final Float32List _values;

  /// Works the whole song out, on several isolates: call it once a scene.
  static Future<ShowcaseSamples> render(WidgetTester tester) async {
    late final Float32List all;
    await tester.runAsync(() async {
      final total = ShowcaseSong.length.inSeconds * rate;
      const parts = 6;
      all = Float32List(total);
      final starts = [for (var i = 0; i <= parts; i++) total * i ~/ parts];
      final done = await Future.wait([
        for (var i = 0; i < parts; i++) _part(starts[i], starts[i + 1]),
      ]);
      for (var i = 0; i < parts; i++) {
        all.setAll(starts[i], done[i]);
      }
    });
    return ShowcaseSamples._(all);
  }

  static Future<Float32List> _part(int from, int to) => Isolate.run(() {
    final stereo = ShowcaseSong.block(
      from / rate,
      to - from,
      rate: rate,
      gain: _gain,
    );
    final mono = Float32List(to - from);
    for (var i = 0; i < mono.length; i++) {
      mono[i] = (stereo[2 * i] + stereo[2 * i + 1]) / 2;
    }
    return mono;
  });

  /// The analysis of a track of [length], which plays the song at its own
  /// pace and starts it again after its end.
  FakeAnalysis analysis(Duration length) => FakeAnalysis(
    value: (n, _) => _values[n % _values.length],
    rate: rate,
    length: _samplesOf(length),
  );

  static int _samplesOf(Duration length) =>
      length.inMicroseconds * rate ~/ Duration.microsecondsPerSecond;

  /// The overview of that track, as the engine reads it.
  WaveformData overview(Duration length, {int bins = 2000}) {
    final total = _samplesOf(length);
    final min = Float32List(bins);
    final max = Float32List(bins);
    final rms = Float32List(bins);
    for (var i = 0; i < bins; i++) {
      final from = total * i ~/ bins;
      final to = total * (i + 1) ~/ bins;
      var lo = 0.0, hi = 0.0, sum = 0.0;
      for (var n = from; n < to; n++) {
        final v = _values[n % _values.length];
        if (v < lo) lo = v;
        if (v > hi) hi = v;
        sum += v * v;
      }
      min[i] = lo;
      max[i] = hi;
      rms[i] = math.sqrt(sum / (to - from));
    }
    return WaveformData(
      duration: length,
      min: min,
      max: max,
      rms: rms,
      filled: Uint8List.fromList(List.filled(bins, 1)),
    );
  }
}
