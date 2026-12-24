import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../ui/tokens.dart';

/// Short readouts shared by the Engine panel views.
class EngineFormat {
  EngineFormat._();

  /// `12.3 s`, or `1:05` past a minute.
  static String seconds(Duration d) {
    if (d.isNegative) d = Duration.zero;
    final ms = d.inMilliseconds;
    if (ms < 60000) return '${(ms / 1000).toStringAsFixed(1)} s';
    final m = d.inMinutes;
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  /// A position as `m:ss.d`, one unit before the minute and past it.
  static String clock(Duration d) {
    if (d.isNegative) d = Duration.zero;
    // In whole milliseconds: a float tenth reads 1.2 s as 1.1.
    final ms = d.inMilliseconds;
    final whole = (ms % 60000 ~/ 1000).toString().padLeft(2, '0');
    return '${d.inMinutes}:$whole.${ms % 1000 ~/ 100}';
  }

  /// A length as `m:ss`.
  static String minutes(Duration d) {
    if (d.isNegative) d = Duration.zero;
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '${d.inMinutes}:$s';
  }

  /// A byte rate as `850 KB/s` or `2.4 MB/s`.
  static String rate(double bytesPerSecond) {
    if (bytesPerSecond <= 0) return '0 KB/s';
    if (bytesPerSecond < 1000 * 1000) {
      return '${(bytesPerSecond / 1000).toStringAsFixed(0)} KB/s';
    }
    return '${(bytesPerSecond / 1e6).toStringAsFixed(1)} MB/s';
  }

  /// `44.1 kHz`, `48 kHz`.
  static String sampleRate(int? hz) {
    if (hz == null || hz <= 0) return 'unknown';
    final k = hz / 1000;
    return k == k.roundToDouble() ? '${k.round()} kHz' : '$k kHz';
  }

  /// Format, rate and channels of [p] as separate readouts.
  static ({String codec, String format, String rate, String channels}) params(
    AudioParams p,
  ) => (
    codec: p.codecName ?? p.codec ?? 'unknown',
    format: p.format?.mpvValue ?? 'unknown',
    rate: sampleRate(p.sampleRate),
    channels:
        p.hrChannels ??
        p.channels?.mpvValue ??
        (p.channelCount != null ? '${p.channelCount} ch' : 'unknown'),
  );

  /// `48` for 48000, `44.1` for 44100, without the unit.
  static String kilohertz(int? hz) {
    if (hz == null || hz <= 0) return Tokens.noValue;
    final k = hz / 1000;
    return k == k.roundToDouble() ? '${k.round()}' : k.toStringAsFixed(1);
  }

  /// mpv's name of a sample format.
  static String sampleFormat(Format? f) =>
      f == null || f == Format.auto ? Tokens.noValue : f.mpvValue;

  /// `2 h 14 m`, `14 m`, or `9 s` in the first minute.
  static String uptime(Duration d) {
    final h = d.inHours, m = d.inMinutes % 60;
    if (h > 0) return '$h h $m m';
    if (m > 0) return '$m m';
    return '${d.inSeconds} s';
  }

  static String playbackState(MpvPlaybackState s) => switch (s) {
    MpvPlaybackState.idle => 'Idle',
    MpvPlaybackState.loading => 'Loading',
    MpvPlaybackState.buffering => 'Buffering',
    MpvPlaybackState.playing => 'Playing',
    MpvPlaybackState.paused => 'Paused',
    MpvPlaybackState.completed => 'Completed',
  };

  static String outputState(AudioOutputState s) => switch (s) {
    AudioOutputState.closed => 'Closed',
    AudioOutputState.initializing => 'Opening',
    AudioOutputState.active => 'Active',
    AudioOutputState.failed => 'Failed',
  };
}
