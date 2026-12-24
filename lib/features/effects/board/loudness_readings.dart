import 'package:flutter/material.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../audio/pcm_analysis.dart';
import '../../../ui/glyphs.dart';
import '../../../ui/tokens.dart';
import 'fx_parts.dart';

/// Whether a loudness, in LUFS, is that of a sound: the meter's gate is
/// at −70.
bool audible(double? lufs) => lufs != null && lufs > -70;

String _lufs(double? v) =>
    audible(v) ? signed(v!, 1, plus: false) : Tokens.noValue;

/// What the loudness meter reads: the short-term figure large over its
/// bar, the others in a list, then the [file]'s own.
class LoudnessReadings extends StatelessWidget {
  const LoudnessReadings({
    super.key,
    required this.reading,
    required this.target,
    this.file,
  });

  final Loudness? reading;

  /// The normalization target, in LUFS.
  final double target;
  final Widget? file;

  @override
  Widget build(BuildContext context) {
    final r = reading;
    final st = r?.shortTerm;
    final has = audible(st);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          container: true,
          label: 'Short-term loudness',
          value: has ? '${st!.toStringAsFixed(1)} LUFS' : 'none',
          excludeSemantics: true,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            spacing: 6,
            children: [
              Text(
                has ? signed(st!, 1, plus: false) : Tokens.noValue,
                style: Tokens.numeric.copyWith(
                  fontSize: 28,
                  height: 1,
                  letterSpacing: -0.5,
                  color: Tokens.fg,
                ),
              ),
              Text('LUFS S', style: fxCap()),
            ],
          ),
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: 14,
          child: CustomPaint(
            painter: _LufsBar(
              value: has ? st : null,
              target: target,
              palette: Tokens.palette,
            ),
          ),
        ),
        const SizedBox(height: 2),
        _Kv('Momentary', _lufs(r?.momentary), 'LUFS'),
        _Kv('Integrated', _lufs(r?.integrated), 'LUFS'),
        _Kv(
          'Range',
          r?.range == null ? Tokens.noValue : r!.range!.toStringAsFixed(1),
          'LU',
        ),
        _Kv(
          'Target',
          signed(target, 1, plus: false),
          'LUFS',
          faint: true,
          color: Tokens.amber,
        ),
        ?file,
      ],
    );
  }
}

/// The scan of the file playing, folded under its title.
class FileLoudness extends StatelessWidget {
  const FileLoudness({
    super.key,
    required this.scan,
    required this.target,
    required this.open,
    required this.onToggle,
  });

  final LoudnessScan? scan;
  final double target;
  final bool open;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final s = scan;
    final ready = s?.state == LoudnessScanState.ready;
    final tag = switch (s?.state) {
      LoudnessScanState.ready => 'scanned',
      LoudnessScanState.scanning =>
        s!.progress == null
            ? 'scanning'
            : 'scanning ${(s.progress! * 100).round()}%',
      LoudnessScanState.failed => 'failed',
      LoudnessScanState.unavailable => 'not scanned',
      _ => 'waiting',
    };
    final tp = ready && s!.truePeak != null ? amplitudeToDb(s.truePeak!) : null;
    final integrated = ready ? s!.integrated : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 8),
        Container(height: 1, color: Tokens.line),
        const SizedBox(height: 10),
        Semantics(
          button: true,
          expanded: open,
          label: 'This file, $tag',
          excludeSemantics: true,
          onTap: onToggle,
          child: InkWell(
            onTap: onToggle,
            borderRadius: BorderRadius.circular(6),
            child: SizedBox(
              height: 24,
              child: Row(
                spacing: 6,
                children: [
                  GlyphIcon(
                    open ? Glyphs.fxDown : Glyphs.fxRight,
                    size: 16,
                    color: Tokens.fgDim,
                  ),
                  Text('This file', style: fxLabel(Tokens.fg)),
                  const Spacer(),
                  FxTag(tag),
                ],
              ),
            ),
          ),
        ),
        if (open) ...[
          const SizedBox(height: 4),
          _Kv('Integrated', _lufs(integrated), 'LUFS'),
          _Kv(
            'Range',
            ready && s!.range != null
                ? s.range!.toStringAsFixed(1)
                : Tokens.noValue,
            'LU',
          ),
          _Kv(
            'True peak',
            tp == null ? Tokens.noValue : signed(tp, 1),
            'dBTP',
            color: tp != null && tp > 0 ? Tokens.red : null,
          ),
          _Kv(
            'ReplayGain',
            !audible(integrated)
                ? Tokens.noValue
                : signed(target - integrated!, 1),
            'dB',
          ),
        ],
      ],
    );
  }
}

class _Kv extends StatelessWidget {
  const _Kv(
    this.label,
    this.value,
    this.unit, {
    this.faint = false,
    this.color,
  });

  final String label, value, unit;
  final bool faint;
  final Color? color;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    label: '$label $value $unit',
    excludeSemantics: true,
    child: SizedBox(
      height: 22,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Text(
            label,
            style: Tokens.body.copyWith(
              fontSize: 12,
              color: faint ? Tokens.fgFaint : Tokens.fgDim,
            ),
          ),
          const Spacer(),
          Text(
            value,
            style: Tokens.numeric.copyWith(
              fontSize: 12.5,
              color: color ?? Tokens.fg,
            ),
          ),
          SizedBox(
            width: 34,
            child: Text(
              unit,
              textAlign: TextAlign.right,
              style: Tokens.numeric.copyWith(
                fontSize: 10.5,
                color: Tokens.fgFaint,
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

/// The short-term bar: −36 to 0 LUFS, the target as an amber tick.
class _LufsBar extends CustomPainter {
  _LufsBar({required this.value, required this.target, required this.palette});

  final double? value;
  final double target;
  final Palette palette;

  @override
  void paint(Canvas canvas, Size size) {
    const top = 4.0;
    final w = size.width;
    final track = RRect.fromRectAndRadius(
      Rect.fromLTWH(0, top, w, 6),
      const Radius.circular(3),
    );
    canvas.drawRRect(track, Paint()..color = palette.surface4);
    if (value case final v?) {
      final f = ((v + 36) / 36).clamp(0.0, 1.0);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(0, top, w * f, 6),
          const Radius.circular(3),
        ),
        Paint()..color = palette.accent,
      );
    }
    final t = ((target + 36) / 36).clamp(0.0, 1.0);
    canvas.drawRect(
      Rect.fromLTWH(w * t, 0, 2, 14),
      Paint()..color = palette.amber,
    );
  }

  @override
  bool shouldRebuildSemantics(_LufsBar oldDelegate) => false;

  @override
  bool shouldRepaint(_LufsBar old) =>
      old.value != value || old.target != target || old.palette != palette;
}
