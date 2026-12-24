import 'dart:math' as math;

import 'package:flutter/painting.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../features/now_playing/track_identity.dart';
import '../ui/tokens.dart';
import '../ui/widgets/meta_line.dart';
import '../util/delivery.dart';
import '../util/media_labels.dart';

// What the Info tab and the phone's Track info say of what plays, as text.

/// A titled card of rows.
typedef InfoCard = ({
  String title,
  (String, Color)? note,
  List<(String, String)> rows,
  String? box,
});

/// The title of the card on the output, which is there with nothing playing.
const outputCardTitle = 'Output';

/// The cards on what plays in [state], with the loudness of [scan].
List<InfoCard> trackReport(PlayerState state, LoudnessScan? scan) {
  final media = state.playback.playlist.current;
  final origin = media == null ? null : originOf(media);
  return [
    _source(state),
    _loudness(state, scan),
    _output(state),
    if (media != null && origin != null && origin != MediaOrigin.file)
      _stream(state, media, origin),
  ];
}

/// [cards] as text, for the clipboard.
String reportText(List<InfoCard> cards) => [
  for (final c in cards)
    [
      c.title + (c.note == null ? '' : '  ${metaSpoken(c.note!.$1)}'),
      for (final (k, v) in c.rows) '  $k: ${metaSpoken(v)}',
      if (c.box case final b?) '  $b',
    ].join('\n'),
].join('\n\n');

InfoCard _source(PlayerState state) {
  final src = state.file.audioParams;
  final codec = src.codec ?? src.codecName;
  final kbps = state.file.audioBitrate;
  return (
    title: 'Source',
    note: isLossless(codec) ? ('lossless', Tokens.green) : null,
    rows: [
      ('Container', state.file.fileFormat.orNone),
      (
        'Codec',
        [
          if (src.codecName case final n? when n.isNotEmpty) n,
          if (src.codecName == null && codec != null) codec,
        ].join(' ').orNone,
      ),
      ('Sample rate', _hz(src.sampleRate)),
      ('Decoded as', _depth(src.format)),
      ('Channels', _channels(src)),
      (
        'Bitrate',
        kbps == null || kbps <= 0
            ? Tokens.noValue
            : '${_grouped((kbps / 1000).round())} kbps',
      ),
      if (state.file.fileSize > 0) ('Size', _size(state.file.fileSize)),
    ],
    box: null,
  );
}

InfoCard _loudness(PlayerState state, LoudnessScan? scan) {
  final peak = scan?.truePeak;
  final track = state.file.currentAudioTrack;
  final tags = state.file.metadata;
  return (
    title: 'Loudness',
    note: null,
    rows: [
      (
        'Integrated',
        scan?.integrated == null
            ? Tokens.noValue
            : '${_minus(scan!.integrated!)} LUFS',
      ),
      (
        'Range',
        scan?.range == null
            ? Tokens.noValue
            : '${scan!.range!.toStringAsFixed(1)} LU',
      ),
      (
        'True peak',
        peak == null || peak <= 0
            ? Tokens.noValue
            : '${_minus(_db(peak))} dBTP',
      ),
      if (scan?.samplePeak case final sample? when sample > 0)
        ('Sample peak', '${_minus(_db(sample))} dBFS'),
      (
        'ReplayGain',
        [
          // The gain the engine applies, which it also reads where there is
          // no such tag (Opus has its own); the tag until it says.
          if (track?.replayGainTrackGain ??
                  _number(tagOf(tags, 'replaygain_track_gain'))
              case final g?)
            'track ${_minus(g)} dB',
          if (track?.replayGainAlbumGain ??
                  _number(tagOf(tags, 'replaygain_album_gain'))
              case final g?)
            'album ${_minus(g)} dB',
        ].join(metaSeparator).orNone,
      ),
      if (track?.replayGainTrackPeak case final p? when p > 0)
        ('ReplayGain peak', '${_minus(_db(p))} dBFS'),
    ],
    box: null,
  );
}

