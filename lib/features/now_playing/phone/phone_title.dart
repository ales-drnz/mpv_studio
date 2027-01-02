import 'package:material_ui/material_ui.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../ui/glyphs.dart';
import '../../../ui/tokens.dart';
import '../../../ui/widgets/meta_line.dart';
import '../../../util/reactive.dart';
import '../../queue/queue_groups.dart' show mediaFileName;
import '../../stream/favorites_controller.dart';
import '../widgets/favorite_toggle.dart';
import 'phone_icon_button.dart';

/// The title in display type, who and from what album under it, and the
/// favourite of a server track at the end.
class PhoneTitle extends StatelessWidget {
  const PhoneTitle({
    super.key,
    required this.player,
    this.favorites,
    this.low = false,
  });

  final PlayerApi player;

  /// A low window: one line of a smaller title.
  final bool low;
  final FavoritesController? favorites;

  @override
  Widget build(BuildContext context) => Live<Playlist>(
    stream: player.stream.playlist,
    initial: player.state.playback.playlist,
    builder: (context, pl) => Live<Map<String, String>>(
      stream: player.stream.metadata,
      initial: player.state.file.metadata,
      builder: (context, tags) {
        final m = pl.current;
        String? pick(String extra, List<String> keys) {
          final e = m?.extras?[extra];
          if (e is String && e.trim().isNotEmpty) return e.trim();
          for (final k in tags.entries) {
            if (keys.contains(k.key.toLowerCase()) &&
                k.value.trim().isNotEmpty) {
              return k.value.trim();
            }
          }
          return null;
        }

        final title =
            pick('title', const ['title']) ??
            (m == null ? '' : mediaFileName(m.uri));
        final by = [
          ?pick('artist', const ['artist', 'album_artist']),
          ?pick('album', const ['album']),
        ];
        final fav = favorites;
        return Padding(
          padding: EdgeInsets.symmetric(horizontal: low ? 16 : 24),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            spacing: 8,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Semantics(
                      header: true,
                      child: Text(
                        title,
                        maxLines: low ? 1 : 2,
                        overflow: TextOverflow.ellipsis,
                        style: Tokens.display.copyWith(
                          fontSize: low ? 22 : 30,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.4,
                          height: 1.1,
                          color: Tokens.fg,
                        ),
                      ),
                    ),
                    if (by.isNotEmpty)
                      MetaLine(
                        by,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Tokens.body.copyWith(
                          fontSize: 15,
                          height: 1.35,
                          color: Tokens.fgDim,
                        ),
                      ),
                  ],
                ),
              ),
              if (fav != null) _Heart(media: m, favorites: fav),
            ],
          ),
        );
      },
    ),
  );
}

/// The heart of a server track, 48 round; nothing for another track.
class _Heart extends StatelessWidget {
  const _Heart({required this.media, required this.favorites});

  final Media? media;
  final FavoritesController favorites;

  @override
  Widget build(BuildContext context) => FavoriteToggle(
    media: media,
    favorites: favorites,
    builder: (context, on, flip) => Semantics(
      toggled: on,
      child: PhoneIconButton(
        glyph: on ? Glyphs.heartFilled : Glyphs.heart,
        tooltip: on ? 'Remove from favourites' : 'Add to favourites',
        onTap: flip,
      ),
    ),
  );
}
