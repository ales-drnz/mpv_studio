import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import 'waveform_curve.dart';
import 'waveform_detail_mesh.dart';
import 'waveform_envelope.dart' show WaveInk;
import 'waveform_samples.dart';
import 'waveform_viewport.dart';

/// 0 up to [from], 1 past [to], and a smooth way between.
double _ease(double v, double from, double to) {
  final t = ((v - from) / (to - from)).clamp(0.0, 1.0);
  return t * t * (3 - 2 * t);
}

double _mix(double a, double b, double t) => a + (b - a) * t;

/// The waveform drawn from its samples, once the bins of the overview are
/// wider than a physical pixel.
///
/// It is one shape at every zoom: for each physical pixel column the upper
/// and the lower edge of what a pen draws. Zoomed out the pen goes over the
/// lowest and highest sample of each column, with the RMS as a fuller body
/// inside; zoomed in it follows the curve between the samples, on which they
/// show as dots, then with a stem each. The way from one to the other is
/// smooth: at no zoom does anything appear at once.
class WaveDetail {
  WaveDetail._(this._samples);

  /// The detail to draw [samples] with: [last] when it is of the same ones.
  static WaveDetail of(WaveformSamples samples, WaveDetail? last) {
    if (last != null && identical(last._samples, samples)) return last;
    last?.dispose();
    return WaveDetail._(samples);
  }

  final WaveformSamples _samples;

  // What the shapes were made for.
  WaveformData? _wave;
  int _revision = -1;
  double _start = double.nan, _secs = double.nan;
  double _width = double.nan, _top = double.nan, _height = double.nan;
  double _dpr = double.nan;
  bool _scope = false, _shows = false;

  /// How many times the shapes were made: for tests.
  @visibleForTesting
  int builds = 0;

  final DetailMesh _peaks = DetailMesh();
  final DetailMesh _body = DetailMesh();
  final DetailMesh _stems = DetailMesh();

  // Of each column: the extremes and the level of its samples.
  Float32List _lo = Float32List(0), _hi = Float32List(0);
  Float32List _rms = Float32List(0);
  Uint8List _known = Uint8List(0);

  // At each border between two columns: the edges of the curve's line, and
  // those of the overview.
  Float32List _upper = Float32List(0), _lower = Float32List(0);
  Float32List _over = Float32List(0);

  /// The curve, in several points a column.
  Float32List _curve = Float32List(0);

  /// The samples the curve goes through, from number [_first] on, and which
  /// of them are there, [_chunk] at a time.
  Float32List _raw = Float32List(0);
  Uint8List _there = Uint8List(0);
  int _first = 0;
  static const int _chunk = 64;

  /// The dots: the x and y of each, and how many there are.
  Float32List _dots = Float32List(0);
  int _dotCount = 0;

  /// Physical pixels: the columns, the zero line and the height of full
  /// scale.
  int _columns = 0;
  double _mid = 0, _half = 0;

  /// The samples in a physical pixel, and the first one shown (fractions
  /// allowed).
  double _perPixel = 1, _from = 0;

  /// Logical pixels from one sample to the next.
  double get _gap => 1 / (_perPixel * _dpr);

  /// The runs of columns without samples nor overview, as x from and to.
  final List<double> _bare = [];

  /// How far the RMS body has melted into the line: whole up to 8 samples a
  /// pixel, gone from 2.
  double get _melt => 1 - _ease(math.log(_perPixel) / math.ln2, 1, 3);

  /// The wider the bins of the overview, in physical pixels, the less they
  /// can stand for samples not read yet.
  static const double _widestBin = 24;

  /// The line's thickness at sample zoom, in logical pixels.
  static const double line = 1.5;

  /// Makes the shapes of [view] in a lane of [width] by [height] logical
  /// pixels from [top] down, unless they are those made last. False where
  /// the overview is to be drawn alone.
  bool resolve(
    WaveformViewport view, {
    required double width,
    required double top,
    required double height,
    required double dpr,
    required double margin,
  }) {
    final samples = _samples;
    if (view.live || samples.state != SamplesState.ready || samples.rate <= 0) {
      return false;
    }
    final start = view.viewStartAbs, secs = view.visibleSecs;
    if (samples.revision == _revision &&
        identical(view.wave, _wave) &&
        start == _start &&
        secs == _secs &&
        width == _width &&
        top == _top &&
        height == _height &&
        dpr == _dpr &&
        view.scope == _scope) {
      return _shows;
    }
    _revision = samples.revision;
    _wave = view.wave;
    _start = start;
    _secs = secs;
    _width = width;
    _top = top;
    _height = height;
    _dpr = dpr;
    _scope = view.scope;
    return _shows = _build(margin);
  }

