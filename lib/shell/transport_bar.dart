import 'package:material_ui/material_ui.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../features/effects/rack_controller.dart';
import '../features/now_playing/playback_scope.dart';
import '../features/now_playing/transport_actions.dart';
import '../features/now_playing/widgets/board_meters.dart';
import '../features/now_playing/widgets/speed_pitch_panel.dart';
import '../studio/playback_issues.dart';
import '../ui/glyphs.dart';
import '../ui/tokens.dart';
import '../ui/widgets/studio_popover.dart';
import '../util/reactive.dart';
import 'inspector_dock.dart';
import 'shell_frame.dart';
import 'transport_buttons.dart';
import 'transport_controls.dart';
import 'transport_track.dart';
import 'transport_volume.dart';

export 'transport_buttons.dart' show BarChip;
export 'transport_seek_row.dart' show SeekLinePainter;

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
                ? const TransportNoTrack()
                : TransportTrack(player: player, onOpen: onOpen),
          ),
          Expanded(
            child: Opacity(
              opacity: empty ? 0.38 : 1,
              child: TransportControls(
                player: player,
                guard: guard,
                empty: empty,
              ),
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
              // A band plays alone, for as long as its button is held.
              if (rack.band != null) {
                return const BarChip(
                  icon: Glyphs.headphones,
                  label: 'Band',
                  tooltip: 'Only one band of an equalizer plays',
                  alert: true,
                  onTap: null,
                );
              }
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
        TransportVolume(player: player, guard: guard),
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
            builder: (context, _) => BarIcon(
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
