import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../features/effects/rack_controller.dart';
import '../features/now_playing/playback_scope.dart';
import '../features/now_playing/transport_actions.dart';
import '../features/now_playing/widgets/cover_art.dart';
import '../features/now_playing/widgets/playback_busy.dart';
import '../ui/widgets/studio_spinner.dart';
import '../features/now_playing/widgets/speed_pitch.dart';
import '../features/now_playing/widgets/board_meters.dart';
import '../features/now_playing/track_identity.dart';
import '../studio/playback_issues.dart';
import '../ui/glyphs.dart';
import '../ui/tokens.dart';
import '../ui/widgets/focus_ring.dart';
import '../ui/widgets/studio_popover.dart';
import '../util/duration_format.dart';
import '../util/reactive.dart';
import 'inspector_dock.dart';
import 'shell_frame.dart';
import '../util/track_length.dart';

/// The transport bar of a wide window, as the design board draws it: 72
/// high on the chrome, the same on every section.
///
/// - Left, 312 wide: the cover (48, corner 12), the title and the artist,
///   and the track's format as a mono chip ("FLAC 96k").
/// - Centre: shuffle, previous, play (a 52 by 40 rounded square in the
///   accent), next and repeat over the seek line: the time played, a 4
///   high rail with the chapters cut into it and the A-B region drawn on
///   it, the time left.
/// - Right: the speed, A-B and FX chips, the volume in dB with its line,
///   a small stereo meter, a separator and the side panel switch.
class TransportBar extends StatelessWidget {
  const TransportBar({
    super.key,
    required this.player,
    this.guard = unguarded,
    this.rack,
    this.onOpen,
  });

  final PlayerApi player;
  final CallGuard guard;
  final RackController? rack;

  /// Opens Now Playing (a click on the track).
  final VoidCallback? onOpen;

  static const double height = 72;
  static const double leftWidth = 312;

  @override
  Widget build(BuildContext context) {
    // The panel's button only where the panel can show.
    final dock = ShellFrame.dockFits(context)
        ? DockScope.maybeOf(context)
        : null;
    // The bar is fixed at 72: its text grows up to 1.5 times, which
    // keeps the title and the artist in it.
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.5,
      child: PlaybackScope(
        player: player,
        guard: guard,
        // An empty queue: the bar stays, quiet, as the first run draws
        // it.
        child: Live<Playlist>(
          stream: player.stream.playlist,
          initial: player.state.playback.playlist,
          builder: (context, pl) => _bar(pl.items.isEmpty, dock),
        ),
      ),
    );
  }

  Widget _bar(bool empty, DockController? dock) => SizedBox(
    height: height,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: Tokens.s12),
      child: Row(
        children: [
          SizedBox(
            width: leftWidth,
            child: empty
                ? const _NoTrack()
                : _Track(player: player, onOpen: onOpen),
          ),
          Expanded(
            child: Opacity(
              opacity: empty ? 0.38 : 1,
              child: _Centre(player: player, guard: guard, empty: empty),
            ),
          ),
          Opacity(
            opacity: empty ? 0.55 : 1,
            child: _Right(
              player: player,
              guard: guard,
              rack: rack,
              dock: dock,
              empty: empty,
            ),
          ),
        ],
      ),
    ),
  );
}

// ---------------------------------------------------------------- left

