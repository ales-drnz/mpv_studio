import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';

/// A line through measured points, and the wash between it and a level.
///
/// In the browser both are meshes: its renderer fills a path of hundreds
/// of points on the processor, again for each reading. Elsewhere the
/// graphics card fills the paths itself. Both look alike.
class Polyline {
  /// The points of [xy], x and y in turn, left to right, on a canvas with
  /// [dpr] physical pixels to the logical one.
  Polyline(this.xy, this.dpr, {this.mesh = kIsWeb});

  final Float32List xy;
  final double dpr;
  final bool mesh;

  int get _length => xy.length ~/ 2;

  late final Path _path = _outline();

  Path _outline() {
    final path = Path()..moveTo(xy[0], xy[1]);
    for (var i = 2; i < xy.length; i += 2) {
      path.lineTo(xy[i], xy[i + 1]);
    }
    return path;
  }

  /// Draws the line [width] wide, its corners round. [color] is opaque: a
  /// mesh covers its corners twice.
  void paintLine(Canvas canvas, Color color, double width) {
    if (_length < 2) return;
    if (mesh) return _lineMesh(width).paint(canvas, color);
    canvas.drawPath(
      _path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = width
        ..strokeJoin = StrokeJoin.round,
    );
  }

  /// Fills the area between the line and the level [foot]. The line goes
  /// over it.
  void paintWash(Canvas canvas, Color color, double foot) {
    if (_length < 2) return;
    if (mesh) return _washMesh(foot).paint(canvas, color);
    canvas.drawPath(
      Path.from(_path)
        ..lineTo(xy[xy.length - 2], foot)
        ..lineTo(xy[0], foot)
        ..close(),
      Paint()..color = color,
    );
  }

  _Triangles _washMesh(double foot) {
    final px = 1 / dpr, n = _length;
    // Where the line goes through its foot, the wash changes side.
    bool crosses(int i) => (xy[i * 2 - 1] - foot) * (xy[i * 2 + 1] - foot) < 0;
    var sets = n + 2;
    for (var i = 1; i < n; i++) {
      if (crosses(i)) sets += 2;
    }
    final out = _Triangles(sets * 4, (sets - 1) * 18);
    // Its edge along the line is under the line, which smooths it.
    void set(double x, double y, double cover, {required bool over}) {
      final up = over ? px / 2 : -px / 2;
      final tall = (foot - y).abs();
      final thin = tall < px;
      final inner = thin ? (y + foot) / 2 : y + up;
      final full = cover * (thin ? tall / px : 1.0);
      final from = out.length;
      out
        ..vertex(x, y - up, 0)
        ..vertex(x, inner, full)
        ..vertex(x, thin ? inner : foot - up, full)
        ..vertex(x, foot + up, 0);
      if (from > 0) out.strip(from - 4, from);
    }

    final left = xy[0], right = xy[n * 2 - 2], last = xy[n * 2 - 1];
    // The upright sides cover a part of a pixel too.
    set(left - px / 2, xy[1], 0, over: xy[1] <= foot);
    set(left + px / 2, xy[1], 1, over: xy[1] <= foot);
    for (var i = 1; i < n; i++) {
      final x = xy[i * 2], y = xy[i * 2 + 1];
      if (crosses(i)) {
        final x0 = xy[i * 2 - 2], y0 = xy[i * 2 - 1];
        final at = x0 + (x - x0) * (foot - y0) / (y - y0);
        set(at, foot, 0, over: y0 <= foot);
        set(at, foot, 0, over: y <= foot);
      }
      if (i < n - 1) set(x, y, 1, over: y <= foot);
    }
    set(right - px / 2, last, 1, over: last <= foot);
    set(right + px / 2, last, 0, over: last <= foot);
    return out;
  }

  /// The cosine of the sharpest turn drawn without a corner of its own.
  static const double _gentle = 0.94;

