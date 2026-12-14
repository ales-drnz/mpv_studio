import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../studio/playback_issues.dart';
import '../../../ui/layout/layout.dart';
import '../../../ui/tokens.dart';
import '../../../ui/widgets/button_group.dart';
import '../../../ui/widgets/focus_ring.dart';
import '../../../ui/widgets/studio_popover.dart';
import '../../../ui/widgets/controls.dart';
import '../../../util/reactive.dart';
import '../transport_actions.dart';

/// Speed and pitch side by side, as the engine moves them: the usual
/// speeds as one tap, the speed on a log track with 1x in the middle, the
/// pitch in semitones (a pitch of 2 is an octave, 12 up), and Keep pitch,
/// which holds the pitch when the speed changes. [SpeedChip] shows it in
/// a popover, wherever the speed is set.
/// The speed presets, the speed and pitch sliders and Keep pitch.
class SpeedPitchPanel extends StatelessWidget {
  const SpeedPitchPanel({super.key, required this.player, required this.guard});

  final PlayerApi player;
  final CallGuard guard;

  /// The speeds one tap away.
  static const presets = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0];

  /// A preset as the board writes it, without the "x" the six would not
  /// fit the popover with: "0.5", "0.75", "1.0", "2.0".
  static String presetLabel(double p) =>
      p.toStringAsFixed(p * 10 == (p * 10).roundToDouble() ? 1 : 2);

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
        builder: (context, keep) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                // Room for a focused preset's ring, which the scroll view
                // would clip down to its corners.
                padding: const EdgeInsets.all(FocusRing.gap + FocusRing.width),
                child: ConnectedButtonGroup(
                  items: [
                    for (final p in presets)
                      ButtonGroupItem(
                        label: presetLabel(p),
                        selected: (rate - p).abs() < 0.001,
                        onPressed: () => guard(() => player.setRate(p)),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: Tokens.s4),
            SliderRow(
              label: 'Speed',
              value: rate,
              min: 0.25,
              max: 4,
              scale: SliderScale.log,
              resetTo: 1,
              format: formatRate,
              onChanged: (v) => guard(() => player.setRate(v)),
            ),
            SliderRow(
              label: 'Pitch',
              description: 'In semitones; 12 is an octave',
              value: semitonesOf(pitch),
              min: -12,
              max: 12,
              divisions: 24,
              resetTo: 0,
              format: formatSemitones,
              onChanged: (v) => guard(() => player.setPitch(pitchOf(v))),
            ),
            SwitchRow(
              label: 'Keep pitch',
              subtitle: 'Hold the pitch when the speed changes',
              value: keep,
              onChanged: (v) => guard(() => player.setPitchCorrection(v)),
            ),
          ],
        ),
      ),
    ),
  );
}

/// The speed as a chip ("1x", "1.25x") that opens [SpeedPitchPanel] in a
/// popover above it: the transport bar's speed control. It takes the
/// secondary selection fill when the speed is not 1x.
class SpeedChip extends StatefulWidget {
  const SpeedChip({super.key, required this.player, required this.guard});

  final PlayerApi player;
  final CallGuard guard;

  @override
  State<SpeedChip> createState() => _SpeedChipState();
}

class _SpeedChipState extends State<SpeedChip> {
  final _popover = StudioPopoverController();

  @override
  void dispose() {
    _popover.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Live<double>(
    stream: widget.player.stream.rate,
    initial: widget.player.state.settings.rate,
    builder: (context, rate) {
      final normal = (rate - 1).abs() < 0.001;
      final fill = normal ? Tokens.tonal : Tokens.accentContainer;
      final fg = normal ? Tokens.onTonal : Tokens.onAccentContainer;
      final height = math.max(Tokens.controlH, context.layout.minTap);
      return StudioPopover(
        controller: _popover,
        preferAbove: true,
        maxWidth: 400,
        semanticLabel: 'Speed and pitch',
        builder: (_) =>
            SpeedPitchPanel(player: widget.player, guard: widget.guard),
        child: ListenableBuilder(
          listenable: _popover,
          builder: (context, _) => Semantics(
            button: true,
            expanded: _popover.isOpen,
            label: 'Speed and pitch',
            value: formatRate(rate),
            excludeSemantics: true,
            onTap: _popover.toggle,
            child: Tooltip(
              message: 'Speed and pitch',
              child: FocusRing(
                child: Material(
                  color: fill,
                  shape: Tokens.pill,
                  child: InkWell(
                    onTap: _popover.toggle,
                    customBorder: Tokens.pill,
                    child: SizedBox(
                      height: height,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: Tokens.s12,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.speed_rounded,
                              size: Tokens.iconMd,
                              color: fg,
                            ),
                            const SizedBox(width: Tokens.s8),
                            Text(
                              formatRate(rate),
                              style: Tokens.numeric.copyWith(
                                color: fg,
                                fontSize: 13,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}

/// The semitones a pitch ratio shifts by, to a tenth (a pitch set
/// elsewhere can fall between semitones).
double semitonesOf(double pitch) => pitch <= 0
    ? 0
    : (12 * math.log(pitch) / math.ln2 * 10).roundToDouble() / 10;

/// The pitch ratio of a shift by [semitones].
double pitchOf(double semitones) => math.pow(2, semitones / 12).toDouble();

/// "+3 st", "0 st", "-5 st", "+0.5 st".
String formatSemitones(double semitones) {
  final whole = semitones == semitones.roundToDouble();
  final s = whole ? semitones.round().toString() : semitones.toStringAsFixed(1);
  return '${semitones > 0 ? '+' : ''}$s st';
}
