import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

/// The colours of a shape before and after the playhead, as ARGB.
typedef DetailInk = ({int played, int rest});

/// One shape of the detail as triangles: a slice for each physical pixel
/// column, whose upper and lower edges run straight across it.
///
/// Built anew at every frame of a view that runs, so its buffers stay from
/// one to the next. Measured at 2400 columns, two shapes a frame: half the
/// time of a path in Dart, and as fast to draw; a line for each column takes
/// 17 ms to draw with Impeller.
///
/// Its edges are smooth by themselves: down each column the opacity follows
/// the part of each pixel the shape covers.
class DetailMesh {
  static const int _corners = 8, _indices = 18;

  /// What 16 bits can number.
  static const int _most = 65536 ~/ _corners;

  Float32List _at = Float32List(0);
  Float32List _cover = Float32List(0);
  Int32List _colors = Int32List(0);
  int _count = 0;

  /// The triangles of a slice, the same for every mesh.
  static Uint16List _order = Uint16List(0);

  static const List<int> _pattern = [
    0, 1, 2, 1, 3, 2, //
    2, 3, 4, 3, 5, 4,
    4, 5, 6, 5, 7, 6,
  ];

  static Uint16List _orderOf(int slices) {
    if (_order.length < slices * _indices) {
      final room = math.min(_most, math.max(1024, slices * 2));
      _order = Uint16List(room * _indices);
      for (var s = 0, i = 0; s < room; s++) {
        for (final corner in _pattern) {
          _order[i++] = s * _corners + corner;
        }
      }
    }
    return Uint16List.sublistView(_order, 0, slices * _indices);
  }

  /// Makes room for [slices], all of which are to be set.
  void begin(int slices) {
    _count = slices;
    _drop();
    if (_cover.length >= slices * _corners) return;
    _at = Float32List(slices * _corners * 2);
    _cover = Float32List(slices * _corners);
    _colors = Int32List(slices * _corners);
  }

  /// Sets slice [s] to the column from [x0] to [x1], in units of [px], with
  /// an upper edge from [t0] to [t1] and a lower one from [b0] to [b1],
  /// [strength] of it showing. All but [px] in physical pixels.
  void column(
    int s,
    double x0,
    double x1,
    double t0,
    double t1,
    double b0,
    double b1,
    double strength,
    double px,
  ) {
    // An edge's part of a pixel grows down the column as the edge crosses
    // it: over the edge's own run, and never less than the pixel.
    final up = t1 - t0, down = b1 - b0;
    final a = up == 0 ? 0.5 : math.sqrt(up * up + 1) / 2;
    final b = down == 0 ? 0.5 : math.sqrt(down * down + 1) / 2;
    final top = (t0 + t1) / 2, bottom = (b0 + b1) / 2;
    final y0 = math.min(top - a, bottom - b);
    final y3 = math.max(top + a, bottom + b);
    var y1 = top + a, y2 = bottom - b;
    var c1 = 1.0, c2 = 1.0;
    if (y1 > y2) {
      // Thinner than its edges: nowhere is a pixel covered whole.
      y1 = math.max(top - a, bottom - b);
      y2 = math.min(top + a, bottom + b);
      if (y1 > y2) y1 = y2 = (y1 + y2) / 2;
      double past(double y, double mid, double reach) {
        final at = (y - mid + reach) / (2 * reach);
        return at <= 0 ? 0 : (at >= 1 ? 1 : at);
      }

      c1 = math.max(0, past(y1, top, a) - past(y1, bottom, b));
      c2 = math.max(0, past(y2, top, a) - past(y2, bottom, b));
    }
    c1 *= strength;
    c2 *= strength;
    final at = _at, cover = _cover;
    final p = s * _corners * 2, c = s * _corners;
    final l = x0 * px, r = x1 * px;
    at[p] = at[p + 4] = at[p + 8] = at[p + 12] = l;
    at[p + 2] = at[p + 6] = at[p + 10] = at[p + 14] = r;
    at[p + 1] = at[p + 3] = y0 * px;
    at[p + 5] = at[p + 7] = y1 * px;
    at[p + 9] = at[p + 11] = y2 * px;
    at[p + 13] = at[p + 15] = y3 * px;
    cover[c] = cover[c + 1] = cover[c + 6] = cover[c + 7] = 0;
    cover[c + 2] = cover[c + 3] = c1;
    cover[c + 4] = cover[c + 5] = c2;
  }

  /// Sets slice [s] to an upright line [width] wide (at least 1) around
  /// [x], from [y0] to [y1]: between two pixels it is part in each.
  void upright(int s, double x, double y0, double y1, double width, double px) {
    final at = _at, cover = _cover;
    final p = s * _corners * 2, c = s * _corners;
    final outer = width / 2 + 0.5, inner = width / 2 - 0.5;
    for (var i = 0; i < 4; i++) {
      final dx = switch (i) {
        0 => -outer,
        1 => -inner,
        2 => inner,
        _ => outer,
      };
      at[p + i * 4] = at[p + i * 4 + 2] = (x + dx) * px;
      at[p + i * 4 + 1] = y0 * px;
      at[p + i * 4 + 3] = y1 * px;
      cover[c + i * 2] = cover[c + i * 2 + 1] = i == 1 || i == 2 ? 1 : 0;
    }
  }

  final List<ui.Vertices> _drawn = [];
  DetailInk? _ink;
  int _split = -1;

  void _drop() {
    for (final v in _drawn) {
      v.dispose();
    }
    _drawn.clear();
    _ink = null;
  }

  /// Paints the slices before [split] in the played colour of [ink] and the
  /// others in the rest's.
  void paint(ui.Canvas canvas, DetailInk ink, int split) {
    if (_count == 0) return;
    if (ink != _ink || split != _split) {
      _drop();
      _ink = ink;
      _split = split;
      _fill(0, math.min(split, _count), ink.played);
      _fill(math.max(0, split), _count, ink.rest);
      for (var from = 0; from < _count; from += _most) {
        final to = math.min(_count, from + _most);
        _drawn.add(
          ui.Vertices.raw(
            ui.VertexMode.triangles,
            Float32List.sublistView(
              _at,
              from * _corners * 2,
              to * _corners * 2,
            ),
            colors: Int32List.sublistView(
              _colors,
              from * _corners,
              to * _corners,
            ),
            indices: _orderOf(to - from),
          ),
        );
      }
    }
    for (final v in _drawn) {
      canvas.drawVertices(v, ui.BlendMode.dst, ui.Paint());
    }
  }

  void _fill(int from, int to, int argb) {
    final rgb = argb & 0xFFFFFF, alpha = argb >>> 24;
    final cover = _cover, colors = _colors;
    for (var i = from * _corners; i < to * _corners; i++) {
      final c = cover[i];
      colors[i] = c == 1 ? argb : (c * alpha + 0.5).toInt() * 0x1000000 | rgb;
    }
  }

  void dispose() => _drop();
}
