import 'dart:math' as math;

import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../audio/filter_response.dart';
import 'rack_catalog.dart';

export 'stage_detector.dart';
export 'stage_nodes.dart';
export 'stage_transfer.dart';

// What each stage of the chain does, as the Effects page draws it. Here
// the level at each frequency of the linear filters; their nodes, the
// transfer curve of those that work on the level and the detector that
// follows it are exported with it. The maths is lib/audio's, held against
// FFmpeg itself by its tests.

/// The sample rate a curve is drawn at while nothing plays.
const double kCurveRate = 48000;

double _lin(double db) => math.pow(10, db / 20).toDouble();

/// What [e] does to each frequency at sample rate [fs], as a complex
/// response, switched on or not; null for a filter that has none (it
/// follows the level, or the time), or that passes the sound through as
/// it is set.
Response? stageComplex(AudioEffect e, {double fs = kCurveRate}) {
  Response? biquad(
    BiquadKind kind, {
    required double frequency,
    double gain = 0,
    required double width,
    required String type,
    int poles = 2,
    required double mix,
    required bool normalize,
    bool csg = false,
    required int blocksize,
    required String transform,
  }) => biquadResponse(
    kind,
    fs: fs,
    frequency: frequency,
    gain: gain,
    width: width,
    widthType: type,
    poles: poles,
    mix: mix,
    normalize: normalize,
    csg: csg,
    zeroPhase: blocksize > 0,
    zdf: transform == 'zdf',
  );
  switch (e) {
    case BassEffect f:
      return biquad(
        BiquadKind.bass,
        frequency: f.frequency,
        gain: f.gain,
        width: f.width,
        type: f.widthType.mpvValue,
        poles: f.poles,
        mix: f.mix,
        normalize: f.normalize,
        blocksize: f.blocksize,
        transform: f.transform.mpvValue,
      );
    case TrebleEffect f:
      return biquad(
        BiquadKind.treble,
        frequency: f.frequency,
        gain: f.gain,
        width: f.width,
        type: f.widthType.mpvValue,
        poles: f.poles,
        mix: f.mix,
        normalize: f.normalize,
        blocksize: f.blocksize,
        transform: f.transform.mpvValue,
      );
    case LowshelfEffect f:
      return biquad(
        BiquadKind.lowshelf,
        frequency: f.frequency,
        gain: f.gain,
        width: f.width,
        type: f.widthType.mpvValue,
        poles: f.poles,
        mix: f.mix,
        normalize: f.normalize,
        blocksize: f.blocksize,
        transform: f.transform.mpvValue,
      );
    case HighshelfEffect f:
      return biquad(
        BiquadKind.highshelf,
        frequency: f.frequency,
        gain: f.gain,
        width: f.width,
        type: f.widthType.mpvValue,
        poles: f.poles,
        mix: f.mix,
        normalize: f.normalize,
        blocksize: f.blocksize,
        transform: f.transform.mpvValue,
      );
    case TiltshelfEffect f:
      return biquad(
        BiquadKind.tiltshelf,
        frequency: f.frequency,
        gain: f.gain,
        width: f.width,
        type: f.widthType.mpvValue,
        poles: f.poles,
        mix: f.mix,
        normalize: f.normalize,
        blocksize: f.blocksize,
        transform: f.transform.mpvValue,
      );
    case EqualizerEffect f:
      return biquad(
        BiquadKind.equalizer,
        frequency: f.frequency,
        gain: f.gain,
        width: f.width,
        type: f.widthType.mpvValue,
        mix: f.mix,
        normalize: f.normalize,
        blocksize: f.blocksize,
        transform: f.transform.mpvValue,
      );
    case LowpassEffect f:
      return biquad(
        BiquadKind.lowpass,
        frequency: f.frequency,
        width: f.width,
        type: f.widthType.mpvValue,
        poles: f.poles,
        mix: f.mix,
        normalize: f.normalize,
        blocksize: f.blocksize,
        transform: f.transform.mpvValue,
      );
    case HighpassEffect f:
      return biquad(
        BiquadKind.highpass,
        frequency: f.frequency,
        width: f.width,
        type: f.widthType.mpvValue,
        poles: f.poles,
        mix: f.mix,
        normalize: f.normalize,
        blocksize: f.blocksize,
        transform: f.transform.mpvValue,
      );
    case BandpassEffect f:
      return biquad(
        BiquadKind.bandpass,
        frequency: f.frequency,
        width: f.width,
        type: f.widthType.mpvValue,
        csg: f.csg,
        mix: f.mix,
        normalize: f.normalize,
        blocksize: f.blocksize,
        transform: f.transform.mpvValue,
      );
    case BandrejectEffect f:
      return biquad(
        BiquadKind.bandreject,
        frequency: f.frequency,
        width: f.width,
        type: f.widthType.mpvValue,
        mix: f.mix,
        normalize: f.normalize,
        blocksize: f.blocksize,
        transform: f.transform.mpvValue,
      );
    case BiquadEffect f:
      return rawBiquadResponse(
        fs: fs,
        b: [f.b0, f.b1, f.b2],
        a: [f.a0, f.a1, f.a2],
        mix: f.mix,
        normalize: f.normalize,
      );
    case AsubcutEffect f:
      return cutResponse(
        high: true,
        fs: fs,
        cutoff: f.cutoff,
        order: f.order,
        level: f.level,
      );
    case AsupercutEffect f:
      return cutResponse(
        high: false,
        fs: fs,
        cutoff: f.cutoff,
        order: f.order,
        level: f.level,
      );
    case AsuperpassEffect f:
      return superBandResponse(
        stop: false,
        fs: fs,
        center: f.centerf,
        q: f.qfactor,
        order: f.order,
        level: f.level,
      );
    case AsuperstopEffect f:
      return superBandResponse(
        stop: true,
        fs: fs,
        center: f.centerf,
        q: f.qfactor,
        order: f.order,
        level: f.level,
      );
    case AtiltEffect f:
      return tiltResponse(
        fs: fs,
        freq: f.freq,
        slope: f.slope,
        width: f.width,
        order: f.order,
        level: f.level,
      );
    case AemphasisEffect f:
      return emphasisResponse(
        type: f.type.mpvValue,
        production: f.mode == AemphasisMode.production,
        fs: fs,
        level: f.levelIn * f.levelOut,
      );
    case AsubboostEffect f:
      return subboostResponse(
        fs: fs,
        cutoff: f.cutoff,
        slope: f.slope,
        boost: f.boost,
        dry: f.dry,
        wet: f.wet,
        feedback: f.feedback,
        decay: f.decay,
        delayMs: f.delay,
      );
    case CrystalizerEffect f:
      return crystalizerResponse(fs: fs, i: f.i);
    case CrossfeedEffect f:
      return _crossfeed(f, fs).direct;
    case SuperequalizerEffect f:
      return superequalizerResponse(
        fs: fs,
        gains: [for (var k = 1; k <= 18; k++) f.params['${k}b'] ?? 1],
      );
    case AnequalizerEffect f:
      final bands = [
        for (final b in f.bands)
          aneqBandDb(
            fs: fs,
            frequency: b.frequency,
            width: b.bandwidth,
            gain: b.gain,
            shape: AneqShape.values[b.type.wireValue],
          ),
      ];
      if (bands.isEmpty) return null;
      return (hz) => (_lin(bands.fold<double>(0, (sum, b) => sum + b(hz))), 0);
    case FirequalizerEffect f
        when f.gain == 'gain_interpolate(f)' &&
            f.scale == FirequalizerScale.linlog:
      final entries = [
        for (final g in f.gainEntries) (g.frequencyHz, g.gainDb),
      ];
      if (entries.isEmpty) return null;
      return (hz) => (_lin(firEntriesDb(entries, hz)), 0);
    default:
      return null;
  }
}

