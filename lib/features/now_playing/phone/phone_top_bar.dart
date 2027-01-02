import 'package:material_ui/material_ui.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../studio/playback_issues.dart';
import '../../../ui/glyphs.dart';
import '../../../ui/layout/layout.dart';
import '../../../ui/tokens.dart';
import '../../../ui/widgets/meta_line.dart';
import '../../../util/reactive.dart';
import '../transport_actions.dart';
import '../widgets/track_info.dart';
import 'phone_icon_button.dart';
import 'phone_sides.dart';

/// What the page plays from: the queue's position and the playlist file,
/// between the close arrow and the menu.
class PhoneTopBar extends StatelessWidget {
  const PhoneTopBar({
    super.key,
    required this.player,
    required this.guard,
    this.onClose,
  });

  final PlayerApi player;
  final CallGuard guard;
  final VoidCallback? onClose;

  Future<void> _menu(BuildContext context) async {
    final picked = await showStudioMenu<String>(
      context,
      title: 'Now Playing',
      items: const [
        StudioMenuItem(
          value: 'info',
          label: 'Track info',
          icon: Icons.info_outline_rounded,
        ),
        StudioMenuItem(
          value: 'undoSeek',
          label: 'Undo the last seek',
          icon: Icons.undo_rounded,
        ),
        StudioMenuItem(value: 'stop', label: 'Stop', icon: Icons.stop_rounded),
      ],
    );
    if (!context.mounted) return;
    switch (picked) {
      case 'info':
        await openTrackInfo(context);
      case 'undoSeek':
        await guard(player.revertSeek);
      case 'stop':
        await stopKeepingQueue(player, guard);
    }
  }

  @override
  Widget build(BuildContext context) => Live<String>(
    stream: player.stream.playlistPath,
    initial: player.state.file.playlistPath,
    builder: (context, path) => Live<Playlist>(
      stream: player.stream.playlist,
      initial: player.state.playback.playlist,
      builder: (context, pl) {
        final name = path.isEmpty ? null : path.split(RegExp(r'[/\\]')).last;
        final n = pl.items.length;
        return SizedBox(
          height: 56,
          child: Padding(
            // The buttons' round ends 8 outside the cards.
            padding: EdgeInsets.symmetric(horizontal: cardSide(context) - 8),
            child: Row(
              spacing: 4,
              children: [
                // Where it is a section of the rail there is nothing to
                // close: the arrow's room keeps the text centred.
                if (onClose == null)
                  const SizedBox(width: 48)
                else
                  PhoneIconButton(
                    glyph: Glyphs.chevronDown,
                    tooltip: 'Close Now Playing',
                    onTap: onClose,
                  ),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      MetaLine(
                        [
                          'Playing from Queue',
                          if (n > 0 && pl.index >= 0) '${pl.index + 1} / $n',
                        ],
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Tokens.label.copyWith(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: Tokens.fgFaint,
                        ),
                      ),
                      if (name != null)
                        Text(
                          name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Tokens.label.copyWith(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            color: Tokens.fg,
                          ),
                        ),
                    ],
                  ),
                ),
                Builder(
                  builder: (context) => PhoneIconButton(
                    glyph: Glyphs.more,
                    tooltip: 'More actions',
                    onTap: () => _menu(context),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}
