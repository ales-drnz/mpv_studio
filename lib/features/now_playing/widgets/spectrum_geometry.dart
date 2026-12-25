import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

/// Where the spectrum's levels and frequencies are in a plot of [size],
/// and what the plot reads at a point.
@immutable
class SpectrumGeometry {
  SpectrumGeometry(this.size, SpectrumSettings spec)
    : lowHz = math.max(spec.bandLowHz, 1),
      highHz = spec.bandHighHz,
      floorDb = spec.minDb,
      ceilingDb = spec.maxDb;

  final Size size;

  /// The frequencies at the left and at the right.
  final double lowHz, highHz;

  /// The levels at the foot and at the top, the spectrum's own range.
  final double floorDb, ceilingDb;
  static const padL = 34.0, padB = 18.0, padT = 6.0;

  double get plotW => size.width - padL;
  double get plotH => size.height - padB - padT;
  double get bottom => plotH + padT;

  late final double _span = math.log(highHz / lowHz);

  double fx(double f) => padL + plotW * math.log(f / lowHz) / _span;
  double freqAt(double x) =>
      lowHz * math.exp(((x - padL) / plotW).clamp(0.0, 1.0) * _span);
  double fy(double db) =>
      padT + plotH * (ceilingDb - db) / (ceilingDb - floorDb);

  /// Where level [i] of [n] is, and how high [level] is, 0 to 1.
  double xOf(int i, int n) => padL + plotW * (i + 0.5) / n;
  double yOf(double level) => padT + plotH * (1 - level.clamp(0.0, 1.0));

  double _dbOf(double level) => floorDb + level * (ceilingDb - floorDb);

  /// The levels to mark: every 12 dB, or more where the plot is low.
  List<int> get marks {
    final span = ceilingDb - floorDb;
    final step = const [
      6,
      12,
      24,
      48,
    ].firstWhere((s) => plotH * s / span >= 18, orElse: () => 48);
    return [
      for (var d = (ceilingDb / step).floor() * step; d >= floorDb; d -= step)
        d,
    ];
  }

  /// The level in [bands] at frequency [f], between its two nearest.
  double at(Float32List bands, double f) {
    final n = bands.length;
    final at = (math.log(f / lowHz) / _span * n - 0.5).clamp(0.0, n - 1.0);
    final i = math.min(at.floor(), n - 2);
    return bands[i] + (bands[i + 1] - bands[i]) * (at - i);
  }

  /// That level in dB; the higher of the two for the [peak] of a tone,
  /// which stands between them.
  double dbAt(Float32List bands, double f, {bool peak = false}) {
    if (!peak) return _dbOf(at(bands, f));
    final n = bands.length;
    final i = (math.log(f / lowHz) / _span * n - 0.5).floor().clamp(0, n - 2);
    return _dbOf(math.max(bands[i], bands[i + 1]));
  }

  /// The frequency and the level at [hover], else of the loudest point.
  (double, double)? reading(
    Float32List? bands,
    Offset? hover, [
    double? loudest,
  ]) {
    if (bands == null || bands.length < 2) return null;
    final n = bands.length;
    if (hover != null) {
      final f = freqAt(hover.dx);
      return (f, dbAt(bands, f));
    }
    var top = 0;
    for (var i = 1; i < n; i++) {
      if (bands[i] > bands[top]) top = i;
    }
    return (
      loudest ?? lowHz * math.exp(_span * (top + 0.5) / n),
      _dbOf(bands[top]),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is SpectrumGeometry &&
      other.size == size &&
      other.lowHz == lowHz &&
      other.highHz == highHz &&
      other.floorDb == floorDb &&
      other.ceilingDb == ceilingDb;

  @override
  int get hashCode => Object.hash(size, lowHz, highHz, floorDb, ceilingDb);
}
