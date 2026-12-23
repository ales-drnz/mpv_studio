/// What is wrong with one line of the raw engine options: an error keeps
/// the options from being applied; a warning does not.
class OptionIssue {
  const OptionIssue({
    required this.line,
    required this.message,
    required this.start,
    required this.end,
    this.error = true,
  });

  /// 1-based, as the editor numbers the lines.
  final int line;
  final String message;

  /// The part of the line at fault, as offsets in the line.
  final int start, end;
  final bool error;
}

/// The engine options that take only yes or no.
const kYesNoOptions = {
  'audio-pitch-correction',
  'audio-exclusive',
  'audio-normalize-downmix',
  'audio-stream-silence',
  'audio-fallback-to-null',
  'ao-null-untimed',
  'replaygain-clip',
  'force-seekable',
  'prefetch-playlist',
  'tls-verify',
  'cookies',
  'resume-playback',
  'save-position-on-quit',
  'cache-pause',
  'cache-pause-initial',
  'cache-on-disk',
  'ytdl',
  'pause',
  'mute',
};

/// The engine option each settings row sets, by the row's id.
const kRowOptions = {
  'speed': 'speed',
  'pitch': 'pitch',
  'pitchCorrection': 'audio-pitch-correction',
  'gapless': 'gapless-audio',
  'volumeLimit': 'volume-max',
  'replayGainMode': 'replaygain',
  'replayGainPreamp': 'replaygain-preamp',
  'replayGainFallback': 'replaygain-fallback',
  'replayGainClip': 'replaygain-clip',
  'normalizeDownmix': 'audio-normalize-downmix',
  'device': 'audio-device',
  'exclusive': 'audio-exclusive',
  'sampleFormat': 'audio-format',
  'channels': 'audio-channels',
  'sampleRate': 'audio-samplerate',
  'outputBuffer': 'audio-buffer',
  'audioDelay': 'audio-delay',
  'driver': 'ao',
  'nullFallback': 'audio-fallback-to-null',
  'nullUntimed': 'ao-null-untimed',
  'resampler': 'audio-swresample-o',
  'audioLanguages': 'alang',
  'companionAudio': 'audio-file-auto',
  'ac3Compression': 'ad-lavc-ac3drc',
  'tlsCertificate': 'tls-cert-file',
  'tlsKey': 'tls-key-file',
  'rtspTransport': 'rtsp-transport',
  'streamSilence': 'audio-stream-silence',
  'spdif': 'audio-spdif',
  'clientName': 'audio-client-name',
  'cacheMode': 'cache',
  'cacheDuration': 'cache-secs',
  'cacheOnDisk': 'cache-on-disk',
  'pauseOnBuffer': 'cache-pause',
  'prebuffer': 'cache-pause-initial',
  'bufferWait': 'cache-pause-wait',
  'readaheadMemory': 'demuxer-max-bytes',
  'readaheadTime': 'demuxer-readahead-secs',
  'seekback': 'demuxer-max-back-bytes',
  'diskCacheFolder': 'demuxer-cache-dir',
  'prefetch': 'prefetch-playlist',
  'forceSeeking': 'force-seekable',
  'hlsVariant': 'hls-bitrate',
  'networkTimeout': 'network-timeout',
  'networkRecovery': 'network-hold',
  'tlsVerify': 'tls-verify',
  'httpProxy': 'http-proxy',
  'cookies': 'cookies',
  'userAgent': 'user-agent',
  'resume': 'resume-playback',
  'resumeFolder': 'watch-later-dir',
};

/// Checks [text], one `name=value` per line, blank lines and `#` comments
/// skipped. [setElsewhere] names where Settings already sets an option
/// ("Output › Output buffer (0.20 s)"), or null: a line setting it again
/// is valid and wins, so it is a warning.
List<OptionIssue> checkEngineOptions(
  String text, {
  String? Function(String name)? setElsewhere,
}) {
  final issues = <OptionIssue>[];
  final seen = <String, int>{};
  final lines = text.split('\n');
  for (final (i, raw) in lines.indexed) {
    final n = i + 1;
    final trimmed = raw.trim();
    if (trimmed.isEmpty || trimmed.startsWith('#')) continue;
    final lead = raw.length - raw.trimLeft().length;
    final end = raw.trimRight().length;
    final eq = raw.indexOf('=');
    if (eq < 0) {
      final parts = trimmed.split(RegExp(r'\s+'));
      issues.add(
        OptionIssue(
          line: n,
          message: parts.length == 2
              ? 'Missing "=": write ${parts[0]}=${parts[1]}'
              : 'Missing "=": write name=value',
          start: lead,
          end: end,
        ),
      );
      continue;
    }
    final name = raw.substring(0, eq).trim();
    final value = raw.substring(eq + 1).trim();
    if (name.isEmpty) {
      issues.add(
        OptionIssue(
          line: n,
          message: 'Missing the option name before "="',
          start: lead,
          end: end,
        ),
      );
      continue;
    }
    if (!RegExp(r'^[a-z0-9][a-z0-9-]*$').hasMatch(name)) {
      issues.add(
        OptionIssue(
          line: n,
          message: 'Option names are lowercase words joined by "-"',
          start: lead,
          end: lead + raw.substring(lead, eq).trimRight().length,
        ),
      );
      continue;
    }
    final valueStart =
        eq +
        1 +
        (raw.length - eq - 1 - raw.substring(eq + 1).trimLeft().length);
    if (kYesNoOptions.contains(name) && value != 'yes' && value != 'no') {
      issues.add(
        OptionIssue(
          line: n,
          message: '$name takes yes or no',
          start: value.isEmpty ? eq : valueStart,
          end: value.isEmpty ? eq + 1 : end,
        ),
      );
      continue;
    }
    final nameRange = (lead, lead + name.length);
    final earlier = seen[name];
    seen[name] = n;
    if (earlier != null) {
      issues.add(
        OptionIssue(
          line: n,
          message: 'Also set on line $earlier. This line wins',
          start: nameRange.$1,
          end: nameRange.$2,
          error: false,
        ),
      );
      continue;
    }
    final where = setElsewhere?.call(name);
    if (where != null) {
      issues.add(
        OptionIssue(
          line: n,
          message: 'Also set in $where. This line wins',
          start: nameRange.$1,
          end: nameRange.$2,
          error: false,
        ),
      );
    }
  }
  return issues;
}

/// The options in [text], skipping blank lines and comments; only for a
/// text [checkEngineOptions] finds no error in.
List<(String, String)> parseEngineOptions(String text) => [
  for (final raw in text.split('\n'))
    if (raw.trim().isNotEmpty &&
        !raw.trim().startsWith('#') &&
        raw.contains('='))
      (
        raw.substring(0, raw.indexOf('=')).trim(),
        raw.substring(raw.indexOf('=') + 1).trim(),
      ),
];

/// How many lines say something: not blank.
int engineOptionLines(String text) =>
    text.split('\n').where((l) => l.trim().isNotEmpty).length;

/// "Fix line 4 to apply", "Fix lines 4 and 6 to apply",
/// "Fix lines 2, 4 and 6 to apply".
String fixLinesText(List<int> lines) {
  if (lines.length == 1) return 'Fix line ${lines.single} to apply';
  final head = lines.sublist(0, lines.length - 1).join(', ');
  return 'Fix lines $head and ${lines.last} to apply';
}