  _Triangles _lineMesh(double width) {
    final px = 1 / dpr, n = _length;
    // Across the line: nothing, then all of it, a pixel further in.
    final outer = (width + px) / 2, inner = math.max(0.0, (width - px) / 2);
    final full = math.min(1.0, width / px);
    // A sharp corner takes two sets of four and a fan of eleven at most.
    final out = _Triangles((n + 2) * 19, (n + 1) * 18 + n * 36);

    // Four points across the line at (x, y), along (nx, ny).
    int set(double x, double y, double nx, double ny, double cover) {
      final at = out.length;
      out
        ..vertex(x - nx * outer, y - ny * outer, 0)
        ..vertex(x - nx * inner, y - ny * inner, cover)
        ..vertex(x + nx * inner, y + ny * inner, cover)
        ..vertex(x + nx * outer, y + ny * outer, 0);
      return at;
    }

    var last = -1;
    var x = xy[0], y = xy[1];
    // The way the line comes from.
    var ux = 0.0, uy = 0.0;
    for (var i = 1; i < n; i++) {
      final toX = xy[i * 2], toY = xy[i * 2 + 1];
      final dx = toX - x, dy = toY - y;
      final far = math.sqrt(dx * dx + dy * dy);
      if (far < 1e-6) continue;
      final vx = dx / far, vy = dy / far;
      if (last < 0) {
        final end = set(x - vx * px / 2, y - vy * px / 2, -vy, vx, 0);
        last = set(x + vx * px / 2, y + vy * px / 2, -vy, vx, full);
        out.strip(end, last);
      } else {
        final cos = ux * vx + uy * vy;
        if (cos > _gentle) {
          final at = set(
            x,
            y,
            -(uy + vy) / (1 + cos),
            (ux + vx) / (1 + cos),
            full,
          );
          out.strip(last, at);
          last = at;
        } else {
          out.strip(last, set(x, y, -uy, ux, full));
          // The gap is on the side away from the turn.
          final turn = ux * vy - uy * vx;
          final side = turn > 0 ? -1.0 : 1.0;
          _corner(
            out,
            x,
            y,
            -uy * side,
            ux * side,
            math.atan2(turn, cos),
            inner,
            outer,
            full,
          );
          last = set(x, y, -vy, vx, full);
        }
      }
      ux = vx;
      uy = vy;
      x = toX;
      y = toY;
    }
    if (last < 0) return out;
    final near = set(x - ux * px / 2, y - uy * px / 2, -uy, ux, full);
    out
      ..strip(last, near)
      ..strip(near, set(x + ux * px / 2, y + uy * px / 2, -uy, ux, 0));
    return out;
  }

  /// Rounds the corner at (x, y), from (nx, ny) through [angle].
  static void _corner(
    _Triangles out,
    double x,
    double y,
    double nx,
    double ny,
    double angle,
    double inner,
    double outer,
    double full,
  ) {
    final steps = (angle.abs() / (math.pi / 4)).ceil();
    final cos = math.cos(angle / steps), sin = math.sin(angle / steps);
    // Its centre a little inside the line, so no seam shows there.
    final half = math.cos(angle / 2), over = math.sin(angle / 2);
    final inset = math.min(inner, 0.5 * (outer - inner));
    final centre = out.length;
    out.vertex(
      x - (nx * half - ny * over) * inset,
      y - (nx * over + ny * half) * inset,
      full,
    );
    var cx = nx, cy = ny;
    for (var i = 0; i <= steps; i++) {
      out
        ..vertex(x + cx * inner, y + cy * inner, full)
        ..vertex(x + cx * outer, y + cy * outer, 0);
      if (i > 0) {
        final a = centre + i * 2 - 1;
        out
          ..triangle(centre, a, a + 2)
          ..triangle(a, a + 1, a + 2)
          ..triangle(a + 1, a + 3, a + 2);
      }
      final rx = cx * cos - cy * sin;
      cy = cx * sin + cy * cos;
      cx = rx;
    }
  }
}

/// Triangles that share their corners, each covering a part of its pixel.
class _Triangles {
  _Triangles(int vertices, int indices)
    : _at = Float32List(vertices * 2),
      _cover = Float32List(vertices),
      _indices = Uint16List(indices);

  final Float32List _at, _cover;
  final Uint16List _indices;
  int length = 0;
  int _used = 0;

  void vertex(double x, double y, double cover) {
    _at[length * 2] = x;
    _at[length * 2 + 1] = y;
    _cover[length++] = cover;
  }

  void triangle(int a, int b, int c) {
    _indices[_used] = a;
    _indices[_used + 1] = b;
    _indices[_used + 2] = c;
    _used += 3;
  }

  /// Joins two sets of four vertices, from [a] and from [b].
  void strip(int a, int b) {
    for (var i = 0; i < 3; i++) {
      triangle(a + i, a + i + 1, b + i);
      triangle(a + i + 1, b + i + 1, b + i);
    }
  }

  void paint(Canvas canvas, Color color) {
    if (_used == 0) return;
    final argb = color.toARGB32();
    final rgb = argb & 0xFFFFFF, alpha = argb >>> 24;
    final colors = Int32List(length);
    for (var i = 0; i < length; i++) {
      colors[i] = (_cover[i] * alpha).round() << 24 | rgb;
    }
    final vertices = ui.Vertices.raw(
      ui.VertexMode.triangles,
      Float32List.sublistView(_at, 0, length * 2),
      colors: colors,
      indices: Uint16List.sublistView(_indices, 0, _used),
    );
    canvas.drawVertices(vertices, BlendMode.dst, Paint());
    vertices.dispose();
  }
}