  /// The width of a bin of the overview, in physical pixels; infinite
  /// without one.
  static double _binWidth(WaveformData? wave, double pixelsPerSec) {
    if (wave == null || wave.bins == 0 || wave.duration <= Duration.zero) {
      return double.infinity;
    }
    return wave.duration.inMicroseconds / 1e6 / wave.bins * pixelsPerSec;
  }

  bool _build(double margin) {
    final n = _columns = (_width * _dpr).ceil();
    final perSec = _width * _dpr / _secs;
    final bin = _binWidth(_wave, perSec);
    if (n == 0 || bin <= 1) return false;
    builds++;
    _reserve(n);
    _mid = (_top + _height / 2) * _dpr;
    _half = math.max(0.5, (_height / 2 - margin) * _dpr);
    _perPixel = _samples.rate / perSec;
    _from = (_start - _samples.originSecs) * _samples.rate;
    // Columns of samples stand on a grid fixed in time, so that each keeps
    // its samples while the view runs, and the peaks do not shimmer. A scope
    // holds the wave still itself.
    var column = double.nan;
    if (_perPixel > 1 && !_scope) {
      column = (_from / _perPixel).roundToDouble();
      _from = column * _perPixel;
    }
    // Half the pen: it only just covers a pixel over columns of samples.
    final wide = math.max(0.5, line / 2 * _dpr);
    final thick = _ease(math.log(8 / _perPixel) / math.log(6 * _dpr), 0, 1);
    final pen = _mix(0.5, wide, thick);

    final columns = _perPixel > 1;
    // How much of the shape is the curve and how much the columns.
    final curve = columns ? 1 - _ease(_perPixel, 1, 2) : 1.0;
    if (columns) {
      _readColumns(n, column);
    } else {
      _known.fillRange(0, n, 1);
      _spanned = double.nan;
    }
    if (curve > 0) _traceCurve(n, pen);
    // The overview gives way as its bins grow from one pixel to two.
    final overview = 1 - _ease(bin, 1, 2);
    // And fades before its bins say too little.
    final standIn = 1 - _ease(bin, _widestBin, 2 * _widestBin);
    var any = overview > 0;
    for (var c = 0; c < n && !any; c++) {
      any = _known[c] == 0;
    }
    if (any && bin < 2 * _widestBin) _traceOverview(n, perSec);
    _shape(
      n,
      columns: columns,
      curve: curve,
      pen: pen,
      overview: overview,
      standIn: bin < 2 * _widestBin ? standIn : 0,
      room: (_height / 2 * _dpr) - pen,
    );
    _placeDots();
    return true;
  }

  /// The first column read last on the grid, how many samples it held and in
  /// which state of them.
  double _spanned = double.nan, _spannedStep = double.nan;
  int _spannedRevision = -1;

  /// Reads the [n] columns of samples. A view that runs shows most of those
  /// of the frame before a little further on, and only the others are read.
  /// The first is number [column] of the grid, or not on it (NaN).
  void _readColumns(int n, double column) {
    final samples = _samples, step = _perPixel;
    final by = column - _spanned;
    final moved =
        _spannedStep == step && _spannedRevision == _revision && by.abs() < n
        ? by.round()
        : n;
    _spanned = column;
    _spannedStep = step;
    _spannedRevision = _revision;
    if (moved == 0) return;
    if (moved.abs() == n) {
      samples.spans(_from, step, lo: _lo, hi: _hi, rms: _rms, known: _known);
      return;
    }
    // Those kept go to their new place, and the gap is read.
    final from = math.max(0, moved), kept = n - moved.abs();
    final to = math.max(0, -moved);
    for (final values in [_lo, _hi, _rms]) {
      values.setRange(to, to + kept, values, from);
    }
    _known.setRange(to, to + kept, _known, from);
    final gap = moved > 0 ? kept : 0, end = gap + moved.abs();
    samples.spans(
      _from + gap * step,
      step,
      lo: Float32List.sublistView(_lo, gap, end),
      hi: Float32List.sublistView(_hi, gap, end),
      rms: Float32List.sublistView(_rms, gap, end),
      known: Uint8List.sublistView(_known, gap, end),
    );
  }

