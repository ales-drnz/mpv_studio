import 'package:material_ui/material_ui.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../features/effects/rack_controller.dart';
import '../features/now_playing/track_identity.dart';
import '../features/now_playing/transport_actions.dart';
import '../features/now_playing/widgets/cover_art_view.dart';
import '../studio/playback_issues.dart';
import '../ui/layout/layout.dart';
import '../ui/tokens.dart';
import '../ui/widgets/focus_ring.dart';
import '../ui/widgets/round_icon_button.dart';
import '../util/reactive.dart';
import 'floating_pill.dart';
import 'fx_bypass_toggle.dart';
import 'mini_play_button.dart';
import 'mini_player_menu.dart';
import 'mini_progress_bar.dart';
import 'player_sheet.dart';
import 'rail_mini_player.dart';
import 'transport_bar.dart';

export 'fx_bypass_toggle.dart';
export 'mini_progress_bar.dart' show MiniProgressBar;

/// The persistent mini-player shown on every section but Now Playing: cover,
/// title and artist, play and pause bound to `playWhenReady`, previous and
/// next, a thin seekable progress bar, a ring while the track loads,
/// buffers or seeks, and the FX bypass toggle of the effects [rack].
///
/// [variant] fits it to the shell: a full [MiniPlayerVariant.bar] under
/// the sidebar or the rail, a trimmed [MiniPlayerVariant.compact] bar above
/// the phone tab bar, or a vertical [MiniPlayerVariant.rail] stack at the
/// foot of the navigation rail on low windows. Tapping the cover or the
/// title calls [onOpen] (Now Playing). On touch, a swipe left or right on
/// them goes to the next or previous track and a swipe up opens Now Playing;
/// with a pointer they light up on hover and a right-click opens a menu.
/// Next and previous say so at either end of the queue. The player calls
/// run through [guard]; the shell owns the safe-area insets around it.
class MiniPlayer extends StatelessWidget {
  final PlayerApi player;
  final RackController? rack;
  final VoidCallback? onOpen;
  final MiniPlayerVariant variant;
  final CallGuard guard;

  const MiniPlayer({
    super.key,
    required this.player,
    this.rack,
    this.onOpen,
    this.variant = MiniPlayerVariant.bar,
    this.guard = unguarded,
  });

  /// The swipe speed, in logical pixels per second, that counts as a
  /// swipe rather than a slow drag.
  static const double _swipeVelocity = 300;

  void _skip(BuildContext context, {required bool forward}) =>
      skipTrack(player, guard, forward: forward, notify: feedbackFor(context));

  Future<void> _menu(BuildContext context, Rect position) => showMiniPlayerMenu(
    context,
    position,
    player: player,
    guard: guard,
    onOpen: onOpen,
  );

