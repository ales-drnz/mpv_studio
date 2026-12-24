import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../http_options.dart' show formatChunkSize;

/// The bitrates read since the current entry began, oldest first.
class BitrateHistory {
  static const most = 60;

  final _rates = <double>[];
  String? _uri;

  /// Adds [rate], read while [uri] plays; another entry starts over.
  void add(String? uri, double? rate) {
    _follow(uri);
    if (rate == null || rate <= 0) return;
    _rates.add(rate);
    if (_rates.length > most) _rates.removeAt(0);
  }

  /// The rates of [uri], the entry playing.
  List<double> of(String? uri) {
    _follow(uri);
    return List.of(_rates);
  }

  void _follow(String? uri) {
    if (uri == _uri) return;
    _rates.clear();
    _uri = uri;
  }
}

/// The codec as the Probe names it: "flac 44.1 kHz 2ch".
String probeCodec(MpvTrack? track, AudioParams params) {
  final name = track?.codec ?? params.codecName ?? params.codec;
  if (name == null || name.isEmpty) return '—';
  final rate = track?.sampleRate ?? params.sampleRate;
  final ch = track?.channelCount ?? params.channelCount;
  final profile = track?.codecProfile ?? '';
  return [
    profile.isEmpty ? name : '$name ($profile)',
    if (rate != null && rate > 0) _khz(rate),
    if (ch != null && ch > 0) '${ch}ch',
  ].join(' ');
}

/// The samples as decoded and as they go out: "s16 → floatp 48 kHz".
String probeDecoded(AudioParams decoded, AudioParams out) {
  final a = decoded.format;
  final b = out.format;
  if (a == null || a == Format.auto) return '—';
  final rate = out.sampleRate;
  return [
    a.mpvValue,
    if (b != null && b != Format.auto) ...[
      '→',
      b.mpvValue,
      if (rate != null && rate > 0) _khz(rate),
    ],
  ].join(' ');
}

String probeBitrate(double? bitsPerSecond) =>
    bitsPerSecond == null || bitsPerSecond <= 0
    ? '—'
    : '${(bitsPerSecond / 1000).toStringAsFixed(1)} kbps';

/// How fast the cache fills.
String probeSpeed(double bytesPerSecond) => bytesPerSecond <= 0
    ? '—'
    : bytesPerSecond >= 1 << 20
    ? '${(bytesPerSecond / (1 << 20)).toStringAsFixed(1)} MB/s'
    : '${(bytesPerSecond / 1024).round()} KB/s';

/// How much is cached of what may be: "3.2 s of 10 s".
String probeCache(Duration cached, Duration readahead) {
  final have = '${(cached.inMilliseconds / 1000).toStringAsFixed(1)} s';
  if (readahead <= Duration.zero) return have;
  return '$have of ${_trimmed(readahead.inMilliseconds / 1000)} s';
}

/// What goes to the server with [media] beyond the defaults.
List<(String, String)> probeSent(Media media) {
  final lavf = media.streamLavfOptions;
  return [
    for (final h in (media.httpHeaders ?? const {}).entries) (h.key, h.value),
    if (media.httpChunkSize case final size?)
      ('Chunk size', formatChunkSize(size)),
    if (lavf?['reconnect_streamed'] == '1') ('Reconnect', 'on'),
    if (lavf?['reconnect_on_network_error'] == '0') ('Fail fast', 'on'),
  ];
}

String _khz(int hz) => '${_trimmed(hz / 1000)} kHz';

/// [v] with a decimal only when it has one.
String _trimmed(double v) =>
    v == v.roundToDouble() ? '${v.round()}' : v.toStringAsFixed(1);