  void _reserve(int n) {
    if (_lo.length == n) return;
    _spanned = double.nan;
    _lo = Float32List(n);
    _hi = Float32List(n);
    _rms = Float32List(n);
    _known = Uint8List(n);
    _upper = Float32List(n + 1);
    _lower = Float32List(n + 1);
    _over = Float32List((n + 1) * 4);
  }

  /// Reads the samples around the view that the curve needs. Where some are
  /// not there yet, [_there] tells which are.
  bool _read(int first, int count) {
    _first = first;
    if (_raw.length != count) {
      _raw = Float32List(count);
      _there = Uint8List(count ~/ _chunk + 1);
    }
    final raw = _raw;
    final whole = _samples.copy(first, raw);
    if (whole) {
      _there.fillRange(0, _there.length, 1);
    } else {
      for (var i = 0; i * _chunk < count; i++) {
        final from = i * _chunk, to = math.min(count, from + _chunk);
        final some = _samples.copy(
          first + from,
          Float32List.sublistView(raw, from, to),
        );
        _there[i] = some ? 1 : 0;
        if (!some) raw.fillRange(from, to, 0);
      }
    }
    // A float file can hold anything: what is no number is silence.
    for (var i = 0; i < count; i++) {
      if (!(raw[i].abs() < 1e6)) raw[i] = 0;
    }
    return whole;
  }

  /// Works out the curve and, at each border between two columns, how far up
  /// and down a round pen of radius [pen] reaches that goes along it.
  void _traceCurve(int n, double pen) {
    // Fine enough for the peaks of the highest tone, and for the pen.
    final fine = math.max(
      (_perPixel > 1 ? 2 * _perPixel : 4 * _perPixel).ceil(),
      (1.5 / pen).ceil(),
    );
    final step = _perPixel / fine;
    final reach = pen * fine;
    final near = reach.floor(), part = reach - near;
    final pad = near + 1;
    final count = n * fine + 2 * pad + 1;
    final start = _from - pad * step;
    final first = start.floor() - WaveCurve.before;
    final last = (start + (count - 1) * step).floor() + 1 + WaveCurve.after;
    final whole = _read(first, last - first + 1);
    if (_curve.length < count) _curve = Float32List(count);
    final y = _curve;
    WaveCurve.draw(_raw, start - first, step, y, count);
    final mid = _mid, half = _half;
    for (var i = 0; i < count; i++) {
      y[i] = mid - y[i] * half;
    }
    final rise = Float64List(near + 1);
    for (var j = 0; j <= near; j++) {
      final x = j / fine;
      rise[j] = math.sqrt(math.max(0, pen * pen - x * x));
    }
    final upper = _upper, lower = _lower;
    for (var c = 0; c <= n; c++) {
      final i = c * fine + pad;
      // The pen's sides, where it is no higher than the curve.
      final l = y[i - near] + (y[i - near - 1] - y[i - near]) * part;
      final r = y[i + near] + (y[i + near + 1] - y[i + near]) * part;
      var up = l < r ? l : r, down = l < r ? r : l;
      for (var j = -near; j <= near; j++) {
        final v = y[i + j], h = rise[j < 0 ? -j : j];
        if (v - h < up) up = v - h;
        if (v + h > down) down = v + h;
      }
      upper[c] = up;
      lower[c] = down;
    }
    if (whole) return;
    // These marks are the curve's, not the columns'.
    _spanned = double.nan;
    for (var c = 0; c < n; c++) {
      final at = (_from + c * _perPixel).floor() - first;
      final to = (_from + (c + 1) * _perPixel).floor() - first;
      if (_there[math.max(0, at - WaveCurve.before) ~/ _chunk] == 0 ||
          _there[(to + WaveCurve.after) ~/ _chunk] == 0) {
        _known[c] = 0;
      }
    }
  }

