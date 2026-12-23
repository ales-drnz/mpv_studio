import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import 'waveform_viewport.dart';

/// The envelope of the view, one physical pixel column at a time: for
/// each column the lowest and highest sample of every bin it touches
/// (min and max kept apart, as the engine measured them), the RMS of
/// those bins and whether any of them holds data. [has] is 0 for a column
/// outside the bin axis, 1 for one over bins not decoded yet, 2 for one
/// with data.
@immutable
class WaveColumns {
  const WaveColumns({
    required this.lo,
    required this.hi,
    required this.rms,
    required this.has,
    required this.columnWidth,
  });

  final Float32List lo;
  final Float32List hi;

  /// NaN where the engine reports no RMS.
  final Float32List rms;
  final Uint8List has;

  /// Logical width of one column: one physical pixel.
  final double columnWidth;

  int get length => lo.length;
}

/// The columns of a [width] wide view (logical pixels) of [wave] from
/// absolute second [viewStart] over [visibleSecs], at [dpr] physical
/// pixels to the logical one.
///
/// A column takes every bin that overlaps its time slice, even by a
/// sliver, so a peak on a column's edge shows in both neighbours rather
/// than in neither. Its RMS is the power mean of those bins, the true RMS
/// of their span; its min and max are the extremes, never averaged.
WaveColumns waveColumns(
  WaveformData wave, {
  required double viewStart,
  required double visibleSecs,
  required double width,
  double dpr = 1,
}) {
  final n = math.max(0, (width * dpr).ceil());
  final lo = Float32List(n), hi = Float32List(n), rms = Float32List(n);
  final has = Uint8List(n);
  final bins = wave.bins;
  final durSecs = wave.duration.inMicroseconds / 1e6;
  if (n == 0 || bins == 0 || durSecs <= 0 || visibleSecs <= 0) {
    return WaveColumns(lo: lo, hi: hi, rms: rms, has: has, columnWidth: 1);
  }
  final start = wave.start.inMicroseconds / 1e6;
  final binSecs = durSecs / bins;
  final colSecs = visibleSecs / (width * dpr);
  final r = wave.rms;
  const eps = 1e-9;
  for (var c = 0; c < n; c++) {
    final f0 = (viewStart + c * colSecs - start) / binSecs;
    final f1 = (viewStart + (c + 1) * colSecs - start) / binSecs;
    final i0 = math.max(0, (f0 + eps).floor());
    final i1 = math.min(bins, (f1 - eps).ceil());
    rms[c] = double.nan;
    if (i1 <= i0) continue;
    var any = false;
    var l = 0.0, h = 0.0, power = 0.0;
    var powerBins = 0;
    for (var i = i0; i < i1; i++) {
      if (wave.filled[i] == 0) continue;
      final mn = wave.min[i], mx = wave.max[i];
      if (!any) {
        l = mn;
        h = mx;
        any = true;
      } else {
        if (mn < l) l = mn;
        if (mx > h) h = mx;
      }
      if (r != null && !r[i].isNaN) {
        power += r[i] * r[i];
        powerBins++;
      }
    }
    if (!any) {
      has[c] = 1;
      continue;
    }
    has[c] = 2;
    lo[c] = l;
    hi[c] = h;
    if (powerBins > 0) rms[c] = math.sqrt(power / powerBins);
  }
  return WaveColumns(lo: lo, hi: hi, rms: rms, has: has, columnWidth: 1 / dpr);
}

/// The envelope of a view as paths, in logical pixels: [peaks] fills from
/// each moment's max down to its min, [body] from plus to minus its RMS
/// (inside the peaks; null without RMS), [unknown] is the baseline under
/// bins not decoded yet.
///
/// Zoomed out, where a physical pixel covers one bin or more, the paths
/// run column by column through [waveColumns]. Zoomed in, where a bin is
/// wider than a pixel, each bin is a point at its centre joined to the
/// next by a straight segment: the measured values, nothing made up
/// between them, and no staircase.
@immutable
class WaveEnvelope {
  const WaveEnvelope({
    required this.peaks,
    required this.body,
    required this.unknown,
    required this.perBin,
  });

  final Path peaks;
  final Path? body;
  final Path unknown;

  /// Whether the view is zoomed past one bin a pixel (joined bin points).
  final bool perBin;

  static final empty = WaveEnvelope(
    peaks: Path(),
    body: null,
    unknown: Path(),
    perBin: false,
  );
}

/// The y of a sample value [v] in `[-1, 1]` on a lane centred at [mid]
/// with full scale [half] pixels away: linear, full scale at the edges.
double _y(double v, double mid, double half) => mid - v.clamp(-1.0, 1.0) * half;

