import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../audio/spectrogram.dart';
import '../../../ui/chart_text.dart';
import '../../../ui/tokens.dart';

/// Where a spectrogram's frequencies and times are in a plot of [size].
@immutable
class SpectrogramGeometry {
  SpectrogramGeometry(
    this.size,
    SpectrumSettings spec, {
    required this.linear,
    required this.seconds,
    required this.legend,
  }) : lowHz = math.max(spec.bandLowHz, 1),
       highHz = spec.bandHighHz;

  final Size size;
  final double lowHz, highHz;

  /// Whether the frequencies are evenly spaced, not log-spaced.
  final bool linear;

  /// How much sound the width shows.
  final double seconds;

  /// Whether the scale of greys has its room at the right.
  final bool legend;

  /// The levels of the darkest and of the lightest grey.
  static const double floorDb = -90, ceilingDb = -6;

  static const double padL = 34, padB = 18, padT = 6, _legendW = 46;

  Rect get plot => Rect.fromLTRB(
    padL,
    padT,
    math.max(padL, size.width - (legend ? _legendW : 0)),
    math.max(padT, size.height - padB),
  );

  /// How wide a column is.
  double get column =>
      plot.width / (seconds * 1e6 / Spectrogram.step.inMicroseconds);

  double y(double hz) {
    final share = linear
        ? (hz - lowHz) / (highHz - lowHz)
        : math.log(hz / lowHz) / math.log(highHz / lowHz);
    return plot.bottom - plot.height * share;
  }

  double hzAt(double y) {
    final share = ((plot.bottom - y) / plot.height).clamp(0.0, 1.0);
    return linear
        ? lowHz + (highHz - lowHz) * share
        : lowHz * math.pow(highHz / lowHz, share);
  }

  /// The column of [s] at [x].
  int columnAt(Spectrogram s, double x) =>
      s.end - 1 - ((plot.right - x) / column).floor();

  /// What was heard at [at]: the frequency, the level in dBFS and how
  /// many seconds ago; null where nothing was.
  ({double hz, double db, double ago})? reading(Spectrogram s, Offset? at) {
    if (at == null || !plot.contains(at)) return null;
    final c = columnAt(s, at.dx);
    if (c < s.start || c >= s.end) return null;
    final row = ((at.dy - plot.top) / plot.height * s.rows).floor();
    final levels = linear ? s.linear : s.log;
    final v = levels[(c % s.columns) * s.rows + row.clamp(0, s.rows - 1)];
    if (v == Spectrogram.none) return null;
    return (hz: hzAt(at.dy), db: Spectrogram.dbOf(v), ago: s.ago(c));
  }

  @override
  bool operator ==(Object other) =>
      other is SpectrogramGeometry &&
      other.size == size &&
      other.lowHz == lowHz &&
      other.highHz == highHz &&
      other.linear == linear &&
      other.seconds == seconds &&
      other.legend == legend;

  @override
  int get hashCode => Object.hash(size, lowHz, highHz, linear, seconds, legend);
}

/// The sound heard, a column at a time: frequency upwards, level in
/// greys, now at the right.
class SpectrogramPlot extends StatefulWidget {
  const SpectrogramPlot({
    super.key,
    required this.geo,
    required this.heard,
    required this.hover,
  });

  final SpectrogramGeometry geo;
  final Spectrogram heard;
  final ValueNotifier<Offset?> hover;

  @override
  State<SpectrogramPlot> createState() => _SpectrogramPlotState();
}

class _SpectrogramPlotState extends State<SpectrogramPlot> {
  _Tiles? _tiles;

  @override
  void dispose() {
    _tiles?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final geo = widget.geo;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final height = (geo.plot.height * dpr).round().clamp(1, widget.heard.rows);
    final dark = Tokens.palette.isDark;
    var tiles = _tiles;
    if (tiles == null ||
        !tiles.serves(widget.heard, height, geo.linear, dark)) {
      tiles?.dispose();
      tiles = _tiles = _Tiles(widget.heard, height, geo.linear, dark);
    }
    return Stack(
      fit: StackFit.expand,
      children: [
        RepaintBoundary(
          child: CustomPaint(
            painter: _ScalePainter(
              geo,
              Tokens.palette,
              tiles.greys,
              chartTextScaler(context),
            ),
          ),
        ),
        RepaintBoundary(
          child: CustomPaint(
            painter: _SoundPainter(
              geo,
              tiles,
              widget.hover,
              Tokens.palette,
              chartTextScaler(context),
              dpr,
            ),
          ),
        ),
      ],
    );
  }
}

/// The columns as images of [width] of them: a finished one stays as it
/// is, only the last is made again as the sound goes on.
class _Tiles extends ChangeNotifier {
  _Tiles(this.heard, this.height, this.linear, this.dark)
    : greys = evenGreys(dark: dark) {
    heard.addListener(_renew);
    _renew();
  }

  static const int width = 50;

  final Spectrogram heard;
  final int height;
  final bool linear, dark;
  final Uint8List greys;