  /// The overview at each border between two columns: its max, min and RMS,
  /// joined from one bin's centre to the next, and whether it has data.
  void _traceOverview(int n, double perSec) {
    final wave = _wave!, bins = wave.bins, over = _over;
    final width = wave.duration.inMicroseconds / 1e6 / bins;
    final from =
        (_samples.originSecs +
                _from / _samples.rate -
                wave.start.inMicroseconds / 1e6) /
            width -
        0.5;
    final step = 1 / perSec / width;
    final rms = wave.rms;
    bool has(int i) => i >= 0 && i < bins && wave.filled[i] != 0;
    for (var c = 0; c <= n; c++) {
      final at = from + c * step;
      var a = at.floor(), b = a + 1;
      final t = at - a, nearest = t < 0.5 ? a : b;
      if (!has(a)) a = b;
      if (!has(b)) b = a;
      final o = c * 4;
      if (!has(nearest)) {
        over[o] = over[o + 1] = over[o + 2] = over[o + 3] = 0;
        continue;
      }
      over[o] = _mix(wave.max[a], wave.max[b], t);
      over[o + 1] = _mix(wave.min[a], wave.min[b], t);
      over[o + 2] = rms == null ? 0 : _mix(rms[a], rms[b], t);
      over[o + 3] = 1;
    }
  }

  /// Fills the meshes, column by column. [curve] is the part of the curve in
  /// the shape and [overview] that of the overview; [standIn] is how much of
  /// the latter shows where there are no samples. Nothing goes further than
  /// [room] from the zero line.
  void _shape(
    int n, {
    required bool columns,
    required double curve,
    required double pen,
    required double overview,
    required double standIn,
    required double room,
  }) {
    final px = 1 / _dpr, mid = _mid, half = _half;
    final highest = mid - room, lowest = mid + room;
    final melted = _melt >= 1;
    _bare.clear();
    _peaks.begin(n);
    _body.begin(melted ? 0 : n);
    double held(double y) =>
        y < highest ? highest : (y > lowest ? lowest : (y == y ? y : mid));
    final over = _over;
    for (var c = 0; c < n; c++) {
      final known = _known[c] != 0;
      final o = c * 4;
      // How much of the column is the overview's.
      final has =
          (known ? overview > 0 : standIn > 0) && over[o + 3] + over[o + 7] > 0;
      final share = has ? (known ? overview : 1.0) : 0.0;
      if (!known && !has) {
        _peaks.column(c, 0, 0, mid, mid, mid, mid, 0, px);
        if (!melted) _body.column(c, 0, 0, mid, mid, mid, mid, 0, px);
        _bareAt(c * px, px);
        continue;
      }
      var t0 = 0.0, t1 = 0.0, b0 = 0.0, b1 = 0.0, r0 = 0.0, r1 = 0.0;
      if (known) {
        if (columns) {
          var hi = _hi[c], lo = _lo[c];
          for (var d = 1; d - 0.5 < pen; d++) {
            // A thick pen on the columns beside covers part of this one.
            final part = math.min(1.0, pen - d + 0.5);
            var h = hi, l = lo;
            for (var by = c - d; by <= c + d; by += 2 * d) {
              if (by < 0 || by >= n || _known[by] == 0) continue;
              if (_hi[by] > h) h = _hi[by];
              if (_lo[by] < l) l = _lo[by];
            }
            hi += (h - hi) * part;
            lo += (l - lo) * part;
          }
          t0 = t1 = held(mid - hi * half - (pen - 0.5));
          b0 = b1 = held(mid - lo * half + (pen - 0.5));
          final rms = _rms[c] * half;
          r0 = r1 = rms == rms ? rms : 0;
        }
        if (curve > 0) {
          t0 = _mix(t0, held(_upper[c]), curve);
          t1 = _mix(t1, held(_upper[c + 1]), curve);
          b0 = _mix(b0, held(_lower[c]), curve);
          b1 = _mix(b1, held(_lower[c + 1]), curve);
        }
      }
      if (share > 0) {
        // A border past the overview's data takes the other side's.
        final p = over[o + 3] > 0 ? o : o + 4;
        final q = over[o + 7] > 0 ? o + 4 : o;
        t0 = _mix(t0, held(mid - over[p] * half), share);
        t1 = _mix(t1, held(mid - over[q] * half), share);
        b0 = _mix(b0, held(mid - over[p + 1] * half), share);
        b1 = _mix(b1, held(mid - over[q + 1] * half), share);
        r0 = _mix(r0, over[p + 2] * half, share);
        r1 = _mix(r1, over[q + 2] * half, share);
        if (!known && standIn < 1) _bareAt(c * px, px);
      }
      // A physical pixel tall at least, around its own middle.
      if (b0 - t0 < 1) {
        final m = (t0 + b0) / 2;
        t0 = m - 0.5;
        b0 = m + 0.5;
      }
      if (b1 - t1 < 1) {
        final m = (t1 + b1) / 2;
        t1 = m - 0.5;
        b1 = m + 0.5;
      }
      final strength = known ? 1.0 : standIn;
      final x0 = c.toDouble(), x1 = x0 + 1;
      _peaks.column(c, x0, x1, t0, t1, b0, b1, strength, px);
      if (melted) continue;
      // Plus and minus the RMS around zero, inside the peaks, a pixel thick
      // at least.
      r0 = r0 < 0.5 ? 0.5 : r0;
      r1 = r1 < 0.5 ? 0.5 : r1;
      double inside(double y, double t, double b) =>
          y < t ? t : (y > b ? b : y);
      final u0 = inside(mid - r0, t0, b0 - 1),
          v0 = inside(mid + r0, u0 + 1, b0);
      final u1 = inside(mid - r1, t1, b1 - 1),
          v1 = inside(mid + r1, u1 + 1, b1);
      _body.column(c, x0, x1, u0, u1, v0, v1, strength, px);
    }
  }