({Response direct, Response cross}) _crossfeed(CrossfeedEffect f, double fs) =>
    crossfeedResponse(
      fs: fs,
      strength: f.strength,
      range: f.range,
      slope: f.slope,
      levelIn: f.levelIn,
      levelOut: f.levelOut,
      zeroPhase: f.blockSize > 0,
    );

/// The level [e] gives each frequency, in dB; null where [stageComplex]
/// is.
double Function(double hz)? stageResponse(
  AudioEffect e, {
  double fs = kCurveRate,
}) {
  final r = stageComplex(e, fs: fs);
  return r == null ? null : (hz) => cxDb(r(hz));
}

/// A second curve [e] has, and the names of the two.
({double Function(double hz) db, String first, String second})? stageSecond(
  AudioEffect e, {
  double fs = kCurveRate,
}) {
  switch (e) {
    case CrossfeedEffect f:
      final r = _crossfeed(f, fs);
      return (
        db: (hz) => cxDb(r.cross(hz)),
        first: 'same side',
        second: 'other side',
      );
    default:
      return null;
  }
}

/// Between which two curves [e] moves with the level: at rest, and at the
/// most it does.
(double Function(double hz), double Function(double hz))? stageSpan(
  AudioEffect e, {
  double fs = kCurveRate,
}) {
  if (e is! AdynamicequalizerEffect) return null;
  if (e.mode == AdynamicequalizerMode.listen) return null;
  final boost =
      e.mode == AdynamicequalizerMode.boostabove ||
      e.mode == AdynamicequalizerMode.boostbelow;
  final most = dynamicEqResponse(
    shape: e.tftype.mpvValue,
    fs: fs,
    frequency: e.tfrequency,
    q: e.tqfactor,
    amount: boost ? e.range : -e.range,
  );
  if (most == null) return null;
  return ((_) => 0.0, (hz) => cxDb(most(hz)));
}

