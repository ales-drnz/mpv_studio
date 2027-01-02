import 'package:material_ui/material_ui.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../features/now_playing/transport_actions.dart';
import '../features/now_playing/widgets/playback_busy.dart';
import '../studio/playback_issues.dart';
import '../ui/glyphs.dart';
import '../ui/tokens.dart';
import '../ui/widgets/focus_ring.dart';
import '../ui/widgets/studio_spinner.dart';
import '../util/reactive.dart';
import 'transport_buttons.dart';
import 'transport_seek_row.dart';

/// The centre of the transport bar: shuffle, previous, play, next and
/// repeat over the seek line.
class TransportControls extends StatelessWidget {
  const TransportControls({
    super.key,
    required this.player,
    required this.guard,
    this.empty = false,
  });

  final PlayerApi player;
  final CallGuard guard;
  final bool empty;

  @override
  Widget build(BuildContext context) {
    final notify = feedbackFor(context);
    // The play button as far below the bar's top as the seek line is
    // above its bottom: 8 over the button, 9 under the line (the middle
    // of its 18 high row), in the bar's 72.
    return Padding(
      padding: const EdgeInsets.fromLTRB(Tokens.s24, 8, Tokens.s24, 0),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.start,
        children: [
          SizedBox(
            height: 44,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Live<bool>(
                  stream: player.stream.shuffle,
                  initial: player.state.playback.shuffle,
                  builder: (context, on) => BarIcon(
                    icon: Glyphs.shuffle,
                    tooltip: on ? 'Shuffle on' : 'Shuffle off',
                    label: 'Shuffle',
                    size: 36,
                    iconSize: 18,
                    on: on,
                    onTap: () => guard(() => player.setShuffle(!on)),
                  ),
                ),
                const SizedBox(width: 6),
                BarIcon(
                  icon: Glyphs.prev,
                  tooltip: 'Previous',
                  size: 40,
                  strong: true,
                  onTap: () =>
                      skipTrack(player, guard, forward: false, notify: notify),
                ),
                const SizedBox(width: 6 + Tokens.s4),
                _Play(player: player, guard: guard, empty: empty),
                const SizedBox(width: 6 + Tokens.s4),
                BarIcon(
                  icon: Glyphs.next,
                  tooltip: 'Next',
                  size: 40,
                  strong: true,
                  onTap: () =>
                      skipTrack(player, guard, forward: true, notify: notify),
                ),
                const SizedBox(width: 6),
                Live<Loop>(
                  stream: player.stream.loop,
                  initial: player.state.playback.loop,
                  builder: (context, loop) => BarIcon(
                    icon: loop == Loop.file ? Glyphs.repeatOne : Glyphs.repeat,
                    tooltip: switch (loop) {
                      Loop.off => 'Repeat off',
                      Loop.file => 'Repeat this track',
                      Loop.playlist => 'Repeat the queue',
                    },
                    label: 'Repeat',
                    value: switch (loop) {
                      Loop.off => 'off',
                      Loop.file => 'this track',
                      Loop.playlist => 'the queue',
                    },
                    size: 36,
                    iconSize: 18,
                    on: loop != Loop.off,
                    onTap: () => guard(() => player.setLoop(nextLoop(loop))),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 2),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620),
            // Nothing on, the queue full or not: no time and a bare
            // rail, not a thumb at 0:00.
            child: Live<Playlist>(
              stream: player.stream.playlist,
              initial: player.state.playback.playlist,
              builder: (context, pl) => SizedBox(
                width: double.infinity,
                height: 18,
                child: LiveArea(
                  child: TransportSeekRow(
                    player: player,
                    guard: guard,
                    empty: empty || pl.current == null,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Play extends StatelessWidget {
  const _Play({required this.player, required this.guard, this.empty = false});

  final PlayerApi player;
  final CallGuard guard;

  /// Nothing queued: the button in the quiet tone.
  final bool empty;

  @override
  Widget build(BuildContext context) => PlaybackBusy(
    player: player,
    builder: (context, wait) => Live<bool>(
      stream: player.stream.playWhenReady,
      initial: player.state.playback.playWhenReady,
      builder: (context, playing) {
        final shape = Tokens.shape(14);
        final label = playing ? 'Pause' : 'Play';
        return Semantics(
          button: true,
          label: label,
          value: wait?.label,
          excludeSemantics: true,
          onTap: () => togglePlay(player, guard),
          child: Tooltip(
            message: wait == null ? label : '$label (${wait.label})',
            child: FocusRing(
              shape: shape,
              child: Material(
                color: empty ? Tokens.surface4 : Tokens.accent,
                shape: shape,
                child: InkWell(
                  onTap: () => togglePlay(player, guard),
                  customBorder: shape,
                  // Square: the one primary control of the bar.
                  child: SizedBox(
                    width: 44,
                    height: 44,
                    child: Center(
                      child: wait != null && wait.spins && !empty
                          ? const StudioSpinner(
                              key: ValueKey('play-busy'),
                              size: 22,
                              onAccent: true,
                            )
                          : GlyphIcon(
                              playing && !empty ? Glyphs.pause : Glyphs.play,
                              size: 22,
                              color: empty ? Tokens.fg : Tokens.onAccent,
                            ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    ),
  );
}
