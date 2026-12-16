import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

/// What a reference stream is, as the Lab's table sorts it.
enum StreamKind {
  /// A radio: no end, reopened when its connection drops.
  live('Live'),

  /// HTTP Live Streaming: a playlist of segments.
  hls('HLS'),

  /// A lossless radio.
  lossless('Lossless'),

  /// A file with an end.
  file('File');

  const StreamKind(this.label);
  final String label;
}

/// One streamable reference URL, with what the Lab's table says of it:
/// the [codec], the [kbps] it is sent at (null when it varies or is not
/// published) and its [channels].
class StreamItem {
  final String label;
  final String url;

  /// A live radio: it has no end, and reopens when its connection drops.
  final bool live;

  final String codec;
  final int? kbps;
  final int channels;

  /// Whether the entry carries chapters.
  final bool chapters;

  const StreamItem({
    required this.label,
    required this.url,
    this.live = false,
    this.codec = '',
    this.kbps,
    this.channels = 2,
    this.chapters = false,
  });

  /// What it is: lossless and live go to lossless, HLS by its playlist.
  StreamKind get kind => url.endsWith('.m3u8')
      ? StreamKind.hls
      : codec.startsWith('FLAC')
      ? StreamKind.lossless
      : live
      ? StreamKind.live
      : StreamKind.file;

  /// The server, without a leading `www.` or `streams.` part.
  String get host {
    final h = Uri.tryParse(url)?.host ?? '';
    final parts = h.split('.');
    return parts.length > 2 ? parts.sublist(parts.length - 2).join('.') : h;
  }
}

/// A named group of [StreamItem]s.
class StreamCategory {
  final String name;
  final List<StreamItem> items;
  const StreamCategory({required this.name, required this.items});
}

/// Reference network streams (codecs, lossless, HLS) for the Lab tab, to
/// exercise the engine's network and demuxer paths.
const labStreams = <StreamCategory>[
  StreamCategory(
    name: 'MP3 reference',
    items: [
      StreamItem(
        label: 'MP3 128k Stereo (standard)',
        url: 'https://streams.radiomast.io/ref-128k-mp3-stereo',
        live: true,
        codec: 'MP3',
        kbps: 128,
      ),
      StreamItem(
        label: 'MP3 128k Stereo (with preroll)',
        url: 'https://streams.radiomast.io/ref-128k-mp3-stereo-preroll',
        live: true,
        codec: 'MP3',
        kbps: 128,
      ),
      StreamItem(
        label: 'MP3 32k Mono (low-bandwidth)',
        url: 'https://streams.radiomast.io/ref-32k-mp3-mono',
        live: true,
        codec: 'MP3',
        kbps: 32,
        channels: 1,
      ),
    ],
  ),
  StreamCategory(
    name: 'AAC reference',
    items: [
      StreamItem(
        label: 'AAC-LC 128k Stereo',
        url: 'https://streams.radiomast.io/ref-128k-aaclc-stereo',
        live: true,
        codec: 'AAC-LC',
        kbps: 128,
      ),
      StreamItem(
        label: 'HE-AAC v1 64k Stereo (SBR)',
        url: 'https://streams.radiomast.io/ref-64k-heaacv1-stereo',
        live: true,
        codec: 'HE-AAC',
        kbps: 64,
      ),
      StreamItem(
        label: 'HE-AAC v2 64k Stereo (SBR+PS)',
        url: 'https://streams.radiomast.io/ref-64k-heaacv2-stereo',
        live: true,
        codec: 'HE-AAC v2',
        kbps: 64,
      ),
      StreamItem(
        label: 'HE-AAC v1 24k Mono',
        url: 'https://streams.radiomast.io/ref-24k-heaacv1-mono',
        live: true,
        codec: 'HE-AAC',
        kbps: 24,
        channels: 1,
      ),
    ],
  ),
  StreamCategory(
    name: 'Ogg and open formats',
    items: [
      StreamItem(
        label: 'Ogg Vorbis 64k Stereo',
        url: 'https://streams.radiomast.io/ref-64k-ogg-vorbis-stereo',
        live: true,
        codec: 'Vorbis',
        kbps: 64,
      ),
      StreamItem(
        label: 'Ogg Opus 64k Stereo',
        url: 'https://streams.radiomast.io/ref-64k-ogg-opus-stereo',
        live: true,
        codec: 'Opus',
        kbps: 64,
      ),
    ],
  ),
  StreamCategory(
    name: 'Lossless and hi-fi',
    items: [
      StreamItem(
        label: 'Ogg FLAC (16-bit lossless)',
        url: 'https://streams.radiomast.io/ref-lossless-ogg-flac-stereo',
        live: true,
        codec: 'FLAC 16',
      ),
      StreamItem(
        label: 'Radio Paradise (main mix FLAC)',
        url: 'http://stream.radioparadise.com/flacm',
        live: true,
        codec: 'FLAC 16',
      ),
    ],
  ),
  StreamCategory(
    name: 'HLS (HTTP Live Streaming)',
    items: [
      StreamItem(
        label: 'MP3 128k HLS adaptive',
        url: 'https://streams.radiomast.io/ref-128k-mp3-stereo/hls.m3u8',
        codec: 'MP3',
        kbps: 128,
      ),
      StreamItem(
        label: 'AAC-LC 128k HLS adaptive',
        url: 'https://streams.radiomast.io/ref-128k-aaclc-stereo/hls.m3u8',
        codec: 'AAC-LC',
        kbps: 128,
      ),
      StreamItem(
        label: 'Apple BipBop (HLS audio)',
        url:
            'https://devstreaming-cdn.apple.com/videos/streaming/examples/bipbop_4x3/gear0/prog_index.m3u8',
        codec: 'AAC',
      ),
    ],
  ),
];

/// Reference streams with embedded chapter markers in their container, for
/// the Chapters tab: they exercise the engine's `chapter-list` path and the
/// chapter scrubber. Stable, non-expiring, royalty-free or public domain.
const chapterStreams = <StreamCategory>[
  StreamCategory(
    name: 'Embedded chapters',
    items: [
      StreamItem(
        label: 'Auphonic demo — 8 chapters (MP4, m4a)',
        url: 'https://auphonic.com/media/blog/auphonic_chapters_demo.m4a',
        codec: 'AAC',
        chapters: true,
      ),
      StreamItem(
        label: 'Auphonic demo — 8 chapters (MP3, ID3 CHAP)',
        url: 'https://auphonic.com/media/blog/auphonic_chapters_demo.mp3',
        codec: 'MP3',
        chapters: true,
      ),
      StreamItem(
        label:
            'LibriVox — Saga of Grettir the Strong (long M4B, many chapters)',
        url:
            'https://ia800905.us.archive.org/17/items/sagaofgrettirthestrong_2507_librivox/SagaGrettir_LibriVox.m4b',
        codec: 'AAC',
        chapters: true,
      ),
    ],
  ),
];

/// [item] as a queue entry. No artist: the stream's own tags fill it in
/// once it loads. A live radio reopens when its connection drops
/// (`reconnect_streamed`) and, in a browser, asks for its ICY titles
/// across origins (`icy_cross_origin`).
Media streamMedia(StreamItem item) => Media(
  item.url,
  extras: {'title': item.label},
  streamLavfOptions: item.live
      ? {'reconnect_streamed': '1', if (kIsWeb) 'icy_cross_origin': '1'}
      : null,
);
