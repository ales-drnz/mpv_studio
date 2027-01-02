import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../ui/glyphs.dart';
import '../../../ui/tokens.dart';
import '../../../ui/widgets/tonal_cover.dart';
import '../../../util/reactive.dart';
import '../track_identity.dart';

/// Square album art of the current track: the embedded cover from
/// `stream.coverArt`, else the artwork URL the queue entry carries in
/// `extras['art']` (server tracks), else an image from the file's folder
/// (an external album art track, loaded when Settings' Cover art is on;
/// not on the web), else a flat placeholder; the empty disc while
/// nothing is on. Shared by the Playback page
/// and the mini-player.
class CoverArtView extends StatelessWidget {
  const CoverArtView({
    super.key,
    required this.player,
    required this.size,
    this.radius = Tokens.rXl,
  });

  final PlayerApi player;
  final double size;
  final double radius;

  /// The most a cover is decoded to, on its longer side: over the largest
  /// one drawn (320 on a tablet of 3 pixels a point). One size for all, so
  /// the covers on screen share one picture; a smaller one stays as it is.
  static const int _most = 1280;

  static ImageProvider _bounded(ImageProvider image) => ResizeImage(
    image,
    width: _most,
    height: _most,
    policy: ResizeImagePolicy.fit,
  );

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: size,
      child: ClipPath(
        clipper: ShapeBorderClipper(shape: Tokens.shape(radius)),
        child: Live<Playlist>(
          stream: player.stream.playlist,
          initial: player.state.playback.playlist,
          builder: (context, pl) => Live<CoverArt?>(
            stream: player.stream.coverArt,
            initial: player.state.file.coverArt,
            builder: (context, art) => Live<List<MpvTrack>>(
              stream: player.stream.tracks,
              initial: player.state.file.tracks,
              builder: (context, tracks) {
                // Nothing on: the disc the empty transport shows, not
                // a cover made up for no track.
                if (pl.current == null) {
                  return Semantics(
                    image: true,
                    label: 'No cover art',
                    excludeSemantics: true,
                    child: ColoredBox(
                      color: Tokens.surface3,
                      child: Center(
                        child: GlyphIcon(
                          Glyphs.discPlain,
                          size: (size * 0.42).roundToDouble(),
                          color: Tokens.fgFaint,
                        ),
                      ),
                    ),
                  );
                }
                final placeholder = TonalCover(
                  seed:
                      currentExtra(pl, 'album') ??
                      currentExtra(pl, 'title') ??
                      pl.current?.uri ??
                      '',
                );
                final folder = folderCover(tracks);
                final hasArt =
                    art != null ||
                    currentExtra(pl, 'art') != null ||
                    folder != null;
                final Widget image;
                if (art != null) {
                  image = Image(
                    image: _bounded(MemoryImage(art.bytes)),
                    fit: BoxFit.cover,
                    gaplessPlayback: true,
                    errorBuilder: (_, _, _) => placeholder,
                  );
                } else if (currentExtra(pl, 'art') case final url?) {
                  image = Image(
                    image: _bounded(NetworkImage(url)),
                    fit: BoxFit.cover,
                    gaplessPlayback: true,
                    errorBuilder: (_, _, _) => placeholder,
                  );
                } else if (folder != null) {
                  image = Image(
                    image: _bounded(FileImage(File(folder))),
                    fit: BoxFit.cover,
                    gaplessPlayback: true,
                    errorBuilder: (_, _, _) => placeholder,
                  );
                } else {
                  image = placeholder;
                }
                return Semantics(
                  image: true,
                  label: hasArt ? 'Cover art' : 'No cover art',
                  excludeSemantics: true,
                  child: image,
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// The path of the image the engine found next to the playing file (an
/// external album art track), or null; always null on the web, where
/// there is no folder to read.
String? folderCover(List<MpvTrack> tracks) {
  if (kIsWeb) return null;
  for (final t in tracks) {
    if (t.external && t.albumArt && t.externalFilename != null) {
      return t.externalFilename;
    }
  }
  return null;
}
