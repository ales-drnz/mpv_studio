import 'package:material_ui/material_ui.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../audio/loudness_history.dart';
import '../../../ui/chart_text.dart';
import '../../../ui/tokens.dart';
import '../../../util/reactive.dart';
import '../../effects/rack_catalog.dart' show isMeterStage;
import '../playback_scope.dart';
import 'meter_parts.dart';

/// The loudness heard, over time: the short-term and the momentary, the
/// integrated since the meter last started over, and the target. Each
/// start over is a gap with its reason, never crossed by a line.
class LoudnessHistoryView extends StatelessWidget {
  const LoudnessHistoryView({
    super.key,
    required this.history,
    this.phone = false,
  });

  final LoudnessHistory history;

  /// The reasons without their positions.
  final bool phone;

  @override
  Widget build(BuildContext context) {
    final scope = PlaybackScope.of(context);
    return Stack(
      fit: StackFit.expand,
      children: [
        Semantics(
          image: true,
          label:
              'Loudness heard: short-term, momentary and integrated, with '
              'the target at ${scope.targetLufs().round()} LUFS',
          child: RepaintBoundary(
            child: CustomPaint(
              painter: LoudnessHistoryPainter(
                history,
                target: scope.targetLufs,
                phone: phone,
                palette: Tokens.palette,
                scaler: chartTextScaler(context),
              ),
            ),
          ),
        ),
        if (scope.onAddMeter case final add?)
          Live<List<AudioEffect>>(
            stream: scope.player.stream.audioEffects,
            initial: scope.player.state.settings.audioEffects,
            builder: (context, chain) =>
                chain.any((e) => isMeterStage(e) && e.enabled)
                ? const SizedBox()
                : Center(
                    child: SizedBox(
                      width: 180,
                      height: 44,
                      child: AddMeter(onTap: add),
                    ),
                  ),
          ),
      ],
    );
  }
}

/// The names of the lines, as they are drawn.
class LoudnessLegend extends StatelessWidget {
  const LoudnessLegend({super.key, this.short = false});

  /// "Short" for "Short-term", where there is less room.
  final bool short;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    spacing: short ? 11 : 14,
    children: [
      for (final (kind, name) in [
        (_Line.shortTerm, short ? 'Short' : 'Short-term'),
        (_Line.momentary, 'Momentary'),
        (_Line.integrated, 'Integrated'),
        (_Line.target, 'Target'),
      ])
        Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 6,
          children: [
            CustomPaint(
              size: const Size(15, 10),
              painter: _SwatchPainter(kind, Tokens.palette),
            ),
            Text(
              name,
              maxLines: 1,
              softWrap: false,
              style: Tokens.label.copyWith(
                fontSize: 11,
                letterSpacing: 0,
                color: Tokens.fgDim,
              ),
            ),
          ],
        ),
    ],
  );
}

enum _Line { shortTerm, momentary, integrated, target }

Paint _stroke(_Line line, Palette p) {
  final paint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeJoin = StrokeJoin.round;
  return switch (line) {
    _Line.shortTerm =>
      paint
        ..color = p.accent
        ..strokeWidth = 1.75,
    _Line.momentary =>
      paint
        ..color = p.lineRef
        ..strokeWidth = 1,
    _Line.integrated =>
      paint
        ..color = p.fgDim
        ..strokeWidth = 1.75
        ..strokeCap = StrokeCap.round,
    _Line.target =>
      paint
        ..color = p.amber
        ..strokeWidth = 1,
  };
}

/// [path] in dashes of [on] with [off] between.
Path _dashed(Path path, double on, double off) {
  final out = Path();
  for (final m in path.computeMetrics()) {
    for (var d = 0.0; d < m.length; d += on + off) {
      out.addPath(m.extractPath(d, d + on), Offset.zero);
    }
  }
  return out;
}

class _SwatchPainter extends CustomPainter {
  _SwatchPainter(this.kind, this.palette);

