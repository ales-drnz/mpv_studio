import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mpv_audio_kit/mpv_audio_kit.dart';

/// The floor and the ceiling the spectrum starts with, in dBFS: up to
/// full scale, so nothing loud is cut off the top.
const double kSpectrumFloorDb = -90;
const double kSpectrumCeilingDb = 0;

/// The spectrum as the app draws it: log-spaced bands that read true
/// levels, from the bins of an [FftFrame].
///
/// The engine's own bands are the mean of their bins' decibels, which
/// sinks with the width of the band (a full-scale tone at 10 kHz reads
/// under -90 dB). Here a band is its strongest bin, and the window's loss
/// is made up, so a full-scale sine reads 0 dBFS (within the 1.4 dB a
/// Hann window loses for a tone between two bins) wherever it sits.
/// Bands above half the sample rate are empty.
class SpectrumReader {
  SpectrumSettings? _settings;
  double _correction = 0;
  Float32List? _shown;
  Duration _last = Duration.zero;
  FftFrame? _frame;

  /// The loss of [window] over [n] samples for a steady tone, in dB to
  /// add back.
  static double windowCorrectionDb(WindowFunction window, int n) {
    final w = window.compute(n);
    var sum = 0.0;
    for (final v in w) {
      sum += v;
    }
    return -20 * math.log(sum / n) / math.ln10;
  }

  /// The bands of [frame], each 0 (the floor of [s]) to 1 (its ceiling),
  /// after the rise and the fall of [s]. A new list each time. A frame
  /// without bins (made by hand) gives the bands it carries; the frame
  /// just read gives the same bands again.
  Float32List read(FftFrame frame, SpectrumSettings s) {
    if (frame.bins.isEmpty) return frame.bands;
    final old = _settings;
    if (old == null || old.window != s.window || old.fftSize != s.fftSize) {
      _correction = windowCorrectionDb(s.window, s.fftSize);
    }
    if (old != s) {
      _settings = s;
      _shown = null;
    } else if (identical(frame, _frame)) {
      return _shown!;
    }
    _frame = frame;
    final target = _bands(frame, s);
    final before = _shown;
    if (before != null) {
      // The engine runs an FFT every hop and hands over the last: the
      // smoothing covers the hops in between, whatever the frame rate.
      final hop = s.fftSize / s.overlapFactor;
      final elapsed = (frame.timestamp - _last).inMicroseconds / 1e6;
      final hops = (elapsed * frame.sampleRate / hop).clamp(1.0, 64.0);
      final rise = 1 - math.pow(1 - s.attackSmoothing, hops).toDouble();
      final fall = 1 - math.pow(1 - s.releaseSmoothing, hops).toDouble();
      for (var b = 0; b < target.length; b++) {
        final from = before[b], to = target[b];
        target[b] = from + (to > from ? rise : fall) * (to - from);
      }
    }
    _last = frame.timestamp;
    return _shown = target;
  }

  Float32List _bands(FftFrame frame, SpectrumSettings s) {
    final bins = frame.bins;
    final range = s.maxDb - s.minDb;
    final gain = range <= 0 ? 0.0 : _correction / range;
    final binHz = frame.sampleRate / (2 * bins.length);
    final nyquist = frame.sampleRate / 2;
    final low = math.max(s.bandLowHz, 1.0);
    final ratio = math.pow(s.bandHighHz / low, 1 / s.bandCount).toDouble();
    final out = Float32List(s.bandCount);
    for (var b = 0; b < out.length; b++) {
      final from = low * math.pow(ratio, b);
      final to = from * ratio;
      final centre = math.sqrt(from * to);
      if (centre >= nyquist) break;
      final first = (from / binHz).ceil();
      final last = math.min((to / binHz).ceil() - 1, bins.length - 1);
      var v = 0.0;
      if (first <= last) {
        for (var i = first; i <= last; i++) {
          if (bins[i] > v) v = bins[i];
        }
      } else {
        // Narrower than a bin, at the low end: between its two bins.
        final at = centre / binHz;
        final i = math.min(at.floor(), bins.length - 2);
        v = bins[i] + (bins[i + 1] - bins[i]) * (at - i);
      }
      // A bin at the floor is silence: nothing to make up.
      out[b] = v <= 0 ? 0 : (v + gain).clamp(0.0, 1.0);
    }
    return out;
  }
}
