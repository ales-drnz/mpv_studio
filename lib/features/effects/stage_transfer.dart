import 'dart:math' as math;

import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../audio/dynamics.dart';
import '../../audio/pcm_analysis.dart' show amplitudeToDb;

double _lin(double db) => math.pow(10, db / 20).toDouble();

double _tenth(double v) => (v * 10).round() / 10;

/// How a handle of a transfer curve is drawn and moves.
enum HandleKind {
  /// The threshold: a line down the plot, dragged across.
  threshold,

  /// The slope: a diamond on the curve, dragged up and down.
  slope,

  /// The most the output reaches or falls to: a line across, dragged up
  /// and down.
  level,

  /// A point of the curve, dragged both ways.
  point,
}

/// Something to drag on a transfer curve, in dB in and out.
class TransferHandle {
  const TransferHandle({
    required this.kind,
    required this.x,
    required this.y,
    required this.label,
    required this.name,
    required this.move,
  });

  final HandleKind kind;
  final double x, y;

  /// Its value as shown, and what it is.
  final String label, name;
  final AudioEffect Function(double x, double y) move;
}

/// What a stage puts out for each level going in, in dB.
class StageTransfer {
  const StageTransfer({
    required this.out,
    this.bare,
    this.floor = -60,
    this.headroom = 0,
    this.knee,
    this.handles = const [],
    this.widenKnee,
    this.reduces = true,
  });

  final double Function(double input) out;

  /// The curve without the makeup gain, drawn dotted.
  final double Function(double input)? bare;

  /// The foot of both axes, and how far over 0 dB the output's goes.
  final double floor, headroom;

  /// The knee, from and to, at the input.
  final (double, double)? knee;
  final List<TransferHandle> handles;

  /// A turn of the wheel: up is positive.
  final AudioEffect Function(int turn)? widenKnee;

  /// Whether the stage has a gain reduction worth a meter.
  final bool reduces;
}

String _dbLabel(double v) => v == double.negativeInfinity
    ? '−∞ dB'
    : '${v < -0.05 ? '−' : ''}${v.abs().toStringAsFixed(1)} dB';

/// The room over 0 dB an output raised by [db] asks for: steps of 6, up
/// to 24.
double _headroom(double db) =>
    db <= 0.05 ? 0 : math.min(24, (db / 6).ceil() * 6);