  final _Line kind;
  final Palette palette;

  @override
  void paint(Canvas canvas, Size size) {
    var line = Path()
      ..moveTo(kind == _Line.integrated ? 1 : 0, 5)
      ..lineTo(14, 5);
    if (kind == _Line.integrated) line = _dashed(line, 1.5, 3);
    if (kind == _Line.target) line = _dashed(line, 5, 4);
    canvas.drawPath(line, _stroke(kind, palette));
  }

  @override
  bool shouldRepaint(_SwatchPainter old) => old.palette != palette;
}

@visibleForTesting
class LoudnessHistoryPainter extends CustomPainter {
  LoudnessHistoryPainter(
    this.history, {
    required this.target,
    required this.phone,
    required this.palette,
    required this.scaler,
  }) : super(repaint: history);

  final LoudnessHistory history;
  final double Function() target;
  final bool phone;
  final Palette palette;
  final TextScaler scaler;

  static const double _low = -34, _high = -4, _left = 34, _gap = 8;

  /// The seconds of sound the width shows.
  static const double _wide = 144, _narrow = 120;

  /// Where each run on screen is, the latest last; now at the right.
  static List<(LoudnessRun, double, double)> place(
    List<LoudnessRun> runs,
    double left,
    double right,
    double perSecond,
  ) {
    final out = <(LoudnessRun, double, double)>[];
    var x = right;
    for (final r in runs.reversed) {
      if (x <= left) break;
      final from = x - r.seconds * perSecond;
      out.insert(0, (r, from, x));
      x = from - _gap;
    }
    return out;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final tall = scaler.scale(Tokens.chartLabelSize);
    final top = 10 + tall, bottom = size.height - 18;
    if (w < 80 || bottom - top < 20) return;
    double y(double v) =>
        top + (bottom - top) * (_high - v.clamp(_low, _high)) / (_high - _low);
    final aim = target();
    final grid = Paint()
      ..color = palette.line
      ..strokeWidth = 1;
    void side(double v, Color color, {FontWeight? weight}) => paintChartLabel(
      canvas,
      '−${-v.round()}',
      Offset(_left - 6, y(v) - tall / 2),
      color,
      scaler: scaler,
      weight: weight,
      end: true,
    );
    for (final v in const [-10.0, -16.0, -22.0, -28.0]) {
      canvas.drawLine(Offset(_left, y(v)), Offset(w, y(v)), grid);
      if ((y(v) - y(aim)).abs() > tall + 1) side(v, palette.fgFaint);
    }
    side(aim, palette.amber, weight: FontWeight.w700);

    final perSecond = (w - _left) / (w - _left > 420 ? _wide : _narrow);
    final placed = place(history.runs, _left, w, perSecond);
    _times(canvas, placed, perSecond, top, bottom, size);

    canvas.drawPath(
      _dashed(
        Path()
          ..moveTo(_left, y(aim))
          ..lineTo(w, y(aim)),
        5,
        4,
      ),
      _stroke(_Line.target, palette),
    );
    canvas
      ..save()
      ..clipRect(Rect.fromLTRB(_left, 0, w, size.height));
    for (final (run, from, _) in placed) {
      Path trace(double? Function(LoudnessPoint p) read, {Path? wash}) {
        final path = Path();
        var open = false;
        double last = 0;
        void close() {
          if (open) {
            wash
              ?..lineTo(last, bottom)
              ..close();
          }
          open = false;
        }

        for (final p in run.points) {
          final v = read(p);
          final x = from + (p.at - run.start) * perSecond;
          if (v == null) {
            close();
            continue;
          }
          if (open) {
            path.lineTo(x, y(v));
          } else {
            path.moveTo(x, y(v));
            wash?.moveTo(x, bottom);
          }
          wash?.lineTo(x, y(v));
          open = true;
          last = x;
        }
        close();
        return path;
      }

      final wash = Path();
      final short = trace((p) => p.shortTerm, wash: wash);
      final whole = trace((p) => p.integrated);
      canvas
        ..drawPath(wash, Paint()..color = palette.accentWash)
        ..drawPath(trace((p) => p.momentary), _stroke(_Line.momentary, palette))
        // Apart from the momentary, which it runs through.
        ..drawPath(
          whole,
          _stroke(_Line.integrated, palette)
            ..color = palette.surface
            ..strokeWidth = 4,
        )
        ..drawPath(_dashed(whole, 1.5, 3.5), _stroke(_Line.integrated, palette))
        // Last: on an even sound the others run over it.
        ..drawPath(short, _stroke(_Line.shortTerm, palette));
    }
    _breaks(canvas, placed, w, bottom);
    canvas.restore();
  }

