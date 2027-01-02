import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../features/now_playing/transport_actions.dart';
import '../studio/control_steps.dart';
import '../studio/playback_issues.dart';
import '../ui/glyphs.dart';
import '../ui/tokens.dart';
import '../ui/widgets/focus_ring.dart';
import '../util/reactive.dart';

/// mpv's volume is cubic: the gain in dB of [percent].
String volumeInDb(double percent, {required bool muted}) {
  if (muted || percent <= 0) return '−∞ dB';
  final v = 60 * math.log(percent / 100) / math.ln10;
  final s = v.abs() < 0.05 ? '0.0' : v.abs().toStringAsFixed(1);
  return '${v < -0.05
      ? '−'
      : v > 0.05
      ? '+'
      : ''}$s dB';
}

/// The volume: its icon (mute on a click), an 88 wide line with its
/// thumb, the level in dB.
class TransportVolume extends StatelessWidget {
  const TransportVolume({super.key, required this.player, required this.guard});

  final PlayerApi player;
  final CallGuard guard;

  /// Left and right belong to the track everywhere else: on the line they
  /// are its own. Up and down change the volume from anywhere.
  KeyEventResult _onKey(FocusNode _, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final step = ControlSteps.now.value.volume;
    switch (event.logicalKey) {
      case LogicalKeyboardKey.arrowRight:
        stepVolume(player, guard, step);
      case LogicalKeyboardKey.arrowLeft:
        stepVolume(player, guard, -step);
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) => Live<bool>(
    stream: player.stream.mute,
    initial: player.state.settings.mute,
    builder: (context, muted) => Live<double>(
      stream: player.stream.volumeMax,
      initial: player.state.settings.volumeMax,
      builder: (context, vmax) => Live<double>(
        stream: player.stream.volume,
        initial: player.state.settings.volume,
        builder: (context, vol) {
          final max = vmax < 100 ? 100.0 : vmax;
          final share = (vol / max).clamp(0.0, 1.0);
          void set(double dx) => guard(
            () => player.setVolume(
              ((dx / 88).clamp(0.0, 1.0) * max).roundToDouble(),
            ),
          );
          return Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              // The bare speaker of the board, 18 with its 8 gap, as the
              // mute button.
              Semantics(
                button: true,
                label: muted ? 'Unmute' : 'Mute',
                excludeSemantics: true,
                onTap: () => guard(() => player.setMute(!muted)),
                child: Tooltip(
                  message: muted ? 'Unmute' : 'Mute',
                  child: FocusRing(
                    child: InkWell(
                      onTap: () => guard(() => player.setMute(!muted)),
                      customBorder: Tokens.shape(Tokens.rXs),
                      child: SizedBox(
                        width: 26,
                        height: 32,
                        child: Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: GlyphIcon(
                            muted ? Glyphs.volumeOff : Glyphs.volume,
                            size: 18,
                            color: Tokens.fg,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              FocusRing(
                child: Focus(
                  onKeyEvent: _onKey,
                  child: Semantics(
                    slider: true,
                    label: 'Volume',
                    value: '${vol.round()} percent',
                    increasedValue:
                        '${(vol + 5).clamp(0, max).round()} percent',
                    decreasedValue:
                        '${(vol - 5).clamp(0, max).round()} percent',
                    onIncrease: () => stepVolume(player, guard, 5),
                    onDecrease: () => stepVolume(player, guard, -5),
                    excludeSemantics: true,
                    child: Listener(
                      onPointerSignal: (e) {
                        if (e is PointerScrollEvent) {
                          stepVolume(
                            player,
                            guard,
                            e.scrollDelta.dy < 0 ? 5 : -5,
                          );
                        }
                      },
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTapUp: (d) => set(d.localPosition.dx),
                        onHorizontalDragUpdate: (d) => set(d.localPosition.dx),
                        child: SizedBox(
                          width: 88,
                          height: 24,
                          child: CustomPaint(
                            painter: _VolumeLine(
                              share: share,
                              dim: muted,
                              palette: Tokens.palette,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                width: MediaQuery.textScalerOf(context).scale(60),
                child: Text(
                  volumeInDb(vol, muted: muted),
                  // At the default volume a hair wider than its box.
                  softWrap: false,
                  overflow: TextOverflow.visible,
                  style: Tokens.numeric.copyWith(
                    fontSize: 11.5,
                    color: Tokens.fgDim,
                  ),
                ),
              ),
            ],
          );
        },
      ),
    ),
  );
}

class _VolumeLine extends CustomPainter {
  _VolumeLine({required this.share, required this.dim, required this.palette});

  final double share;
  final bool dim;
  final Palette palette;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final y = size.height / 2 - 2;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(0, y, w, 4),
        const Radius.circular(2),
      ),
      Paint()..color = palette.surface4,
    );
    final fg = dim ? palette.fgFaint : palette.fg;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(0, y, share * w, 4),
        const Radius.circular(2),
      ),
      Paint()..color = fg,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(share * w - 2, y - 6, 4, 16),
        const Radius.circular(2),
      ),
      Paint()..color = fg,
    );
  }

  @override
  bool shouldRebuildSemantics(_VolumeLine oldDelegate) => false;

  @override
  bool shouldRepaint(_VolumeLine old) =>
      share != old.share || dim != old.dim || palette != old.palette;
}
