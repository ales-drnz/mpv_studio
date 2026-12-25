import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';

/// A filled shape of the envelope, in logical pixels.
///
/// A mesh in the browser, whose renderer fills an outline of thousands of
/// points on the processor: 150 ms a frame at 4K. A path elsewhere, where
/// the graphics card fills it and a mesh only costs more. Both look alike.
abstract class WaveShape {
  /// Adds the shape between the points [tops] and [bottoms] at [xs], left
  /// to right, joined by straight segments.
  void addRun(List<double> xs, List<double> tops, List<double> bottoms);

  /// Paints at least what shows between [left] and [right].
  void paint(
    Canvas canvas,
    Color color, {
    double left = double.negativeInfinity,
    double right = double.infinity,
  });

  void dispose();
}

/// A [WaveShape] drawn as its outline.
class WavePath extends WaveShape {
  final Path path = Path();

  /// One polygon a run: the top edge left to right, the bottom edge back.
  @override
  void addRun(List<double> xs, List<double> tops, List<double> bottoms) {
    path.moveTo(xs.first, tops.first);
    for (var k = 1; k < xs.length; k++) {
      path.lineTo(xs[k], tops[k]);
    }
    for (var k = xs.length - 1; k >= 0; k--) {
      path.lineTo(xs[k], bottoms[k]);
    }
    path.close();
  }

  @override
  void paint(
    Canvas canvas,
    Color color, {
    double left = double.negativeInfinity,
    double right = double.infinity,
  }) => canvas.drawPath(path, Paint()..color = color);

  @override
  void dispose() {}
}

/// Neighbouring columns of a shape, between [left] and [right], as
/// triangles: their corners, and how much of a pixel is covered at each.
class _Mesh {
  _Mesh(this.left, this.right, this.corners, this.cover, this.indices);

  final double left, right;
  final Float32List corners, cover;
  final Uint16List indices;

  /// The mesh in each colour drawn. The colour is in the mesh, since some
  /// renderers leave out the paint's where a mesh has its own.
  final Map<int, ui.Vertices> _inked = {};

  ui.Vertices inked(int argb) => _inked[argb] ??= _ink(argb);

  ui.Vertices _ink(int argb) {
    final rgb = argb & 0xFFFFFF, alpha = argb >>> 24;
    final colors = Int32List(cover.length);
    for (var i = 0; i < colors.length; i++) {
      colors[i] = (cover[i] * alpha).round() << 24 | rgb;
    }
    return ui.Vertices.raw(
      ui.VertexMode.triangles,
      corners,
      colors: colors,
      indices: indices,
    );
  }

  void dispose() {
    for (final vertices in _inked.values) {
      vertices.dispose();
    }
    _inked.clear();
  }
}

/// A [WaveShape] cut into slices: each lies within one physical pixel
/// column, covers a part of its width and has straight edges.
///
/// Its edges are smooth by themselves: down each column the opacity follows
/// the part of each pixel the shape covers.
class WaveMesh extends WaveShape {
  WaveMesh(this.columnWidth, this.columns);

  /// Logical width of one column: one physical pixel.
  final double columnWidth;

  /// How many columns the view has.
  final int columns;

  /// The column of each slice, left to right.
  Int32List _columns = Int32List(256);

  /// The five numbers of each slice: the part of the column it covers,
  /// then the extents of its upper and lower edges.
  Float64List _slices = Float64List(256 * _stride);
  static const int _stride = 5;
  int _count = 0;

  /// Adds to column [c], the last one or one after it, a slice covering
  /// [part] of its width, whose edges run from [t0] to [t1] and from [b0]
  /// to [b1].
  void _add(int c, double part, double t0, double t1, double b0, double b1) {
    if (_count == _columns.length) {
      _columns = Int32List(_count * 2)..setAll(0, _columns);
      _slices = Float64List(_count * 2 * _stride)..setAll(0, _slices);
    }
    final s = _count * _stride;
    _columns[_count++] = c;
    _slices[s] = part;
    _slices[s + 1] = math.min(t0, t1);
    _slices[s + 2] = math.max(t0, t1);
    _slices[s + 3] = math.min(b0, b1);
    _slices[s + 4] = math.max(b0, b1);
  }

