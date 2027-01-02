import 'package:material_ui/material_ui.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../features/now_playing/track_identity.dart';
import '../features/now_playing/widgets/cover_art_view.dart';
import '../ui/glyphs.dart';
import '../ui/tokens.dart';
import '../ui/widgets/focus_ring.dart';
import '../util/reactive.dart';

/// The left of the bar with nothing queued.
class TransportNoTrack extends StatelessWidget {
  const TransportNoTrack({super.key});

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

/// The left of the bar: the cover, the title and the artist, and the
/// format of what plays.
class TransportTrack extends StatelessWidget {
  const TransportTrack({super.key, required this.player, this.onOpen});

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
