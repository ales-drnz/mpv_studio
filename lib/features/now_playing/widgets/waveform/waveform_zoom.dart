import 'dart:math' as math;

import '../../../../util/duration_format.dart';

/// A zoom on its way: the window closes or opens by the same share in the
/// same time, around one moment, which may move across the view meanwhile.
class ZoomGlide {
  ZoomGlide({
    required this.from,
    required this.to,
    required this.shareFrom,
    required this.shareTo,
    this.at,
  }) : seconds = (0.2 + 0.055 * math.max(0, _span(from, to) - 1)).clamp(
         0.2,
         0.9,
       );

  /// The windows it goes between, in seconds.
  final double from, to;

  /// The moment it closes in on, in seconds; null for the playhead.
  final double? at;

  /// Where that moment stands, in shares of the width.
  final double shareFrom, shareTo;

  /// How long it takes: longer for a zoom across the whole range, which would
  /// be a flash otherwise.
  final double seconds;

  double _passed = 0;

  static double _span(double a, double b) => math.log(a / b).abs();

  bool get done => _passed >= seconds;

  void pass(double dt) => _passed += dt;

  /// A short one starts at full speed, so that notches of the wheel run into
  /// each other; a long one starts and ends gently.
  double get _part {
    if (done) return 1;
    final t = _passed / seconds, rest = 1 - t;
    if (_span(from, to) < 2) return 1 - rest * rest * rest;
    return t < 0.5 ? 2 * t * t : 1 - 2 * rest * rest;
  }

  double get window => done ? to : from * math.pow(to / from, _part).toDouble();
  double get share => shareFrom + (shareTo - shareFrom) * _part;
}

/// How far in a view is, as `×1.0`, `×240`, `×4.2k` or `×240k`: never more
/// than five characters.
String formatZoom(double factor) {
  String short(double v, String unit) =>
      v < 9.95 ? '${v.toStringAsFixed(1)}$unit' : '${v.round()}$unit';
  if (!factor.isFinite) return '×1.0';
  if (factor < 99.95) return '×${factor.toStringAsFixed(1)}';
  if (factor < 999.5) return '×${factor.round()}';
  if (factor < 999500) return '×${short(factor / 1e3, 'k')}';
  return '×${short(factor / 1e6, 'M')}';
}

/// [d] with the decimals that tell it from the next pixel, [pixel] seconds
/// on: [least] of them, and up to the microsecond.
String formatPoint(Duration d, double pixel, {int least = 0}) {
  var decimals = least;
  while (decimals < 6 && math.pow(10, -decimals) > pixel * 1.0001) {
    decimals++;
  }
  if (d.isNegative) d = Duration.zero;
  if (decimals == 0) return formatDuration(d);
  // Rounded, or a sample would read as the one before it; the carry goes
  // into the seconds.
  final unit = math.pow(10, 6 - decimals).toInt();
  final us = (d.inMicroseconds / unit).round() * unit;
  final part = (us % Duration.microsecondsPerSecond) ~/ unit;
  return '${formatDuration(Duration(microseconds: us))}'
      '.${part.toString().padLeft(decimals, '0')}';
}
