import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../features/now_playing/track_identity.dart';
import '../ui/tokens.dart';
import '../util/delivery.dart';
import '../util/media_labels.dart';

/// The Info tab of the side panel, as the design board has it: cards of
/// keys and values (Source, Loudness, Output, and Stream for a track that
/// comes over the network), the values in mono on the right, a coloured
/// note on a card where colour says something (lossless, resampled).
class DockInfo extends StatefulWidget {
  const DockInfo({super.key, required this.player, this.loudnessSeed});

  final PlayerApi player;
  final LoudnessScan? Function()? loudnessSeed;

  @override
  State<DockInfo> createState() => DockInfoState();
}

/// A titled card of rows.
typedef InfoCard = ({
  String title,
  (String, Color)? note,
  List<(String, String)> rows,
  String? box,
});

class DockInfoState extends State<DockInfo> {
  final _subs = <StreamSubscription<Object?>>[];
  LoudnessScan? _scan;

  @override
  void initState() {
    super.initState();
    _scan = widget.loudnessSeed?.call();
    final s = widget.player.stream;
    void rebuild(Object? _) {
      if (mounted) setState(() {});
    }

    _subs
      ..add(s.audioParams.listen(rebuild))
      ..add(s.audioOutParams.listen(rebuild))
      ..add(s.currentAo.listen(rebuild))
      ..add(s.audioDevice.listen(rebuild))
      ..add(s.audioBitrate.listen(rebuild))
      ..add(s.metadata.listen(rebuild))
      ..add(s.playlist.listen(rebuild))
      ..add(s.loudnessScan.listen((v) => setState(() => _scan = v)));
  }

  @override
  void dispose() {
    for (final sub in _subs) {
      sub.cancel();
    }
    super.dispose();
  }

  static String _grouped(int v) {
    final s = v.toString();
    final out = StringBuffer();
    for (var i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) out.write(' ');
      out.write(s[i]);
    }
    return out.toString().replaceAll(' ', ' ');
  }

  static String _hz(int? hz) =>
      hz == null || hz <= 0 ? Tokens.noValue : '${_grouped(hz)} Hz';

  static String _khz(int? hz) {
    if (hz == null || hz <= 0) return Tokens.noValue;
    final k = hz / 1000;
    return '${k == k.roundToDouble() ? k.round() : k} kHz';
  }

  static String _minus(double v, int digits) =>
      '${v < 0 ? '−' : ''}${v.abs().toStringAsFixed(digits)}';

  /// The depth a sample format pins down; an integer 32 holds 16 to 32
  /// bits of the source, so it says only its format.
  static String _depth(Format? f) => switch (f) {
    null || Format.auto => Tokens.noValue,
    Format.u8 || Format.u8Planar => '8 bit · ${f.mpvValue}',
    Format.s16 || Format.s16Planar => '16 bit · ${f.mpvValue}',
    Format.float32 || Format.float32Planar => '32 bit float · ${f.mpvValue}',
    Format.float64 || Format.float64Planar => '64 bit float · ${f.mpvValue}',
    _ => f.mpvValue,
  };

  static String _channels(AudioParams p) {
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

  static String _driver(String ao) => switch (ao.toLowerCase()) {
    'pipewire' => 'PipeWire',
    'pulse' => 'PulseAudio',
    'alsa' => 'ALSA',
    'jack' => 'JACK',
    'wasapi' => 'WASAPI',
    'coreaudio' => 'Core Audio',
    'audiotrack' => 'AudioTrack',
    'aaudio' => 'AAudio',
    'opensles' => 'OpenSL ES',
    final other => other,
  };

  /// The cards as they stand, for the panel and for Copy.
  List<InfoCard> cards() {
    final st = widget.player.state;
    final src = st.file.audioParams;
    final out = st.output.audioOutParams;
    final codec = src.codec ?? src.codecName;
    final tags = st.file.metadata;
    final kbps = st.file.audioBitrate;
    final scan = _scan;
    final rg = [
      for (final (k, name) in [
        ('replaygain_track_gain', 'track'),
        ('replaygain_album_gain', 'album'),
      ])
        if (tagOf(tags, k) case final v?)
          if (double.tryParse(
                RegExp(r'[-+]?\d+(\.\d+)?').firstMatch(v)?.group(0) ?? '',
              )
              case final g?)
            '$name ${_minus(g, 1)} dB',
    ];
    final peak = scan?.truePeak;
    final media = st.playback.playlist.current;
    final origin = media == null ? null : originOf(media);
    final delivery = media == null ? null : deliveryOf(media);
    final resampled =
        (out.sampleRate ?? 0) > 0 &&
        (src.sampleRate ?? 0) > 0 &&
        out.sampleRate != src.sampleRate;
    final device = st.output.audioDevice.description;
    return [
      (
        title: 'Source',
        note: isLossless(codec) ? ('lossless', Tokens.green) : null,
        rows: [
          (
            'Container',
            st.file.fileFormat.isEmpty ? Tokens.noValue : st.file.fileFormat,
          ),
          (
            'Codec',
            [
              if (src.codecName case final n? when n.isNotEmpty) n,
              if (src.codecName == null && codec != null) codec,
            ].join(' ').ifEmpty(Tokens.noValue),
          ),
          ('Sample rate', _hz(src.sampleRate)),
          ('Bit depth', _depth(src.format)),
          ('Channels', _channels(src)),
          (
            'Bitrate',
            kbps == null || kbps <= 0
                ? Tokens.noValue
                : '${_grouped((kbps / 1000).round())} kbps',
          ),
        ],
        box: null,
      ),
      (
        title: 'Loudness',
        note: null,
        rows: [
          (
            'Integrated',
            scan?.integrated == null
                ? Tokens.noValue
                : '${_minus(scan!.integrated!, 1)} LUFS',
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
                : '${_minus(20 * math.log(peak) / math.ln10, 1)} dBTP',
          ),
          ('ReplayGain', rg.isEmpty ? Tokens.noValue : rg.join(' · ')),
        ],
        box: null,
      ),
      (
        title: 'Output',
        note: resampled ? ('resampled', Tokens.amber) : null,
        rows: [
          (
            'Format',
            [
              if (out.format case final f? when f != Format.auto) f.mpvValue,
              if ((out.sampleRate ?? 0) > 0) _khz(out.sampleRate),
            ].join(' · ').ifEmpty(Tokens.noValue),
          ),
          (
            'Device',
            [
              if (st.output.currentAo.isNotEmpty) _driver(st.output.currentAo),
              if (device.isNotEmpty && device != st.output.currentAo) device,
            ].join(' · ').ifEmpty(Tokens.noValue),
          ),
          ('Device rate', _hz(out.sampleRate)),
        ],
        box: null,
      ),
      if (origin != null && origin != MediaOrigin.file)
        (
          title: 'Stream',
          note: (
            [
              origin.label,
              if (delivery != null) delivery.label.toLowerCase(),
            ].join(' · '),
            Tokens.fgFaint,
          ),
          rows: const [],
          box: st.file.streamPath.isNotEmpty ? st.file.streamPath : media!.uri,
        ),
    ];
  }

  /// The cards as text, for the clipboard.
  String asText() => [
    for (final c in cards())
      [
        c.title + (c.note == null ? '' : '  ${c.note!.$1}'),
        for (final (k, v) in c.rows) '  $k: $v',
        if (c.box case final b?) '  $b',
      ].join('\n'),
  ].join('\n\n');

  Future<void> copy() => Clipboard.setData(ClipboardData(text: asText()));

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
    children: [for (final c in cards()) _Card(c)],
  );
}

