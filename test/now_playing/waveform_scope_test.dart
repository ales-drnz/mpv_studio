import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_studio/features/now_playing/widgets/waveform/waveform_scope.dart';

/// The trigger of the oscilloscope, measured as the eye would: how far a
/// sound that repeats moves from one frame to the next, in pixels of a view
/// 1200 wide that shows 32 samples.
void main() {
  const px = 1200 / 32;
  double sine(double turns) => math.sin(2 * math.pi * turns);

  /// Plays [sound] for some seconds and returns, frame by frame, the moments
  /// shown and the playhead, in seconds.
  List<(double, double)> play(
    double Function(double t) sound, {
    int rate = 44100,
    double fps = 60,
    double speed = 1,
    int frames = 240,
    double window = 32 / 44100,
    bool Function(int frame)? there,
  }) {
    final scope = WaveformScope();
    final out = <(double, double)>[];
    for (var k = 0; k < frames; k++) {
      final head = (0.3 + k / fps * speed) * rate;
      final at = scope.next(
        head,
        rate: rate,
        window: window,
        copy: (first, to) {
          if (there != null && !there(k)) return false;
          for (var i = 0; i < to.length; i++) {
            to[i] = sound((first + i) / rate);
          }
          return true;
        },
      );
      if (at != null) out.add((at / rate, head / rate));
    }
    return out;
  }

  /// The most the picture of a sound of [hz] moves between two frames.
  double drift(List<(double, double)> shown, double hz, int rate) {
    var most = 0.0;
    for (var i = 1; i < shown.length; i++) {
      final turns = (shown[i].$1 - shown[i - 1].$1) * hz;
      most = math.max(most, (turns - turns.roundToDouble()).abs());
    }
    return most / hz * rate * px;
  }

  void within(List<(double, double)> shown) {
    for (final (at, head) in shown) {
      expect((at - head).abs(), lessThanOrEqualTo(WaveformScope.reach + 1e-9));
    }
  }

  double voice(double turns) {
    var v = 0.0;
    for (var h = 1; h <= 12; h++) {
      v += sine(h * turns + h * h * 0.13) / h;
    }
    return 0.3 * v;
  }

  group('a sound that repeats stands still', () {
    for (final hz in [61.7, 113.0, 440.3, 997.0, 8123.0]) {
      test('a sine of $hz Hz', () {
        final shown = play((t) => 0.5 * sine(hz * t), window: 0.1);
        expect(drift(shown, hz, 44100), lessThan(0.5));
        within(shown);
      });
    }

    for (final window in [0.005, 0.01, 0.02, 0.1]) {
      test('a voice, $window s across', () {
        final shown = play((t) => voice(113.0 * t), window: window);
        expect(drift(shown, 113, 44100), lessThan(0.5));
        within(shown);
      });
    }

    test('a bass of 40 Hz', () {
      final shown = play((t) => 0.5 * sine(40 * t), window: 0.1);
      expect(drift(shown, 40, 44100), lessThan(1.5));
      within(shown);
    });

    // The closest view compares little around it, so that music is calm in
    // it: the deepest tones pay for that with a few pixels.
    test('the deepest tones, 32 samples across', () {
      for (final hz in [40.0, 61.7]) {
        final shown = play((t) => 0.5 * sine(hz * t));
        expect(drift(shown, hz, 44100), lessThan(6), reason: '$hz Hz');
        within(shown);
      }
    });

    for (final rate in [44100, 96000, 192000]) {
      test('a voice, at $rate', () {
        final shown = play((t) => voice(146.83 * t), rate: rate, frames: 120);
        expect(drift(shown, 146.83, rate), lessThan(0.3));
        within(shown);
      });
    }

    for (final speed in [0.25, 4.0]) {
      test('a voice played at ${speed}x', () {
        final shown = play((t) => voice(146.83 * t), speed: speed);
        expect(drift(shown, 146.83, 44100), lessThan(0.3));
        within(shown);
      });
    }

    test('a note that dies away', () {
      final shown = play((t) => voice(220 * t) * math.exp(-t));
      expect(drift(shown, 220, 44100), lessThan(0.3));
    });

    test('and does not wander over half a minute', () {
      final shown = play((t) => voice(146.83 * t), frames: 1800, window: 0.1);
      final turns = (shown.last.$1 - shown[10].$1) * 146.83;
      final off = (turns - turns.roundToDouble()) / 146.83 * 44100 * px;
      expect(off.abs(), lessThan(2));
    });
  });

  test('a gliding pitch is followed', () {
    // An octave in 4 s: the turns run so far.
    double turns(double t) =>
        110 * 4 / math.ln2 * (math.pow(2, t / 4).toDouble() - 1);
    final shown = play((t) => voice(turns(t)));
    var most = 0.0;
    for (var i = 1; i < shown.length; i++) {
      final d = turns(shown[i].$1) - turns(shown[i - 1].$1);
      most = math.max(most, (d - d.roundToDouble()).abs());
    }
    expect(most, lessThan(0.002), reason: 'in turns of the wave');
    within(shown);
  });

  test('noise, silence and a drum stay by the playhead', () {
    final rnd = math.Random(4);
    final noise = [for (var i = 0; i < 200000; i++) rnd.nextDouble() - 0.5];
    double hiss(double t) => noise[(t * 44100).round() % noise.length];
    within(play(hiss));
    for (final (at, head) in play((_) => 0)) {
      expect(at, closeTo(head, 1e-9));
    }
    within(
      play((t) {
        final u = t % 0.5;
        return math.exp(-u / 0.05) * sine(60 * u) +
            math.exp(-u / 0.005) * hiss(t);
      }),
    );
  });

  test('the first frame starts at a rising zero crossing', () {
    final (at, _) = play((t) => 0.5 * sine(200 * t), frames: 1).single;
    final turns = at * 200;
    expect(turns - turns.roundToDouble(), closeTo(0, 1e-4));
  });

  test('without samples it says so, and holds on once they are back', () {
    const hz = 146.83;
    final shown = play((t) => voice(hz * t), there: (k) => k % 7 != 3);
    expect(shown.length, lessThan(240));
    expect(drift(shown, hz, 44100), lessThan(0.3));
  });

  test('it reads no further than it says', () {
    for (final rate in [8000, 44100, 48000, 96000, 192000, 384000]) {
      WaveformScope().next(
        10.0 * rate,
        rate: rate,
        copy: (first, out) {
          final most = WaveformScope.needs * rate + 1;
          expect(10 * rate - first, lessThanOrEqualTo(most), reason: '$rate');
          expect(first + out.length - 10 * rate, lessThanOrEqualTo(most + 1));
          return false;
        },
      );
    }
  });
}
