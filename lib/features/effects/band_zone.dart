import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import 'stage_curve.dart' show bandsAlike, kCurveRate;

/// The frequencies one band of an equalizer works on, and the filter that
/// lets them through alone: the same frequency and width as the band's,
/// its edges where that filter is 3 dB down.
@immutable
class BandZone {
  const BandZone._(this.filter, this.low, this.high);

  final AudioEffect filter;

  /// The edges, in Hz; null where the zone goes to the end of the range.
  final double? low, high;

  /// "2.06 to 4.97 kHz", "below 120 Hz", "above 8.00 kHz".
  String get label => switch ((low, high)) {
    (final a?, final b?) when a >= 1000 =>
      '${(a / 1000).toStringAsFixed(2)} to ${_hz(b)}',
    (final a?, final b?) when b < 1000 => '${a.round()} to ${_hz(b)}',
    (final a?, final b?) => '${_hz(a)} to ${_hz(b)}',
    (null, final b?) => 'below ${_hz(b)}',
    (final a?, null) => 'above ${_hz(a)}',
    _ => 'all of it',
  };

  static String _hz(double hz) =>
      hz < 1000 ? '${hz.round()} Hz' : '${(hz / 1000).toStringAsFixed(2)} kHz';

  @override
  bool operator ==(Object other) => other is BandZone && other.filter == filter;

  @override
  int get hashCode => filter.hashCode;
}

/// The zone of band [item] of [e], for a stage that has bands: a bell
/// works around its frequency, a shelf on all that is below or above its
/// own. Null for any other stage.
BandZone? bandZone(AudioEffect e, {int item = 0, double fs = kCurveRate}) {
  switch (e) {
    case EqualizerEffect s:
      return _bell(
        s.frequency,
        _quality(s.frequency, s.width, s.widthType.mpvValue, s.gain, fs),
        fs,
      );
    case BassEffect(:final frequency) || LowshelfEffect(:final frequency):
      return _below(frequency);
    case TrebleEffect(:final frequency) || HighshelfEffect(:final frequency):
      return _above(frequency);
    case AdynamicequalizerEffect s:
      return switch (s.tftype) {
        AdynamicequalizerTftype.lowshelf => _below(s.tfrequency),
        AdynamicequalizerTftype.highshelf => _above(s.tfrequency),
        _ => _bell(s.tfrequency, s.tqfactor, fs),
      };
    case AnequalizerEffect s when bandsAlike(s.params):
      final b = s.bands.elementAtOrNull(item);
      return b == null ? null : _bell(b.frequency, b.q, fs);
    case FirequalizerEffect s when s.gain == 'gain_interpolate(f)':
      // A point bends the curve as far as the points either side.
      final points = s.gainEntries;
      if (points.length < 2 || item < 0 || item >= points.length) return null;
      final before = item == 0 ? null : points[item - 1].frequencyHz;
      final after = item == points.length - 1
          ? null
          : points[item + 1].frequencyHz;
      if (before == null) return _below(after!);
      if (after == null) return _above(before);
      return _between(before, after, fs);
    default:
      return null;
  }
}

BandZone _below(double hz) =>
    BandZone._(LowpassEffect(frequency: hz), null, hz);

BandZone _above(double hz) =>
    BandZone._(HighpassEffect(frequency: hz), hz, null);

/// The Q of a bell [width] wide in the unit [type], as FFmpeg has it.
double _quality(double hz, double width, String type, double gain, double fs) {
  final w0 = 2 * math.pi * hz / fs;
  final s = math.sin(w0);
  return switch (type) {
    'h' => hz / width,
    'k' => hz / (width * 1000),
    'o' => () {
      final x = math.ln2 / 2 * width * w0 / s;
      return 1 / (math.exp(x) - math.exp(-x));
    }(),
    's' => () {
      final a = math.pow(10, gain / 40);
      return 1 / math.sqrt((a + 1 / a) * (1 / width - 1) + 2);
    }(),
    _ => width,
  };
}

BandZone? _bell(double hz, double q, double fs) {
  if (!(hz > 0) || hz >= fs / 2 || !q.isFinite || q <= 0) return null;
  // Where a digital band-pass of this Q is 3 dB down.
  final k = math.tan(math.pi * hz / fs);
  final half = 1 / (2 * q), root = math.sqrt(1 + half * half);
  double edge(double by) => math.atan(k * by) * fs / math.pi;
  return BandZone._(
    BandpassEffect(frequency: hz, width: q),
    edge(root - half),
    edge(root + half),
  );
}

BandZone? _between(double low, double high, double fs) {
  if (!(low > 0) || high <= low || high >= fs / 2) return null;
  final a = math.tan(math.pi * low / fs), b = math.tan(math.pi * high / fs);
  final k = math.sqrt(a * b);
  return _bell(math.atan(k) * fs / math.pi, k / (b - a), fs);
}