  /// By the number of their first column over [width].
  final images = <int, ui.Image>{};

  /// How many columns the last image has, and those of [images] too.
  int shown = 0;
  bool _busy = false, _gone = false;

  bool serves(Spectrogram s, int h, bool l, bool d) =>
      s == heard && h == height && l == linear && d == dark;

  Future<void> _renew() async {
    if (_busy) return;
    _busy = true;
    try {
      while (!_gone && (shown < heard.end || shown < heard.start)) {
        if (shown < heard.start) shown = heard.start;
        final tile = shown ~/ width;
        final to = math.min(heard.end, (tile + 1) * width);
        final image = await _draw(tile, to);
        if (_gone) {
          image.dispose();
          return;
        }
        images[tile]?.dispose();
        images[tile] = image;
        shown = to;
        images.removeWhere((k, old) {
          final past = (k + 1) * width <= heard.start;
          if (past) old.dispose();
          return past;
        });
        // The ones before the last are drawn in one go.
        if (shown >= heard.end - width) notifyListeners();
      }
    } finally {
      _busy = false;
    }
  }

  Future<ui.Image> _draw(int tile, int to) {
    final rows = heard.rows;
    final levels = linear ? heard.linear : heard.log;
    final out = Uint8List(width * height * 4);
    const lo = SpectrogramGeometry.floorDb, hi = SpectrogramGeometry.ceilingDb;
    final grey = Uint8List.fromList([
      for (var v = 0; v < 256; v++)
        greys[((Spectrogram.dbOf(v) - lo) / (hi - lo) * 255).round().clamp(
          0,
          255,
        )],
    ]);
    for (var c = math.max(tile * width, heard.start); c < to; c++) {
      final x = c - tile * width;
      final from = (c % heard.columns) * rows;
      if (levels[from] == Spectrogram.none) continue;
      for (var y = 0; y < height; y++) {
        // A row of the screen has the strongest of the levels under it.
        final first = y * rows ~/ height;
        final last = math.max(first + 1, (y + 1) * rows ~/ height);
        var top = 0;
        for (var r = first; r < last; r++) {
          final v = levels[from + r];
          if (v > top) top = v;
        }
        final at = (y * width + x) * 4;
        final g = grey[top];
        out[at] = g;
        out[at + 1] = g;
        out[at + 2] = g;
        out[at + 3] = 255;
      }
    }
    final done = Completer<ui.Image>();
    ui.decodeImageFromPixels(
      out,
      width,
      height,
      ui.PixelFormat.rgba8888,
      done.complete,
    );
    return done.future;
  }

  @override
  void dispose() {
    _gone = true;
    heard.removeListener(_renew);
    for (final i in images.values) {
      i.dispose();
    }
    images.clear();
    super.dispose();
  }
}

class _SoundPainter extends CustomPainter {
  _SoundPainter(
    this.geo,
    this.tiles,
    this.hover,
    this.palette,
    this.scaler,
    this.dpr,
  ) : super(repaint: Listenable.merge([tiles, hover]));

  final SpectrogramGeometry geo;
  final _Tiles tiles;
  final ValueNotifier<Offset?> hover;
  final Palette palette;
  final TextScaler scaler;
  final double dpr;

  @override
  void paint(Canvas canvas, Size size) {
    final plot = geo.plot;
    if (plot.width < 20 || plot.height < 12) return;
    final col = geo.column;
    canvas
      ..save()
      ..clipRRect(RRect.fromRectAndRadius(plot, const Radius.circular(6)));
    double snap(double v) => (v * dpr).round() / dpr;
    final paint = Paint()
      ..isAntiAlias = false
      ..filterQuality = FilterQuality.low;
    for (final MapEntry(key: tile, value: image) in tiles.images.entries) {
      final left = snap(plot.right - (tiles.shown - tile * _Tiles.width) * col);
      final right = snap(
        plot.right - (tiles.shown - (tile + 1) * _Tiles.width) * col,
      );
      if (right < plot.left) continue;
      canvas.drawImageRect(
        image,
        Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
        Rect.fromLTRB(left, plot.top, right, plot.bottom),
        paint,
      );
    }
    canvas.restore();
    _times(canvas);
    final at = hover.value;
    if (at == null || !plot.contains(at)) return;
    final dash = Paint()
      ..color = palette.fgDim
      ..strokeWidth = 1;
    for (var y = plot.top; y < plot.bottom; y += 6) {
      canvas.drawLine(
        Offset(at.dx, y),
        Offset(at.dx, math.min(y + 3, plot.bottom)),
        dash,
      );
    }
    for (var x = plot.left; x < plot.right; x += 6) {
      canvas.drawLine(
        Offset(x, at.dy),
        Offset(math.min(x + 3, plot.right), at.dy),
        dash,
      );
    }
  }

