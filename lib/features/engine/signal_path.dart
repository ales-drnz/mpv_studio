import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../ui/glyphs.dart';
import '../../ui/tokens.dart';
import '../../ui/widgets/meta_line.dart';
import '../../util/delivery.dart';
import '../../util/media_labels.dart';
import '../effects/board/fx_parts.dart';
import '../effects/board/stage_text.dart';
import '../effects/rack_catalog.dart';
import 'engine_format.dart';

/// Where a link of the Engine board leads.
enum EngineLink { library, effects, console }

/// How a step leaves the sound.
enum Quality {
  exact,
  altered,
  lossy;

  Color get color => switch (this) {
    exact => Tokens.green,
    altered => Tokens.amber,
    lossy => Tokens.red,
  };
}

/// One step of the signal path.
@immutable
class PathNode {
  const PathNode({
    required this.name,
    required this.glyph,
    required this.main,
    required this.lines,
    required this.quality,
    required this.grade,
    this.setting,
    this.link,
  });

  final String name;
  final Glyph glyph;
  final String main;
  final List<String> lines;

  /// What the step does to the sound, in words ("Lossless").
  final String quality;
  final Quality grade;

  /// The setting it opens, by id; or the page it leads to.
  final String? setting;
  final EngineLink? link;
}

/// The path the sound takes, in mpv's order: the source, the decoder, the
/// user's filters (at the decoder's rate), the volume, the conversion to
/// the output's rate and format, the output.
class SignalPath {
  const SignalPath(
    this.nodes,
    this.causes, {
    required this.lossy,
    this.exclusive = false,
  });

  final List<PathNode> nodes;

  /// What alters the sound on its way: DSP, speed, gain, resampling...
  final List<String> causes;
  final bool lossy;

  /// Whether the output is the player's alone. Shared, the system's mixer
  /// comes after it and may alter what the player leaves as it was.
  final bool exclusive;

  bool get perfect => causes.isEmpty && !lossy;

  String get verdict => perfect
      ? (exclusive ? 'Bit-perfect' : 'Unaltered by the player')
      : lossy && causes.isEmpty
      ? 'Lossy source'
      : 'Not bit-perfect: ${causes.join(', ')}';

  /// The bits of precision a sample format carries; null when unknown.
  static int? _bits(Format? f) => switch (f) {
    Format.u8 || Format.u8Planar => 8,
    Format.s16 || Format.s16Planar => 16,
    Format.float32 || Format.float32Planar => 24,
    Format.s32 || Format.s32Planar => 32,
    Format.float64 || Format.float64Planar => 53,
    _ => null,
  };

  static bool _isFloat(Format? f) => switch (f) {
    Format.float32 ||
    Format.float32Planar ||
    Format.float64 ||
    Format.float64Planar => true,
    _ => false,
  };

  /// Whether going [from] a format [to] another drops precision. A 32-bit
  /// integer holds 24-bit sources too, which a 32-bit float keeps whole:
  /// that step is not called a loss.
  static bool _narrows(Format? from, Format? to) {
    final a = _bits(from), b = _bits(to);
    if (a == null || b == null || b >= a) return false;
    return !(a == 32 && b == 24 && _isFloat(to));
  }

