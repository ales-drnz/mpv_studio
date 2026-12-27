import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import 'waveform_detail.dart';
import 'waveform_samples.dart';
import 'waveform_shape.dart';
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

/// A picture of meshes laid over each other.
///
/// The JavaScript build would stop for a second to take it from the
/// graphics card, so there its pixels are worked out here, a few
/// milliseconds at a time between the frames, and [image] is null until
/// they are ready. The WebAssembly one would stop as long to hand such
/// pixels over, and keeps what the graphics card drew.
class _Still {
  _Still(this._layers, this._rows, double dpr, {required bool drawn}) {
    drawn ? _draw(dpr) : _work();
  }

  final List<(WaveMesh, Color)> _layers;
  final int _rows;
  late final int _columns = _layers.first.$1.columns;
  late Uint32List? _pixels = Uint32List(_columns * _rows);
  int _layer = 0, _slice = 0;
  Timer? _next;
  bool _dropped = false;

  ui.Image? image;

  static const int _slotMs = 3;

  void _draw(double dpr) {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)..scale(dpr);
    for (final (mesh, color) in _layers) {
      mesh.paint(canvas, color, left: 0, right: double.infinity);
    }
    final picture = recorder.endRecording();
    image = picture.toImageSync(_columns, _rows);
    picture.dispose();
  }

  void _work() {
    final pixels = _pixels!;
    final clock = Stopwatch()..start();
    while (_layer < _layers.length) {
      final (mesh, color) = _layers[_layer];
      _slice = mesh.fill(pixels, _rows, color.toARGB32(), _slice, 16);
      if (mesh.isPast(_slice)) {
        _layer++;
        _slice = 0;
      }
      if (clock.elapsedMilliseconds >= _slotMs) {
        _next = Timer(const Duration(milliseconds: 4), _work);
        return;
      }
    }
    ui.decodeImageFromPixels(
      pixels.buffer.asUint8List(),
      _columns,
      _rows,
      ui.PixelFormat.rgba8888,
      (made) => _dropped ? made.dispose() : image = made,
    );
    _pixels = null;
  }

  void dispose() {
    _dropped = true;
    _next?.cancel();
    image?.dispose();
  }
}

/// The colours of the envelope on one side of the playhead.
typedef WaveInk = ({Color body, Color peaks});

/// The envelope of a view, in logical pixels: [peaks] fills from each
/// moment's max down to its min, [body] from plus to minus its RMS (inside
/// the peaks; null without RMS), [unknown] is the baseline under bins not
/// decoded yet.
///
/// Zoomed out, where a physical pixel covers one bin or more, the shapes
/// take their columns from [waveColumns]. Zoomed in, where a bin is wider
/// than a pixel, each bin is a point at its centre joined to the next by a
/// straight segment: the measured values, nothing made up between them,
/// and no staircase.
class WaveEnvelope {
  WaveEnvelope({
    required this.peaks,
    required this.body,
    required this.unknown,
    required this.perBin,
  });

  final WaveShape peaks;
  final WaveShape? body;
  final Path unknown;

  /// Whether the view is zoomed past one bin a pixel (joined bin points).
  final bool perBin;

  static WaveEnvelope get empty => WaveEnvelope(
    peaks: WavePath(),
    body: null,
    unknown: Path(),
    perBin: false,
  );

  void _paintShapes(Canvas canvas, WaveInk ink, double left, double right) {
    final b = body;
    peaks.paint(
      canvas,
      b == null ? ink.body : ink.peaks,
      left: left,
      right: right,
    );
    b?.paint(canvas, ink.body, left: left, right: right);
  }

  /// The view as a picture in each side's colours, once it stands still.
  final Map<WaveInk, _Still> _stills = {};
  int _paints = 0;

  /// The frames after which a view counts as still. One that moves is
  /// another envelope at every frame, and never gets that far.
  static const int _settled = 3;

  /// The widest picture kept, which every graphics card can hold.
  static const int _widest = 8192;

  /// Whether the graphics card draws the picture of a still view.
  @visibleForTesting
  static bool drawsStills = kIsWasm;

  /// The picture of the view in [ink], started on once the view is still.
  /// Only a mesh gains by it: its thousands of triangles go to the graphics
  /// card again at every frame, and a picture once.
  ui.Image? _still(WaveInk ink, Rect bounds, double dpr) {
    final peaks = this.peaks, body = this.body;
    if (peaks is! WaveMesh || _paints <= _settled) return null;
    final rows = (bounds.bottom * dpr).ceil();
    if (peaks.columns > _widest || rows > _widest) return null;
    // A change of theme leaves the old colours behind.
    if (_stills.length > 2 && !_stills.containsKey(ink)) _dropStills();
    final still = _stills[ink] ??= _Still(
      [
        if (body is WaveMesh) ...[
          (peaks, ink.peaks),
          (body, ink.body),
        ] else
          (peaks, ink.body),
      ],
      rows,
      dpr,
      drawn: drawsStills,
    );
    return still.image;
  }