/// The transfer curve of [e], or of its band [item] where it has several;
/// null for a stage that has none.
StageTransfer? stageTransfer(AudioEffect e, {int item = 0}) {
  double level(double linear) => amplitudeToDb(linear);
  double lin(double db, double min, double max) =>
      _lin(_tenth(db)).clamp(min, max);
  switch (e) {
    case AcompressorEffect c:
      final t = level(c.threshold), k = level(c.knee), m = level(c.makeup);
      final li = level(c.levelIn);
      final up = c.mode == AcompressorMode.upward;
      double out(double x, [double makeup = 0]) => compressorDb(
        x,
        threshold: t,
        ratio: c.ratio,
        knee: k,
        makeup: makeup,
        levelIn: li,
        mix: c.mix,
        upward: up,
      );
      // The slope's handle: past the knee, where there is room for it.
      final x0 = t - li;
      final at = up
          ? math.min(-54.0, (x0 - k / 2 - 60) / 2)
          : math.max(-6.0, math.min(x0 + k / 2, 0) / 2);
      final room = up ? x0 - at : at - x0;
      return StageTransfer(
        out: (x) => out(x, m),
        bare: c.makeup > 1.0001 ? out : null,
        headroom: _headroom(m + li + (up ? 0 : 0)),
        knee: (x0 - k / 2, x0 + k / 2),
        widenKnee: (turn) => c.copyWith(
          knee: _lin(
            k + turn * 0.5,
          ).clamp(AcompressorEffect.kneeMin, AcompressorEffect.kneeMax),
        ),
        handles: [
          TransferHandle(
            kind: HandleKind.threshold,
            name: 'Threshold',
            x: x0,
            y: out(x0, m),
            label: _dbLabel(t),
            move: (x, _) => c.copyWith(
              threshold: lin(
                math.min(0, x + li),
                AcompressorEffect.thresholdMin,
                AcompressorEffect.thresholdMax,
              ),
            ),
          ),
          TransferHandle(
            kind: HandleKind.slope,
            name: 'Ratio',
            x: at,
            y: out(at, m),
            label: '${c.ratio.toStringAsFixed(1)}:1',
            move: (_, y) {
              // How far the curve is over the threshold there, without
              // the makeup and the input gain.
              final over = (up ? -1 : 1) * (y - m - t);
              final r = over > 0.05 && room > 0 ? room / over : 20.0;
              return c.copyWith(ratio: _tenth(r).clamp(1.0, 20.0));
            },
          ),
        ],
      );
    case AgateEffect g:
      final t = level(g.threshold), k = level(g.knee), m = level(g.makeup);
      final li = level(g.levelIn);
      final range = g.range <= 0 ? -200.0 : level(g.range);
      final rms = g.detection == AgateDetection.rms;
      final up = g.mode == AgateMode.upward;
      double out(double x, [double makeup = 0]) => gateDb(
        x,
        threshold: t,
        ratio: g.ratio,
        knee: k,
        range: range,
        makeup: makeup,
        levelIn: li,
        rms: rms,
        upward: up,
      );
      final x0 = t - li;
      // In RMS mode the filter's knee is half as wide in dB.
      final half = k / (rms ? 4 : 2);
      const floor = -80.0;
      return StageTransfer(
        out: (x) => out(x, m),
        bare: g.makeup > 1.0001 ? out : null,
        floor: floor,
        headroom: _headroom(m + li),
        knee: (x0 - half, x0 + half),
        widenKnee: (turn) => g.copyWith(
          knee: _lin(
            k + turn * 0.5,
          ).clamp(AgateEffect.kneeMin, AgateEffect.kneeMax),
        ),
        handles: [
          TransferHandle(
            kind: HandleKind.threshold,
            name: 'Threshold',
            x: x0,
            y: out(x0, m),
            label: _dbLabel(t),
            move: (x, _) => g.copyWith(
              threshold: lin(
                math.min(0, x + li),
                AgateEffect.thresholdMin,
                AgateEffect.thresholdMax,
              ),
            ),
          ),
          // How far down the gate shuts: where the curve runs beside the
          // unity line again, at the foot.
          if (!up)
            TransferHandle(
              kind: HandleKind.point,
              name: 'Range',
              x: math.max(floor + 8, _rangeAt(out, x0 - half, range, li)),
              y: out(
                math.max(floor + 8, _rangeAt(out, x0 - half, range, li)),
                m,
              ),
              label: _dbLabel(g.range <= 0 ? double.negativeInfinity : range),
              move: (x, y) => g.copyWith(
                range: lin(
                  (y - m - li - x).clamp(-90.0, 0.0),
                  AgateEffect.rangeMin,
                  AgateEffect.rangeMax,
                ),
              ),
            ),
        ],
      );
    case AlimiterEffect l:
      final limit = level(l.limit);
      final li = level(l.levelIn), lo = level(l.levelOut);
      final ceiling = (l.level ? 0 : limit) + lo;
      return StageTransfer(
        out: (x) => limiterDb(
          x,
          limit: limit,
          level: l.level,
          levelIn: li,
          levelOut: lo,
        ),
        bare: l.level && limit < -0.05
            ? (x) => limiterDb(x, limit: limit, level: false, levelIn: li)
            : null,
        headroom: _headroom(ceiling),
        handles: [
          TransferHandle(
            kind: HandleKind.threshold,
            name: 'Ceiling',
            x: limit - li,
            y: ceiling,
            label: _dbLabel(limit),
            move: (x, _) => l.copyWith(
              limit: lin(
                math.min(0, x + li),
                AlimiterEffect.limitMin,
                AlimiterEffect.limitMax,
              ),
            ),
          ),
        ],
      );
    case CompandEffect c:
      final points = compandPoints(c);
      final curve = CompandCurve(
        [for (final p in points) (p.inDb, p.outDb)],
        softKnee: c.softKnee,
        gain: c.gain,
      );
      return StageTransfer(
        out: curve.out,
        floor: -90,
        headroom: _headroom(curve.out(0)),
        reduces: false,
        widenKnee: (turn) => c.withSoftKnee(
          math.max(kCompandSoftKneeDefault, _tenth(c.softKnee + turn * 0.5)),
        ),
        handles: [
          for (final (i, p) in points.indexed)
            if (p.inDb >= -90 && p.inDb <= 0)
              TransferHandle(
                kind: HandleKind.point,
                name: 'Point ${i + 1}',
                x: p.inDb,
                y: p.outDb + c.gain,
                label: '${_dbLabel(p.inDb)} → ${_dbLabel(p.outDb)}',
                move: (x, y) {
                  final lo = i == 0 ? -90.0 : points[i - 1].inDb + 1;
                  final hi = i == points.length - 1 ? 0.0 : points[i + 1].inDb;
                  return c.withTransferPoints(
                    [...points]
                      ..[i] = CompandPoint(
                        inDb: _tenth(x).clamp(lo, math.max(lo, hi - 1)),
                        outDb: _tenth(y - c.gain).clamp(-90.0, 24.0),
                      ),
                  );
                },
              ),
        ],
      );
    case McompandEffect m:
      return _bandTransfer(m, item);
    default:
      return null;
  }
}

