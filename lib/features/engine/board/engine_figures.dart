import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../ui/glyphs.dart';
import '../../../ui/tokens.dart';
import '../../../ui/widgets/meta_line.dart';
import '../engine_format.dart';
import '../engine_frame.dart';
import '../engine_snapshot.dart';
import 'engine_parts.dart';

class EngineFigures extends StatelessWidget {
  const EngineFigures({
    super.key,
    required this.frame,
    this.narrow = false,
    this.column = false,
  });

  final EngineFrame frame;

  /// Two rows of figures, three over two.
  final bool narrow;

  /// The column's: two rows of two. The cache's dry runs stand with the
  /// session's counts there.
  final bool column;

  @override
  Widget build(BuildContext context) {
    final f = frame;
    final s = f.state;
    final out = s.output.audioOutParams;
    final src = s.file.audioParams;
    final buffer = s.settings.audioBuffer;
    final rate = out.sampleRate;
    final smp = rate == null || rate <= 0
        ? null
        : (buffer.inMicroseconds * rate / 1e6).round();
    final ahead = secondsOf(s.network.bufferDuration);
    // The last two minutes, thirty points.
    final window = [
      for (final x in f.samples)
        if (x.t >= f.now - 120) x,
    ];
    final recent = [
      for (var i = 0; i < 30 && window.isNotEmpty; i++)
        window[(i * (window.length - 1) / 29).round()],
    ];
    final cores = f.session.cores;
    final stallColor = f.underruns == 0
        ? Tokens.green
        : f.underruns < 5
        ? Tokens.amber
        : Tokens.red;
    final kpis = <Widget>[
      _Kpi(
        glyph: Glyphs.speaker,
        label: 'Output rate',
        value: EngineFormat.kilohertz(rate),
        unit: 'kHz',
        sub: [
          EngineFormat.sampleFormat(out.format),
          if (out.channelCount != null) '${out.channelCount} ch',
          if (src.sampleRate != null && src.sampleRate != rate)
            'from ${EngineFormat.kilohertz(src.sampleRate)} kHz',
        ].join(metaSeparator),
      ),
      _Kpi(
        glyph: Glyphs.clock,
        label: 'Requested buffer',
        value: '${buffer.inMilliseconds}',
        unit: 'ms',
        sub: smp == null ? 'audio-buffer' : '$smp samples',
      ),
      _Kpi(
        glyph: Glyphs.buffer,
        label: 'Buffer ahead',
        value: ahead.toStringAsFixed(1),
        unit: 's',
        sub:
            'target ${secondsOf(s.settings.demuxer.readahead).round()} s'
            '${metaSeparator}demuxer',
        spark: [for (final x in recent) x.ahead],
      ),
      _Kpi(
        glyph: Glyphs.pulse,
        label: 'Cache ran dry',
        value: '${f.underruns}',
        valueColor: stallColor,
        dot: stallColor,
        sub: 'session ${EngineFormat.uptime(f.uptime)}',
      ),
      _Kpi(
        glyph: Glyphs.chip,
        label: 'CPU',
        value: f.cpu == null ? Tokens.noValue : f.cpu!.toStringAsFixed(1),
        unit: f.cpu == null ? null : '%',
        sub: cores == null ? 'the app' : 'the app$metaSeparator$cores cores',
        spark: [for (final x in recent) ?x.cpu],
      ),
    ];
    final height = MediaQuery.textScalerOf(context).scale(88);
    Widget row(List<Widget> cards) => SizedBox(
      height: height,
      child: Row(spacing: 8, children: cards),
    );
    if (column) {
      return Column(
        spacing: 8,
        children: [
          row([kpis[0], kpis[1]]),
          row([kpis[2], kpis[4]]),
        ],
      );
    }
    if (!narrow) return row(kpis);
    return Column(
      spacing: 8,
      children: [row(kpis.sublist(0, 3)), row(kpis.sublist(3))],
    );
  }
}

class _Kpi extends StatelessWidget {
  const _Kpi({
    required this.glyph,
    required this.label,
    required this.value,
    required this.sub,
    this.unit,
    this.valueColor,
    this.dot,
    this.spark,
  });

  final Glyph glyph;
  final String label, value, sub;
  final String? unit;
  final Color? valueColor, dot;
  final List<double>? spark;

  @override
  Widget build(BuildContext context) => Expanded(
    child: Semantics(
      container: true,
      label:
          '$label: $value${unit == null ? '' : ' $unit'}, ${metaSpoken(sub)}',
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: ShapeDecoration(
          color: Tokens.surface,
          shape: Tokens.shape(Tokens.rMd),
        ),
        child: Stack(
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  spacing: 6,
                  children: [
                    GlyphIcon(glyph, size: 15, color: Tokens.fgDim),
                    Expanded(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Tokens.label.copyWith(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0,
                          color: Tokens.fgDim,
                        ),
                      ),
                    ),
                    if (dot != null) EngineDot(dot!),
                  ],
                ),
                const SizedBox(height: 4),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  spacing: 4,
                  children: [
                    Text(
                      value,
                      style: Tokens.numeric.copyWith(
                        fontSize: 26,
                        height: 1.1,
                        letterSpacing: -0.5,
                        color: valueColor ?? Tokens.fg,
                      ),
                    ),
                    if (unit != null)
                      Text(
                        unit!,
                        style: Tokens.numeric.copyWith(
                          fontSize: 13,
                          color: Tokens.fgFaint,
                        ),
                      ),
                  ],
                ),
                const Spacer(),
                MetaLine.text(
                  sub,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Tokens.numeric.copyWith(
                    fontSize: 11,
                    height: 1.2,
                    color: Tokens.fgFaint,
                  ),
                ),
              ],
            ),
            if (spark case final s? when s.length > 1)
              // Beside the figure, in the room it leaves.
              Positioned(
                right: 0,
                left: 82,
                top: 26,
                height: 26,
                child: Align(
                  alignment: Alignment.centerRight,
                  child: SizedBox(
                    width: 74,
                    height: 26,
                    child: CustomPaint(painter: _Spark(s, Tokens.fgDim)),
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

class _Spark extends CustomPainter {
  _Spark(this.values, this.color);

  final List<double> values;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final mx = values.reduce(math.max), mn = values.reduce(math.min);
    final span = (mx - mn) == 0 ? 1 : mx - mn;
    final p = Path();
    for (final (i, v) in values.indexed) {
      final x = i * size.width / (values.length - 1);
      final y = size.height - 2 - (v - mn) / span * (size.height - 4);
      i == 0 ? p.moveTo(x, y) : p.lineTo(x, y);
    }
    canvas.drawPath(
      p,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
  }

  @override
  bool shouldRebuildSemantics(_Spark oldDelegate) => false;

  @override
  bool shouldRepaint(_Spark old) => true;
}