/// The left of the bar with nothing queued.
class _NoTrack extends StatelessWidget {
  const _NoTrack();

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Nothing playing',
    excludeSemantics: true,
    child: Row(
      children: [
        Container(
          width: 48,
          height: 48,
          alignment: Alignment.center,
          decoration: ShapeDecoration(
            color: Tokens.surface3,
            shape: Tokens.shape(Tokens.rSm),
          ),
          child: GlyphIcon(Glyphs.discPlain, size: 20, color: Tokens.fgFaint),
        ),
        const SizedBox(width: Tokens.s12),
        Flexible(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Nothing playing',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Tokens.body.copyWith(
                  fontWeight: FontWeight.w600,
                  color: Tokens.fgDim,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                'Open something to start',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Tokens.body.copyWith(
                  fontSize: 12.5,
                  color: Tokens.fgFaint,
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class _Track extends StatelessWidget {
  const _Track({required this.player, this.onOpen});

  final PlayerApi player;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    return LiveTrackIdentity(
      player: player,
      builder: (context, id) => Semantics(
        button: onOpen != null,
        label: [id.displayTitle, ?id.artist].join(', '),
        hint: onOpen == null ? null : 'Open Now Playing',
        excludeSemantics: true,
        onTap: onOpen,
        child: FocusRing(
          shape: Tokens.shape(Tokens.rSm),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              onTap: onOpen,
              customBorder: Tokens.shape(Tokens.rSm),
              child: Row(
                children: [
                  CoverArtView(player: player, size: 48, radius: 12),
                  const SizedBox(width: Tokens.s12),
                  Flexible(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          id.displayTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Tokens.body.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (id.artist != null) ...[
                          const SizedBox(height: 2),
                          Text(
                            id.artist!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Tokens.body.copyWith(
                              fontSize: 12.5,
                              color: Tokens.fgDim,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 16),
                  _FormatChip(player: player),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _FormatChip extends StatelessWidget {
  const _FormatChip({required this.player});

  final PlayerApi player;

  @override
  Widget build(BuildContext context) => Live<AudioParams>(
    stream: player.stream.audioParams,
    initial: player.state.file.audioParams,
    builder: (context, p) {
      final codec = (p.codecName ?? p.codec)?.toUpperCase();
      final hz = p.sampleRate;
      if (codec == null && (hz == null || hz <= 0)) {
        return const SizedBox.shrink();
      }
      final rate = hz == null || hz <= 0
          ? null
          : '${(hz / 1000).toStringAsFixed(hz % 1000 == 0 ? 0 : 1)}k';
      return Container(
        height: 24,
        padding: const EdgeInsets.symmetric(horizontal: Tokens.s8),
        alignment: Alignment.center,
        decoration: ShapeDecoration(
          color: Tokens.surface3,
          shape: Tokens.shape(Tokens.rXs),
        ),
        child: Text(
          [?codec, ?rate].join(' '),
          style: Tokens.numeric.copyWith(fontSize: 11, color: Tokens.fgDim),
        ),
      );
    },
  );
}

// ---------------------------------------------------------------- centre

class _Centre extends StatelessWidget {
  const _Centre({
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
                  builder: (context, on) => _BarIcon(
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
                _BarIcon(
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
                _BarIcon(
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
                  builder: (context, loop) => _BarIcon(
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
                  child: _SeekRow(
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

/// A round icon of the bar: [strong] in the foreground tone (the skips),
/// else dim, or the foreground when [on].
class _BarIcon extends StatelessWidget {
  const _BarIcon({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.size = 36,
    this.iconSize = 20,
    this.on = false,
    this.strong = false,
    this.label,
    this.value,
  });

  /// What a screen reader calls it ("Repeat") when the tooltip says more.
  final String? label;

  /// The state it reads after the name ("the queue").
  final String? value;

  final Glyph icon;
  final String tooltip;
  final VoidCallback? onTap;
  final double size;
  final double iconSize;
  final bool on;
  final bool strong;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: label ?? tooltip,
    value: value,
    toggled: strong || value != null ? null : on,
    excludeSemantics: true,
    onTap: onTap,
    child: Tooltip(
      message: tooltip,
      child: FocusRing(
        shape: const CircleBorder(),
        child: Material(
          color: on ? Tokens.accentWash : Colors.transparent,
          shape: const CircleBorder(),
          child: InkWell(
            onTap: onTap,
            customBorder: const CircleBorder(),
            child: SizedBox.square(
              dimension: size,
              child: Center(
                child: GlyphIcon(
                  icon,
                  size: iconSize,
                  color: strong || on ? Tokens.fg : Tokens.fgDim,
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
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

/// The time played, the seek line and the time left.
class _SeekRow extends StatefulWidget {
  const _SeekRow({
    required this.player,
    required this.guard,
    this.empty = false,
  });

  final PlayerApi player;
  final CallGuard guard;

  /// Nothing on: dashes for the times, a bare rail.
  final bool empty;

  @override
  State<_SeekRow> createState() => _SeekRowState();
}

class _SeekRowState extends State<_SeekRow> {
  /// Where a drag holds the thumb, as a share of the track; null when
  /// nothing drags.
  double? _drag;

  PlayerApi get _player => widget.player;

  void _seekTo(double share, Duration total) {
    final at = total * share.clamp(0.0, 1.0);
    widget.guard(() => _player.seek(at));
  }

  @override
  Widget build(BuildContext context) {
    final time = Tokens.numeric.copyWith(fontSize: 11.5, color: Tokens.fgDim);
    return Live<Duration>(
      stream: _player.lengthChanges,
      initial: _player.length,
      builder: (context, total) => LivePosition(
        player: _player,
        builder: (context, position) => Live<List<Chapter>>(
          stream: _player.stream.chapters,
          initial: _player.state.file.chapters,
          builder: (context, chapters) => Live<Duration?>(
            stream: _player.stream.abLoopA,
            initial: _player.state.playback.abLoopA,
            builder: (context, a) => Live<Duration?>(
              stream: _player.stream.abLoopB,
              initial: _player.state.playback.abLoopB,
              builder: (context, b) {
                final ms = total.inMilliseconds;
                double share(Duration d) =>
                    ms <= 0 ? 0 : (d.inMilliseconds / ms).clamp(0.0, 1.0);
                final played = _drag ?? share(position);
                final shown = _drag == null ? position : total * played;
                final left = total - shown;
                // An Ogg radio starts at its server's clock: hundreds of
                // hours, at times.
                final timeWidth = math.max(total.inHours, shown.inHours) >= 10
                    ? 66.0
                    : 52.0;
                return SizedBox(
                  height: 18,
                  child: Row(
                    children: [
                      SizedBox(
                        width: timeWidth,
                        child: Text(
                          widget.empty ? '-:--' : formatDuration(shown),
                          textAlign: TextAlign.end,
                          style: time,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: LayoutBuilder(
                          builder: (context, c) {
                            double at(double dx) =>
                                (dx / c.maxWidth).clamp(0.0, 1.0);
                            return Semantics(
                              slider: true,
                              label: 'Seek',
                              value: formatDuration(shown),
                              excludeSemantics: true,
                              child: GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTapUp: ms <= 0
                                    ? null
                                    : (d) => _seekTo(
                                        at(d.localPosition.dx),
                                        total,
                                      ),
                                onHorizontalDragUpdate: ms <= 0
                                    ? null
                                    : (d) => setState(
                                        () => _drag = at(d.localPosition.dx),
                                      ),
                                onHorizontalDragEnd: ms <= 0
                                    ? null
                                    : (_) {
                                        final to = _drag;
                                        setState(() => _drag = null);
                                        if (to != null) _seekTo(to, total);
                                      },
                                child: MouseRegion(
                                  cursor: ms <= 0
                                      ? MouseCursor.defer
                                      : SystemMouseCursors.click,
                                  child: CustomPaint(
                                    size: Size(c.maxWidth, 18),
                                    painter: SeekLinePainter(
                                      bare: widget.empty,
                                      played: played,
                                      chapters: [
                                        for (final ch in chapters.skip(1))
                                          share(ch.time),
                                      ],
                                      a: a == null ? null : share(a),
                                      b: b == null ? null : share(b),
                                      palette: Tokens.palette,
                                    ),
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                      const SizedBox(width: 10),
                      SizedBox(
                        width: timeWidth,
                        child: Text(
                          widget.empty
                              ? '-:--'
                              : ms <= 0
                              ? (position > Duration.zero ? 'LIVE' : '')
                              : '−${formatDuration(left)}',
                          style: time,
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// The bar's seek line: a 4 high rail, the A-B region as a washed box
/// over it, the played part in the accent, chapter starts cut into it in
/// the chrome tone, and a 4 by 14 thumb.
@visibleForTesting
class SeekLinePainter extends CustomPainter {
  SeekLinePainter({
    this.bare = false,
    required this.played,
    required this.chapters,
    required this.palette,
    this.a,
    this.b,
  });

  /// The rail alone, no thumb: nothing queued.
  final bool bare;
  final double played;
  final List<double> chapters;
  final double? a;
  final double? b;
  final Palette palette;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final rail = RRect.fromRectAndRadius(
      Rect.fromLTWH(0, 7, w, 4),
      const Radius.circular(2),
    );
    canvas.drawRRect(rail, Paint()..color = palette.surface4);
    if (bare) return;
    if (a != null) {
      final end = b ?? played;
      final region = RRect.fromRectAndRadius(
        Rect.fromLTWH(a! * w, 2, math.max(2, (end - a!) * w), 14),
        const Radius.circular(4),
      );
      canvas.drawRRect(region, Paint()..color = palette.accentWash);
    }
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(0, 7, played * w, 4),
        const Radius.circular(2),
      ),
      Paint()..color = palette.accent,
    );
    final cut = Paint()..color = palette.surface2;
    for (final c in chapters) {
      canvas.drawRect(Rect.fromLTWH(c * w - 1.5, 5, 3, 8), cut);
    }
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(played * w - 2, 2, 4, 14),
        const Radius.circular(2),
      ),
      Paint()..color = palette.accent,
    );
  }

  @override
  bool shouldRebuildSemantics(SeekLinePainter oldDelegate) => false;

  @override
  bool shouldRepaint(SeekLinePainter old) =>
      played != old.played ||
      bare != old.bare ||
      a != old.a ||
      b != old.b ||
      palette != old.palette ||
      chapters.length != old.chapters.length;
}

// ---------------------------------------------------------------- right

class _Right extends StatelessWidget {
  const _Right({
    required this.player,
    required this.guard,
    this.rack,
    this.dock,
    this.empty = false,
  });

  /// Nothing queued: no A-B, no meter.
  final bool empty;

  final PlayerApi player;
  final CallGuard guard;
  final RackController? rack;
  final DockController? dock;

  @override
  Widget build(BuildContext context) {
    final notify = feedbackFor(context);
    final rack = this.rack;
    final dock = this.dock;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _SpeedChip(player: player, guard: guard),
        if (!empty) ...[
          const SizedBox(width: 6),
          Live<Duration?>(
            stream: player.stream.abLoopA,
            initial: player.state.playback.abLoopA,
            builder: (context, a) => BarChip(
              icon: Glyphs.loop,
              label: 'A-B',
              tooltip: switch (nextAbLoopStep(player.state)) {
                AbLoopStep.setA => 'A-B loop: set A here',
                AbLoopStep.setB => 'A-B loop: set B here',
                AbLoopStep.clear => 'A-B loop: clear it',
              },
              on: a != null,
              onTap: () => cycleAbLoop(player, guard, notify: notify),
            ),
          ),
        ],
        if (rack != null) ...[
          const SizedBox(width: 6),
          ListenableBuilder(
            listenable: rack,
            builder: (context, _) {
              final on = rack.chain.stages
                  .where((s) => s.effect.enabled)
                  .length;
              return BarChip(
                icon: Glyphs.effects,
                label: rack.bypass
                    ? 'FX off'
                    : rack.chain.stages.isEmpty
                    ? 'FX'
                    : 'FX $on',
                tooltip: rack.bypass
                    ? 'Play the effects again'
                    : 'Bypass the effects',
                on: false,
                onTap: rack.canBypass
                    ? () => rack.setBypass(!rack.bypass)
                    : null,
              );
            },
          ),
        ],
        const SizedBox(width: 12),
        _Volume(player: player, guard: guard),
        if (!empty) ...[
          const SizedBox(width: 6),
          const SizedBox(
            width: 10,
            height: 28,
            child: LiveArea(child: MiniPpm()),
          ),
        ],
        if (dock != null) ...[
          Container(
            width: 1,
            height: 24,
            margin: const EdgeInsets.symmetric(horizontal: 12),
            color: Tokens.line2,
          ),
          ListenableBuilder(
            listenable: dock,
            builder: (context, _) => _BarIcon(
              icon: Glyphs.dock,
              tooltip: 'Side panel',
              size: 32,
              iconSize: 18,
              on: dock.isOpen,
              onTap: dock.toggle,
            ),
          ),
        ],
      ],
    );
  }
}

/// A chip of the bar's right side: 32 high, corner 10, a hairline, its
/// icon and label; washed when [on], filled in the accent when [open]
/// (its popover shows).
class BarChip extends StatelessWidget {
  const BarChip({
    super.key,
    required this.icon,
    required this.label,
    required this.tooltip,
    required this.onTap,
    this.on = false,
    this.open = false,
    this.mono = false,
  });

  final Glyph icon;
  final String label;
  final String tooltip;
  final VoidCallback? onTap;
  final bool on;
  final bool open;
  final bool mono;

  @override
  Widget build(BuildContext context) {
    final fg = open
        ? Tokens.onAccent
        : on
        ? Tokens.onAccentContainer
        : Tokens.onTonal;
    final shape = Tokens.shape(10);
    return Semantics(
      button: true,
      label: tooltip,
      value: label,
      toggled: on,
      expanded: open ? true : null,
      excludeSemantics: true,
      onTap: onTap,
      child: Tooltip(
        message: tooltip,
        child: FocusRing(
          shape: Tokens.shape(10),
          child: Material(
            color: open
                ? Tokens.accent
                : on
                ? Tokens.accentContainer
                : Tokens.tonal,
            shape: shape,
            child: InkWell(
              onTap: onTap,
              customBorder: shape,
              child: SizedBox(
                height: 32,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      GlyphIcon(icon, size: 16, color: fg),
                      const SizedBox(width: 6),
                      Text(
                        label,
                        style: mono
                            ? Tokens.numeric.copyWith(fontSize: 12.5, color: fg)
                            : Tokens.labelLg.copyWith(
                                fontSize: 12.5,
                                color: fg,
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
    );
  }
}

class _SpeedChip extends StatefulWidget {
  const _SpeedChip({required this.player, required this.guard});

  final PlayerApi player;
  final CallGuard guard;

  @override
  State<_SpeedChip> createState() => _SpeedChipState();
}

class _SpeedChipState extends State<_SpeedChip> {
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
    builder: (context, rate) => StudioPopover(
      controller: _popover,
      preferAbove: true,
      // The six presets on one line, none scrolled out.
      maxWidth: 380,
      semanticLabel: 'Speed and pitch',
      builder: (_) =>
          SpeedPitchPanel(player: widget.player, guard: widget.guard),
      child: ListenableBuilder(
        listenable: _popover,
        builder: (context, _) => BarChip(
          icon: Glyphs.speed,
          label: '${rate.toStringAsFixed(2)}×',
          tooltip: 'Speed and pitch',
          mono: true,
          on: (rate - 1).abs() > 0.001,
          open: _popover.isOpen,
          onTap: _popover.toggle,
        ),
      ),
    ),
  );
}

/// The volume: its icon (mute on a click), an 88 wide line with its
/// thumb, the level in dB.
class _Volume extends StatelessWidget {
  const _Volume({required this.player, required this.guard});

  final PlayerApi player;
  final CallGuard guard;

  /// mpv's volume is cubic: the gain in dB of [percent].
  static String db(double percent, {required bool muted}) {
    if (muted || percent <= 0) return '−∞ dB';
    final v = 60 * math.log(percent / 100) / math.ln10;
    final s = v.abs() < 0.05 ? '0.0' : v.abs().toStringAsFixed(1);
    return '${v < -0.05
        ? '−'
        : v > 0.05
        ? '+'
        : ''}$s dB';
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
              Semantics(
                slider: true,
                label: 'Volume',
                value: '${vol.round()} percent',
                increasedValue: '${(vol + 5).clamp(0, max).round()} percent',
                decreasedValue: '${(vol - 5).clamp(0, max).round()} percent',
                onIncrease: () => stepVolume(player, guard, 5),
                onDecrease: () => stepVolume(player, guard, -5),
                excludeSemantics: true,
                child: Listener(
                  onPointerSignal: (e) {
                    if (e is PointerScrollEvent) {
                      stepVolume(player, guard, e.scrollDelta.dy < 0 ? 5 : -5);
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
              const SizedBox(width: 8),
              SizedBox(
                width: MediaQuery.textScalerOf(context).scale(60),
                child: Text(
                  db(vol, muted: muted),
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
