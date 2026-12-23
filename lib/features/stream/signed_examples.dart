import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../util/media_labels.dart';
import 'signed_url_resolver.dart';
import 'stream_catalog.dart';

/// Reference streams played through the demo resolver.
const signedExamples = [
  StreamCategory(
    name: 'Signed links',
    items: [
      StreamItem(
        label: 'MP3 128k Stereo, signed',
        url: 'https://streams.radiomast.io/ref-128k-mp3-stereo',
        live: true,
        codec: 'MP3',
        kbps: 128,
      ),
      StreamItem(
        label: 'Ogg Opus 64k Stereo, signed',
        url: 'https://streams.radiomast.io/ref-64k-ogg-opus-stereo',
        live: true,
        codec: 'Opus',
        kbps: 64,
      ),
      StreamItem(
        label: 'Auphonic chapters demo, signed',
        url: 'https://auphonic.com/media/blog/auphonic_chapters_demo.mp3',
        codec: 'MP3',
        chapters: true,
      ),
    ],
  ),
];

/// [url] as an entry the demo resolver signs.
Media signedMedia(String url, {String? title}) => Media(
  SignedUrlResolver.wrap(url),
  extras: {'title': title ?? nameFromUri(url)},
);

/// Why [url] cannot be signed, or null when it can: the resolver only
/// handles full http and https URLs.
String? signableUrlProblem(String url) {
  final uri = Uri.tryParse(url);
  final ok =
      uri != null &&
      (uri.scheme == 'http' || uri.scheme == 'https') &&
      SignedUrlResolver.unwrap(SignedUrlResolver.wrap(url)) != null;
  return ok
      ? null
      : 'Enter a full http or https URL, e.g. http://localhost:8000/a.flac.';
}