  /// The path of [s]. [chain] is the user's chain when the engine plays
  /// a muted copy of it, [bypassed] then: its stages count, none plays.
  factory SignalPath.of(
    PlayerState s, {
    List<AudioEffect>? chain,
    bool bypassed = false,
  }) {
    final src = s.file.audioParams;
    final out = s.output.audioOutParams;
    final codec = src.codecName ?? src.codec;
    final lossless = isLossless(codec);
    final playlist = s.playback.playlist;
    final media = playlist.index >= 0 && playlist.index < playlist.items.length
        ? playlist.items[playlist.index]
        : null;
    final origin = media == null ? null : originOf(media);
    final delivery = media == null ? null : deliveryOf(media);
    final bitrate = s.file.audioBitrate;
    final size = s.file.fileSize;
    final effects = chain ?? s.settings.audioEffects;
    final shown = effects.where((e) => !isMeterStage(e)).toList();
    final on = bypassed ? 0 : shown.where((e) => e.enabled).length;
    final (peakHz, peakDb) = chainPeak(
      chainResponse(
        bypassed ? const [] : shown,
        fs: (src.sampleRate ?? 0) > 0 ? src.sampleRate!.toDouble() : kCurveRate,
      ),
    );
    final volume = s.settings.volume;
    final volumeDb = volume <= 0
        ? -120.0
        : 60 * math.log(volume / 100) / math.ln10; // mpv's volume is cubic.
    final rg = s.settings.replayGain.mode;
    final gainDb = s.settings.volumeGain;
    final gain =
        (volumeDb.abs() > 0.05) || rg != ReplayGain.no || gainDb.abs() > 0.05;
    final resampled =
        (src.sampleRate ?? 0) > 0 &&
        (out.sampleRate ?? 0) > 0 &&
        src.sampleRate != out.sampleRate;
    final inCh = src.channelCount ?? 0, outCh = out.channelCount ?? 0;
    final remixed = inCh > 0 && outCh > 0 && inCh != outCh;
    final narrowed = _narrows(src.format, out.format);
    final speed = s.settings.rate, pitch = s.settings.pitch;
    final paced = (speed - 1).abs() > 1e-6, pitched = (pitch - 1).abs() > 1e-6;
    final mute = s.settings.mute;
    final device = s.output.audioDevice;
    final ao = s.output.currentAo;
    final outState = s.output.audioOutputState;
    // What the player has, which is not always what the setting asks for.
    final exclusive = s.output.exclusive == ExclusiveOutput.active;
    String mb(int bytes) => '${(bytes / 1e6).toStringAsFixed(1)} MB';
    final nodes = [
      PathNode(
        name: 'Source',
        glyph: origin == MediaOrigin.file ? Glyphs.folder : Glyphs.cloud,
        main: codec == null
            ? Tokens.noValue
            : '${codec.toUpperCase()} ${EngineFormat.kilohertz(src.sampleRate)}k',
        lines: [
          [
            ?origin?.label,
            if (delivery != null && origin != MediaOrigin.file)
              delivery.label.toLowerCase(),
          ].join(metaSeparator),
          [
            if (bitrate != null && bitrate > 0)
              '${(bitrate / 1e6).toStringAsFixed(1)} Mb/s',
            if (size > 0) mb(size),
          ].join(metaSeparator),
        ],
        quality: codec == null
            ? 'Nothing playing'
            : lossless
            ? 'Lossless'
            : 'Lossy',
        grade: lossless || codec == null ? Quality.exact : Quality.lossy,
        link: EngineLink.library,
      ),
      PathNode(
        name: 'Decoder',
        glyph: Glyphs.chip,
        main:
            '${EngineFormat.sampleFormat(src.format)}$metaSeparator${EngineFormat.kilohertz(src.sampleRate)} kHz',
        lines: [
          codec ?? Tokens.noValue,
          [
            if (src.channelCount != null) '${src.channelCount} ch',
            ?src.hrChannels,
          ].join(metaSeparator),
        ],
        quality: lossless ? 'Bit-exact' : 'Decoded',
        grade: lossless || codec == null ? Quality.exact : Quality.altered,
        setting: 'audioTrack',
      ),
      PathNode(
        name: 'Filter chain',
        glyph: Glyphs.effects,
        main:
            '${EngineFormat.sampleFormat(src.format)}$metaSeparator${EngineFormat.kilohertz(src.sampleRate)} kHz',
        lines: [
          '${shown.length} ${shown.length == 1 ? 'stage' : 'stages'}$metaSeparator'
              '${bypassed ? 'bypassed' : '$on on'}',
          peakDb.abs() < 0.05
              ? 'flat response'
              : 'net ${signed(peakDb, 1)} dB @ ${hz(peakHz)}',
        ],
        quality: paced || pitched
            ? 'Altered$metaSeparator${paced ? 'speed' : 'pitch'}'
            : on > 0
            ? 'Altered${metaSeparator}DSP'
            : bypassed
            ? 'Bypassed'
            : 'Untouched',
        grade: on > 0 || paced || pitched ? Quality.altered : Quality.exact,
        link: EngineLink.effects,
      ),
      PathNode(
        name: 'Volume',
        glyph: Glyphs.volume,
        main: '${signed(volumeDb.clamp(-99.0, 99.0), 1)} dB',
        lines: [
          gainDb.abs() > 0.05
              ? 'softvol${metaSeparator}gain ${signed(gainDb, 1)} dB'
              : 'softvol',
          rg == ReplayGain.no ? 'ReplayGain off' : 'ReplayGain ${rg.name}',
        ],
        quality: mute
            ? 'Muted'
            : gain
            ? 'Altered${metaSeparator}gain'
            : 'Unity',
        grade: gain || mute ? Quality.altered : Quality.exact,
        setting: 'replayGainMode',
      ),
      PathNode(
        name: 'Conversion',
        glyph: Glyphs.wave,
        main: resampled
            ? '${EngineFormat.kilohertz(src.sampleRate)} → ${EngineFormat.kilohertz(out.sampleRate)} kHz'
            : '${EngineFormat.kilohertz(out.sampleRate)} kHz',
        lines: [
          resampled ? 'swresample' : 'no conversion of rate',
          [
            '${EngineFormat.sampleFormat(src.format)} → ${EngineFormat.sampleFormat(out.format)}',
            if (remixed) '$inCh → $outCh ch',
          ].join(metaSeparator),
        ],
        quality: resampled
            ? 'Resampled'
            : remixed
            ? 'Channels mixed'
            : narrowed
            ? 'Fewer bits'
            : 'Exact',
        grade: resampled || remixed || narrowed
            ? Quality.altered
            : Quality.exact,
        setting: 'sampleRate',
      ),
      PathNode(
        name: 'Output',
        glyph: Glyphs.speaker,
        main:
            '${EngineFormat.sampleFormat(out.format)}$metaSeparator${EngineFormat.kilohertz(out.sampleRate)} kHz',
        lines: [
          [
            if (ao.isNotEmpty) driverLabel(ao),
            if (device.description.isNotEmpty) device.description,
          ].join(metaSeparator),
          switch (s.output.exclusive) {
            ExclusiveOutput.active => 'exclusive',
            ExclusiveOutput.off => 'shared',
            ExclusiveOutput.inUse => 'shared${metaSeparator}device in use',
            ExclusiveOutput.lost => 'shared${metaSeparator}device released',
            ExclusiveOutput.refused || ExclusiveOutput.unsupported =>
              'shared${metaSeparator}no exclusive mode',
          },
        ],
        quality: switch (outState) {
          AudioOutputState.active =>
            exclusive ? 'Active' : 'Active, system mixer',
          AudioOutputState.initializing => 'Opening',
          AudioOutputState.failed => 'Failed',
          AudioOutputState.closed => 'Closed',
        },
        grade: switch (outState) {
          AudioOutputState.failed => Quality.lossy,
          AudioOutputState.active => Quality.exact,
          _ => Quality.altered,
        },
        setting: 'device',
      ),
    ];
    return SignalPath(
      nodes,
      [
        if (on > 0) 'DSP',
        if (paced) 'speed',
        if (pitched) 'pitch',
        if (mute) 'mute',
        if (gain) 'gain',
        if (resampled) 'resampling',
        if (remixed) 'channel mix',
        if (narrowed) 'fewer bits',
      ],
      lossy: codec != null && !lossless,
      exclusive: exclusive,
    );
  }
}
