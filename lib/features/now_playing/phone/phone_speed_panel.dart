import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../studio/playback_issues.dart';
import '../../../ui/tokens.dart';
import '../../../ui/widgets/button_group.dart';
import '../../../ui/widgets/controls/board_rows.dart';
import '../../../ui/widgets/focus_ring.dart';
import '../../../util/reactive.dart';
import '../transport_actions.dart';
import '../widgets/speed_pitch_panel.dart';

/// The speed and pitch, opened in place under the modes: the usual
/// speeds as a connected group, the speed on a log track with its value,
/// the pitch in semitones from the centre, and Keep pitch.
class PhoneSpeedPanel extends StatelessWidget {
  const PhoneSpeedPanel({super.key, required this.player, required this.guard});

  final PlayerApi player;
  final CallGuard guard;

  /// The speeds one tap away, as the board lists them.
  static const presets = [0.75, 1.0, 1.25, 1.5, 2.0];

  static const double _minRate = 0.25, _maxRate = 4;

  static double _rateAt(double t) =>
      _minRate * math.pow(_maxRate / _minRate, t.clamp(0.0, 1.0));
  static double _rateShare(double r) =>
      math.log(r.clamp(_minRate, _maxRate) / _minRate) /
      math.log(_maxRate / _minRate);

  /// The speed at share [t] of the track, to the hundredth.
  static double _snapRate(double t) => (_rateAt(t) * 100).roundToDouble() / 100;

  /// The pitch at share [t] of the track, to the semitone.
  static double _snapPitch(double t) => (t * 24 - 12).roundToDouble();

  static String _preset(double p) =>
      p == p.roundToDouble() ? p.toStringAsFixed(1) : '$p';

