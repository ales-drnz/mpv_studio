import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../audio/pcm_analysis.dart';
import '../../../ui/glyphs.dart';
import '../../../ui/tokens.dart';
import '../../../util/track_length.dart';
import '../../effects/board/fx_parts.dart';
import '../engine_frame.dart';
import '../signal_path.dart';
import 'engine_parts.dart';

class AnalysisCard extends StatelessWidget {
  const AnalysisCard({
    super.key,
    required this.frame,
    this.column = false,
    this.onLink,
  });

  final EngineFrame frame;

  /// In a page that scrolls: its own height, and the cache's dry runs
  /// with the session's counts.
  final bool column;
  final ValueChanged<EngineLink>? onLink;

  @override
  Widget build(BuildContext context) {
    final f = frame;
    final scan = f.scan;
    final ready = scan?.state == LoudnessScanState.ready;
    final (tag, tagColor) = switch (scan?.state) {
      LoudnessScanState.ready => ('scan done', Tokens.green),
      LoudnessScanState.scanning => (
        scan!.progress == null
            ? 'scanning'
            : 'scanning ${(scan.progress! * 100).round()}%',
        Tokens.amber,
      ),
      LoudnessScanState.failed => ('scan failed', Tokens.red),
      LoudnessScanState.unavailable => ('not scannable', Tokens.fgDim),
      _ => ('waiting', Tokens.fgDim),
    };
    String db(double? v, {bool plus = false}) =>
        v == null || v <= -70 ? Tokens.noValue : signed(v, 1, plus: plus);
    final tp = ready && scan!.truePeak != null
        ? amplitudeToDb(scan.truePeak!)
        : null;
    final sp = ready && scan!.samplePeak != null
        ? amplitudeToDb(scan.samplePeak!)
        : null;
    final dur = f.state.length;
    final pos = f.state.playback.position;
    return EngineCard(
      foot: column ? 4 : 16,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 28,
            child: Row(
              spacing: 10,
              children: [engineHeading('Analysis'), EngineTag(tag, tagColor)],
            ),
          ),
          const SizedBox(height: 10),
          Container(
            height: 72,
            padding: const EdgeInsets.all(8),
            decoration: ShapeDecoration(
              color: Tokens.inset,
              shape: Tokens.shape(Tokens.rSm),
            ),
            child: Semantics(
              label: 'Waveform of the track',
              child: CustomPaint(
                size: Size.infinite,
                painter: _WavePainter(
                  f.wave,
                  dur.inMicroseconds == 0
                      ? 0
                      : pos.inMicroseconds / dur.inMicroseconds,
                  Tokens.palette,
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          _Row('Integrated', db(ready ? scan!.integrated : null), 'LUFS'),
          _Row(
            'Range',
            ready && scan!.range != null
                ? scan.range!.toStringAsFixed(1)
                : Tokens.noValue,
            'LU',
          ),
          _Row(
            'True peak',
            db(tp, plus: true),
            'dBTP',
            color: tp != null && tp > 0 ? Tokens.red : null,
          ),
          _Row('Sample peak', db(sp, plus: true), 'dBFS'),
          _Row(
            'Duration',
            dur == Duration.zero ? Tokens.noValue : _tenths(dur),
            '',
          ),
          const SizedBox(height: 16),
          Padding(
            padding: const EdgeInsets.only(bottom: 2),
            child: Semantics(
              header: true,
              child: Text('Session', style: fxLabel()),
            ),
          ),
          if (column)
            _Row(
              'Cache ran dry',
              '${f.underruns}',
              '',
              color: f.underruns == 0 ? null : Tokens.amber,
            ),
          _Row(
            'Paused for cache (${f.stalls}×)',
            f.stalledFor.toStringAsFixed(1),
            's',
            color: f.stalledFor > 0 ? Tokens.amber : null,
          ),
          _Row('Read errors', '${f.readErrors}', ''),
          _Row('Tracks played', '${f.tracksPlayed}', ''),
          if (column) const SizedBox(height: 8) else const Spacer(),
          Semantics(
            button: true,
            label: 'Live loudness in Effects, Meters',
            excludeSemantics: true,
            onTap: onLink == null ? null : () => onLink!(EngineLink.effects),
            child: InkWell(
              onTap: onLink == null ? null : () => onLink!(EngineLink.effects),
              borderRadius: BorderRadius.circular(6),
              child: TouchHeight(
                child: Row(
                  spacing: 6,
                  children: [
                    GlyphIcon(Glyphs.diamond, size: 13, color: Tokens.fgDim),
                    Text(
                      'Live loudness in Effects › Meters',
                      style: Tokens.body.copyWith(
                        fontSize: 12,
                        color: Tokens.fgDim,
                      ),
                    ),
                    const Spacer(),
                    GlyphIcon(Glyphs.link, size: 14, color: Tokens.fgDim),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  static String _tenths(Duration d) {
    final m = d.inMinutes;
    final s = (d.inMilliseconds % 60000) / 1000;
    return '$m:${s.toStringAsFixed(1).padLeft(4, '0')}';
  }
}

class _Row extends StatelessWidget {
  const _Row(this.label, this.value, this.unit, {this.color});

  final String label, value, unit;
  final Color? color;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    label: '$label $value $unit',
    excludeSemantics: true,
    child: Column(
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 25),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Expanded(
                child: Text(
                  label,
                  style: Tokens.body.copyWith(
                    fontSize: 12.5,
                    color: Tokens.fgDim,
                  ),
                ),
              ),
              Text(
                value,
                style: Tokens.numeric.copyWith(
                  fontSize: 13,
                  color: color ?? Tokens.fg,
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                width: 30,
                child: Text(
                  unit,
                  style: Tokens.numeric.copyWith(
                    fontSize: 10.5,
                    color: Tokens.fgFaint,
                  ),
                ),
              ),
            ],
          ),
        ),
        Container(height: 1, color: Tokens.line),
      ],
    ),
  );
}

class _WavePainter extends CustomPainter {
  _WavePainter(this.wave, this.at, this.palette);

  final WaveformData? wave;
  final double at;
  final Palette palette;

  @override
  void paint(Canvas canvas, Size size) {
    final w = wave;
    final mid = size.height / 2;
    if (w == null || w.max.isEmpty) {
      canvas.drawLine(
        Offset(0, mid),
        Offset(size.width, mid),
        Paint()..color = palette.line2,
      );
      return;
    }
    final n = (size.width / 4).floor();
    final head = size.width * at.clamp(0, 1);
    for (var i = 0; i < n; i++) {
      final a = (i * w.max.length / n).floor();
      final b = math.max(a + 1, ((i + 1) * w.max.length / n).floor());
      var v = 0.0;
      for (var k = a; k < b && k < w.max.length; k++) {
        v = math.max(v, math.max(w.max[k].abs(), w.min[k].abs()));
      }
      final h = math.max(2.0, v.clamp(0, 1) * size.height);
      final x = i * 4.0;
      final played = x < head;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x, mid - h / 2, 2.4, h),
          const Radius.circular(1),
        ),
        Paint()
          ..color = (played ? palette.fg : palette.fgFaint).withValues(
            alpha: played ? 0.8 : 0.5,
          ),
      );
    }
    canvas.drawLine(
      Offset(head, 0),
      Offset(head, size.height),
      Paint()
        ..color = palette.accent
        ..strokeWidth = 2,
    );
  }

  @override
  bool shouldRebuildSemantics(_WavePainter oldDelegate) => false;

  @override
  bool shouldRepaint(_WavePainter old) => true;
}
