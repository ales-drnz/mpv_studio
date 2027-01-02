import 'package:material_ui/material_ui.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../studio/playback_issues.dart';
import '../../../ui/glyphs.dart';
import '../../../ui/layout/adaptive_menu.dart';
import '../../../ui/tokens.dart';
import '../../../ui/widgets/focus_ring.dart';
import '../../../util/reactive.dart';
import '../transport_actions.dart';
import 'waveform/board_wave_painter.dart' show formatDurationMs;

/// The A-B loop under the waveform while one is set: a switch that
/// clears it, A and B to the millisecond, the length, how many times it
/// repeats, Clear.
class LoopRegionBar extends StatelessWidget {
  const LoopRegionBar({
    super.key,
    required this.player,
    required this.guard,
    this.stacked = false,
  });

  /// A phone's: the points on one line, the repeats and Clear under them.
  final bool stacked;

  final PlayerApi player;
  final CallGuard guard;

  static const _counts = <int?>[null, 1, 2, 3, 5, 10];

  Future<void> _repeat(BuildContext context, int? count) async {
    final at = menuAnchor(context);
    final picked = await showStudioMenu<int>(
      context,
      position: at,
      title: 'Repeat',
      items: [
        for (final n in _counts)
          StudioMenuItem(
            value: n ?? 0,
            label: switch (n) {
              null => 'Forever',
              1 => 'Once',
              _ => '$n times',
            },
            icon: n == count ? Icons.check_rounded : null,
          ),
      ],
    );
    if (picked == null) return;
    await guard(() => player.setAbLoopCount(picked == 0 ? null : picked));
  }

  @override
  Widget build(BuildContext context) => Live<Duration?>(
    stream: player.stream.abLoopA,
    initial: player.state.playback.abLoopA,
    builder: (context, a) => Live<Duration?>(
      stream: player.stream.abLoopB,
      initial: player.state.playback.abLoopB,
      builder: (context, b) {
        if (a == null) return const SizedBox.shrink();
        final k = Tokens.label.copyWith(fontSize: 12, color: Tokens.fgDim);
        final mono = Tokens.numeric.copyWith(fontSize: 12.5, color: Tokens.fg);
        Widget value(String v) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: ShapeDecoration(
            color: Tokens.surface2,
            shape: Tokens.shape(Tokens.rXs),
          ),
          child: Text(v, style: mono),
        );
        final h = stacked ? 40.0 : 30.0;
        final repeat = Live<int?>(
          stream: player.stream.abLoopCount,
          initial: player.state.playback.abLoopCount,
          builder: (context, count) => Builder(
            builder: (context) => Semantics(
              button: true,
              label: 'Repeat',
              value: count == null ? 'forever' : '$count times',
              excludeSemantics: true,
              onTap: () => _repeat(context, count),
              child: FocusRing(
                shape: Tokens.shape(Tokens.rXs),
                child: Material(
                  color: Tokens.surface2,
                  shape: Tokens.shape(Tokens.rXs),
                  child: InkWell(
                    onTap: () => _repeat(context, count),
                    customBorder: Tokens.shape(Tokens.rXs),
                    child: Container(
                      height: h,
                      padding: const EdgeInsets.only(left: 10, right: 8),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        spacing: 4,
                        children: [
                          Text(count == null ? '∞' : '$count×', style: mono),
                          // How many are still to come, once it runs.
                          if (count != null)
                            Live<int?>(
                              stream: player.stream.remainingAbLoops,
                              initial: player.state.playback.remainingAbLoops,
                              builder: (context, left) => left == null
                                  ? const SizedBox.shrink()
                                  : Text('$left left', style: k),
                            ),
                          GlyphIcon(
                            Glyphs.chevronDown,
                            size: 16,
                            color: Tokens.fg,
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
        final clear = Semantics(
          button: true,
          label: 'Clear the loop',
          excludeSemantics: true,
          onTap: () => clearLoop(player, guard),
          child: FocusRing(
            shape: Tokens.pill,
            child: Material(
              type: MaterialType.transparency,
              shape: Tokens.pill,
              child: InkWell(
                onTap: () => clearLoop(player, guard),
                customBorder: Tokens.pill,
                child: Container(
                  height: h,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 8,
                    children: [
                      GlyphIcon(Glyphs.close, size: 16, color: Tokens.fg),
                      Text(
                        'Clear',
                        style: Tokens.label.copyWith(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: Tokens.fg,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
        if (stacked) {
          return Container(
            margin: const EdgeInsets.only(top: 8),
            padding: const EdgeInsets.all(8),
            decoration: ShapeDecoration(
              color: Tokens.surface3,
              shape: Tokens.shape(Tokens.rMd),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 8,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Row(
                      spacing: 8,
                      children: [
                        Text('A', style: k),
                        Text(formatDurationMs(a), style: mono),
                        const SizedBox(width: 2),
                        Text('B', style: k),
                        Text(
                          b == null ? 'set B' : formatDurationMs(b),
                          style: mono,
                        ),
                        if (b != null) ...[
                          const SizedBox(width: 2),
                          Text('length', style: k),
                          Text(formatDurationMs(b - a), style: mono),
                        ],
                      ],
                    ),
                  ),
                ),
                Row(
                  children: [
                    const SizedBox(width: 8),
                    Text('Repeat', style: k),
                    const SizedBox(width: 8),
                    repeat,
                    const Spacer(),
                    clear,
                  ],
                ),
              ],
            ),
          );
        }
        return Container(
          height: 40,
          margin: const EdgeInsets.only(top: 8),
          padding: const EdgeInsets.only(left: 10, right: 5),
          decoration: ShapeDecoration(
            color: Tokens.surface3,
            shape: Tokens.shape(Tokens.rSm),
          ),
          child: LayoutBuilder(
            builder: (context, box) => Row(
              spacing: 8,
              children: [
                Semantics(
                  toggled: true,
                  label: 'Loop A-B',
                  onTap: () => clearLoop(player, guard),
                  excludeSemantics: true,
                  child: GestureDetector(
                    onTap: () => clearLoop(player, guard),
                    child: const _SmallSwitch(),
                  ),
                ),
                Text(
                  'Loop A–B',
                  style: Tokens.label.copyWith(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: Tokens.fg,
                  ),
                ),
                const SizedBox(width: 0),
                Text('A', style: k),
                value(formatDurationMs(a)),
                const SizedBox(width: 0),
                Text('B', style: k),
                value(b == null ? 'set B' : formatDurationMs(b)),
                // A narrow card leaves out what A and B already say.
                if (b != null &&
                    box.maxWidth >=
                        MediaQuery.textScalerOf(context).scale(640)) ...[
                  const SizedBox(width: 0),
                  Text('length', style: k),
                  Text(formatDurationMs(b - a), style: mono),
                ],
                const Spacer(),
                Text('Repeat', style: k),
                repeat,
                clear,
              ],
            ),
          ),
        );
      },
    ),
  );
}

/// The loop bar's switch, on: a 36 by 20 accent track, its 14 knob at the
/// right.
class _SmallSwitch extends StatelessWidget {
  const _SmallSwitch();

  @override
  Widget build(BuildContext context) => Container(
    width: 36,
    height: 20,
    padding: const EdgeInsets.all(3),
    alignment: Alignment.centerRight,
    decoration: ShapeDecoration(color: Tokens.accent, shape: Tokens.pill),
    child: Container(
      width: 14,
      height: 14,
      decoration: BoxDecoration(color: Tokens.onAccent, shape: BoxShape.circle),
    ),
  );
}
