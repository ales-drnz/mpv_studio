import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../../ui/tokens.dart';
import '../../../../util/duration_format.dart';
import 'waveform_viewport.dart';

/// The rank of a mark on the time ruler, by its height: a labelled one,
/// the ones that part the room between two labels, and the rest.
enum RulerRank { major, medium, minor }

/// The divisions of the time ruler at a zoom: a label every [major], and
/// between two labels taller marks every [medium] and short ones every
/// [minor], where there is room for them.
@immutable
class RulerScale {
  const RulerScale(this.major, {this.medium, this.minor});

  /// In microseconds, so that a mark far into a track is where it says.
  final int major;
  final int? medium, minor;

  /// Two marks stand at least this far apart.
  static const double minGap = 6;

  static const int _s = Duration.microsecondsPerSecond;

  /// The steps a clock is read in, with what parts each evenly: the medium
  /// marks, then the minor ones, the finest first.
  static const List<(int, int?, List<int>)> _steps = [
    (10, 5, [1]),
    (20, 10, [2, 5]),
    (50, null, [5, 10]),
    (100, 50, [10]),
    (200, 100, [20, 50]),
    (500, null, [50, 100]),
    (1000, 500, [100]),
    (2000, 1000, [200, 500]),
    (5000, null, [500, 1000]),
    (10000, 5000, [1000]),
    (20000, 10000, [2000, 5000]),
    (50000, null, [5000, 10000]),
    (_s ~/ 10, _s ~/ 20, [_s ~/ 100]),
    (_s ~/ 5, _s ~/ 10, [_s ~/ 50]),
    (_s ~/ 2, null, [_s ~/ 20, _s ~/ 10]),
    (_s, _s ~/ 2, [_s ~/ 10]),
    (2 * _s, _s, [_s ~/ 5, _s ~/ 2]),
    (5 * _s, null, [_s ~/ 2, _s]),
    (10 * _s, 5 * _s, [_s]),
    (15 * _s, 5 * _s, [_s]),
    (30 * _s, 10 * _s, [2 * _s, 5 * _s]),
    (60 * _s, 30 * _s, [5 * _s, 10 * _s]),
    (120 * _s, 60 * _s, [10 * _s, 30 * _s]),
    (300 * _s, null, [30 * _s, 60 * _s]),
    (600 * _s, 300 * _s, [60 * _s]),
    (900 * _s, 300 * _s, [60 * _s]),
    (1800 * _s, 600 * _s, [120 * _s, 300 * _s]),
    (3600 * _s, 1800 * _s, [300 * _s, 600 * _s]),
    (7200 * _s, 3600 * _s, [600 * _s, 1800 * _s]),
    (18000 * _s, null, [1800 * _s, 3600 * _s]),
    (36000 * _s, 18000 * _s, [3600 * _s]),
  ];

  /// The finest divisions whose labels stand [labelGap] apart, with
  /// [pxPerSec] pixels to a second.
  factory RulerScale.of(double pxPerSec, double labelGap) {
    bool fits(int step, double gap) => step / _s * pxPerSec >= gap;
    final (major, medium, minors) = _steps.firstWhere(
      // Each decimal past the first makes the labels a digit longer.
      (s) => fits(s.$1, labelGap + 6.5 * math.max(0, _decimals(s.$1) - 1)),
      orElse: () => _steps.last,
    );
    return RulerScale(
      major,
      medium: medium != null && fits(medium, minGap) ? medium : null,
      minor: minors.where((m) => fits(m, minGap)).firstOrNull,
    );
  }

  /// The decimals of a second that tell the multiples of [step] apart.
  static int _decimals(int step) {
    var n = 0;
    for (var unit = _s; step % unit != 0; unit ~/= 10) {
      n++;
    }
    return n;
  }

