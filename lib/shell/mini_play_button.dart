import 'package:material_ui/material_ui.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../features/now_playing/widgets/playback_busy.dart'
    show PlaybackBusy, PlaybackWait;
import '../studio/playback_issues.dart';
import '../ui/glyphs.dart';
import '../ui/studio_icon.dart';
import '../ui/tokens.dart';
import '../ui/widgets/focus_ring.dart';
import '../ui/widgets/studio_spinner.dart';
import '../util/reactive.dart';

/// Play and pause, bound to `playWhenReady`, ringed by a spinner while the
/// track loads, buffers or seeks.
class MiniPlayButton extends StatelessWidget {
  final PlayerApi player;
  final CallGuard guard;

  /// When set, a ring around the button shows this much progress.
  final double? progress;

  /// The phone's button: a circle, playing or not.
  final bool board;
  const MiniPlayButton({
    super.key,
    required this.player,
    required this.guard,
    this.progress,
    this.board = false,
  });

  static const double _size = 48;

  @override
  Widget build(BuildContext context) => PlaybackBusy(
    player: player,
    builder: (context, wait) => Live<bool>(
      stream: player.stream.playWhenReady,
      initial: player.state.playback.playWhenReady,
      builder: (context, wants) {
        final action = wants ? 'Pause' : 'Play';
        void onTap() => guard(wants ? player.pause : player.play);
        const shape = CircleBorder();
        return Semantics(
          button: true,
          label: action,
          value: wait?.label,
          excludeSemantics: true,
          onTap: onTap,
          child: Tooltip(
            message: wait == null ? action : '$action (${wait.label})',
            child: FocusRing(
              shape: shape,
              child: Material(
                type: board ? MaterialType.canvas : MaterialType.transparency,
                color: board ? Tokens.accent : null,
                shape: board ? shape : null,
                child: InkWell(
                  onTap: onTap,
                  customBorder: shape,
                  child: SizedBox.square(
                    dimension: _size,
                    child: board ? _filled(wants, wait) : _ringed(wants, wait),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    ),
  );

  Widget _filled(bool wants, PlaybackWait? wait) => Center(
    child: wait != null
        ? const StudioSpinner(
            key: ValueKey('mini-waiting'),
            size: 20,
            onAccent: true,
          )
        : GlyphIcon(
            wants ? Glyphs.pause : Glyphs.play,
            size: 20,
            color: Tokens.onAccent,
          ),
  );

  Widget _ringed(bool wants, PlaybackWait? wait) => Stack(
    alignment: Alignment.center,
    children: [
      if (wait != null)
        const StudioSpinner(key: ValueKey('mini-waiting'), size: _size - 2)
      else if (progress != null)
        StudioSpinner(size: _size - 2, value: progress),
      Container(
        width: _size - 8,
        height: _size - 8,
        decoration: BoxDecoration(shape: BoxShape.circle, color: Tokens.accent),
        child: StudioIcon(
          wants ? Icons.pause_rounded : Icons.play_arrow_rounded,
          size: 24,
          color: Tokens.onAccent,
        ),
      ),
    ],
  );
}

/// Next on the phone card: a 44 round button.
class MiniNextButton extends StatelessWidget {
  const MiniNextButton({super.key, required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: 'Next',
    excludeSemantics: true,
    onTap: onTap,
    child: Tooltip(
      message: 'Next',
      child: FocusRing(
        shape: const CircleBorder(),
        child: Material(
          type: MaterialType.transparency,
          shape: const CircleBorder(),
          child: InkWell(
            onTap: onTap,
            customBorder: const CircleBorder(),
            child: SizedBox.square(
              dimension: 44,
              child: Center(
                child: GlyphIcon(Glyphs.next, size: 20, color: Tokens.fg),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
