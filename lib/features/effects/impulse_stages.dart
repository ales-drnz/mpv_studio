import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' show IconData, Icons;
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../ui/widgets/meta_line.dart' show metaSeparator;
import 'bundled_models.dart';

// The two stages that play an impulse response, ConvolutionEffect and
// HeadphoneEffect: the responses the app bundles (made from formulas by
// tool/irs/generate_irs.py), a new stage of each, their JSON, and the
// files they need back after a restart, which empties the temp folder
// the bundled ones are copied to.

/// A response the app bundles, by the name the rack shows.
typedef BundledIr = ({String name, String asset});

/// The responses a convolution stage can start from.
const List<BundledIr> kBundledIrs = [
  (name: 'Room', asset: 'assets/irs/room.wav'),
  (name: 'Hall', asset: 'assets/irs/hall.wav'),
  (name: 'Guitar cabinet', asset: 'assets/irs/cabinet.wav'),
];

/// The speaker sets a headphone stage can place around the head.
const Map<String, List<HeadphoneSpeaker>> kSpeakerSets = {
  'Stereo': [HeadphoneSpeaker.frontLeft, HeadphoneSpeaker.frontRight],
  '5.1': [
    HeadphoneSpeaker.frontLeft,
    HeadphoneSpeaker.frontRight,
    HeadphoneSpeaker.frontCenter,
    HeadphoneSpeaker.lowFrequency,
    HeadphoneSpeaker.sideLeft,
    HeadphoneSpeaker.sideRight,
  ],
  '7.1': [
    HeadphoneSpeaker.frontLeft,
    HeadphoneSpeaker.frontRight,
    HeadphoneSpeaker.frontCenter,
    HeadphoneSpeaker.lowFrequency,
    HeadphoneSpeaker.backLeft,
    HeadphoneSpeaker.backRight,
    HeadphoneSpeaker.sideLeft,
    HeadphoneSpeaker.sideRight,
  ],
};

/// The bundled head's response for [s], a stereo pair (left ear, right
/// ear). The head has none behind the centre.
String? bundledHrirAsset(HeadphoneSpeaker s) => s == HeadphoneSpeaker.backCenter
    ? null
    : 'assets/irs/head_${s.ffmpegName}.wav';

/// Whether this build can play impulse responses: the web has no local
/// file for the chain to open.
bool get impulseStagesSupported => !kIsWeb;

/// The asset [path] is a copy of, when it is one of the bundled
/// responses the kit copied out: it names the copy after the asset's
/// path (`.../mpv_asset_<hash>_assets_irs_room.wav`).
String? bundledAssetOf(String path) {
  final base = path.split(RegExp(r'[/\\]')).last;
  if (!base.startsWith('mpv_asset_')) return null;
  for (final asset in _allBundled) {
    if (base.endsWith('_${asset.replaceAll('/', '_')}')) return asset;
  }
  return null;
}

final List<String> _allBundled = [
  for (final b in kBundledIrs) b.asset,
  for (final s in HeadphoneSpeaker.values) ?bundledHrirAsset(s),
];

/// The name the rack shows for [ir]: a bundled one's, else its file's.
String irName(ImpulseResponse ir) {
  final asset = bundledAssetOf(ir.path);
  for (final b in kBundledIrs) {
    if (b.asset == asset) return b.name;
  }
  if (asset != null) return 'Built-in head';
  return ir.path.split(RegExp(r'[/\\]')).last;
}

/// Reads the bundled response [asset] (copied out to a file mpv opens).
Future<ImpulseResponse> loadBundledIr(String asset) =>
    ImpulseResponse.load('asset://$asset');

/// The gain that keeps the loudest frequency of [ir] at 0 dB, within
/// what a convolution stage takes; 0 for a response with no analysis.
double levelFor(ImpulseResponse ir) => (ir.analysis?.suggestedPreampDb ?? 0)
    .clamp(ConvolutionEffect.minGainDb, ConvolutionEffect.maxGainDb);

/// A new convolution stage on [ir], at its level, dry and wet mixed half
/// and half.
ConvolutionEffect convolutionStageOn(ImpulseResponse ir) =>
    ConvolutionEffect(ir, gainDb: levelFor(ir), mix: 0.5);

/// A new convolution stage on the first bundled response, the room.
Future<ConvolutionEffect> newConvolutionStage() async =>
    convolutionStageOn(await loadBundledIr(kBundledIrs.first.asset));