/// Whether [e] acts on every channel alike, as far as its settings say.
bool _everyChannel(AudioEffect e) {
  final channels = switch (e) {
    BassEffect f => f.channels,
    TrebleEffect f => f.channels,
    LowshelfEffect f => f.channels,
    HighshelfEffect f => f.channels,
    TiltshelfEffect f => f.channels,
    EqualizerEffect f => f.channels,
    LowpassEffect f => f.channels,
    HighpassEffect f => f.channels,
    BandpassEffect f => f.channels,
    BandrejectEffect f => f.channels,
    BiquadEffect f => f.channels,
    AsubboostEffect f => f.channels,
    _ => 'all',
  };
  if (channels != 'all' && channels.isNotEmpty) return false;
  return e is! AnequalizerEffect || bandsAlike(e.params);
}

/// Whether anequalizer's [params] have the same bands on every channel
/// they name, as the band editor writes them.
bool bandsAlike(String params) {
  final byChannel = <String, List<String>>{};
  for (final part in params.split('|')) {
    final s = part.trim();
    if (s.isEmpty) continue;
    final gap = s.indexOf(' ');
    if (gap < 0) return false;
    (byChannel[s.substring(0, gap)] ??= []).add(s.substring(gap + 1).trim());
  }
  if (byChannel.length == 1) return false;
  final first = byChannel.values.firstOrNull;
  return byChannel.values.every(
    (l) =>
        l.length == first!.length &&
        [for (final (i, b) in l.indexed) b == first[i]].every((same) => same),
  );
}

/// The whole chain's response in dB: every stage that plays and has one.
/// [chainUnplotted] names the others.
double Function(double hz) chainResponse(
  Iterable<AudioEffect> stages, {
  double fs = kCurveRate,
}) {
  final parts = [
    for (final e in stages)
      if (e.enabled) ?stageResponse(e, fs: fs),
  ];
  return (hz) => parts.fold(0, (sum, r) => sum + r(hz));
}

/// The stages that play and that the chain's one curve cannot tell:
/// those that follow the level or the time, or act on some channels.
List<AudioEffect> chainUnplotted(
  Iterable<AudioEffect> stages, {
  double fs = kCurveRate,
}) => [
  for (final e in stages)
    if (e.enabled &&
        !isMeterStage(e) &&
        !_transparent(e) &&
        (stageResponse(e, fs: fs) == null ||
            e is CrossfeedEffect ||
            !_everyChannel(e)))
      e,
];

/// Whether [e] has a response in general but leaves the sound alone as it
/// is set: no bands yet, a cut above what the rate holds.
bool _transparent(AudioEffect e) => switch (e) {
  AnequalizerEffect f => f.bands.isEmpty,
  FirequalizerEffect f =>
    f.gain == 'gain_interpolate(f)' && f.gainEntries.isEmpty,
  AsupercutEffect() ||
  AsubcutEffect() ||
  AsuperpassEffect() ||
  AsuperstopEffect() => stageComplex(e) == null,
  _ => false,
};