  /// The marks from [from] to [to], in microseconds, in order. None is
  /// before 0, unless the times are counted from the playhead ([signed]).
  Iterable<(int, RulerRank)> marks(
    int from,
    int to, {
    bool signed = false,
  }) sync* {
    final step = minor ?? medium ?? major;
    final last = (to / step).floor();
    final first = signed ? from : math.max(0, from);
    for (var i = (first / step).ceil(); i <= last; i++) {
      final t = i * step;
      yield (
        t,
        t % major == 0
            ? RulerRank.major
            : medium != null && t % medium! == 0
            ? RulerRank.medium
            : RulerRank.minor,
      );
    }
  }

  /// [t] as a label of this scale: m:ss, with the decimals it takes where
  /// the labels are under a second apart.
  String label(int t) {
    final text = formatDuration(Duration(microseconds: t));
    final n = _decimals(major);
    if (n == 0) return text;
    return '$text.${'${t % _s}'.padLeft(6, '0').substring(0, n)}';
  }

  /// [t], counted from the playhead, as a label of this scale: `−0.2 ms`.
  String offsetLabel(int t) {
    if (t == 0) return '0';
    final sign = t < 0 ? '−' : '+', by = t.abs();
    if (major < 100) return '$sign$by µs';
    final ms = by / 1000;
    return '$sign${major < 1000 ? ms.toStringAsFixed(1) : ms.round()} ms';
  }

  @override
  bool operator ==(Object other) =>
      other is RulerScale &&
      other.major == major &&
      other.medium == medium &&
      other.minor == minor;

  @override
  int get hashCode => Object.hash(major, medium, minor);
}

/// The labels of a ruler, laid out once each: one that moves draws them anew
/// at every frame.
class RulerLabels {
  static const int _most = 64;

  final _laid = <String, TextPainter>{};
  Color? _color;

  TextPainter of(String text, Color color) {
    if (color != _color) dispose();
    _color = color;
    final known = _laid.remove(text);
    if (known != null) return _laid[text] = known;
    // The one not drawn for longest goes.
    if (_laid.length >= _most) _laid.remove(_laid.keys.first)!.dispose();
    return _laid[text] = TextPainter(
      textDirection: TextDirection.ltr,
      text: TextSpan(
        text: text,
        style: Tokens.numeric.copyWith(fontSize: 10, height: 1.2, color: color),
      ),
    )..layout();
  }

  void dispose() {
    for (final p in _laid.values) {
      p.dispose();
    }
    _laid.clear();
  }
}

/// The ruler's place in a view: its scale and what of the time axis it
/// marks. The waveform draws its grid from the same, line for line.
@immutable
class RulerFrame {
  const RulerFrame._(
    this.scale,
    this.from,
    this.to,
    this._left,
    this._perUs, {
    this.fromHead = false,
  });

  /// Null where there is no room or no time to mark.
  static RulerFrame? of(WaveformViewport view, double width) {
    final secs = view.visibleSecs;
    if (width <= 0 || !secs.isFinite || secs <= 0) return null;
    final left = view.viewStartAbs, perSec = width / secs;
    // An hour in, the labels are three characters longer.
    final long = view.axisEnd >= 3600;
    final scale = RulerScale.of(perSec, long ? 76 : 58);
    int us(double s) => (s * 1e6).round();
    // Times of the track would be others at every frame of a scope; counted
    // from the playhead they stand still.
    if (view.scope) {
      final before = (view.headAt ?? 0.5) * secs;
      return RulerFrame._(
        scale,
        us(-before),
        us(secs - before),
        -before * 1e6,
        perSec / 1e6,
        fromHead: true,
      );
    }
    return RulerFrame._(
      scale,
      // A label that began before a live view still leaves through its edge.
      view.live ? us(left) - scale.major : us(math.max(left, view.originSecs)),
      us(math.min(left + secs, view.axisEnd)),
      left * 1e6,
      perSec / 1e6,
    );
  }

  final RulerScale scale;
  final int from, to;
  final double _left, _perUs;

