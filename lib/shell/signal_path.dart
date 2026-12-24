import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../features/engine/engine_format.dart';
import '../ui/widgets/meta_line.dart';
import '../util/media_labels.dart' show driverLabel;

// What the status bar and the phone's More say of the engine, as text.

/// A rate in thousands ("48k", "44.1k"), empty when it is not known.
String rateInK(int? hz) {
  if (hz == null || hz <= 0) return '';
  final k = hz / 1000;
  return k == k.roundToDouble() ? '${k.round()}k' : '${k}k';
}

String _filters(int n) => n == 1 ? '1 filter' : '$n filters';

String _words(List<String?> parts) => [
  for (final p in parts)
    if (p != null && p.isNotEmpty) p,
].join(' ');

/// The engine in a line, as the phone's More says it: mpv's version,
/// the output with its rate, the filters on ("mpv 0.40", "AAudio 48 kHz",
/// "3 filters"), joined with [metaSeparator].
String engineLine(PlayerState state, int filters) {
  final mpv = RegExp(
    r'\d+\.\d+',
  ).firstMatch(state.versions.mpvVersion)?.group(0);
  final ao = state.output.currentAo;
  final rate = rateInK(state.output.audioOutParams.sampleRate);
  return [
    if (mpv != null) 'mpv $mpv',
    if (ao.isNotEmpty)
      _words([
        driverLabel(ao),
        if (rate.isNotEmpty) '${rate.replaceAll('k', '')} kHz',
      ]),
    if (filters > 0) _filters(filters),
  ].join(metaSeparator);
}

/// Whether the engine has a file open to say something of.
bool hasSignal(PlayerState state) {
  final src = state.file.audioParams;
  return (src.codecName ?? src.codec) != null || (src.sampleRate ?? 0) > 0;
}

/// The stages the sound goes through: the codec, the decoded samples as
/// the filters get them, the filters on, and the output with the rate it
/// runs at.
List<String> signalPath(PlayerState state, int filters) {
  final src = state.file.audioParams;
  final driver = state.output.currentAo;
  final rate = rateInK(src.sampleRate);
  return [
    if (hasSignal(state))
      _words([(src.codecName ?? src.codec)?.toUpperCase(), rate]),
    if (src.format case final f? when f != Format.auto)
      _words([f.mpvValue, rate]),
    if (filters > 0) _filters(filters),
    if (driver.isNotEmpty)
      _words([
        driverLabel(driver),
        rateInK(state.output.audioOutParams.sampleRate),
      ]),
  ];
}

/// The output by itself, with no file open: the driver, its rate and its
/// format; null when it is closed.
String? openOutput(PlayerState state) {
  final driver = state.output.currentAo;
  if (driver.isEmpty) return null;
  final out = state.output.audioOutParams;
  return _words([
    driverLabel(driver),
    rateInK(out.sampleRate),
    if (out.format case final f? when f != Format.auto) f.mpvValue,
  ]);
}

/// The cache ahead of the playhead, in seconds, when the stream is
/// cached from the network, or where a lost connection stands; null
/// otherwise.
String? cacheAhead(PlayerState state) {
  final wait = state.network.wait;
  if (wait.phase == NetworkWaitPhase.givenUp) return 'connection lost';
  if (wait.phase != NetworkWaitPhase.none) return 'reconnecting';
  final cache = state.network.demuxerCacheState;
  if (cache.rawInputRate == null) return null;
  final at = state.playback.position;
  for (final r in cache.seekableRanges) {
    if (r.start <= at && at <= r.end) {
      return cache.eofCached
          ? 'cached to the end'
          : 'cache ${EngineFormat.seconds(r.end - at)}';
    }
  }
  return cache.underrun ? 'cache empty' : null;
}
