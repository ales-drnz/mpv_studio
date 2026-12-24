import 'dart:math' as math;

/// Where a value sits along a slider's track.
enum SliderScale {
  /// Even steps of value: gain in dB, a percentage, a mix.
  linear,

  /// Even ratios: frequencies, times, ratios, speeds. The middle of the
  /// track is the geometric mean of the range, so 1x sits in the middle
  /// of 0.25x to 4x. Needs a range above zero.
  log,
}

/// The values of a slider along its track, from [min] at 0 to [max] at 1,
/// and the steps the keys and the buttons move it by.
class SliderTrack {
  const SliderTrack({
    required this.min,
    required this.max,
    this.scale = SliderScale.linear,
    this.divisions,
    this.step,
  });

  final double min, max;
  final SliderScale scale;

  /// Even parts of the track the value snaps to, when given.
  final int? divisions;

  /// The value an arrow key moves; null for a round hundredth of the
  /// range (on a [SliderScale.log] track, a hundredth of the track).
  final double? step;

  bool get _log => scale == SliderScale.log && min > 0 && max > 0;

  /// Where [v] sits along the track, from 0 to 1.
  double at(double v) {
    if (max <= min) return 0;
    final t = _log
        ? math.log(v / min) / math.log(max / min)
        : (v - min) / (max - min);
    return t.isFinite ? t.clamp(0.0, 1.0) : 0.0;
  }

  /// The value at [t] along the track.
  double valueAt(double t) {
    final c = t.clamp(0.0, 1.0);
    return _log
        ? min * math.pow(max / min, c).toDouble()
        : min + c * (max - min);
  }

  /// [v] on the nearest of the [divisions], which are even along the
  /// track (even ratios on a log track).
  double snap(double v) {
    final c = v.clamp(min, max).toDouble();
    final d = divisions;
    if (d == null || max <= min) return c;
    if (_log) return valueAt((at(c) * d).round() / d);
    final step = (max - min) / d;
    return (min + ((c - min) / step).round() * step).clamp(min, max).toDouble();
  }

  /// The value an arrow key moves on a linear track: a division, the
  /// given step, or a round hundredth of the range (1, 2 or 5 times a
  /// power of ten).
  double get _linearStep {
    final span = max - min;
    if (span <= 0) return 0;
    final d = divisions;
    if (d != null && d > 0) return span / d;
    if (step case final step?) return step;
    final raw = span / 100;
    final unit = math.pow(10, (math.log(raw) / math.ln10).floor()).toDouble();
    final f = raw / unit;
    return (f <= 1 ? 1 : (f <= 2 ? 2 : (f <= 5 ? 5 : 10))) * unit;
  }

  /// [v] on the grid of [step] that starts at the minimum, without the
  /// float noise of the sum (0.30000000000000004).
  double _onGrid(double v, double step) {
    if (step <= 0) return v;
    final r = min + ((v - min) / step).round() * step;
    final decimals = math.max(_decimals(step), _decimals(min));
    return double.parse(r.toStringAsFixed(decimals));
  }

  /// The decimals [x] is written with, at most 12.
  static int _decimals(double x) {
    final text = x.toString();
    if (text.contains('e')) return 12;
    final dot = text.indexOf('.');
    if (dot < 0) return 0;
    final fraction = text.substring(dot + 1);
    return fraction == '0' ? 0 : math.min(fraction.length, 12);
  }

  /// [v] to three significant figures, or more when fewer would not move
  /// it from [from] the way [v] moves (rounding can undo a fine step).
  static double _round(double v, double from) {
    for (final figures in [3, 4, 6, 9]) {
      final r = double.parse(v.toStringAsPrecision(figures));
      if (r != from && (r - from).sign == (v - from).sign) return r;
    }
    return v;
  }

  /// The value [times] steps from [from]: on a log track a hundredth of
  /// the track per step, else a division, the [step] or a round hundredth
  /// of the range. [fine] steps a tenth.
  double stepped(double from, double times, {bool fine = false}) {
    final divided = (divisions ?? 0) > 0;
    final k = fine && !divided ? times / 10 : times;
    if (_log && step == null && !divided) {
      final next = valueAt(at(from) + k / 100);
      return _round(next, from).clamp(min, max).toDouble();
    }
    final by = _linearStep;
    final next = from + k * by;
    final grid = divided ? next : _onGrid(next, fine ? by / 10 : by);
    return snap(grid);
  }

  // The settings rows' track and stepper keep to even steps of value from
  // the minimum, on a log track too, and step twice as far along one.

  /// The value at [t] of a settings row's track.
  double rowValueAt(double t) {
    final v = valueAt(t);
    final d = divisions;
    final by = step ?? (d == null ? null : (max - min) / d);
    if (by == null || by <= 0) return v;
    return (min + ((v - min) / by).round() * by).clamp(min, max).toDouble();
  }

  /// The value one press of a settings row's stepper from [from]: up for
  /// a [direction] of 1, down for -1, a tenth of a step when [fine].
  double rowStepped(double from, int direction, {bool fine = false}) {
    if (_log) return rowValueAt(at(from) + direction * (fine ? 0.002 : 0.02));
    final by = step ?? (max - min) / (divisions ?? 100);
    return (from + direction * by * (fine ? 0.1 : 1))
        .clamp(min, max)
        .toDouble();
  }
}