  void _bareAt(double x, double px) {
    if (_bare.isNotEmpty && _bare.last == x) {
      _bare.last = x + px;
    } else {
      _bare
        ..add(x)
        ..add(x + px);
    }
  }

  /// How much the dots show, how far they are from the first they show at to
  /// their full size, and how much the stems do, by the [_gap] between them.
  double get _dotsShow => _ease(_gap, 4, 8);
  double get _radius => _mix(1.4, 3, _ease(_gap, 4, 26));
  double get _stemsShow => _ease(_gap, 9, 18);

  void _placeDots() {
    _dotCount = 0;
    if (_dotsShow <= 0) {
      _stems.begin(0);
      return;
    }
    // One past each side, whose dot can reach into the view.
    final from = _from.floor(), to = (_from + _columns * _perPixel).ceil();
    if (_dots.length < (to - from + 1) * 2) {
      _dots = Float32List((to - from + 1) * 2);
    }
    final px = 1 / _dpr;
    for (var s = from; s <= to; s++) {
      final at = s - _first;
      if (!_isInTrack(s) || _there[at ~/ _chunk] == 0) continue;
      _dots[_dotCount * 2] = (s - _from) / _perPixel * px;
      _dots[_dotCount * 2 + 1] = _yOf(_raw[at]) * px;
      _dotCount++;
    }
    final stems = _stemsShow > 0 ? _dotCount : 0;
    _stems.begin(stems);
    for (var i = 0; i < stems; i++) {
      _stems.upright(
        i,
        _dots[i * 2] * _dpr,
        _mid,
        _dots[i * 2 + 1] * _dpr,
        math.max(1, _dpr),
        px,
      );
    }
  }

  double _yOf(double v) {
    final room = _height / 2 * _dpr - math.max(0.5, line / 2 * _dpr);
    return _mid - (v * _half).clamp(-room, room);
  }

  /// How strong the line is after the playhead: thinner than the bars, it
  /// says more to be read as well.
  static const double _restLine = 0.85;

  /// The ink of the peaks and of the body over them, so that the two
  /// together go evenly from the bars' colours to the line's.
  (Color, Color) _inks(WaveInk ink, double end) {
    final m = _melt;
    final p = _mix(ink.peaks.a, end, m);
    final both = _mix(1 - (1 - ink.peaks.a) * (1 - ink.body.a), end, m);
    final body = p >= 1 ? 0.0 : (1 - (1 - both) / (1 - p)).clamp(0.0, 1.0);
    return (ink.peaks.withValues(alpha: p), ink.body.withValues(alpha: body));
  }

  static int _dim(Color color, double by) =>
      color.withValues(alpha: color.a * by).toARGB32();

