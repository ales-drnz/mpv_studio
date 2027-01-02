import 'package:material_ui/material_ui.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../ui/chart_text.dart';
import '../../../ui/tokens.dart';

/// A LUFS scale with the live EBU R128 readings on it: momentary as the
/// bar, short-term as a bright tick, integrated as the marker the bar
/// should settle around. A [target] draws the loudness range around it
/// (the loudnorm aim) and [truePeak] the ceiling, so the reading is seen
/// against where the chain is trying to go.
class LoudnessGauge extends StatelessWidget {
  /// The live reading, `null` while the meter is off.
  final Loudness? reading;

  /// Integrated loudness target, LUFS.
  final double? target;

  /// Loudness range around [target], LU.
  final double? range;

  /// True peak ceiling, dBTP.
  final double? truePeak;

  final bool enabled;

  const LoudnessGauge({
    super.key,
    this.reading,
    this.target,
    this.range,
    this.truePeak,
    this.enabled = true,
  });

  /// The readings in words, for screen readers.
  String _describe() {
    String lufs(double? v) => v == null || v <= _luMin
        ? 'no reading'
        : '${v.toStringAsFixed(1)} LUFS';
    final r = reading;
    return [
      if (!enabled)
        'meter off'
      else ...[
        'momentary ${lufs(r?.momentary)}',
        'short-term ${lufs(r?.shortTerm)}',
        'integrated ${lufs(r?.integrated)}',
      ],
      if (target != null) 'target ${target!.round()} LUFS',
      if (truePeak != null)
        'true peak ceiling ${truePeak!.toStringAsFixed(1)} dB',
    ].join(', ');
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Loudness gauge',
      value: _describe(),
      child: SizedBox(
        height: 84,
        width: double.infinity,
        child: CustomPaint(
          size: Size.infinite,
          painter: _GaugePainter(
            scaler: chartTextScaler(context),
            reading: reading,
            target: target,
            range: range,
            truePeak: truePeak,
            enabled: enabled,
          ),
        ),
      ),
    );
  }
}

const double _luMin = -48;
const double _luMax = 0;

class _GaugePainter extends CustomPainter {
  final TextScaler scaler;

  final Loudness? reading;
  final double? target;
  final double? range;
  final double? truePeak;
  final bool enabled;

  _GaugePainter({
    this.scaler = TextScaler.noScaling,
    required this.reading,
    required this.target,
    required this.range,
    required this.truePeak,
    required this.enabled,
  });

  static const _ticks = [-48, -36, -24, -18, -12, -6, 0];