  /// The seconds under the plot, which a break moves.
  void _times(Canvas canvas) {
    final plot = geo.plot;
    final tick = Paint()
      ..color = palette.lineRef
      ..strokeWidth = 1;
    final y = geo.size.height - 4 - scaler.scale(Tokens.chartLabelSize) * 0.8;
    void mark(double x, String text, {bool end = false}) {
      canvas.drawLine(
        Offset(x, plot.bottom + 1),
        Offset(x, plot.bottom + 4),
        tick,
      );
      paintChartLabel(
        canvas,
        text,
        Offset(x, y),
        palette.fgFaint,
        scaler: scaler,
        center: !end,
        end: end,
      );
    }

    mark(plot.right, 'now', end: true);
    final wide = chartLabelWidth('−00 s', scaler: scaler);
    final per = Spectrogram.step.inMicroseconds / 1e6;
    final step = const [2, 4, 8].firstWhere(
      (s) => s * 8 >= geo.seconds && s / per * geo.column > wide + 12,
      orElse: () => 12,
    );
    final s = tiles.heard;
    var gap = s.gaps.length - 1;
    var empty = 0;
    for (var t = step; t < geo.seconds; t += step) {
      final back = (t / per).round();
      // The breaks after it take room, and no time.
      while (gap >= 0 &&
          s.end - s.gaps[gap] - Spectrogram.gapColumns - empty < back) {
        empty += Spectrogram.gapColumns;
        gap--;
      }
      final x = plot.right - (back + empty) * geo.column;
      if (x < plot.left + wide / 2 - 8) break;
      mark(x, '−$t s');
    }
  }

  @override
  bool shouldRepaint(_SoundPainter old) =>
      old.geo != geo ||
      old.tiles != tiles ||
      old.palette != palette ||
      old.scaler != scaler ||
      old.dpr != dpr;

  @override
  bool shouldRebuildSemantics(_SoundPainter old) => false;
}

/// The frequencies at the left and the greys at the right.
class _ScalePainter extends CustomPainter {
  _ScalePainter(this.geo, this.palette, this.greys, this.scaler);

  final SpectrogramGeometry geo;
  final Palette palette;
  final Uint8List greys;
  final TextScaler scaler;

  static const _log = [
    (1000.0, '1k'),
    (100.0, '100'),
    (10000.0, '10k'),
    (5000.0, '5k'),
    (500.0, '500'),
    (200.0, '200'),
    (2000.0, '2k'),
    (50.0, '50'),
    (20000.0, '20k'),
  ];

  static const _linear = [
    (20000.0, '20k'),
    (16000.0, '16k'),
    (12000.0, '12k'),
    (8000.0, '8k'),
    (4000.0, '4k'),
    (2000.0, '2k'),
    (1000.0, '1k'),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final plot = geo.plot;
    if (plot.width < 20 || plot.height < 12) return;
    canvas.drawRRect(
      RRect.fromRectAndRadius(plot, const Radius.circular(6)),
      Paint()..color = palette.isDark ? palette.surface2 : palette.inset,
    );
    final tall = scaler.scale(Tokens.chartLabelSize);
    final tick = Paint()
      ..color = palette.lineRef
      ..strokeWidth = 1;
    final taken = <double>[];
    for (final (hz, text) in geo.linear ? _linear : _log) {
      if (hz <= geo.lowHz || hz > geo.highHz) continue;
      final y = geo.y(hz).clamp(plot.top + 3, plot.bottom);
      if (taken.any((t) => (t - y).abs() < tall + 2)) continue;
      taken.add(y);
      paintChartLabel(
        canvas,
        text,
        Offset(SpectrogramGeometry.padL - 9, y - tall / 2),
        palette.fgFaint,
        scaler: scaler,
        end: true,
      );
      canvas.drawLine(
        Offset(SpectrogramGeometry.padL - 5, y),
        Offset(SpectrogramGeometry.padL - 1, y),
        tick,
      );
    }
    if (!geo.legend) return;
    final bar = Rect.fromLTWH(size.width - 34, plot.top, 8, plot.height);
    const lo = SpectrogramGeometry.floorDb, hi = SpectrogramGeometry.ceilingDb;
    final paint = Paint()..isAntiAlias = false;
    for (var y = 0.0; y < bar.height; y++) {
      final g = greys[(255 * (1 - y / bar.height)).round()];
      canvas.drawRect(
        Rect.fromLTRB(
          bar.left,
          bar.top + y,
          bar.right,
          math.min(bar.top + y + 1, bar.bottom),
        ),
        paint..color = Color.fromARGB(255, g, g, g),
      );
    }
    for (final db in const [-6, -90, -48, -24, -72]) {
      final y = bar.top + bar.height * (hi - db) / (hi - lo);
      if (bar.height < 5 * tall && (db == -24 || db == -72)) continue;
      paintChartLabel(
        canvas,
        '−${-db}',
        Offset(size.width, (y - tall / 2).clamp(bar.top, bar.bottom - tall)),
        palette.fgFaint,
        fontSize: 9,
        scaler: scaler,
        end: true,
      );
    }
  }

  @override
  bool shouldRepaint(_ScalePainter old) =>
      old.geo != geo || old.palette != palette || old.scaler != scaler;

  @override
  bool shouldRebuildSemantics(_ScalePainter old) => false;
}
