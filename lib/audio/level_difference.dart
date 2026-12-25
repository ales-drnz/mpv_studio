import 'dart:math' as math;

import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import 'k_weighting.dart';
import 'pcm_joiner.dart';

/// Measures how much louder a passage comes out of a chain than it went
/// in, in LU: the K-weighted power of the same tenths of a second, by
/// their position in the track, on both sides.
class LevelDifference {
  /// How much of the same passage it takes, in tenths of a second.
  static const int needed = 30;

  /// With this much heard after the chain and nothing of it before, the
  /// chain is looking too far ahead to be measured.
  static const int _hopeless = 80;

  final _in = _Side(), _out = _Side();

  /// How much louder the output is, in dB; null until [needed].
  double? get value => _value;
  double? _value;

  bool get ready => _value != null;

  /// The two sides never cover the same passage, or never a whole tenth of
  /// it: at some rates the taps miss a part of each.
  bool get hopeless => _value == null && _heard >= _hopeless && _shared == 0;
  int _heard = 0, _shared = 0;

  void addInput(PcmFrame f) {
    if (_value == null) _in.add(f);
  }

  void addOutput(PcmFrame f) {
    if (_value != null) return;
    _out.add(f);
    _read();
  }

  void _read() {
    _heard = _shared = 0;
    var counted = 0;
    var before = 0.0, after = 0.0;
    for (final MapEntry(:key, value: o) in _out.tenths.entries) {
      _heard++;
      if (!o.whole) continue;
      final i = _in.tenths[key];
      if (i == null || !i.whole) continue;
      _shared++;
      // Silence says nothing of a chain.
      if (lufsOf(i.power) < -70) continue;
      counted++;
      before += i.power;
      after += o.power;
    }
    if (counted < needed) return;
    final d = 10 * math.log(math.max(after, 1e-20) / before) / math.ln10;
    // A chain that lets nothing through has no level to match.
    if (d > -60) _value = d;
  }
}

class _Tenth {
  _Tenth(this.expected);

  /// How many samples make it whole.
  final double expected;
  int n = 0;
  double sum = 0;

  bool get whole => n >= expected * 0.97;
  double get power => n == 0 ? 0 : sum / n;
}

class _Side {
  final tenths = <int, _Tenth>{};
  final _joiner = PcmJoiner();
  List<KWeighting> _filters = const [];
  int _rate = 0;
  double _last = double.negativeInfinity;

  void add(PcmFrame f) {
    final ch = f.channels, rate = f.sampleRate;
    if (ch < 1 || rate < 1) return;
    // The position of the last sample.
    final end = f.timestamp.inMicroseconds / 1e6;
    if (end < _last) tenths.clear();
    _last = end;
    if (_filters.length != ch || _rate != rate) {
      _filters = [for (var c = 0; c < ch; c++) KWeighting(rate)];
      _rate = rate;
      tenths.clear();
    }
    final s = f.samples;
    final frames = s.length ~/ ch;
    final weights = [for (var c = 0; c < ch; c++) loudnessWeight(c, ch)];
    _Tenth? tenth;
    var at = -1 << 62;
    for (var i = _joiner.firstNew(f); i < frames; i++) {
      var power = 0.0;
      for (var c = 0; c < ch; c++) {
        final x = s[i * ch + c].toDouble();
        final y = _filters[c].next(x.isFinite ? x : 0);
        power += weights[c] * y * y;
      }
      final key = ((end - (frames - 1 - i) / rate) * 10).floor();
      if (key != at || tenth == null) {
        at = key;
        tenth = tenths.putIfAbsent(key, () => _Tenth(rate / 10));
      }
      tenth.n++;
      tenth.sum += power;
    }
    // Thirty seconds are more than any chain looks ahead.
    if (tenths.length > 300) {
      final oldest = tenths.keys.reduce(math.min);
      tenths.remove(oldest);
    }
  }
}