/// The bundled head's responses for [speakers], in their order.
Future<List<ImpulseResponse>> bundledHrirs(List<HeadphoneSpeaker> speakers) =>
    Future.wait([
      for (final s in speakers) loadBundledIr(bundledHrirAsset(s)!),
    ]);

/// A new headphone stage: the two stereo speakers on the bundled head.
Future<HeadphoneEffect> newHeadphoneStage() async {
  final map = kSpeakerSets['Stereo']!;
  return HeadphoneEffect(map: map, hrirs: await bundledHrirs(map));
}

/// The speaker set [map] is, by its name in [kSpeakerSets], or `null`.
String? speakerSetOf(List<HeadphoneSpeaker> map) {
  for (final MapEntry(:key, :value) in kSpeakerSets.entries) {
    if (listEquals(value, map)) return key;
  }
  return null;
}

/// The one line a headphone stage shows: its speakers and its head.
String headphoneSummary(HeadphoneEffect e) {
  final set = speakerSetOf(e.map) ?? '${e.map.length} speakers';
  final head = usesBundledHead(e) ? 'built-in head' : irName(e.hrirs.first);
  return '$set$metaSeparator$head';
}

/// Whether [e] plays the bundled head.
bool usesBundledHead(HeadphoneEffect e) =>
    e.format == HeadphoneHrirFormat.stereo &&
    e.hrirs.every((h) => bundledAssetOf(h.path) != null);

// ---- JSON -------------------------------------------------------------

Map<String, Object?> encodeIr(ImpulseResponse ir) => {
  'path': ir.path,
  'format': ir.format.name,
  'sampleRate': ir.sampleRate,
  'channels': ir.channels,
  'frames': ir.frames,
  if (ir.channelMask != null) 'channelMask': ir.channelMask,
};

/// The response in [json], or `null` when it is not one. Its analysis is
/// not kept: a stored stage plays without it.
ImpulseResponse? decodeIr(Object? json) {
  if (json is! Map) return null;
  final path = json['path'];
  final format = ImpulseResponseFormat.values
      .where((f) => f.name == json['format'])
      .firstOrNull;
  final rate = json['sampleRate'];
  final channels = json['channels'];
  final frames = json['frames'];
  final mask = json['channelMask'];
  if (path is! String ||
      format == null ||
      rate is! int ||
      channels is! int ||
      frames is! int) {
    return null;
  }
  return ImpulseResponse(
    path: path,
    format: format,
    sampleRate: rate,
    channels: channels,
    frames: frames,
    channelMask: mask is int ? mask : null,
  );
}

/// [e] as JSON, or `null` when it is not an impulse stage.
Map<String, Object?>? encodeImpulseStage(AudioEffect e) => switch (e) {
  ConvolutionEffect c => {
    'stage': 'convolution',
    'enabled': c.enabled,
    'ir': encodeIr(c.ir),
    'gainDb': c.gainDb,
    'mix': c.mix,
  },
  HeadphoneEffect h => {
    'stage': 'headphone',
    'enabled': h.enabled,
    'map': [for (final s in h.map) s.ffmpegName],
    'hrirs': [for (final r in h.hrirs) encodeIr(r)],
    'format': h.format.name,
    'gainDb': h.gainDb,
    'lfeGainDb': h.lfeGainDb,
    'processing': h.processing.name,
  },
  _ => null,
};

/// The impulse stage in [m], or `null` when [m] holds none or one it
/// cannot read.
AudioEffect? decodeImpulseStage(Map<String, Object?> m) {
  final enabled = m['enabled'] is bool ? m['enabled'] as bool : true;
  double number(String key, double def) {
    final v = m[key];
    return v is num && v.isFinite ? v.toDouble() : def;
  }

  switch (m['stage']) {
    case 'convolution':
      final ir = decodeIr(m['ir']);
      if (ir == null) return null;
      return ConvolutionEffect(
        ir,
        gainDb: number('gainDb', 0),
        mix: number('mix', 1),
        enabled: enabled,
      );
    case 'headphone':
      final names = m['map'];
      final list = m['hrirs'];
      if (names is! List || list is! List) return null;
      final map = <HeadphoneSpeaker>[];
      for (final n in names) {
        final s = HeadphoneSpeaker.values
            .where((s) => s.ffmpegName == n)
            .firstOrNull;
        if (s == null) return null;
        map.add(s);
      }
      final hrirs = <ImpulseResponse>[];
      for (final j in list) {
        final r = decodeIr(j);
        if (r == null) return null;
        hrirs.add(r);
      }
      return HeadphoneEffect(
        map: map,
        hrirs: hrirs,
        format:
            HeadphoneHrirFormat.values
                .where((f) => f.name == m['format'])
                .firstOrNull ??
            HeadphoneHrirFormat.stereo,
        gainDb: number('gainDb', 0),
        lfeGainDb: number('lfeGainDb', 0),
        processing:
            HeadphoneProcessing.values
                .where((p) => p.name == m['processing'])
                .firstOrNull ??
            HeadphoneProcessing.frequency,
        enabled: enabled,
      );
  }
  return null;
}

