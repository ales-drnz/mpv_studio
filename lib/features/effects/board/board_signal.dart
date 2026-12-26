import 'package:flutter/foundation.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../ui/widgets/meta_line.dart';
import '../../../util/media_labels.dart' show driverLabel;

/// What comes into the chain and where it goes: "FLAC 96k/24" with
/// "2 ch" and "float" set apart, and "→ volume → PipeWire 48k".
@immutable
class RackPorts {
  const RackPorts({
    this.input,
    this.inputDetail,
    this.output,
    this.outputRate,
    this.rate,
  });

  final String? input, inputDetail, output;

  /// The output's rate alone, "48k".
  final String? outputRate;

  /// The rate the filters run at, in Hz.
  final int? rate;

  @override
  bool operator ==(Object other) =>
      other is RackPorts &&
      other.input == input &&
      other.inputDetail == inputDetail &&
      other.output == output &&
      other.outputRate == outputRate &&
      other.rate == rate;

  @override
  int get hashCode => Object.hash(input, inputDetail, output, outputRate, rate);
}

/// What the board shows of the signal around the chain: the ports, the
/// file's loudness scan and the normalization target, with what the
/// bridge's gear does.
@immutable
class BoardSignal {
  const BoardSignal({
    this.ports = const RackPorts(),
    this.scan,
    this.target = -16,
    this.tracks,
    this.onLoudnessSettings,
  });

  final RackPorts ports;
  final LoudnessScan? scan;
  final double target;

  /// Tells when another track starts: the held peaks start over.
  final Stream<void>? tracks;
  final VoidCallback? onLoudnessSettings;
}

/// The rack's ports for [s]: the source as the Input chip writes it
/// ("FLAC 44.1k/16", "2 ch" and "float"), the output after the volume
/// ("→ volume → PipeWire 48k") and the rate the filters run at.
RackPorts rackPortsOf(PlayerState s) {
  String k(int hz) {
    final v = hz / 1000;
    return v == v.roundToDouble() ? '${v.round()}' : v.toStringAsFixed(1);
  }

  final playing = s.playback.playlist.current != null;
  final src = s.file.audioParams;
  final codec = src.codecName ?? src.codec;
  final rate = src.sampleRate ?? 0;
  final bits = switch (src.format) {
    Format.u8 || Format.u8Planar => 8,
    Format.s16 || Format.s16Planar => 16,
    Format.s32 || Format.s32Planar => 32,
    _ => null,
  };
  final float = switch (src.format) {
    Format.float32 ||
    Format.float32Planar ||
    Format.float64 ||
    Format.float64Planar => true,
    _ => false,
  };
  final detail = [
    if (src.channelCount case final n? when n > 0) '$n ch',
    if (float) 'float',
  ].join(metaSeparator);
  final ao = s.output.currentAo;
  final outRate = s.output.audioOutParams.sampleRate ?? 0;
  return RackPorts(
    input: !playing || codec == null || codec.isEmpty
        ? null
        : [
            codec.toUpperCase(),
            if (rate > 0) '${k(rate)}k${bits == null ? '' : '/$bits'}',
          ].join(' '),
    inputDetail: !playing || detail.isEmpty ? null : detail,
    output: ao.isEmpty
        ? null
        : [
            '→ volume → ${driverLabel(ao)}',
            if (outRate > 0) '${k(outRate)}k',
          ].join(' '),
    outputRate: ao.isEmpty || outRate <= 0 ? null : '${k(outRate)}k',
    rate: playing && rate > 0 ? rate : null,
  );
}