/// Builds the [WaveEnvelope] of [wave] in a [width] wide lane from [top]
/// down [height] pixels, viewing [visibleSecs] from absolute second
/// [viewStart], at [dpr]. Full scale sits [margin] pixels inside the
/// lane's edges.
WaveEnvelope buildWaveEnvelope(
  WaveformData wave, {
  required double viewStart,
  required double visibleSecs,
  required double width,
  required double top,
  required double height,
  double dpr = 1,
  double margin = 2,
}) {
  final bins = wave.bins;
  final durSecs = wave.duration.inMicroseconds / 1e6;
  if (width <= 0 || height <= 0 || visibleSecs <= 0 || bins == 0) {
    return WaveEnvelope.empty;
  }
  if (durSecs <= 0) return WaveEnvelope.empty;
  final mid = top + height / 2;
  final half = math.max(0.5, height / 2 - margin);
  final px = 1 / dpr;
  final pxPerSec = width / visibleSecs;
  final binSecs = durSecs / bins;
  final binPhysPx = binSecs * pxPerSec * dpr;
  final peaks = Path(), unknown = Path();
  final body = wave.rms == null ? null : Path();

  // A run of drawable points: x, the max's and min's y, the RMS body's
  // top and bottom y. One polygon a run: the top edge left to right, the
  // bottom edge back.
  final xs = <double>[], ys = <double>[], yl = <double>[];
  final bt = <double>[], bb = <double>[];
  void flush() {
    if (xs.isEmpty) return;
    peaks.moveTo(xs.first, ys.first);
    for (var k = 1; k < xs.length; k++) {
      peaks.lineTo(xs[k], ys[k]);
    }
    for (var k = xs.length - 1; k >= 0; k--) {
      peaks.lineTo(xs[k], yl[k]);
    }
    peaks.close();
    if (body != null) {
      body.moveTo(xs.first, bt.first);
      for (var k = 1; k < xs.length; k++) {
        body.lineTo(xs[k], bt[k]);
      }
      for (var k = xs.length - 1; k >= 0; k--) {
        body.lineTo(xs[k], bb[k]);
      }
      body.close();
    }
    xs.clear();
    ys.clear();
    yl.clear();
    bt.clear();
    bb.clear();
  }

  void point(double x, double lo, double hi, double r) {
    var yHi = _y(hi, mid, half), yLo = _y(lo, mid, half);
    // At least one physical pixel tall, around the span's own centre.
    if (yLo - yHi < px) {
      final c = (yHi + yLo) / 2;
      yHi = c - px / 2;
      yLo = c + px / 2;
    }
    xs.add(x);
    ys.add(yHi);
    yl.add(yLo);
    if (body != null) {
      // RMS is a magnitude: plus and minus it around zero, kept inside
      // the peaks, at least a pixel thick.
      final rr = r.isNaN ? 0.0 : r.clamp(0.0, 1.0) * half;
      var t = (mid - rr).clamp(yHi, yLo), b = (mid + rr).clamp(yHi, yLo);
      if (b - t < px) {
        // In a span of one pixel, rounding can put yLo - px above yHi.
        t = (mid - px / 2).clamp(yHi, math.max(yHi, yLo - px));
        b = t + px;
      }
      bt.add(t);
      bb.add(b);
    }
  }

  void baseline(double x0, double x1) {
    if (x1 > x0) unknown.addRect(Rect.fromLTRB(x0, mid - 0.5, x1, mid + 0.5));
  }

  if (binPhysPx < 1) {
    final cols = waveColumns(
      wave,
      viewStart: viewStart,
      visibleSecs: visibleSecs,
      width: width,
      dpr: dpr,
    );
    double? unknownFrom;
    for (var c = 0; c < cols.length; c++) {
      final x0 = c * px, x1 = x0 + px;
      if (cols.has[c] == 1) {
        unknownFrom ??= x0;
      } else if (unknownFrom != null) {
        baseline(unknownFrom, x0);
        unknownFrom = null;
      }
      if (cols.has[c] != 2) {
        flush();
        continue;
      }
      // Both edges of the column, so it stands exactly on its pixel.
      point(x0, cols.lo[c], cols.hi[c], cols.rms[c]);
      point(x1, cols.lo[c], cols.hi[c], cols.rms[c]);
    }
    if (unknownFrom != null) baseline(unknownFrom, cols.length * px);
    flush();
    return WaveEnvelope(
      peaks: peaks,
      body: body,
      unknown: unknown,
      perBin: false,
    );
  }

  // Zoomed in: the bins in view and one either side, so the segments run
  // on past the edges.
  final start = wave.start.inMicroseconds / 1e6;
  double xAt(double t) => (t - viewStart) * pxPerSec;
  final first = math.max(0, ((viewStart - start) / binSecs).floor() - 1);
  final last = math.min(
    bins - 1,
    ((viewStart + visibleSecs - start) / binSecs).ceil() + 1,
  );
  final r = wave.rms;
  double? unknownFrom;
  for (var i = first; i <= last; i++) {
    final x0 = xAt(start + i * binSecs);
    final x1 = xAt(start + (i + 1) * binSecs);
    if (wave.filled[i] == 0) {
      unknownFrom ??= x0;
      if (xs.isNotEmpty) {
        // The run ends flat at its last bin's right edge.
        _extend(xs, ys, yl, bt, bb, x0);
        flush();
      }
      continue;
    }
    if (unknownFrom != null) {
      baseline(unknownFrom, x0);
      unknownFrom = null;
    }
    final rv = r == null ? double.nan : r[i];
    // A run starts flat from its first bin's left edge: the segments
    // only join measured points, and never reach before the data.
    if (xs.isEmpty) point(x0, wave.min[i], wave.max[i], rv);
    point((x0 + x1) / 2, wave.min[i], wave.max[i], rv);
    if (i == bins - 1 || i == last) _extend(xs, ys, yl, bt, bb, x1);
  }
  if (unknownFrom != null) {
    baseline(unknownFrom, xAt(start + (last + 1) * binSecs));
  }
  flush();
  return WaveEnvelope(peaks: peaks, body: body, unknown: unknown, perBin: true);
}