// ---- After a restart ----------------------------------------------------

/// The responses of [e], none for a stage that plays no file.
List<ImpulseResponse> responsesOf(AudioEffect e) => switch (e) {
  ConvolutionEffect c => [c.ir],
  HeadphoneEffect h => h.hrirs,
  _ => const [],
};

/// Whether a response of [chain], or a noise model the app bundles, is
/// missing its file, so the chain needs
/// [restoreImpulseFiles] before it plays.
bool impulseFilesMissing(
  List<AudioEffect> chain, {
  bool Function(String path)? exists,
}) {
  if (!impulseStagesSupported && exists == null) return false;
  final there = exists ?? (String p) => File(p).existsSync();
  return chain.any(
    (e) =>
        responsesOf(e).any((r) => !there(r.path)) ||
        e is ArnndnEffect && modelAssetOf(e.model) != null && !there(e.model),
  );
}

/// [chain] with the files of its impulse stages back: a bundled response
/// whose copy the system cleared is copied out again, and a stage whose
/// own file is gone is switched off, so the chain still plays. [onGone]
/// hears each file that is gone for good.
Future<List<AudioEffect>> restoreImpulseFiles(
  List<AudioEffect> chain, {
  void Function(String path)? onGone,
  bool Function(String path)? exists,
}) async {
  final there = exists ?? (String p) => File(p).existsSync();
  Future<ImpulseResponse?> back(ImpulseResponse ir) async {
    if (there(ir.path)) return ir;
    final asset = bundledAssetOf(ir.path);
    if (asset == null) return null;
    try {
      return await loadBundledIr(asset);
    } on Object {
      return null;
    }
  }

  final out = <AudioEffect>[];
  for (final e in chain) {
    switch (e) {
      case ConvolutionEffect c:
        final ir = await back(c.ir);
        if (ir == null) onGone?.call(c.ir.path);
        out.add(ir == null ? c.copyWith(enabled: false) : c.copyWith(ir: ir));
      case HeadphoneEffect h:
        final hrirs = <ImpulseResponse>[];
        String? gone;
        for (final r in h.hrirs) {
          final b = await back(r);
          if (b == null) gone ??= r.path;
          hrirs.add(b ?? r);
        }
        if (gone != null) onGone?.call(gone);
        out.add(
          gone == null ? h.copyWith(hrirs: hrirs) : h.copyWith(enabled: false),
        );
      case ArnndnEffect(:final model):
        final asset = modelAssetOf(model);
        if (asset != null && !there(model)) {
          try {
            out.add(e.copyWith(model: await materializeModel(asset)));
          } on Object {
            onGone?.call(model);
            out.add(e.copyWith(enabled: false));
          }
        } else {
          out.add(e);
        }
      default:
        out.add(e);
    }
  }
  return out;
}

// ---- Adding one ---------------------------------------------------------

/// One of the impulse stages "Add stage" offers.
typedef ImpulseKind = ({
  String kind,
  String title,
  String subtitle,
  IconData icon,
});

/// The impulse stages "Add stage" offers, none on the web.
List<ImpulseKind> get kImpulseKinds => impulseStagesSupported
    ? const [
        (
          kind: 'convolution',
          title: 'Convolution',
          subtitle: 'A room, a hall or a cabinet, from its impulse response',
          icon: Icons.waves_rounded,
        ),
        (
          kind: 'headphone',
          title: 'Headphones',
          subtitle: 'Speakers placed around your head, on headphones',
          icon: Icons.headphones_rounded,
        ),
      ]
    : const [];

/// A new stage of [kind], or `null` when its bundled response could not
/// be read ([onError] says why).
Future<AudioEffect?> newImpulseStage(
  String kind,
  void Function(String message) onError,
) async {
  try {
    return kind == 'headphone'
        ? await newHeadphoneStage()
        : await newConvolutionStage();
  } on Object catch (e) {
    onError('The bundled response could not be prepared: $e');
    return null;
  }
}