  @override
  Widget build(BuildContext context) => Live<double>(
    stream: player.stream.rate,
    initial: player.state.settings.rate,
    builder: (context, rate) => Live<double>(
      stream: player.stream.pitch,
      initial: player.state.settings.pitch,
      builder: (context, pitch) => Live<bool>(
        stream: player.stream.pitchCorrection,
        initial: player.state.settings.pitchCorrection,
        builder: (context, keep) {
          final st = semitonesOf(pitch);
          void flipKeep() => guard(() => player.setPitchCorrection(!keep));
          return Container(
            padding: const EdgeInsets.all(16),
            decoration: ShapeDecoration(
              color: Tokens.surface,
              shape: stackedSegmentShape(top: 16, bottom: 28),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  spacing: 2,
                  children: [
                    for (final (i, p) in presets.indexed)
                      _Preset(
                        label: _preset(p),
                        selected: (rate - p).abs() < 0.001,
                        first: i == 0,
                        last: i == presets.length - 1,
                        onTap: () => guard(() => player.setRate(p)),
                      ),
                  ],
                ),
                const SizedBox(height: 14),
                _ValueRow(label: 'Speed', value: phoneRate(rate)),
                PhoneTrack(
                  label: 'Speed',
                  format: (t) => phoneRate(_snapRate(t)),
                  step: 1 / 48,
                  share: _rateShare(rate),
                  onChanged: (t) {
                    final r = _snapRate(t);
                    guard(() => player.setRate(r));
                  },
                ),
                const SizedBox(height: 8),
                _ValueRow(label: 'Pitch', value: formatSemitones(st)),
                PhoneTrack(
                  label: 'Pitch',
                  format: (t) => formatSemitones(_snapPitch(t)),
                  share: (st + 12) / 24,
                  centred: true,
                  onChanged: (t) {
                    final s = _snapPitch(t);
                    guard(() => player.setPitch(pitchOf(s)));
                  },
                ),
                const SizedBox(height: 8),
                Semantics(
                  toggled: keep,
                  label: 'Keep pitch',
                  excludeSemantics: true,
                  onTap: flipKeep,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: flipKeep,
                    child: SizedBox(
                      height: 24,
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Keep pitch',
                              style: Tokens.body.copyWith(
                                fontSize: 14,
                                color: Tokens.fg,
                              ),
                            ),
                          ),
                          BoardSwitch(value: keep),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    ),
  );
}

/// One speed of the presets: 40 high, mono, the selected one a pill in
/// the accent.
class _Preset extends StatelessWidget {
  const _Preset({
    required this.label,
    required this.selected,
    required this.first,
    required this.last,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final bool first, last;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final shape = selected
        ? Tokens.pill
        : connectedSegmentShape(first: first, last: last, outer: 20, inner: 6);
    return Expanded(
      child: Semantics(
        button: true,
        selected: selected,
        label: '${label}x',
        excludeSemantics: true,
        onTap: onTap,
        child: FocusRing(
          shape: shape,
          child: Material(
            color: selected ? Tokens.accent : Tokens.tonal,
            shape: shape,
            child: InkWell(
              customBorder: shape,
              onTap: onTap,
              child: SizedBox(
                height: 40,
                child: Center(
                  child: Text(
                    label,
                    style: Tokens.numeric.copyWith(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      color: selected ? Tokens.onAccent : Tokens.onTonal,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A label and its value in the inset box, right-aligned.
class _ValueRow extends StatelessWidget {
  const _ValueRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Row(
      children: [
        Text(
          label,
          style: Tokens.label.copyWith(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: Tokens.fg,
          ),
        ),
        const Spacer(),
        Container(
          constraints: const BoxConstraints(minWidth: 64),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: ShapeDecoration(
            color: Tokens.inset,
            shape: Tokens.shape(Tokens.rXs),
          ),
          child: Text(
            value,
            textAlign: TextAlign.right,
            style: Tokens.numeric.copyWith(
              fontSize: 13,
              fontWeight: FontWeight.w500,
              color: Tokens.fg,
            ),
          ),
        ),
      ],
    ),
  );
}

/// The board's track at phone size: 32 high, a 4 rail, the handle an
/// upright bar 24 high; [centred] marks the middle and fills from it.
/// A tap or a drag sets it; [onChanged] takes the share of the track.
class PhoneTrack extends StatelessWidget {
  const PhoneTrack({
    super.key,
    required this.label,
    required this.format,
    required this.share,
    required this.onChanged,
    this.step = 1 / 24,
    this.centred = false,
  });

  final String label;

  /// What the track says at a share of it.
  final String Function(double share) format;

  /// How far the screen reader's increase and decrease move it.
  final double step;
  final double share;
  final bool centred;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      double at(Offset p) => (p.dx / c.maxWidth).clamp(0.0, 1.0);
      final up = (share + step).clamp(0.0, 1.0);
      final down = (share - step).clamp(0.0, 1.0);
      return Semantics(
        slider: true,
        label: label,
        value: format(share),
        increasedValue: format(up),
        decreasedValue: format(down),
        excludeSemantics: true,
        onIncrease: () => onChanged(up),
        onDecrease: () => onChanged(down),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: (d) => onChanged(at(d.localPosition)),
          onHorizontalDragUpdate: (d) => onChanged(at(d.localPosition)),
          child: CustomPaint(
            size: Size(c.maxWidth, 32),
            painter: _TrackPainter(
              share: share.clamp(0.0, 1.0),
              centred: centred,
              accent: Tokens.accent,
              rail: Tokens.surface4,
              mark: Tokens.fgFaint,
            ),
          ),
        ),
      );
    },
  );
}

class _TrackPainter extends CustomPainter {
  _TrackPainter({
    required this.share,
    required this.centred,
    required this.accent,
    required this.rail,
    required this.mark,
  });

  final double share;
  final bool centred;
  final Color accent, rail, mark;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final x = share * w;
    RRect bar(double l, double t, double r, double b) =>
        RRect.fromLTRBR(l, t, r, b, const Radius.circular(2));
    canvas.drawRRect(bar(0, 14, w, 18), Paint()..color = rail);
    final from = centred ? w / 2 : 0.0;
    if ((x - from).abs() > 0) {
      canvas.drawRRect(
        bar(math.min(from, x), 14, math.max(from, x), 18),
        Paint()..color = accent,
      );
    }
    if (centred) {
      canvas.drawRRect(
        RRect.fromLTRBR(w / 2 - 1, 10, w / 2 + 1, 22, const Radius.circular(1)),
        Paint()..color = mark,
      );
    }
    canvas.drawRRect(bar(x - 2, 4, x + 2, 28), Paint()..color = accent);
  }

  @override
  bool shouldRebuildSemantics(_TrackPainter oldDelegate) => false;

  @override
  bool shouldRepaint(_TrackPainter old) =>
      old.share != share ||
      old.centred != centred ||
      old.accent != accent ||
      old.rail != rail ||
      old.mark != mark;
}

/// The speed as the board writes it: "1.25×", "1×".
String phoneRate(double rate) => formatRate(rate).replaceFirst('x', '×');