InfoCard _output(PlayerState state) {
  final src = state.file.audioParams;
  final out = state.output.audioOutParams;
  final driver = state.output.currentAo;
  final device = state.output.audioDevice.description;
  final resampled =
      (out.sampleRate ?? 0) > 0 &&
      (src.sampleRate ?? 0) > 0 &&
      out.sampleRate != src.sampleRate;
  return (
    title: outputCardTitle,
    note: resampled ? ('resampled', Tokens.amber) : null,
    rows: [
      (
        'Format',
        [
          if (out.format case final f? when f != Format.auto) f.mpvValue,
          if ((out.sampleRate ?? 0) > 0) _khz(out.sampleRate),
        ].join(metaSeparator).orNone,
      ),
      (
        'Device',
        [
          if (driver.isNotEmpty) driverLabel(driver),
          if (device.isNotEmpty && device != driver) device,
        ].join(metaSeparator).orNone,
      ),
      ('Rate sent', _hz(out.sampleRate)),
    ],
    box: null,
  );
}

InfoCard _stream(PlayerState state, Media media, MediaOrigin origin) => (
  title: 'Stream',
  note: (
    [
      origin.label,
      if (deliveryOf(media) case final d?) d.label.toLowerCase(),
    ].join(metaSeparator),
    Tokens.fgFaint,
  ),
  rows: const [],
  box: state.file.streamPath.isNotEmpty ? state.file.streamPath : media.uri,
);

String _grouped(int v) {
  final s = v.toString();
  final out = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) out.write(' ');
    out.write(s[i]);
  }
  return out.toString().replaceAll(' ', ' ');
}

String _hz(int? hz) =>
    hz == null || hz <= 0 ? Tokens.noValue : '${_grouped(hz)} Hz';

String _khz(int? hz) {
  if (hz == null || hz <= 0) return Tokens.noValue;
  final k = hz / 1000;
  return '${k == k.roundToDouble() ? k.round() : k} kHz';
}

String _size(int bytes) {
  final mib = bytes / (1024 * 1024);
  return mib >= 1
      ? '${mib.toStringAsFixed(1)} MiB'
      : '${(bytes / 1024).toStringAsFixed(1)} KiB';
}

/// [v] with one decimal and a true minus.
String _minus(double v) => '${v < 0 ? '−' : ''}${v.abs().toStringAsFixed(1)}';

double _db(double linear) => 20 * math.log(linear) / math.ln10;

/// The depth a sample format pins down; an integer 32 holds 16 to 32
/// bits of the source, so it says only its format.
String _depth(Format? f) => switch (f) {
  null || Format.auto => Tokens.noValue,
  Format.u8 || Format.u8Planar => '8 bit$metaSeparator${f.mpvValue}',
  Format.s16 || Format.s16Planar => '16 bit$metaSeparator${f.mpvValue}',
  Format.float32 ||
  Format.float32Planar => '32 bit float$metaSeparator${f.mpvValue}',
  Format.float64 ||
  Format.float64Planar => '64 bit float$metaSeparator${f.mpvValue}',
  _ => f.mpvValue,
};

String _channels(AudioParams p) {
  final n = p.channelCount;
  final hr = p.hrChannels;
  final layout = switch (n ??
      (hr == 'stereo'
          ? 2
          : hr == 'mono'
          ? 1
          : 0)) {
    1 => '1.0',
    2 => '2.0',
    6 => '5.1',
    8 => '7.1',
    _ => null,
  };
  final words = [?layout, if (hr != null && hr.isNotEmpty) hr];
  return words.isEmpty ? Tokens.noValue : words.join(' ');
}

/// The number a tag starts with ("-7.2 dB").
double? _number(String? tag) => tag == null
    ? null
    : double.tryParse(
        RegExp(r'[-+]?\d+(\.\d+)?').firstMatch(tag)?.group(0) ?? '',
      );

extension on String {
  /// The dash of a value there is none of, when empty.
  String get orNone => isEmpty ? Tokens.noValue : this;
}