/// Carries the run's last point on flat to [x].
void _extend(
  List<double> xs,
  List<double> ys,
  List<double> yl,
  List<double> bt,
  List<double> bb,
  double x,
) {
  xs.add(x);
  ys.add(ys.last);
  yl.add(yl.last);
  if (bt.isNotEmpty) {
    bt.add(bt.last);
    bb.add(bb.last);
  }
}

/// Where the envelope of [view] starts. A live one that has a bin or more
/// a pixel moves by whole physical pixels, on a grid fixed in time: its
/// columns always take the same bins, so the peaks do not shimmer as they
/// run.
double envelopeStart(WaveformViewport view, double width, double dpr) {
  final at = view.viewStartAbs;
  final wave = view.wave;
  if (!view.live || wave == null || wave.bins == 0 || width <= 0) return at;
  final column = view.visibleSecs / (width * dpr);
  final bin = wave.duration.inMicroseconds / 1e6 / wave.bins;
  return bin < column ? (at / column).round() * column : at;
}

/// Keeps the last [WaveEnvelope] built, so the paths are made once for a
/// view and a size and the playhead's frames only paint them. Held by the
/// meter's state across its painters.
class WaveEnvelopeCache {
  WaveformData? _wave;
  double _viewStart = double.nan, _visibleSecs = double.nan;
  double _width = double.nan, _top = double.nan, _height = double.nan;
  double _dpr = double.nan, _margin = double.nan;
  WaveEnvelope? _envelope;

  /// How many times the paths were built: for tests.
  @visibleForTesting
  int builds = 0;

  WaveEnvelope resolve(
    WaveformData wave, {
    required double viewStart,
    required double visibleSecs,
    required double width,
    required double top,
    required double height,
    double dpr = 1,
    double margin = 2,
  }) {
    final hit =
        _envelope != null &&
        identical(wave, _wave) &&
        viewStart == _viewStart &&
        visibleSecs == _visibleSecs &&
        width == _width &&
        top == _top &&
        height == _height &&
        dpr == _dpr &&
        margin == _margin;
    if (hit) return _envelope!;
    builds++;
    _wave = wave;
    _viewStart = viewStart;
    _visibleSecs = visibleSecs;
    _width = width;
    _top = top;
    _height = height;
    _dpr = dpr;
    _margin = margin;
    return _envelope = buildWaveEnvelope(
      wave,
      viewStart: viewStart,
      visibleSecs: visibleSecs,
      width: width,
      top: top,
      height: height,
      dpr: dpr,
      margin: margin,
    );
  }
}

/// Paints [env] with the part left of [playedX] in the played paints and
/// the rest in the upcoming ones: the paths stay as they are, only the
/// clip moves with the playhead. Without an RMS body the peaks take the
/// body's paint.
void paintWaveEnvelope(
  Canvas canvas,
  WaveEnvelope env, {
  required Rect bounds,
  required double playedX,
  required double dpr,
  required Paint playedBody,
  required Paint playedPeaks,
  required Paint restBody,
  required Paint restPeaks,
  required Paint unknown,
}) {
  canvas.drawPath(env.unknown, unknown);
  // The split on a physical pixel, so it does not blur across two.
  final split = ((playedX * dpr).round() / dpr).clamp(
    bounds.left,
    bounds.right,
  );
  void side(Rect clip, Paint bodyPaint, Paint peakPaint) {
    if (clip.width <= 0) return;
    canvas
      ..save()
      ..clipRect(clip);
    final b = env.body;
    if (b == null) {
      canvas.drawPath(env.peaks, bodyPaint);
    } else {
      canvas
        ..drawPath(env.peaks, peakPaint)
        ..drawPath(b, bodyPaint);
    }
    canvas.restore();
  }

  side(
    Rect.fromLTRB(bounds.left, bounds.top, split, bounds.bottom),
    playedBody,
    playedPeaks,
  );
  side(
    Rect.fromLTRB(split, bounds.top, bounds.right, bounds.bottom),
    restBody,
    restPeaks,
  );
}