  @override
  void addRun(List<double> xs, List<double> tops, List<double> bottoms) {
    for (var k = 1; k < xs.length; k++) {
      _addSpan(
        xs[k - 1],
        xs[k],
        tops[k - 1],
        tops[k],
        bottoms[k - 1],
        bottoms[k],
      );
    }
  }

  /// Adds the span between [x0] and [x1], whose edges run straight from
  /// [t0] to [t1] and from [b0] to [b1].
  void _addSpan(
    double x0,
    double x1,
    double t0,
    double t1,
    double b0,
    double b1,
  ) {
    if (x1 <= x0) return;
    final w = columnWidth;
    final from = math.max(0, (x0 / w).floor());
    final to = math.min(columns, (x1 / w).ceil());
    for (var c = from; c < to; c++) {
      final l = math.max(x0, c * w), r = math.min(x1, (c + 1) * w);
      // Rounding can leave a sliver in the column beside.
      if (r - l < w * 1e-6) continue;
      final p = (l - x0) / (x1 - x0), q = (r - x0) / (x1 - x0);
      _add(
        c,
        (r - l) / w,
        t0 + (t1 - t0) * p,
        t0 + (t1 - t0) * q,
        b0 + (b1 - b0) * p,
        b0 + (b1 - b0) * q,
      );
    }
  }

  /// How much of the pixel centred on [y] in column [column] the shape
  /// covers, 0 to 1.
  @visibleForTesting
  double coverAt(int column, double y) {
    var first = 0;
    while (first < _count && _columns[first] < column) {
      first++;
    }
    if (first == _count || _columns[first] != column) return 0;
    return _cover(first, _endOf(first), y);
  }

  /// The slice after the last one in the column of slice [first].
  int _endOf(int first) {
    var end = first;
    while (end < _count && _columns[end] == _columns[first]) {
      end++;
    }
    return end;
  }

  double _cover(int first, int end, double y) {
    var cover = 0.0;
    for (var s = first * _stride; s < end * _stride; s += _stride) {
      final inside =
          _past(y, _slices[s + 1], _slices[s + 2]) -
          _past(y, _slices[s + 3], _slices[s + 4]);
      if (inside > 0) cover += inside * _slices[s];
    }
    return cover > 1 ? 1 : cover;
  }

  /// Half the height over which an edge that runs over [run] pixels within
  /// its slice crosses a pixel. The cover of a pixel is the edge's extent
  /// averaged over the pixel's height; a straight ramp of the same spread
  /// stands for it, exact for a level edge.
  double _reach(double run) =>
      math.sqrt(run * run + columnWidth * columnWidth) / 2;

  /// How much of the pixel centred on [y] lies below an edge that runs
  /// between [from] and [to].
  double _past(double y, double from, double to) {
    final half = _reach(to - from);
    final at = (y - (from + to) / 2 + half) / (2 * half);
    return at <= 0 ? 0 : (at >= 1 ? 1 : at);
  }

  /// Lays the shape in [argb] over [pixels], premultiplied RGBA in rows of
  /// [columns] and [rows] of them, from slice [first] on and for as many
  /// columns as [budget]. Returns the slice to go on from.
  int fill(Uint32List pixels, int rows, int argb, int first, int budget) {
    final alpha = (argb >>> 24) / 255;
    final r = argb >> 16 & 0xFF, g = argb >> 8 & 0xFF, b = argb & 0xFF;
    // [cover] of the ink over [under].
    int over(int under, double cover) {
      final a = cover * alpha, rest = 1 - a;
      int mix(int ink, int shift) =>
          (ink * a + (under >> shift & 0xFF) * rest).round() << shift;
      return mix(r, 0) | mix(g, 8) | mix(b, 16) | mix(255, 24);
    }

    // The last pixel covered whole, which most are like.
    var under = 0, whole = over(0, 1);
    var s = first;
    for (var done = 0; s < _count && done < budget; done++) {
      final end = _endOf(s), c = _columns[s];
      // Where the column starts and ends, and between which heights it is
      // covered whole.
      var top = double.infinity, bottom = double.negativeInfinity;
      var from = double.negativeInfinity, to = double.infinity;
      var parts = 0.0;
      for (var e = s * _stride; e < end * _stride; e += _stride) {
        final t0 = _slices[e + 1], t1 = _slices[e + 2];
        final b0 = _slices[e + 3], b1 = _slices[e + 4];
        final up = (t0 + t1) / 2, down = (b0 + b1) / 2;
        final upReach = _reach(t1 - t0), downReach = _reach(b1 - b0);
        top = math.min(top, up - upReach);
        from = math.max(from, up + upReach);
        to = math.min(to, down - downReach);
        bottom = math.max(bottom, down + downReach);
        parts += _slices[e];
      }
      final w = columnWidth;
      final last = math.min(rows, (bottom / w).ceil() + 1);
      for (var y = math.max(0, (top / w).floor() - 1); y < last; y++) {
        final at = y * columns + c, middle = (y + 0.5) * w;
        final pixel = pixels[at];
        if (parts > 0.9999 && middle >= from && middle <= to) {
          if (pixel != under) whole = over(under = pixel, 1);
          pixels[at] = whole;
          continue;
        }
        final cover = _cover(s, end, middle);
        if (cover > 0) pixels[at] = over(pixel, cover);
      }
      s = end;
    }
    return s;
  }

