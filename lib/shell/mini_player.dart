import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../features/effects/rack_controller.dart';
import '../features/now_playing/track_identity.dart';
import '../features/now_playing/transport_actions.dart';
import '../features/now_playing/widgets/cover_art.dart';
import '../features/now_playing/widgets/transport_controls.dart'
    show PlaybackBusy, PlaybackWait;
import '../studio/playback_issues.dart';
import '../ui/layout/layout.dart';
import '../ui/glyphs.dart';
import '../ui/tokens.dart';
import 'transport_bar.dart';
import '../ui/widgets/studio_spinner.dart';
import '../ui/widgets/focus_ring.dart';
import '../ui/widgets/round_icon_button.dart';
import '../util/duration_format.dart';
import '../util/reactive.dart';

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

  Future<void> _menu(BuildContext context, Offset position) async {
    final s = player.state;
    final picked = await showStudioMenu<_MiniAction>(
      context,
      position: position,
      title: 'Now Playing',
      items: [
        if (onOpen != null)
          const StudioMenuItem(
            value: _MiniAction.open,
            label: 'Open Now Playing',
            icon: Icons.open_in_full_rounded,
          ),
        StudioMenuItem(
          value: _MiniAction.playPause,
          label: s.playback.playWhenReady ? 'Pause' : 'Play',
          icon: s.playback.playWhenReady
              ? Icons.pause_rounded
              : Icons.play_arrow_rounded,
        ),
        const StudioMenuItem(
          value: _MiniAction.previous,
          label: 'Previous track',
          icon: Icons.skip_previous_rounded,
        ),
        const StudioMenuItem(
          value: _MiniAction.next,
          label: 'Next track',
          icon: Icons.skip_next_rounded,
        ),
        StudioMenuItem(
          value: _MiniAction.mute,
          label: s.settings.mute ? 'Unmute' : 'Mute',
          icon: s.settings.mute
              ? Icons.volume_up_rounded
              : Icons.volume_off_rounded,
        ),
        const StudioMenuItem(
          value: _MiniAction.stop,
          label: 'Stop',
          icon: Icons.stop_rounded,
        ),
      ],
    );
    if (!context.mounted) return;
    switch (picked) {
      case null:
        return;
      case _MiniAction.open:
        onOpen?.call();
      case _MiniAction.playPause:
        await togglePlay(player, guard);
      case _MiniAction.previous:
        _skip(context, forward: false);
      case _MiniAction.next:
        _skip(context, forward: true);
      case _MiniAction.mute:
        await guard(() => player.setMute(!s.settings.mute));
      case _MiniAction.stop:
        await stopKeepingQueue(player, guard);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (variant == MiniPlayerVariant.rail) {
      return _RailMini(
        player: player,
        guard: guard,
        onNext: () => _skip(context, forward: true),
        onOpen: onOpen,
      );
    }
    final compact = variant == MiniPlayerVariant.compact;
    final touch = context.layout.isTouch;
    // Shape contrast: a round cover (the logo's disc), a large accent
    // circle for play, smaller tonal circles for the rest; the phone's
    // card has the board's rounded square cover.
    final info = Row(
      children: [
        ExcludeSemantics(
          child: CoverArtView(
            player: player,
            size: 48,
            radius: compact ? Tokens.rSm : Tokens.rPill,
          ),
        ),
        const SizedBox(width: Tokens.s12),
        Expanded(
          child: _MiniTitle(player: player, board: compact),
        ),
      ],
    );
    final infoArea = GestureDetector(
      key: const ValueKey('mini-info'),
      onSecondaryTapUp: (d) => _menu(context, d.globalPosition),
      onLongPressStart: (d) => _menu(context, d.globalPosition),
      onHorizontalDragEnd: touch
          ? (d) {
              final v = d.primaryVelocity ?? 0;
              if (v.abs() < _swipeVelocity) return;
              _skip(context, forward: v < 0);
            }
          : null,
      onVerticalDragEnd: touch && onOpen != null
          ? (d) {
              if ((d.primaryVelocity ?? 0) < -_swipeVelocity) onOpen!();
            }
          : null,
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
      // The board's phone card: 64 high in the raised tone, 8 from the
      // screen edges and the tab bar, play a rounded square, the progress
      // a 3 high line along its foot; none until something plays.
      return Live<Playlist>(
        stream: player.stream.playlist,
        initial: player.state.playback.playlist,
        builder: (context, pl) => pl.current == null
            ? const SizedBox(width: double.infinity)
            : Padding(
                padding: const EdgeInsets.fromLTRB(
                  Tokens.s8,
                  Tokens.s8,
                  Tokens.s8,
                  Tokens.s8,
                ),
                child: Material(
                  color: Tokens.surface3,
                  shape: Tokens.shape(20),
                  clipBehavior: Clip.antiAlias,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 64),
                    child: Stack(
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(
                            Tokens.s8,
                            Tokens.s8,
                            Tokens.s8,
                            Tokens.s8,
                          ),
                          child: Row(
                            children: [
                              Expanded(child: infoArea),
                              const SizedBox(width: Tokens.s12),
                              _PlayPause(
                                player: player,
                                guard: guard,
                                board: true,
                              ),
                              _MiniNext(
                                onTap: () => _skip(context, forward: true),
                              ),
                            ],
                          ),
                        ),
                        Positioned(
                          left: Tokens.s16,
                          right: Tokens.s16,
                          bottom: 0,
                          child: _ThinProgress(player: player),
                        ),
                      ],
                    ),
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
                _PlayPause(player: player, guard: guard),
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
                            child: _TimedProgress(player: player, guard: guard),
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

/// Position, the progress pill and the length, in a row.
class _TimedProgress extends StatelessWidget {
  const _TimedProgress({required this.player, required this.guard});

  final PlayerApi player;
  final CallGuard guard;

  /// The least the progress pill keeps between the times.
  static const double _minBar = 48;

  @override
  Widget build(BuildContext context) {
    final style = Tokens.numeric.copyWith(fontSize: 11);
    final scaler = MediaQuery.textScalerOf(context);
    double widthOf(String text) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: style),
        textDirection: TextDirection.ltr,
        textScaler: scaler,
        maxLines: 1,
      )..layout();
      final w = painter.width.ceilToDouble();
      painter.dispose();
      return w;
    }

    Widget time(String text, TextAlign align) => Text(
      text,
      style: style,
      maxLines: 1,
      softWrap: false,
      textAlign: align,
    );

    return LayoutBuilder(
      builder: (context, c) => Live<Playlist>(
        stream: player.stream.playlist,
        initial: player.state.playback.playlist,
        builder: (context, pl) => Live<Duration>(
          stream: player.stream.duration,
          initial: player.state.playback.duration,
          builder: (context, d) => Live<Duration>(
            stream: player.stream.position,
            initial: player.state.playback.position,
            builder: (context, p) {
              // Nothing on: no time, as the full transport bar says it.
              final none = pl.current == null;
              final at = none ? '-:--' : formatDuration(p);
              final length = none
                  ? '-:--'
                  : markEstimated(
                      formatDuration(d),
                      player.state.playback.durationEstimated,
                    );
              // Both labels take the wider one's width, so the pill does not
              // shift as the position grows.
              final label = math.max(widthOf(at), widthOf(length));
              final bar = MiniProgressBar(player: player, guard: guard);
              // Hour-long times on a narrow bar: the pill alone.
              if (c.maxWidth < 2 * (label + Tokens.s12) + _minBar) return bar;
              return Row(
                children: [
                  SizedBox(width: label, child: time(at, TextAlign.end)),
                  const SizedBox(width: Tokens.s12),
                  Expanded(child: bar),
                  const SizedBox(width: Tokens.s12),
                  SizedBox(width: label, child: time(length, TextAlign.start)),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

enum _MiniAction { open, playPause, previous, next, mute, stop }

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

/// The rail mini-player: play and pause inside a ring that shows the
/// progress (or spins while waiting), then next.
class _RailMini extends StatelessWidget {
  final PlayerApi player;
  final CallGuard guard;
  final VoidCallback onNext;
  final VoidCallback? onOpen;
  const _RailMini({
    required this.player,
    required this.guard,
    required this.onNext,
    this.onOpen,
  });

  @override
  Widget build(BuildContext context) {
    // The cover says what plays, and opens Now Playing, as the title does in
    // the other mini-players. A low window (a phone in landscape) has
    // room for two targets under the rail's: the cover and play; next
    // stays on Now Playing and the media keys.
    final short = context.layout.isShort;
    final cover = CoverArtView(
      player: player,
      size: Tokens.controlH,
      radius: Tokens.rPill,
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Tooltip(
          message: 'Open Now Playing',
          child: Semantics(
            button: onOpen != null,
            label: 'Open Now Playing',
            onTap: onOpen,
            excludeSemantics: true,
            child: FocusRing(
              shape: const CircleBorder(),
              child: Material(
                type: MaterialType.transparency,
                child: InkWell(
                  onTap: onOpen,
                  customBorder: const CircleBorder(),
                  child: SizedBox.square(
                    dimension: context.layout.minTap,
                    child: Center(child: cover),
                  ),
                ),
              ),
            ),
          ),
        ),
        Live<Duration>(
          stream: player.stream.duration,
          initial: player.state.playback.duration,
          builder: (context, duration) => Live<Duration>(
            stream: player.stream.position,
            initial: player.state.playback.position,
            builder: (context, position) {
              final total = duration.inMilliseconds;
              final f = total <= 0
                  ? 0.0
                  : (position.inMilliseconds / total).clamp(0.0, 1.0);
              return _PlayPause(player: player, guard: guard, progress: f);
            },
          ),
        ),
        if (!short)
          RoundIconButton(
            icon: Icons.skip_next_rounded,
            tooltip: 'Next',
            onTap: onNext,
          ),
      ],
    );
  }
}

/// A slim progress pill of the mini-player. With a pointer, a click or
/// drag anywhere on it seeks (the hit area is taller than the pill). On
/// touch it only shows the progress: a strip this thin is no tap target
/// and sits next to the swipe area, so seeking is left to Now Playing and to
/// the screen reader's increase and decrease actions.
class MiniProgressBar extends StatelessWidget {
  final PlayerApi player;
  final CallGuard guard;
  const MiniProgressBar({
    super.key,
    required this.player,
    this.guard = unguarded,
  });

  static const double _hit = 16;

  static String _of(Duration at, Duration total) {
    final clamped = at < Duration.zero
        ? Duration.zero
        : (at > total ? total : at);
    return '${formatDuration(clamped)} of ${formatDuration(total)}';
  }

  void _seekAt(double dx, double width, Duration duration) {
    if (width <= 0 || duration <= Duration.zero) return;
    final f = (dx / width).clamp(0.0, 1.0);
    guard(() => player.seek(duration * f));
  }

  @override
  Widget build(BuildContext context) {
    final touch = context.layout.isTouch;
    return Live<Duration>(
      stream: player.stream.duration,
      initial: player.state.playback.duration,
      builder: (context, duration) => Live<Duration>(
        stream: player.stream.position,
        initial: player.state.playback.position,
        builder: (context, position) {
          final total = duration.inMilliseconds;
          final f = total <= 0
              ? 0.0
              : (position.inMilliseconds / total).clamp(0.0, 1.0);
          final seekable = total > 0;
          return Semantics(
            slider: true,
            label: 'Seek',
            value: seekable
                ? '${formatDuration(position)} of ${formatDuration(duration)}'
                : 'Not seekable',
            increasedValue: seekable
                ? _of(position + const Duration(seconds: 5), duration)
                : null,
            decreasedValue: seekable
                ? _of(position - const Duration(seconds: 5), duration)
                : null,
            onIncrease: seekable
                ? () => guard(
                    () =>
                        player.seek(const Duration(seconds: 5), relative: true),
                  )
                : null,
            onDecrease: seekable
                ? () => guard(
                    () => player.seek(
                      const Duration(seconds: -5),
                      relative: true,
                    ),
                  )
                : null,
            child: Tooltip(
              message: seekable
                  ? '${formatDuration(position)} of ${formatDuration(duration)}'
                  : 'Nothing to seek',
              waitDuration: const Duration(milliseconds: 600),
              child: LayoutBuilder(
                builder: (context, c) => MouseRegion(
                  cursor: seekable && !touch
                      ? SystemMouseCursors.click
                      : SystemMouseCursors.basic,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapDown: touch
                        ? null
                        : (d) =>
                              _seekAt(d.localPosition.dx, c.maxWidth, duration),
                    onHorizontalDragUpdate: touch
                        ? null
                        : (d) =>
                              _seekAt(d.localPosition.dx, c.maxWidth, duration),
                    child: SizedBox(
                      key: const ValueKey('mini-progress'),
                      height: _hit,
                      child: Center(
                        child: SizedBox(
                          height: 4,
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(2),
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                ColoredBox(color: Tokens.surface4),
                                FractionallySizedBox(
                                  alignment: Alignment.centerLeft,
                                  widthFactor: f,
                                  child: DecoratedBox(
                                    decoration: ShapeDecoration(
                                      color: Tokens.accent,
                                      shape: Tokens.pill,
                                    ),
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
      ),
    );
  }
}

class _MiniTitle extends StatelessWidget {
  final PlayerApi player;

  /// The phone card's type: 14 semibold over 12.5 dim.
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
        ],
      ),
    );
  }
}

/// Play and pause, bound to `playWhenReady`, ringed by a spinner while the
/// track loads, buffers or seeks.
class _PlayPause extends StatelessWidget {
  final PlayerApi player;
  final CallGuard guard;

  /// When set, a ring around the button shows this much progress.
  final double? progress;

  /// The phone card's button: a 48 by 40 rounded square.
  final bool board;
  const _PlayPause({
    required this.player,
    required this.guard,
    this.progress,
    this.board = false,
  });

  Widget _board(BuildContext context, bool wants, PlaybackWait? wait) {
    final action = wants ? 'Pause' : 'Play';
    void onTap() => guard(wants ? player.pause : player.play);
    final shape = Tokens.shape(14);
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
            color: Tokens.accent,
            shape: shape,
            child: InkWell(
              onTap: onTap,
              customBorder: shape,
              child: SizedBox(
                width: 48,
                height: 40,
                child: Center(
                  child: wait != null
                      ? StudioSpinner(
                          key: const ValueKey('mini-waiting'),
                          size: 20,
                          onAccent: true,
                        )
                      : GlyphIcon(
                          wants ? Glyphs.pause : Glyphs.play,
                          size: 20,
                          color: Tokens.onAccent,
                        ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PlaybackBusy(
      player: player,
      builder: (context, wait) => Live<bool>(
        stream: player.stream.playWhenReady,
        initial: player.state.playback.playWhenReady,
        builder: (context, wants) {
          if (board) return _board(context, wants, wait);
          final action = wants ? 'Pause' : 'Play';
          const dimension = 48.0;
          void onTap() => guard(wants ? player.pause : player.play);
          return Semantics(
            button: true,
            label: action,
            value: wait?.label,
            excludeSemantics: true,
            onTap: onTap,
            child: Tooltip(
              message: wait == null ? action : '$action (${wait.label})',
              child: FocusRing(
                shape: const CircleBorder(),
                child: Material(
                  type: MaterialType.transparency,
                  child: InkWell(
                    onTap: onTap,
                    customBorder: const CircleBorder(),
                    child: SizedBox.square(
                      dimension: dimension,
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          if (wait != null)
                            StudioSpinner(
                              key: const ValueKey('mini-waiting'),
                              size: dimension - 2,
                            )
                          else if (progress != null)
                            StudioSpinner(size: dimension - 2, value: progress),
                          Container(
                            width: dimension - 8,
                            height: dimension - 8,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: Tokens.accent,
                            ),
                            child: Icon(
                              wants
                                  ? Icons.pause_rounded
                                  : Icons.play_arrow_rounded,
                              size: 24,
                              color: Tokens.onAccent,
                            ),
                          ),
                        ],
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
}

/// The before and after switch: the rack's global bypass, the same one
/// as on the Effects page. Disabled when no stage but the meter is
/// switched on and nothing is bypassed.
class FxBypassToggle extends StatelessWidget {
  final RackController rack;
  final bool compact;

  const FxBypassToggle({super.key, required this.rack, this.compact = false});

  void _toggle() => rack.setBypass(!rack.bypass);

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: rack,
      builder: (context, _) {
        final on = rack.bypass;
        final enabled = rack.canBypass;
        final tip = on
            ? 'FX bypassed. Tap to restore the chain'
            : enabled
            ? 'Bypass FX to compare before and after'
            : 'No effects to bypass';
        final color = on
            ? Tokens.amber
            : (enabled ? Tokens.fgDim : Tokens.fgFaint);
        return Semantics(
          button: true,
          toggled: on,
          enabled: enabled,
          label: 'Bypass FX',
          excludeSemantics: true,
          onTap: enabled ? _toggle : null,
          child: Tooltip(
            message: tip,
            child: FocusRing(
              child: Material(
                type: MaterialType.transparency,
                child: InkWell(
                  onTap: enabled ? _toggle : null,
                  customBorder: Tokens.pill,
                  // The pill stays small; the tap area grows to a full target.
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minWidth: context.layout.minTap,
                      minHeight: context.layout.minTap,
                    ),
                    child: Center(
                      widthFactor: 1,
                      heightFactor: 1,
                      child: AnimatedContainer(
                        duration: Tokens.motion(context, Tokens.motionShort),
                        padding: EdgeInsets.symmetric(
                          horizontal: compact ? Tokens.s8 : Tokens.s12,
                          vertical: Tokens.s8,
                        ),
                        decoration: ShapeDecoration(
                          color: on
                              ? Tokens.amber.withValues(alpha: 0.18)
                              : (compact ? Colors.transparent : Tokens.tonal),
                          shape: Tokens.pill,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              on
                                  ? Icons.layers_clear_rounded
                                  : Icons.layers_rounded,
                              size: compact ? 20 : 18,
                              color: color,
                            ),
                            if (!compact) ...[
                              const SizedBox(width: Tokens.s8),
                              Text(
                                on ? 'Dry' : 'FX',
                                style: Tokens.label.copyWith(
                                  color: color,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ],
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
}

/// Next on the phone card: a 44 round button.
class _MiniNext extends StatelessWidget {
  const _MiniNext({required this.onTap});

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

/// The phone card's progress: a 3 high line along its foot, the played
/// part in the accent.
class _ThinProgress extends StatelessWidget {
  const _ThinProgress({required this.player});

  final PlayerApi player;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Live<Duration>(
      stream: player.stream.duration,
      initial: player.state.playback.duration,
      builder: (context, duration) => Live<Duration>(
        stream: player.stream.position,
        initial: player.state.playback.position,
        builder: (context, position) {
          final total = duration.inMilliseconds;
          final f = total <= 0
              ? 0.0
              : (position.inMilliseconds / total).clamp(0.0, 1.0);
          return SizedBox(
            key: const ValueKey('mini-progress'),
            height: 3,
            child: Stack(
              fit: StackFit.expand,
              children: [
                DecoratedBox(
                  decoration: ShapeDecoration(
                    color: Tokens.surface4,
                    shape: Tokens.shape(2),
                  ),
                ),
                FractionallySizedBox(
                  alignment: Alignment.centerLeft,
                  widthFactor: f,
                  child: DecoratedBox(
                    decoration: ShapeDecoration(
                      color: Tokens.accent,
                      shape: Tokens.shape(2),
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