  @override
  void paint(Canvas canvas, Size size) {
    final accent = enabled ? Tokens.accent : Tokens.fgFaint;
    const padX = 6.0;
    const barTop = 22.0;
    const barH = 22.0;
    final left = padX;
    final w = size.width - 2 * padX;
    if (w <= 0) return;

    double x(double lu) =>
        left + ((lu.clamp(_luMin, _luMax) - _luMin) / (_luMax - _luMin)) * w;

    // Rail.
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(left, barTop, w, barH),
        const Radius.circular(barH / 2),
      ),
      Paint()..color = Tokens.surface3,
    );
    // Target and its range.
    final t = target;
    if (t != null) {
      final lra = range ?? 0;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTRB(x(t - lra / 2), barTop, x(t + lra / 2), barTop + barH),
          const Radius.circular(barH / 2),
        ),
        Paint()..color = Tokens.accentWash,
      );
      canvas.drawRect(
        Rect.fromLTWH(x(t) - 1, barTop, 2, barH),
        Paint()..color = enabled ? Tokens.fg : Tokens.fgFaint,
      );
      paintChartLabel(
        canvas,
        'target ${t.round()}',
        Offset(x(t), 6),
        Tokens.fgDim,
        center: true,
        scaler: scaler,
      );
    }

    // The true peak's limit is in another unit: written, not on the scale.
    if (truePeak case final tp?) {
      final words = 'peaks under ${tp.toStringAsFixed(1)} dBTP';
      final end = left + w;
      final room = t == null
          ? double.infinity
          : end -
                x(t) -
                chartLabelWidth('target ${t.round()}', scaler: scaler) / 2;
      final before = t == null
          ? double.infinity
          : x(t) -
                left -
                chartLabelWidth('target ${t.round()}', scaler: scaler) / 2;
      final fits = chartLabelWidth(words, scaler: scaler) + Tokens.s8 <= room;
      final wide = chartLabelWidth(words, scaler: scaler) + Tokens.s8;
      // Under the scale where neither side of the target has the room.
      final beside = fits || wide <= before;
      paintChartLabel(
        canvas,
        words,
        beside
            ? Offset(fits ? end : left, 6)
            : Offset(
                left,
                barTop + barH + 2 * chartLabelHeight(scaler: scaler),
              ),
        Tokens.fgDim,
        end: fits,
        scaler: scaler,
      );
    }

    // Painted over the target, which otherwise crossed the words.
    if (reading?.momentary == null) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: Offset(left + w / 2, barTop + barH / 2),
            width:
                chartLabelWidth('waiting for signal', scaler: scaler) +
                Tokens.s8,
            height: barH - 4,
          ),
          const Radius.circular(Tokens.rXs),
        ),
        Paint()..color = Tokens.surface3,
      );
      paintChartLabel(
        canvas,
        'waiting for signal',
        Offset(left + w / 2, barTop + barH / 2),
        Tokens.fgFaint,
        center: true,
        middle: true,
        scaler: scaler,
      );
    }

    // Momentary bar.
    final r = reading;
    final m = r?.momentary;
    if (m != null && m > _luMin) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTRB(left + 6, barTop + 6, x(m), barTop + barH - 6),
          const Radius.circular(5),
        ),
        Paint()..color = accent,
      );
    }
    // Short-term tick.
    final s = r?.shortTerm;
    if (s != null && s > _luMin) {
      // A gap in the card's tone around it: on the white momentary bar
      // of dark the near-white tick would merge into it.
      canvas.drawRect(
        Rect.fromLTWH(x(s) - 3.5, barTop + 2, 7, barH - 4),
        Paint()..color = Tokens.surface,
      );
      canvas.drawRect(
        Rect.fromLTWH(x(s) - 1.5, barTop + 2, 3, barH - 4),
        Paint()..color = Tokens.fgDim,
      );
    }
    // Integrated marker, below the rail.
    final i = r?.integrated;
    if (i != null && i > _luMin) {
      final xi = x(i);
      final tri = Path()
        ..moveTo(xi, barTop + barH + 1)
        ..lineTo(xi - 4, barTop + barH + 7)
        ..lineTo(xi + 4, barTop + barH + 7)
        ..close();
      canvas.drawPath(tri, Paint()..color = Tokens.amber);
    }

    // Scale.
    // The labels clear the integrated marker's row; the outer ones stay
    // inside the card, the last carrying the unit.
    for (final lu in _ticks) {
      final xx = x(lu.toDouble());
      canvas.drawLine(
        Offset(xx, barTop + barH),
        Offset(xx, barTop + barH + 3),
        Paint()..color = Tokens.fgFaint,
      );
      final first = lu == _ticks.first;
      final last = lu == _ticks.last;
      // A label that would run into the last one (which carries the
      // unit) is left out on a narrow gauge.
      final lastLeft =
          x(_ticks.last.toDouble()) -
          chartLabelWidth('${_ticks.last} LUFS', scaler: scaler);
      if (!last &&
          xx + chartLabelWidth('$lu', scaler: scaler) / 2 + Tokens.s4 >
              lastLeft) {
        continue;
      }
      paintChartLabel(
        canvas,
        last ? '$lu LUFS' : '$lu',
        Offset(xx, barTop + barH + 12),
        Tokens.fgFaint,
        center: !first && !last,
        end: last,
        scaler: scaler,
      );
    }
  }

  @override
  bool shouldRebuildSemantics(_GaugePainter oldDelegate) => false;

  @override
  bool shouldRepaint(_GaugePainter old) =>
      old.reading != reading ||
      old.target != target ||
      old.range != range ||
      old.truePeak != truePeak ||
      old.enabled != enabled ||
      old.scaler != scaler;
}
