import 'package:material_ui/material_ui.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../studio/playback_issues.dart';
import '../../../ui/glyphs.dart';
import '../../../ui/tokens.dart';
import '../../../ui/widgets/button_group.dart';
import '../../../ui/widgets/focus_ring.dart';
import '../../../ui/widgets/studio_spinner.dart';
import '../../../util/reactive.dart';
import '../transport_actions.dart';
import '../widgets/playback_busy.dart';
import 'phone_speed_panel.dart';

/// Previous and next as tonal circles of 64, play between them a rounded
/// square of 112 by 80 that morphs into an 80 circle in pause.
class PhoneTransport extends StatelessWidget {
  const PhoneTransport({super.key, required this.player, required this.guard});

  final PlayerApi player;
  final CallGuard guard;

  @override
  Widget build(BuildContext context) {
    Widget side(Glyph glyph, String label, {required bool forward}) =>
        Semantics(
          button: true,
          label: label,
          excludeSemantics: true,
          onTap: () => skipTrack(
            player,
            guard,
            forward: forward,
            notify: feedbackFor(context),
          ),
          child: Tooltip(
            message: label,
            child: FocusRing(
              shape: const CircleBorder(),
              child: Material(
                color: Tokens.tonal,
                shape: const CircleBorder(),
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: () => skipTrack(
                    player,
                    guard,
                    forward: forward,
                    notify: feedbackFor(context),
                  ),
                  child: SizedBox.square(
                    dimension: 64,
                    child: Center(
                      child: GlyphIcon(glyph, size: 20, color: Tokens.onTonal),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      spacing: 16,
      children: [
        side(Glyphs.prev, 'Previous track', forward: false),
        MorphingPlay(player: player, guard: guard),
        side(Glyphs.next, 'Next track', forward: true),
      ],
    );
  }
}

/// The play button that changes shape with the state: a rounded square
/// 112 by 80 (radius 28) while it plays, an 80 circle in pause.
class MorphingPlay extends StatelessWidget {
  const MorphingPlay({super.key, required this.player, required this.guard});

  final PlayerApi player;
  final CallGuard guard;

  @override
  Widget build(BuildContext context) => PlaybackBusy(
    player: player,
    builder: (context, wait) => Live<bool>(
      stream: player.stream.playWhenReady,
      initial: player.state.playback.playWhenReady,
      builder: (context, playing) {
        final label = playing ? 'Pause' : 'Play';
        return Semantics(
          button: true,
          label: label,
          value: wait?.label,
          excludeSemantics: true,
          onTap: () => togglePlay(player, guard),
          child: Tooltip(
            message: wait == null ? label : '$label (${wait.label})',
            child: TweenAnimationBuilder<double>(
              tween: Tween(end: playing ? 1 : 0),
              duration: Tokens.motion(context, Tokens.motionLong),
              curve: Curves.easeOutBack,
              builder: (context, t, _) {
                final width = 80 + 32 * t;
                final shape = RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(40 - 12 * t),
                );
                return FocusRing(
                  shape: shape,
                  child: Material(
                    color: Tokens.accent,
                    shape: shape,
                    child: InkWell(
                      customBorder: shape,
                      onTap: () => togglePlay(player, guard),
                      child: SizedBox(
                        width: width,
                        height: 80,
                        child: Center(
                          child: wait != null && wait.spins
                              ? const StudioSpinner(
                                  key: ValueKey('play-busy'),
                                  size: 24,
                                  onAccent: true,
                                )
                              : GlyphIcon(
                                  playing ? Glyphs.pause : Glyphs.play,
                                  size: 20,
                                  color: Tokens.onAccent,
                                ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        );
      },
    ),
  );
}

/// The modes as a connected group of four, labels under the icons:
/// Shuffle, Repeat, Speed (open: in the accent, its foot squared to meet
/// the panel under it) and A-B.
class PhoneModes extends StatelessWidget {
  const PhoneModes({
    super.key,
    required this.player,
    required this.guard,
    required this.speedOpen,
    required this.onSpeed,
  });

  final PlayerApi player;
  final CallGuard guard;
  final bool speedOpen;
  final VoidCallback onSpeed;

  @override
  Widget build(BuildContext context) => Live<bool>(
    stream: player.stream.shuffle,
    initial: player.state.playback.shuffle,
    builder: (context, shuffle) => Live<Loop>(
      stream: player.stream.loop,
      initial: player.state.playback.loop,
      builder: (context, loop) => Live<double>(
        stream: player.stream.rate,
        initial: player.state.settings.rate,
        builder: (context, rate) => Live<Duration?>(
          stream: player.stream.abLoopA,
          initial: player.state.playback.abLoopA,
          builder: (context, a) => Live<Duration?>(
            stream: player.stream.abLoopB,
            initial: player.state.playback.abLoopB,
            builder: (context, b) => Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              spacing: 3,
              children: [
                _ModeSegment(
                  position: _Position.first,
                  glyph: Glyphs.shuffle,
                  label: 'Shuffle',
                  on: shuffle,
                  semanticsValue: shuffle ? 'on' : 'off',
                  onTap: () => guard(() => player.setShuffle(!shuffle)),
                ),
                _ModeSegment(
                  position: _Position.middle,
                  glyph: loop == Loop.file ? Glyphs.repeatOne : Glyphs.repeat,
                  label: 'Repeat',
                  on: loop != Loop.off,
                  semanticsValue: switch (loop) {
                    Loop.off => 'off',
                    Loop.file => 'this track',
                    Loop.playlist => 'the queue',
                  },
                  onTap: () => guard(() => player.setLoop(nextLoop(loop))),
                ),
                _ModeSegment(
                  position: _Position.middle,
                  glyph: Glyphs.speed,
                  label: phoneRate(rate),
                  mono: true,
                  open: speedOpen,
                  on: (rate - 1).abs() > 0.001,
                  semanticsLabel: 'Speed and pitch',
                  semanticsValue: phoneRate(rate),
                  onTap: onSpeed,
                ),
                _ModeSegment(
                  position: _Position.last,
                  glyph: Glyphs.range,
                  label: 'A-B',
                  // On once A is set, as it says.
                  on: a != null,
                  semanticsLabel: 'A-B loop',
                  semanticsValue: a == null
                      ? 'off'
                      : b == null
                      ? 'A set'
                      : 'on',
                  onTap: () =>
                      cycleAbLoop(player, guard, notify: feedbackFor(context)),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

enum _Position { first, middle, last }

class _ModeSegment extends StatelessWidget {
  const _ModeSegment({
    required this.position,
    required this.glyph,
    required this.label,
    required this.on,
    required this.onTap,
    this.open = false,
    this.mono = false,
    this.semanticsLabel,
    this.semanticsValue,
  });

  final _Position position;
  final Glyph glyph;
  final String label;
  final bool on;
  final bool open;
  final bool mono;
  final VoidCallback onTap;
  final String? semanticsLabel;
  final String? semanticsValue;

  @override
  Widget build(BuildContext context) {
    final ShapeBorder shape = open
        ? stackedSegmentShape(top: 26, bottom: 8)
        : connectedSegmentShape(
            first: position == _Position.first,
            last: position == _Position.last,
            outer: 26,
            inner: 8,
          );
    final fg = open
        ? Tokens.onAccent
        : on
        ? Tokens.onAccentContainer
        : Tokens.onTonal;
    final text = (mono && open ? Tokens.numeric : Tokens.label).copyWith(
      fontSize: mono && open ? 13 : 11.5,
      fontWeight: mono && open ? FontWeight.w500 : FontWeight.w600,
      color: fg,
    );
    final content = open
        ? Row(
            mainAxisAlignment: MainAxisAlignment.center,
            spacing: 6,
            children: [
              GlyphIcon(glyph, size: 20, color: fg),
              Text(label, maxLines: 1, softWrap: false, style: text),
              GlyphIcon(Glyphs.chevronUp, size: 20, color: fg),
            ],
          )
        : Column(
            mainAxisAlignment: MainAxisAlignment.center,
            spacing: 2,
            children: [
              GlyphIcon(glyph, size: 20, color: fg),
              Text(label, maxLines: 1, softWrap: false, style: text),
            ],
          );
    return Expanded(
      child: Semantics(
        button: true,
        toggled: open ? null : on,
        expanded: semanticsLabel == 'Speed and pitch' ? open : null,
        label: semanticsLabel ?? label,
        value: semanticsValue,
        excludeSemantics: true,
        onTap: onTap,
        child: FocusRing(
          shape: shape,
          child: Material(
            color: open
                ? Tokens.accent
                : on
                ? Tokens.accentContainer
                : Tokens.tonal,
            shape: shape,
            child: InkWell(
              customBorder: shape,
              onTap: onTap,
              child: SizedBox(
                height: 52,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: content,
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