extension on String {
  String ifEmpty(String other) => isEmpty ? other : this;
}

class _Card extends StatelessWidget {
  const _Card(this.card);

  final InfoCard card;

  @override
  Widget build(BuildContext context) {
    final head = Tokens.label.copyWith(
      fontSize: 11.5,
      fontWeight: FontWeight.w600,
      color: Tokens.fgFaint,
    );
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(4, 4, 4, 6),
      decoration: ShapeDecoration(
        color: Tokens.surface,
        shape: Tokens.shape(Tokens.rMd),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
            child: Row(
              children: [
                Semantics(header: true, child: Text(card.title, style: head)),
                const Spacer(),
                if (card.note case (final text, final color)) ...[
                  // A coloured note says a state: a dot before it.
                  if (color != Tokens.fgFaint) ...[
                    Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                        color: color,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 6),
                  ],
                  Flexible(
                    child: Text(
                      text,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Tokens.numeric.copyWith(
                        fontSize: 11,
                        fontWeight: FontWeight.w500,
                        color: color,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          for (final (k, v) in card.rows)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: SizedBox(
                height: 30,
                child: Row(
                  children: [
                    SizedBox(
                      width: 104,
                      child: Text(
                        k,
                        style: Tokens.body.copyWith(
                          fontSize: 13,
                          color: Tokens.fgDim,
                        ),
                      ),
                    ),
                    Expanded(
                      child: Text(
                        v,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.end,
                        style: Tokens.numeric.copyWith(
                          fontSize: 12.5,
                          color: Tokens.fg,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          if (card.box case final b?)
            Container(
              margin: const EdgeInsets.fromLTRB(8, 2, 8, 6),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: ShapeDecoration(
                color: Tokens.inset,
                shape: Tokens.shape(10),
              ),
              child: SelectableText(
                b,
                style: Tokens.numeric.copyWith(
                  fontSize: 11.5,
                  height: 1.5,
                  color: Tokens.fgDim,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
