import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../studio/control_steps.dart';
import '../../../studio/playback_issues.dart';
import '../../../ui/widgets/focus_ring.dart';
import '../../../util/duration_format.dart';

/// What every seek line is besides its drawing and its drags: a slider to
/// a screen reader, which steps through the track, and a stop of the Tab
/// key.
class SeekControl extends StatelessWidget {
  const SeekControl({
    super.key,
    required this.player,
    required this.guard,
    required this.position,
    required this.total,
    required this.child,
    this.tabStop = true,
  });

  final PlayerApi player;
  final CallGuard guard;

  /// Where the line shows its thumb, of a track [total] long: zero for one
  /// that cannot seek.
  final Duration position;
  final Duration total;

  /// Whether Tab stops here.
  final bool tabStop;
  final Widget child;

  void _step(int by) => guard(
    () => player.seek(ControlSteps.now.value.seek * by, relative: true),
  );

  String _at(Duration at) {
    final shown = at < Duration.zero
        ? Duration.zero
        : at > total
        ? total
        : at;
    return '${formatDuration(shown)} of ${formatDuration(total)}';
  }

  /// Left and right seek from anywhere in the app: here up and down do
  /// too, as on any slider, and Home goes back to the start.
  KeyEventResult _onKey(FocusNode _, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    switch (event.logicalKey) {
      case LogicalKeyboardKey.arrowUp:
        _step(1);
      case LogicalKeyboardKey.arrowDown:
        _step(-1);
      case LogicalKeyboardKey.home:
        guard(() => player.seek(Duration.zero));
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final seekable = total > Duration.zero;
    final step = ControlSteps.now.value.seek;
    return FocusRing(
      child: Focus(
        canRequestFocus: seekable && tabStop,
        onKeyEvent: _onKey,
        child: Semantics(
          slider: true,
          label: 'Seek',
          value: seekable ? _at(position) : 'Not seekable',
          increasedValue: seekable ? _at(position + step) : null,
          decreasedValue: seekable ? _at(position - step) : null,
          onIncrease: seekable ? () => _step(1) : null,
          onDecrease: seekable ? () => _step(-1) : null,
          excludeSemantics: true,
          child: child,
        ),
      ),
    );
  }
}