  /// Whether a picture stands for the view by now.
  @visibleForTesting
  bool get isStill =>
      _stills.isNotEmpty && _stills.values.every((s) => s.image != null);

  /// Paints what shows of the envelope in [clip], a part of [bounds] whose
  /// sides are on physical pixels.
  void _paint(Canvas canvas, Rect clip, Rect bounds, WaveInk ink, double dpr) {
    if (clip.width <= 0) return;
    final still = _still(ink, bounds, dpr);
    if (still != null) {
      final from = Rect.fromLTRB(
        clip.left * dpr,
        0,
        math.min(clip.right * dpr, still.width.toDouble()),
        still.height.toDouble(),
      );
      canvas.drawImageRect(
        still,
        from,
        Rect.fromLTRB(from.left / dpr, 0, from.right / dpr, from.bottom / dpr),
        // A pixel to a pixel.
        Paint()..filterQuality = FilterQuality.none,
      );
      return;
    }
    canvas
      ..save()
      ..clipRect(clip);
    _paintShapes(canvas, ink, clip.left, clip.right);
    canvas.restore();
  }

  void _dropStills() {
    for (final still in _stills.values) {
      still.dispose();
    }
    _stills.clear();
  }

  void dispose() {
    _dropStills();
    peaks.dispose();
    body?.dispose();
  }
}

/// The y of a sample value [v] in `[-1, 1]` on a lane centred at [mid]
/// with full scale [half] pixels away: linear, full scale at the edges.
double _y(double v, double mid, double half) => mid - v.clamp(-1.0, 1.0) * half;

/// Builds the [WaveEnvelope] of [wave] in a [width] wide lane from [top]
/// down [height] pixels, viewing [visibleSecs] from absolute second
/// [viewStart], at [dpr]. Full scale sits [margin] pixels inside the
/// lane's edges. The shapes are meshes with [mesh], and paths without.
WaveEnvelope buildWaveEnvelope(
  WaveformData wave, {
  required double viewStart,
  required double visibleSecs,
  required double width,
  required double top,
  required double height,
  double dpr = 1,
  double margin = 2,
  bool mesh = kIsWeb,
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
  final columns = (width * dpr).ceil();
  WaveShape shape() => mesh ? WaveMesh(px, columns) : WavePath();
  final peaks = shape(), unknown = Path();
  final body = wave.rms == null ? null : shape();

  // A run of drawable points: x, the max's and min's y, the RMS body's
  // top and bottom y.
  final xs = <double>[], ys = <double>[], yl = <double>[];
  final bt = <double>[], bb = <double>[];
  void flush() {
    if (xs.isEmpty) return;
    peaks.addRun(xs, ys, yl);
    body?.addRun(xs, bt, bb);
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

/// Keeps the last [WaveEnvelope] built, so its shapes are made once for a
/// view and a size and the playhead's frames only paint them. Held by the
/// meter's state across its painters.
class WaveEnvelopeCache {
  WaveformData? _wave;
  double _viewStart = double.nan, _visibleSecs = double.nan;
  double _width = double.nan, _top = double.nan, _height = double.nan;
  double _dpr = double.nan, _margin = double.nan;
  WaveEnvelope? _envelope;

  /// How many times the envelope was built: for tests.
  @visibleForTesting
  int builds = 0;

  WaveDetail? _detail;

  /// The drawing of [samples], whose buffers and shapes are kept as well.
  WaveDetail detailOf(WaveformSamples samples) =>
      _detail = WaveDetail.of(samples, _detail);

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
    _envelope?.dispose();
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

  void dispose() {
    _envelope?.dispose();
    _envelope = null;
    _detail?.dispose();
    _detail = null;
  }
}

/// Paints [env] with the part left of [playedX] in the [played] colours and
/// the rest in the [rest] ones: the shapes stay as they are, only the split
/// moves with the playhead. Without an RMS body the peaks take the body's
/// colour.
void paintWaveEnvelope(
  Canvas canvas,
  WaveEnvelope env, {
  required Rect bounds,
  required double playedX,
  required double dpr,
  required WaveInk played,
  required WaveInk rest,
  required Paint unknown,
}) {
  canvas.drawPath(env.unknown, unknown);
  // The split on a physical pixel, so it does not blur across two.
  final split = ((playedX * dpr).round() / dpr).clamp(
    bounds.left,
    bounds.right,
  );
  env._paints++;
  final Rect(:left, :top, :right, :bottom) = bounds;
  env
    .._paint(
      canvas,
      Rect.fromLTRB(left, top, split, bottom),
      bounds,
      played,
      dpr,
    )
    .._paint(
      canvas,
      Rect.fromLTRB(split, top, right, bottom),
      bounds,
      rest,
      dpr,
    );
}
