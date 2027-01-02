import 'package:material_ui/material_ui.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../features/now_playing/widgets/cover_art_view.dart';
import '../studio/playback_issues.dart';
import '../ui/layout/layout.dart';
import '../ui/tokens.dart';
import '../ui/widgets/focus_ring.dart';
import '../ui/widgets/round_icon_button.dart';
import '../util/reactive.dart';
import '../util/track_length.dart';
import 'mini_play_button.dart';

/// The rail mini-player: play and pause inside a ring that shows the
/// progress (or spins while waiting), then next.
class RailMiniPlayer extends StatelessWidget {
  final PlayerApi player;
  final CallGuard guard;
  final VoidCallback onNext;
  final VoidCallback? onOpen;
  const RailMiniPlayer({
    super.key,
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
          stream: player.lengthChanges,
          initial: player.length,
          builder: (context, duration) => LivePosition(
            player: player,
            builder: (context, position) {
              final f = playedShare(position, duration);
              return MiniPlayButton(player: player, guard: guard, progress: f);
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