  /// Whether the times are counted from the playhead.
  final bool fromHead;

  Iterable<(int, RulerRank)> get marks =>
      scale.marks(from, to, signed: fromHead);

  String label(int t) => fromHead ? scale.offsetLabel(t) : scale.label(t);

  double x(int t) => (t - _left) * _perUs;
}

/// The time ruler over the waveform: marks of three heights standing on
/// its foot, the tallest with the time beside its top; the A-B loop as a
/// wash, and what the engine holds of a network track along the foot.
class WaveformRulerPainter extends CustomPainter {
  WaveformRulerPainter({
    required this.view,
    required this.palette,
    required this.labels,
    this.cached = const [],
    this.abA,
    this.abB,
    this.dpr = 1,
  });

  final WaveformViewport view;
  final Palette palette;
  final RulerLabels labels;

  /// What the engine holds in its cache; empty for a source that is all
  /// there (a local file).
  final List<CacheRange> cached;
  final Duration? abA, abB;
  final double dpr;

  static const double height = 24;

  /// How far from the foot each mark reaches.
  static const double _major = 20, _medium = 7, _minor = 4;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final frame = RulerFrame.of(view, w);
    if (frame == null) return;
    // Lines sit on whole pixels of the screen; a live ruler moves with its
    // waveform, less than a pixel at a time.
    final live = view.live;
    double snap(double x) => live ? x : (x * dpr).roundToDouble() / dpr;
    canvas
      ..save()
      ..clipRect(Offset.zero & size);
    if ((abA, abB) case (final a?, final b?)) {
      canvas.drawRect(
        Rect.fromLTRB(
          view.xOf(a, w).clamp(0, w),
          0,
          view.xOf(b, w).clamp(0, w),
          h,
        ),
        Paint()..color = palette.accentWash,
      );
    }
    canvas.drawRect(
      Rect.fromLTWH(0, h - 1, w, 1),
      Paint()..color = palette.line2,
    );
    final held = Paint()..color = palette.lineRef;
    for (final r in cached) {
      final x0 = view.xOf(r.start, w).clamp(0.0, w);
      final x1 = view.xOf(r.end, w).clamp(0.0, w);
      if (x1 - x0 < 1) continue;
      canvas.drawRect(Rect.fromLTRB(x0, h - 2, x1, h), held);
    }
    final strong = Paint()..color = palette.fgFaint;
    final faint = Paint()..color = palette.lineRef;
    for (final (t, rank) in frame.marks) {
      final x = snap(frame.x(t));
      final reach = switch (rank) {
        RulerRank.major => _major,
        RulerRank.medium => _medium,
        RulerRank.minor => _minor,
      };
      canvas.drawRect(
        Rect.fromLTWH(x, h - 1 - reach, 1, reach),
        rank == RulerRank.major ? strong : faint,
      );
      if (rank != RulerRank.major) continue;
      final text = labels.of(frame.label(t), palette.fgDim);
      // The last one of a track is left out rather than cut.
      if (live || x + 5 + text.width <= w) {
        text.paint(canvas, Offset(x + 5, h - 2 - _major));
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRebuildSemantics(WaveformRulerPainter oldDelegate) => false;

  /// Whether the ruler of [old] shows the same: that of a scope, whose view
  /// is another at every frame, unless something on it belongs to a time.
  bool _standsAs(WaveformRulerPainter old) =>
      view.scope &&
      old.view.scope &&
      view.visibleSecs == old.view.visibleSecs &&
      view.headAt == old.view.headAt &&
      cached.isEmpty &&
      (abA == null || abB == null);

  @override
  bool shouldRepaint(WaveformRulerPainter old) =>
      (old.view != view && !_standsAs(old)) ||
      old.palette != palette ||
      old.abA != abA ||
      old.abB != abB ||
      old.dpr != dpr ||
      !listEquals(old.cached, cached);
}
