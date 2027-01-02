import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../audio/channel_meter.dart';
import '../../../ui/meter_scale.dart';
import '../../../ui/tokens.dart';
import 'meter_figures.dart';
import 'meter_parts.dart';
import 'stereo_levels.dart';

/// The stereo level meter of the meter card: the dB scale, then per
/// channel the clip light and the bar, which is the RMS in full with the
/// sample peak over it in a lighter tone and the held peak as a line.
/// Beside the bars, or under them where the room is [narrow], the highest
/// peak since the track began, or since a click.
class BoardPpm extends StatefulWidget {
  const BoardPpm({super.key, this.narrow = true});

  /// Only the highest sample peak, under the bars, in [narrowWidth]; else
  /// the peak, the true peak and the RMS in boxes beside them.
  final bool narrow;

  static const double wideWidth = 230, narrowWidth = 90;

  /// The letter under each bar, and the room over it.
  static const double _letter = 14, _gap = 4;

  @override
  State<BoardPpm> createState() => _BoardPpmState();
}

class _BoardPpmState extends State<BoardPpm>
    with SingleTickerProviderStateMixin, StereoLevels {
  /// The RMS in figures: a new one four times a second can be read, thirty
  /// cannot.
  (double, double) _rms = (kMeterFloor, kMeterFloor);
  Duration _rmsAt = Duration.zero;

  @override
  bool get truePeak => true;

  @override
  Object get spoken {
    if ((clock - _rmsAt).inMilliseconds >= 250 || resting) {
      _rmsAt = clock;
      _rms = (leftMeter.rmsDb, rightMeter.rmsDb);
    }
    return [
      _value,
      for (final m in [leftMeter, rightMeter]) ...[
        levelFigure(m.maxPeakDb),
        if (!widget.narrow) levelFigure(m.maxTruePeakDb),
      ],
      if (!widget.narrow) ...[_figure(_rms.$1), _figure(_rms.$2)],
    ].join(' ');
  }

  static String _figure(double rms) =>
      levelFigure(rms <= kMeterFloor ? null : rms);

  String get _value {
    final clip = leftMeter.clipped || rightMeter.clipped;
    double top(double? a, double? b) =>
        math.max(a ?? kMeterFloor, b ?? kMeterFloor);
    return 'left ${levelInWords(left.db)}, right ${levelInWords(right.db)}, '
        'highest peak '
        '${levelInWords(top(leftMeter.maxPeakDb, rightMeter.maxPeakDb))}'
        '${clip ? ', clipped' : ''}';
  }

  @override
  Widget build(BuildContext context) {
    final small = Tokens.numeric.copyWith(fontSize: 10, color: Tokens.fgDim);
    final letter = small.copyWith(color: Tokens.fgFaint);
    Color lit(bool over) => over
        ? Tokens.red
        : widget.narrow
        ? Tokens.fgDim
        : Tokens.fg;

    Widget bar(ChannelMeter m) => Column(
      spacing: 3,
      children: [
        Container(
          width: 14,
          height: 4,
          decoration: ShapeDecoration(
            color: m.clipped ? Tokens.red : Tokens.surface4,
            shape: Tokens.shape(1.5),
          ),
        ),
        Expanded(
          child: SizedBox(
            width: 14,
            child: RepaintBoundary(
              child: CustomPaint(
                painter: _PpmBarPainter(m, Tokens.palette, moved),
              ),
            ),
          ),
        ),
      ],
    );

    Widget channel(String name, ChannelMeter m) => SizedBox(
      width: widget.narrow ? 30 : 14,
      child: Column(
        spacing: BoardPpm._gap,
        children: [
          Expanded(child: bar(m)),
          // One line however wide: −10.0 and lower is wider than the
          // column, and scales down instead of wrapping.
          if (widget.narrow)
            SizedBox(
              height: BoardPpm._letter,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  levelFigure(m.maxPeakDb),
                  style: small.copyWith(color: lit(m.clipped)),
                  maxLines: 1,
                ),
              ),
            ),
          SizedBox(
            height: BoardPpm._letter,
            child: Center(child: Text(name, style: letter)),
          ),
        ],
      ),
    );

    final bars = Row(
      spacing: widget.narrow ? 2 : 4,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // The scale runs beside the bars: under the clip light, over what
        // stands at their foot.
        Padding(
          padding: EdgeInsets.only(
            top: 7,
            bottom:
                (BoardPpm._letter + BoardPpm._gap) * (widget.narrow ? 2 : 1),
          ),
          child: SizedBox(
            width: 26,
            // Not drawn again with each figure.
            child: RepaintBoundary(
              child: CustomPaint(
                painter: _PpmScalePainter(Tokens.fgFaint, Tokens.lineRef),
              ),
            ),
          ),
        ),
        channel('L', leftMeter),
        channel('R', rightMeter),
      ],
    );

    return Semantics(
      label: 'Output level',
      value: _value,
      hint: 'Clear the highest levels',
      onTap: clearMax,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: clearMax,
        child: widget.narrow
            ? bars
            : Row(
                spacing: 14,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  bars,
                  Expanded(
                    child: _LevelFigures(
                      rows: [
                        (
                          'Peak',
                          Tokens.fg.withValues(alpha: peakTone),
                          [
                            for (final m in [leftMeter, rightMeter])
                              (levelFigure(m.maxPeakDb), lit(m.clipped)),
                          ],
                        ),
                        (
                          'True peak',
                          null,
                          [
                            for (final m in [leftMeter, rightMeter])
                              (
                                levelFigure(m.maxTruePeakDb),
                                lit((m.maxTruePeakDb ?? -1) > 0),
                              ),
                          ],
                        ),
                        (
                          'RMS',
                          Tokens.fg,
                          [
                            for (final db in [_rms.$1, _rms.$2])
                              (_figure(db), Tokens.fg),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}

/// The figures beside the bars: a box for each reading, with the tone it
/// has on the bar, and in it a figure for each channel.
class _LevelFigures extends StatelessWidget {
  const _LevelFigures({required this.rows});

  final List<(String, Color?, List<(String, Color)>)> rows;

  @override
  Widget build(BuildContext context) => MeterBoxes([
    for (final (name, tone, cells) in rows) _box(name, tone, cells),
  ]);

  Widget _box(String name, Color? tone, List<(String, Color)> cells) =>
      MeterBox(
        label: name,
        tone: tone,
        reading: (size) => Row(
          children: [
            for (final (i, (text, color)) in cells.indexed)
              Expanded(
                child: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: i == 0 ? 'L ' : 'R ',
                        style: Tokens.numeric.copyWith(
                          fontSize: 10,
                          color: Tokens.fgFaint,
                        ),
                      ),
                      TextSpan(text: text),
                    ],
                  ),
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.visible,
                  style: Tokens.numeric.copyWith(
                    fontSize: math.min(size, 14.5),
                    fontWeight: FontWeight.w500,
                    letterSpacing: -0.3,
                    color: color,
                  ),
                ),
              ),
          ],
        ),
      );
}

class _PpmBarPainter extends CustomPainter {
  _PpmBarPainter(this.level, this.palette, Listenable moved)
    : super(repaint: moved);

  final ChannelMeter level;
  final Palette palette;

  @override
  void paint(Canvas canvas, Size size) {
    final peak = level.peak;
    paintLevelBar(
      canvas,
      Offset.zero & size,
      palette,
      peakDb: peak.db,
      rmsDb: level.rmsDb,
      holdDb: peak.holdDb,
    );
  }

  @override
  bool shouldRebuildSemantics(_PpmBarPainter oldDelegate) => false;

  @override
  bool shouldRepaint(_PpmBarPainter old) =>
      old.level != level || old.palette != palette;
}

class _PpmScalePainter extends CustomPainter {
  _PpmScalePainter(this.color, this.tick);

  final Color color, tick;

  @override
  void paint(Canvas canvas, Size size) {
    TextPainter painter(int d) => TextPainter(
      text: TextSpan(
        text: d == 0 ? '0' : '−${-d}',
        style: Tokens.numeric.copyWith(fontSize: 10, color: color),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    double y(int d) => ppmShareFromTop(d.toDouble()) * size.height;
    void mark(int d, double length, Color c) => canvas.drawRect(
      Rect.fromLTWH(
        size.width - length,
        (y(d) - 0.5).clamp(0, size.height - 1),
        length,
        1,
      ),
      Paint()..color = c,
    );
    final probe = painter(0);
    final marks = ppmScaleMarks(size.height, probe.height);
    for (final d in ppmScaleTicks(size.height)) {
      if (!marks.contains(d)) mark(d, 2, tick);
    }
    for (final d in marks) {
      mark(d, 4, color);
      final tp = painter(d);
      tp.paint(canvas, Offset(size.width - 6 - tp.width, y(d) - tp.height / 2));
      tp.dispose();
    }
    probe.dispose();
  }

  @override
  bool shouldRebuildSemantics(_PpmScalePainter oldDelegate) => false;

  @override
  bool shouldRepaint(_PpmScalePainter old) =>
      old.color != color || old.tick != tick;
}