/// The curve of one band of mcompand, from its text: attack and decay,
/// soft knee, points, crossover, then its delay, first level and gain.
StageTransfer? _bandTransfer(McompandEffect m, int item) {
  final parts = m.args.split('|');
  if (item < 0 || item >= parts.length) return null;
  final f = parts[item].trim().split(RegExp(r'\s+'));
  if (f.length < 4) return null;
  final points = <(double, double)>[];
  for (final p in f[2].split(',')) {
    final v = p.split('/');
    final x = v.length == 2 ? double.tryParse(v[0]) : null;
    final y = v.length == 2 ? double.tryParse(v[1]) : null;
    if (x == null || y == null) return null;
    points.add((x, y));
  }
  final gain = f.length > 6 ? double.tryParse(f[6]) ?? 0 : 0.0;
  final curve = CompandCurve(
    points,
    softKnee: math.max(double.tryParse(f[1]) ?? 0.01, 0.01),
    gain: gain,
  );
  return StageTransfer(
    out: curve.out,
    floor: -90,
    headroom: _headroom(curve.out(0)),
    reduces: false,
  );
}

/// Where a gate's curve reaches its [range], going down from [from].
double _rangeAt(
  double Function(double) out,
  double from,
  double range,
  double levelIn,
) {
  for (var x = from; x > -80; x -= 0.5) {
    if (out(x) - x - levelIn <= range + 0.05) return x;
  }
  return -80;
}

/// The points of [e]'s curve by ascending input: apart by spaces or, as
/// in FFmpeg's own default, by bars.
List<CompandPoint> compandPoints(CompandEffect e) => [
  for (final pair in e.points.trim().split(RegExp(r'[\s|]+')))
    if (pair.split('/') case [final x, final y])
      if ((double.tryParse(x), double.tryParse(y)) case (final x?, final y?))
        CompandPoint(inDb: x, outDb: y),
]..sort((a, b) => a.inDb.compareTo(b.inDb));

/// Whether points can be added to [e]'s transfer curve and taken away.
bool canAddPoints(AudioEffect e) => e is CompandEffect;

/// [e] with a point more on its transfer curve.
AudioEffect withPoint(AudioEffect e, double x, double y) {
  if (e is! CompandEffect) return e;
  return e.withTransferPoints(
    [
      ...compandPoints(e),
      CompandPoint(inDb: _tenth(x), outDb: _tenth(y - e.gain)),
    ]..sort((a, b) => a.inDb.compareTo(b.inDb)),
  );
}

/// [e] without the handle [i] of its transfer curve; [e] itself when it
/// needs it (two points make the least curve).
AudioEffect withoutPoint(AudioEffect e, int i) {
  if (e is! CompandEffect) return e;
  final points = compandPoints(e);
  if (points.length <= 2) return e;
  final shown = [
    for (final (k, p) in points.indexed)
      if (p.inDb >= -90 && p.inDb <= 0) k,
  ];
  return e.withTransferPoints([...points]..removeAt(shown[i]));
}