  /// Paints the shapes last made: in [played] what is before [playedX], in
  /// [rest] what is after. [baseline] is the ink of the zero line, where
  /// there is nothing else and under the stems.
  void paint(
    ui.Canvas canvas, {
    required double playedX,
    required WaveInk played,
    required WaveInk rest,
    required Color baseline,
  }) {
    final mid = _top + _height / 2;
    final (peaksBefore, bodyBefore) = _inks(played, 1);
    final (peaksAfter, bodyAfter) = _inks(rest, _restLine);
    canvas
      ..save()
      ..clipRect(Rect.fromLTWH(0, _top, _width, _height));
    final zero = _ease(_gap, 1, 8);
    if (zero > 0) {
      canvas.drawRect(
        Rect.fromLTRB(0, mid - 0.5, _width, mid + 0.5),
        Paint()..color = Color(_dim(baseline, zero)),
      );
    }
    if (zero < 1 && _bare.isNotEmpty) {
      final paint = Paint()..color = Color(_dim(baseline, 1 - zero));
      for (var i = 0; i < _bare.length; i += 2) {
        canvas.drawRect(
          Rect.fromLTRB(_bare[i], mid - 0.5, _bare[i + 1], mid + 0.5),
          paint,
        );
      }
    }
    // A sample is played once the playhead is on it.
    var before = 0;
    while (before < _dotCount && _dots[before * 2] <= playedX) {
      before++;
    }
    final stems = _stemsShow;
    if (stems > 0) {
      _stems.paint(canvas, (
        played: _dim(peaksBefore, 0.4 * stems),
        rest: _dim(peaksAfter, 0.4 * stems),
      ), before);
    }
    // The split on a physical pixel, so it does not blur across two.
    final split = (playedX * _dpr).round().clamp(0, _columns);
    _peaks.paint(canvas, (
      played: peaksBefore.toARGB32(),
      rest: peaksAfter.toARGB32(),
    ), split);
    _body.paint(canvas, (
      played: bodyBefore.toARGB32(),
      rest: bodyAfter.toARGB32(),
    ), split);
    if (_dotCount > 0) {
      final dot = Paint()
        ..strokeCap = StrokeCap.round
        ..strokeWidth = _radius * 2;
      void dots(int from, int to, Color color) {
        if (to <= from) return;
        canvas.drawRawPoints(
          ui.PointMode.points,
          Float32List.sublistView(_dots, from * 2, to * 2),
          dot..color = color,
        );
      }

      dots(0, before, played.body.withValues(alpha: _dotsShow));
      dots(before, _dotCount, rest.body.withValues(alpha: _dotsShow));
    }
    canvas.restore();
  }

  /// Whether the track has a sample [n]: around it all reads as silence.
  bool _isInTrack(int n) => n >= 0 && n < (_samples.length ?? n + 1);

  /// Whether a sample is wide enough to be pointed at.
  bool get _pointable => _gap >= 1;

  /// The sample nearest to [x], its value and where it stands; null where
  /// samples are too narrow to point at, or not there.
  ({int number, double value, Offset at})? sampleAt(double x) {
    if (!_shows || !_pointable) return null;
    final number = (_from + x * _dpr * _perPixel).round();
    final i = number - _first;
    if (i < 0 || i >= _raw.length || _there[i ~/ _chunk] == 0) return null;
    if (!_isInTrack(number)) return null;
    return (
      number: number,
      value: _raw[i],
      at: Offset((number - _from) / _perPixel / _dpr, _yOf(_raw[i]) / _dpr),
    );
  }

  /// The loudest peak, 0 to 1, of the samples from [t0] to [t1] (seconds of
  /// the track); null where they are not all there, or the overview is what
  /// shows.
  double? peakBetween(double t0, double t1) {
    if (!_shows) return null;
    final rate = _samples.rate, origin = _samples.originSecs;
    final first = ((t0 - origin) * rate).round();
    final end = math.max(first + 1, ((t1 - origin) * rate).round());
    final span = _samples.span(first, end);
    return span == null ? null : math.max(span.hi.abs(), span.lo.abs());
  }

  /// The radius of a ring around the dot of a sample pointed at.
  double get ringRadius => _mix(3, 5.5, _ease(_gap, 1, 26));

  void dispose() {
    _peaks.dispose();
    _body.dispose();
    _stems.dispose();
  }
}