  /// Whether [slice] is past the last one.
  bool isPast(int slice) => slice >= _count;

  /// The columns of one mesh. The two sides of the playhead each draw the
  /// meshes they show, so only the one under it is drawn twice.
  static const int _meshColumns = 128;

  late final List<_Mesh> _meshes = _build();

  List<_Mesh> _build() {
    final out = <_Mesh>[];
    for (var first = 0; first < _count;) {
      final from = _columns[first] - _columns[first] % _meshColumns;
      var end = first;
      while (end < _count && _columns[end] < from + _meshColumns) {
        end++;
      }
      out.add(_mesh(from, first, end));
      first = end;
    }
    return out;
  }

  /// The mesh of the slices from [first] up to [end], whose columns start
  /// at [from].
  _Mesh _mesh(int from, int first, int end) {
    // Each slice starts and ends two edges: the heights where the cover of
    // its column changes its slope.
    final most = (end - first) * 4;
    final corners = Float32List(most * 4), cover = Float32List(most * 2);
    final indices = Uint16List(most * 6);
    final stops = Float64List(most);
    var v = 0, k = 0;
    for (var s = first; s < end;) {
      final to = _endOf(s);
      var n = 0;
      for (var e = s * _stride; e < to * _stride; e += _stride) {
        for (var edge = 1; edge < _stride; edge += 2) {
          final a = _slices[e + edge], b = _slices[e + edge + 1];
          final mid = (a + b) / 2, half = _reach(b - a);
          for (var y = mid - half, i = 0; i < 2; y = mid + half, i++) {
            var at = n++;
            for (; at > 0 && stops[at - 1] > y; at--) {
              stops[at] = stops[at - 1];
            }
            stops[at] = y;
          }
        }
      }
      final x0 = _columns[s] * columnWidth, x1 = x0 + columnWidth;
      for (var i = 0; i < n; i++, v += 2) {
        final y = stops[i];
        corners[v * 2] = x0;
        corners[v * 2 + 1] = y;
        corners[v * 2 + 2] = x1;
        corners[v * 2 + 3] = y;
        cover[v] = cover[v + 1] = _cover(s, to, y);
        if (i == 0) continue;
        indices[k++] = v - 2;
        indices[k++] = v - 1;
        indices[k++] = v;
        indices[k++] = v - 1;
        indices[k++] = v + 1;
        indices[k++] = v;
      }
      s = to;
    }
    return _Mesh(
      from * columnWidth,
      (from + _meshColumns) * columnWidth,
      corners,
      cover,
      Uint16List.sublistView(indices, 0, k),
    );
  }

  @override
  void paint(
    Canvas canvas,
    Color color, {
    double left = double.negativeInfinity,
    double right = double.infinity,
  }) {
    final argb = color.toARGB32();
    for (final mesh in _meshes) {
      if (mesh.right <= left || mesh.left >= right) continue;
      canvas.drawVertices(mesh.inked(argb), BlendMode.dst, Paint());
    }
  }

  @override
  void dispose() {
    for (final mesh in _meshes) {
      mesh.dispose();
    }
  }
}
