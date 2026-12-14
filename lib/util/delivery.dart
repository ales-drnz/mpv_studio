import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import 'media_labels.dart';

/// How a track reaches the player: as the file itself, or re-encoded by
/// a media server on the way.
enum Delivery {
  direct('Direct'),
  transcoded('Transcoded');

  const Delivery(this.label);

  final String label;
}

/// The [Delivery] of [media], or null when it is not known (a web
/// stream): a local or shared file is always the file itself; a Plex
/// entry is transcoded when its session says so (direct play goes
/// through the same `plex-transcode://` marker, its session's
/// `transcode` false); a Jellyfin one is direct when it asks for the
/// file as it is (`static=true`).
Delivery? deliveryOf(Media media) {
  final uri = media.uri;
  switch (originOf(media)) {
    case MediaOrigin.file || MediaOrigin.smb:
      return Delivery.direct;
    case MediaOrigin.plex:
      if (!uri.toLowerCase().startsWith('plex-transcode')) {
        return Delivery.direct;
      }
      // PlexTranscodeSessionManager.extrasKey.
      final session = media.extras?['plexSession'];
      return session is Map && session['transcode'] == false
          ? Delivery.direct
          : Delivery.transcoded;
    case MediaOrigin.jellyfin:
      return uri.toLowerCase().contains('static=true')
          ? Delivery.direct
          : Delivery.transcoded;
    case MediaOrigin.http:
      return null;
  }
}

/// Whether [codec] (mpv's codec name) stores the signal without loss.
bool isLossless(String? codec) {
  final c = codec?.toLowerCase();
  if (c == null) return false;
  return c == 'flac' ||
      c == 'alac' ||
      c == 'wavpack' ||
      c == 'ape' ||
      c == 'tta' ||
      c == 'mlp' ||
      c == 'truehd' ||
      c.startsWith('pcm_') ||
      c == 'pcm';
}
