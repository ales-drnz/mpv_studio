import 'package:material_ui/material_ui.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../ui/glyphs.dart';
import '../../../ui/tokens.dart';
import '../../../ui/widgets/button_group.dart';
import '../../../ui/widgets/focus_ring.dart';
import '../../../ui/widgets/meta_line.dart';
import '../../../util/reactive.dart';
import '../../stream/favorites_controller.dart';
import '../playback_scope.dart';
import '../track_identity.dart';
import 'board_chips.dart';
import 'cover_art_view.dart';
import 'favorite_toggle.dart';

/// The hero: 192 high, the 188 cover in its 32 corner, the queue line,
/// the title at 52, the artist and the album, the chips; the Waveform and
/// Meters switches on its top right.
class BoardHero extends StatelessWidget {
  const BoardHero({
    super.key,
    this.favorites,
    required this.showWaveform,
    required this.showMeters,
    required this.onWaveform,
    required this.onMeters,
    this.low = false,
  });

  /// A low window: a smaller cover and title, the room to the cards.
  final bool low;

  /// The favourites of server tracks: the heart shows for those.
  final FavoritesController? favorites;

  final bool showWaveform;
  final bool showMeters;
  final VoidCallback onWaveform;
  final VoidCallback onMeters;

  static const double height = 192, lowHeight = 136;

  @override
  Widget build(BuildContext context) {
    final scope = PlaybackScope.of(context);
    final player = scope.player;
    return SizedBox(
      height: low ? lowHeight : height,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
        child: Stack(
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                CoverArtView(
                  player: player,
                  size: low ? 132 : 188,
                  radius: low ? 24 : 32,
                ),
                const SizedBox(width: 24),
                Expanded(
                  child: LiveTrackIdentity(
                    player: player,
                    builder: (context, id) {
                      final pl = player.state.playback.playlist;
                      final tags = player.state.file.metadata;
                      final year = firstTagOf(tags, ['date', 'year']);
                      final track = firstTagOf(tags, ['track', 'tracknumber']);
                      final path = player.state.file.playlistPath;
                      final from = path.isEmpty
                          ? null
                          : path.split(RegExp(r'[\\/]')).last;
                      final over = Tokens.label.copyWith(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: Tokens.fgFaint,
                      );
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 2),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.end,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (pl.index >= 0 && pl.items.isNotEmpty)
                              Row(
                                children: [
                                  Text('Queue', style: over),
                                  const SizedBox(width: 8),
                                  Text(
                                    '${pl.index + 1} / ${pl.items.length}',
                                    style: Tokens.numeric.copyWith(
                                      fontSize: 12,
                                      color: Tokens.fgFaint,
                                    ),
                                  ),
                                  if (from != null) ...[
                                    MetaRule(style: over),
                                    Flexible(
                                      child: Text(
                                        'from $from',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: over,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            SizedBox(height: low ? 4 : 8),
                            Semantics(
                              header: true,
                              child: Text(
                                id.displayTitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Tokens.display.copyWith(
                                  fontSize: low ? 36 : 52,
                                  height: 1.02,
                                  letterSpacing: -1,
                                ),
                              ),
                            ),
                            SizedBox(height: low ? 4 : 8),
                            _Byline(
                              artist: id.artist,
                              album: id.album,
                              extra: [
                                ?year,
                                if (track != null) 'track $track',
                              ].join(metaSeparator),
                            ),
                            SizedBox(height: low ? 8 : 14),
                            BoardChips(player: player, scope: scope),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
            Positioned(
              right: 0,
              top: 0,
              child: Row(
                children: [
                  if (favorites case final f?) ...[
                    _Heart(player: player, favorites: f),
                    const SizedBox(width: 8),
                  ],
                  _ViewSwitch(
                    label: 'Waveform',
                    on: showWaveform,
                    onTap: onWaveform,
                    first: true,
                  ),
                  const SizedBox(width: 2),
                  _ViewSwitch(label: 'Meters', on: showMeters, onTap: onMeters),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Byline extends StatelessWidget {
  const _Byline({this.artist, this.album, this.extra = ''});

  final String? artist;
  final String? album;
  final String extra;

  @override
  Widget build(BuildContext context) {
    final link = Tokens.body.copyWith(
      fontSize: 16,
      fontWeight: FontWeight.w500,
      color: Tokens.fg,
    );
    return Row(
      children: [
        if (artist != null) Flexible(child: _one(artist!, link)),
        if (artist != null && album != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: GlyphIcon(
              Glyphs.chevronRight,
              size: 16,
              color: Tokens.fgDim,
            ),
          ),
        if (album != null) Flexible(child: _one(album!, link)),
        if (extra.isNotEmpty) ...[
          const SizedBox(width: 10),
          MetaLine.text(
            extra,
            maxLines: null,
            overflow: TextOverflow.clip,
            style: Tokens.numeric.copyWith(fontSize: 16, color: Tokens.fgFaint),
          ),
        ],
      ],
    );
  }

  /// A link of the byline, underlined in the hairline tone 4 under the
  /// baseline, as the board has it.
  static Widget _one(String text, TextStyle style) => IntrinsicWidth(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: style.copyWith(height: 1.25),
        ),
        Container(height: 1, color: Tokens.line2),
      ],
    ),
  );
}

/// The view switches of the hero: a connected pair, each in the
/// secondary selection fill with a check while its card shows.
class _ViewSwitch extends StatelessWidget {
  const _ViewSwitch({
    required this.label,
    required this.on,
    required this.onTap,
    this.first = false,
  });

  final String label;
  final bool on;
  final VoidCallback onTap;
  final bool first;

  @override
  Widget build(BuildContext context) {
    final shape = connectedSegmentShape(first: first, last: !first);
    final fg = on ? Tokens.onAccentContainer : Tokens.onTonal;
    return Semantics(
      button: true,
      toggled: on,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: FocusRing(
        shape: shape,
        child: Material(
          color: on ? Tokens.accentContainer : Tokens.tonal,
          shape: shape,
          child: InkWell(
            onTap: onTap,
            customBorder: shape,
            child: SizedBox(
              height: 32,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (on) ...[
                      GlyphIcon(Glyphs.check, size: 16, color: fg),
                      const SizedBox(width: 6),
                    ],
                    Text(
                      label,
                      style: Tokens.labelLg.copyWith(fontSize: 12.5, color: fg),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The heart of a server track: in its favourites or not, toggled with a
/// click; nothing for a track that is no server's.
class _Heart extends StatelessWidget {
  const _Heart({required this.player, required this.favorites});

  final PlayerApi player;
  final FavoritesController favorites;

  @override
  Widget build(BuildContext context) => Live<Playlist>(
    stream: player.stream.playlist,
    initial: player.state.playback.playlist,
    builder: (context, pl) => FavoriteToggle(
      media: pl.current,
      favorites: favorites,
      builder: (context, on, flip) => Semantics(
        button: true,
        toggled: on,
        label: 'Favourite',
        excludeSemantics: true,
        onTap: flip,
        child: Tooltip(
          message: on ? 'Remove from favourites' : 'Add to favourites',
          child: FocusRing(
            shape: const CircleBorder(),
            child: Material(
              type: MaterialType.transparency,
              shape: const CircleBorder(),
              child: InkWell(
                onTap: flip,
                customBorder: const CircleBorder(),
                child: SizedBox.square(
                  dimension: 32,
                  child: Center(
                    child: GlyphIcon(
                      on ? Glyphs.heartFilled : Glyphs.heart,
                      size: 18,
                      color: on ? Tokens.fg : Tokens.fgDim,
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
}