  void _breaks(
    Canvas canvas,
    List<(LoudnessRun, double, double)> placed,
    double w,
    double bottom,
  ) {
    for (final (i, (run, from, _)) in placed.indexed) {
      final why = run.why;
      if (why == null || from <= _left) continue;
      canvas.drawRect(
        Rect.fromLTRB(from - _gap, 0, from, bottom),
        Paint()..color = palette.bg,
      );
      final room =
          (i + 1 < placed.length ? placed[i + 1].$2 - _gap : w) - from - 5;
      final name = _words(why.label, palette.fgDim, FontWeight.w600);
      if (name.width > room) continue;
      name.paint(canvas, Offset(from + 5, 1));
      final detail = phone ? null : run.detail;
      if (detail == null) continue;
      final rest = _words(detail, palette.fgFaint, FontWeight.w400);
      if (name.width + 4 + rest.width > room) continue;
      rest.paint(canvas, Offset(from + 5 + name.width + 4, 1));
    }
  }

  TextPainter _words(String text, Color color, FontWeight weight) =>
      TextPainter(
        text: TextSpan(
          text: text,
          style: Tokens.label.copyWith(
            fontSize: 10,
            height: 1.2,
            letterSpacing: 0,
            fontWeight: weight,
            color: color,
          ),
        ),
        textDirection: TextDirection.ltr,
        textScaler: scaler,
      )..layout();

  /// How long ago, in sound heard: the breaks take no time.
  void _times(
    Canvas canvas,
    List<(LoudnessRun, double, double)> placed,
    double perSecond,
    double top,
    double bottom,
    Size size,
  ) {
    final tall = scaler.scale(Tokens.chartLabelSize);
    final y = size.height - 4 - tall * 0.8;
    final grid = Paint()
      ..color = palette.line
      ..strokeWidth = 1;
    double? at(double ago) {
      var left = ago;
      for (final (run, _, to) in placed.reversed) {
        if (left <= run.seconds) return to - left * perSecond;
        left -= run.seconds;
      }
      final first = placed.isEmpty ? size.width : placed.first.$2;
      return first - left * perSecond;
    }

    final wide = chartLabelWidth('−0:00', scaler: scaler);
    final step = 30 * perSecond > wide + 10 ? 30 : 60;
    for (var s = 0; s < 600; s += step) {
      final x = at(s.toDouble())!;
      if (x < _left + wide / 2) break;
      canvas.drawLine(Offset(x, top), Offset(x, bottom), grid);
      paintChartLabel(
        canvas,
        s == 0 ? 'now' : '−${s ~/ 60}:${'${s % 60}'.padLeft(2, '0')}',
        Offset(x, y),
        palette.fgFaint,
        scaler: scaler,
        center: s != 0,
        end: s == 0,
      );
    }
  }

  @override
  bool shouldRepaint(LoudnessHistoryPainter old) =>
      old.history != history ||
      old.phone != phone ||
      old.palette != palette ||
      old.scaler != scaler;

  @override
  bool shouldRebuildSemantics(LoudnessHistoryPainter oldDelegate) => false;
}