  @override
  Widget build(BuildContext context) {
    if (variant == MiniPlayerVariant.rail) {
      return RailMiniPlayer(
        player: player,
        guard: guard,
        onNext: () => _skip(context, forward: true),
        onOpen: onOpen,
      );
    }
    final compact = variant == MiniPlayerVariant.compact;
    final touch = context.layout.isTouch;
    final drag = PlayerSheet.maybeOf(context)?.drag;
    // Shape contrast: a round cover (the logo's disc), a large accent
    // circle for play, smaller tonal circles for the rest.
    final info = Row(
      children: [
        ExcludeSemantics(
          child: CoverArtView(player: player, size: 48, radius: Tokens.rPill),
        ),
        const SizedBox(width: Tokens.s12),
        Expanded(
          child: _MiniTitle(player: player, board: compact),
        ),
      ],
    );
    final infoArea = GestureDetector(
      key: const ValueKey('mini-info'),
      onSecondaryTapUp: (d) => _menu(context, d.globalPosition & Size.zero),
      onLongPressStart: (d) => _menu(context, d.globalPosition & Size.zero),
      onHorizontalDragEnd: touch
          ? (d) {
              final v = d.primaryVelocity ?? 0;
              if (v.abs() < _swipeVelocity) return;
              _skip(context, forward: v < 0);
            }
          : null,
      // On a phone Now Playing rises with the finger.
      onVerticalDragUpdate: touch && drag != null
          ? (d) => drag.dragBy(d.delta.dy)
          : null,
      onVerticalDragCancel: touch && drag != null
          ? () => drag.release(0)
          : null,
      onVerticalDragEnd: !touch || onOpen == null
          ? null
          : (d) {
              final v = d.primaryVelocity ?? 0;
              if (drag != null) {
                drag.release(v);
              } else if (v < -_swipeVelocity) {
                onOpen!();
              }
            },
      child: Semantics(
        button: onOpen != null,
        hint: onOpen != null ? 'Open Now Playing' : null,
        onTap: onOpen,
        child: _OpenTooltip(
          enabled: onOpen != null,
          child: FocusRing(
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                onTap: onOpen,
                customBorder: Tokens.pill,
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: context.layout.minTap),
                  child: info,
                ),
              ),
            ),
          ),
        ),
      ),
    );

    if (compact) {
      // The phone's pill, over the page: the progress under the words;
      // none until something plays.
      return Live<Playlist>(
        stream: player.stream.playlist,
        initial: player.state.playback.playlist,
        builder: (context, pl) => pl.current == null
            ? const SizedBox(width: double.infinity)
            : Padding(
                padding: const EdgeInsets.fromLTRB(
                  Tokens.s16,
                  0,
                  Tokens.s16,
                  Tokens.s8,
                ),
                child: FloatingPill(
                  child: Row(
                    children: [
                      Expanded(child: infoArea),
                      const SizedBox(width: Tokens.s8),
                      MiniNextButton(
                        onTap: () => _skip(context, forward: true),
                      ),
                      const SizedBox(width: Tokens.s4),
                      MiniPlayButton(player: player, guard: guard, board: true),
                    ],
                  ),
                ),
              ),
      );
    }

    // The bar: info on the left, the transport in the centre, the time
    // and the progress with the FX switch on the right, on the chrome.
    // Below [_roomyBar] the FX switch drops its label; the times drop out
    // by themselves when they leave the progress no room.
    // A wide window has the full transport bar of the design board.
    return LayoutBuilder(
      builder: (context, outer) => outer.maxWidth >= _transportBar
          ? Material(
              type: MaterialType.transparency,
              child: TransportBar(
                player: player,
                guard: guard,
                rack: rack,
                onOpen: onOpen,
              ),
            )
          : _narrowBar(context, infoArea),
    );
  }

  Widget _narrowBar(BuildContext context, Widget infoArea) {
    return Material(
      type: MaterialType.transparency,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          Tokens.s16,
          0,
          Tokens.s16,
          Tokens.s8,
        ),
        child: LayoutBuilder(
          // At least 64 tall; large text grows it instead of clipping
          // the title and the artist.
          builder: (context, c) => ConstrainedBox(
            constraints: const BoxConstraints(minHeight: _barHeight),
            child: Row(
              children: [
                Expanded(flex: 4, child: infoArea),
                const SizedBox(width: Tokens.s16),
                RoundIconButton(
                  icon: Icons.skip_previous_rounded,
                  tooltip: 'Previous',
                  tone: RoundTone.tonal,
                  diameter: 40,
                  onTap: () => _skip(context, forward: false),
                ),
                const SizedBox(width: Tokens.s8),
                MiniPlayButton(player: player, guard: guard),
                const SizedBox(width: Tokens.s8),
                RoundIconButton(
                  icon: Icons.skip_next_rounded,
                  tooltip: 'Next',
                  tone: RoundTone.tonal,
                  diameter: 40,
                  onTap: () => _skip(context, forward: true),
                ),
                const SizedBox(width: Tokens.s16),
                Expanded(
                  flex: 4,
                  child: Row(
                    children: [
                      // A seek line across a 2560 window is too long to
                      // read a position from.
                      Expanded(
                        child: Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(
                              maxWidth: _maxProgress,
                            ),
                            child: MiniTimedProgress(
                              player: player,
                              guard: guard,
                            ),
                          ),
                        ),
                      ),
                      if (rack != null) ...[
                        const SizedBox(width: Tokens.s16),
                        FxBypassToggle(
                          rack: rack!,
                          compact: c.maxWidth < _roomyBar,
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// The bar width from which it is the full transport bar.
  static const double _transportBar = 1120;

  /// The bar width from which the FX switch shows its label.
  static const double _roomyBar = 640;

  /// The bar's least height.
  static const double _barHeight = 64;

  /// The widest the position and its seek line grow.
  static const double _maxProgress = 640;
}

/// "Open Now Playing" on hover, when the title opens it.
class _OpenTooltip extends StatelessWidget {
  const _OpenTooltip({required this.enabled, required this.child});

  final bool enabled;
  final Widget child;

  @override
  Widget build(BuildContext context) => enabled
      ? Tooltip(
          message: 'Open Now Playing',
          waitDuration: const Duration(milliseconds: 600),
          child: child,
        )
      : child;
}

/// The shapes of the [MiniPlayer].
enum MiniPlayerVariant {
  /// A full-width bar: cover, title, FX toggle, previous, play and next.
  bar,

  /// The bar trimmed for a phone: smaller cover, icon-only FX toggle, no
  /// previous button (swipe right on the title instead).
  compact,

  /// A narrow vertical stack for the navigation rail: play and pause ringed
  /// by the progress, and next.
  rail,
}

class _MiniTitle extends StatelessWidget {
  final PlayerApi player;

  /// The phone's: 14 semibold over 12.5 dim, the progress under them.
  final bool board;
  const _MiniTitle({required this.player, this.board = false});

  @override
  Widget build(BuildContext context) {
    return LiveTrackIdentity(
      player: player,
      builder: (context, id) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            id.displayTitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Tokens.body.copyWith(
              fontWeight: FontWeight.w600,
              fontSize: board ? 14 : null,
            ),
          ),
          if (id.artist case final artist?)
            Text(
              artist,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: board
                  ? Tokens.label.copyWith(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w400,
                      color: Tokens.fgDim,
                    )
                  : Tokens.label,
            ),
          if (board) ...[
            const SizedBox(height: 3),
            SizedBox(
              height: 3,
              child: LiveArea(child: MiniThinProgress(player: player)),
            ),
          ],
        ],
      ),
    );
  }
}
