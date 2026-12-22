import 'dart:math' as math;

import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../audio/dynamics.dart';
import '../../audio/filter_response.dart';
import '../../audio/pcm_analysis.dart' show amplitudeToDb;
import 'rack_catalog.dart';

// What each stage of the chain does, as the Effects page draws it: the
// level at each frequency of the linear filters with their nodes, and
// the transfer curve of those that work on the level with their handles.
// The maths is lib/audio's, held against FFmpeg itself by its tests.

/// The sample rate a curve is drawn at while nothing plays.
const double kCurveRate = 48000;

double _lin(double db) => math.pow(10, db / 20).toDouble();

double _tenth(double v) => (v * 10).round() / 10;

double _hzStep(double hz) => hz.roundToDouble();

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

/// A node of a stage's response: where it sits, and the stage it makes
/// when dragged there.
class StageNode {
  const StageNode({
    required this.hz,
    this.db,
    required this.move,
    this.widen,
    this.name,
  });

  final double hz;

  /// Its gain; null for a node that only moves across, on the curve.
  final double? db;
  final AudioEffect Function(double hz, double db) move;

  /// A turn of the wheel over it: up is positive.
  final AudioEffect Function(int turn)? widen;

  /// Its number, where a stage has several.
  final String? name;
}

/// The width [w] a turn of the wheel makes, in its unit [type]: a tenth
/// more or less.
double _wider(double w, int turn, String type, double max) {
  final next = (w <= 0 ? 0.1 : w) * math.pow(1.1, turn);
  final (lo, hi) = switch (type) {
    'q' => (0.1, 20.0),
    'o' => (0.05, 6.0),
    's' => (0.1, 1.0),
    'h' => (10.0, 10000.0),
    _ => (0.01, 10.0),
  };
  final k = next < 10 ? 100 : 1;
  return ((next * k).round() / k).clamp(lo, math.min(hi, max));
}

/// The nodes of [e], in order; none for a stage with nothing to drag.
List<StageNode> stageNodes(AudioEffect e) {
  double gain(double db) => _tenth(db).clamp(-900.0, 900.0);
  double f(double hz) => _hzStep(hz).clamp(1, 999999);
  switch (e) {
    case BassEffect s:
      return [
        StageNode(
          hz: s.frequency,
          db: s.gain,
          move: (hz, db) => s.copyWith(frequency: f(hz), gain: gain(db)),
          widen: (t) => s.copyWith(
            width: _wider(s.width, t, s.widthType.mpvValue, 99999),
          ),
        ),
      ];
    case TrebleEffect s:
      return [
        StageNode(
          hz: s.frequency,
          db: s.gain,
          move: (hz, db) => s.copyWith(frequency: f(hz), gain: gain(db)),
          widen: (t) => s.copyWith(
            width: _wider(s.width, t, s.widthType.mpvValue, 99999),
          ),
        ),
      ];
    case LowshelfEffect s:
      return [
        StageNode(
          hz: s.frequency,
          db: s.gain,
          move: (hz, db) => s.copyWith(frequency: f(hz), gain: gain(db)),
          widen: (t) => s.copyWith(
            width: _wider(s.width, t, s.widthType.mpvValue, 99999),
          ),
        ),
      ];
    case HighshelfEffect s:
      return [
        StageNode(
          hz: s.frequency,
          db: s.gain,
          move: (hz, db) => s.copyWith(frequency: f(hz), gain: gain(db)),
          widen: (t) => s.copyWith(
            width: _wider(s.width, t, s.widthType.mpvValue, 99999),
          ),
        ),
      ];
    case TiltshelfEffect s:
      return [
        StageNode(
          hz: s.frequency,
          db: s.gain,
          move: (hz, db) => s.copyWith(frequency: f(hz), gain: gain(db)),
          widen: (t) => s.copyWith(
            width: _wider(s.width, t, s.widthType.mpvValue, 99999),
          ),
        ),
      ];
    case EqualizerEffect s:
      return [
        StageNode(
          hz: s.frequency,
          db: s.gain,
          move: (hz, db) => s.copyWith(frequency: f(hz), gain: gain(db)),
          widen: (t) => s.copyWith(
            width: _wider(s.width, t, s.widthType.mpvValue, 99999),
          ),
        ),
      ];
    case LowpassEffect s:
      return [
        StageNode(
          hz: s.frequency,
          move: (hz, _) => s.copyWith(frequency: f(hz)),
          widen: s.poles == 1
              ? null
              : (t) => s.copyWith(
                  width: _wider(s.width, t, s.widthType.mpvValue, 99999),
                ),
        ),
      ];
    case HighpassEffect s:
      return [
        StageNode(
          hz: s.frequency,
          move: (hz, _) => s.copyWith(frequency: f(hz)),
          widen: s.poles == 1
              ? null
              : (t) => s.copyWith(
                  width: _wider(s.width, t, s.widthType.mpvValue, 99999),
                ),
        ),
      ];
    case BandpassEffect s:
      return [
        StageNode(
          hz: s.frequency,
          move: (hz, _) => s.copyWith(frequency: f(hz)),
          widen: (t) => s.copyWith(
            width: _wider(s.width, t, s.widthType.mpvValue, 99999),
          ),
        ),
      ];
    case BandrejectEffect s:
      return [
        StageNode(
          hz: s.frequency,
          move: (hz, _) => s.copyWith(frequency: f(hz)),
          widen: (t) => s.copyWith(
            width: _wider(s.width, t, s.widthType.mpvValue, 99999),
          ),
        ),
      ];
    case AsubcutEffect s:
      return [
        StageNode(
          hz: s.cutoff,
          move: (hz, _) => s.copyWith(
            cutoff: _hzStep(
              hz,
            ).clamp(AsubcutEffect.cutoffMin, AsubcutEffect.cutoffMax),
          ),
        ),
      ];
    case AsuperpassEffect s:
      return [
        StageNode(
          hz: s.centerf,
          move: (hz, _) => s.copyWith(
            centerf: _hzStep(
              hz,
            ).clamp(AsuperpassEffect.centerfMin, AsuperpassEffect.centerfMax),
          ),
          widen: (t) => s.copyWith(qfactor: _wider(s.qfactor, t, 'q', 100)),
        ),
      ];
    case AsuperstopEffect s:
      return [
        StageNode(
          hz: s.centerf,
          move: (hz, _) => s.copyWith(
            centerf: _hzStep(
              hz,
            ).clamp(AsuperstopEffect.centerfMin, AsuperstopEffect.centerfMax),
          ),
          widen: (t) => s.copyWith(qfactor: _wider(s.qfactor, t, 'q', 100)),
        ),
      ];
    case AsubboostEffect s:
      return [
        StageNode(
          hz: s.cutoff,
          move: (hz, _) => s.copyWith(
            cutoff: _hzStep(
              hz,
            ).clamp(AsubboostEffect.cutoffMin, AsubboostEffect.cutoffMax),
          ),
        ),
      ];
    case AdynamicequalizerEffect s:
      return [
        StageNode(
          hz: s.tfrequency,
          move: (hz, _) => s.copyWith(
            tfrequency: _hzStep(hz).clamp(
              AdynamicequalizerEffect.tfrequencyMin,
              AdynamicequalizerEffect.tfrequencyMax,
            ),
          ),
          widen: (t) => s.copyWith(tqfactor: _wider(s.tqfactor, t, 'q', 1000)),
        ),
      ];
    case AnequalizerEffect s when bandsAlike(s.params):
      final bands = s.bands;
      AudioEffect put(int i, AnequalizerBand b) =>
          s.withBands([...bands]..[i] = b, channels: bandChannels(s.params));
      return [
        for (final (i, b) in bands.indexed)
          StageNode(
            name: '${i + 1}',
            hz: b.frequency,
            db: b.gain,
            move: (hz, db) => put(
              i,
              b.copyWith(
                frequency: _hzStep(hz).clamp(1, 24000),
                // The same width in octaves wherever it goes.
                bandwidth:
                    b.bandwidth *
                    _hzStep(hz).clamp(1, 24000) /
                    math.max(1, b.frequency),
                gain: _tenth(db),
              ),
            ),
            widen: (t) => put(
              i,
              b.copyWith(
                bandwidth: _tenth(
                  b.bandwidth * math.pow(1.1, t),
                ).clamp(1, 20000).toDouble(),
              ),
            ),
          ),
      ];
    case FirequalizerEffect s when s.gain == 'gain_interpolate(f)':
      final entries = s.gainEntries;
      return [
        for (final (i, g) in entries.indexed)
          StageNode(
            name: '${i + 1}',
            hz: g.frequencyHz,
            db: g.gainDb,
            move: (hz, db) {
              // Between its neighbours, so that it stays the same point.
              final lo = i == 0 ? 1.0 : entries[i - 1].frequencyHz + 1;
              final hi = i == entries.length - 1
                  ? 24000.0
                  : entries[i + 1].frequencyHz - 1;
              return s.withGainEntries(
                [...entries]
                  ..[i] = FirequalizerEntry(
                    frequencyHz: _hzStep(hz).clamp(lo, math.max(lo, hi)),
                    gainDb: _tenth(db),
                  ),
              );
            },
          ),
      ];
    default:
      return const [];
  }
}

/// How many channels anequalizer's [params] name, 2 for none.
int bandChannels(String params) {
  var top = 1;
  for (final m in RegExp(r'c(\d+)\s').allMatches(params)) {
    top = math.max(top, int.parse(m.group(1)!));
  }
  return top + 1;
}

/// Whether nodes can be added to [e] and taken from it.
bool canAddNodes(AudioEffect e) =>
    (e is AnequalizerEffect && bandsAlike(e.params)) ||
    (e is FirequalizerEffect && e.gain == 'gain_interpolate(f)');

/// [e] with a node more, at [hz] and [db]; [channels] is how many the
/// source has.
AudioEffect withNode(AudioEffect e, double hz, double db, {int channels = 2}) {
  switch (e) {
    case AnequalizerEffect s:
      return s.withBands([
        ...s.bands,
        AnequalizerBand(
          frequency: _hzStep(hz),
          bandwidth: _hzStep(hz),
          gain: _tenth(db),
        ),
      ], channels: math.max(channels, bandChannels(s.params)));
    case FirequalizerEffect s:
      return s.withGainEntries([
        ...s.gainEntries,
        FirequalizerEntry(frequencyHz: _hzStep(hz), gainDb: _tenth(db)),
      ]);
    default:
      return e;
  }
}

/// [e] without its node [i].
AudioEffect withoutNode(AudioEffect e, int i) {
  switch (e) {
    case AnequalizerEffect s:
      return s.withBands(
        [...s.bands]..removeAt(i),
        channels: bandChannels(s.params),
      );
    case FirequalizerEffect s:
      return s.withGainEntries([...s.gainEntries]..removeAt(i));
    default:
      return e;
  }
}

/// How a handle of a transfer curve is drawn and moves.
enum HandleKind {
  /// The threshold: a line down the plot, dragged across.
  threshold,

  /// The slope: a diamond on the curve, dragged up and down.
  slope,

  /// The most the output reaches or falls to: a line across, dragged up
  /// and down.
  level,

  /// A point of the curve, dragged both ways.
  point,
}

/// Something to drag on a transfer curve, in dB in and out.
class TransferHandle {
  const TransferHandle({
    required this.kind,
    required this.x,
    required this.y,
    required this.label,
    required this.name,
    required this.move,
  });

  final HandleKind kind;
  final double x, y;

  /// Its value as shown, and what it is.
  final String label, name;
  final AudioEffect Function(double x, double y) move;
}

/// What a stage puts out for each level going in, in dB.
class StageTransfer {
  const StageTransfer({
    required this.out,
    this.bare,
    this.floor = -60,
    this.headroom = 0,
    this.knee,
    this.handles = const [],
    this.widenKnee,
    this.reduces = true,
  });

  final double Function(double input) out;

  /// The curve without the makeup gain, drawn dotted.
  final double Function(double input)? bare;

  /// The foot of both axes, and how far over 0 dB the output's goes.
  final double floor, headroom;

  /// The knee, from and to, at the input.
  final (double, double)? knee;
  final List<TransferHandle> handles;

  /// A turn of the wheel: up is positive.
  final AudioEffect Function(int turn)? widenKnee;

  /// Whether the stage has a gain reduction worth a meter.
  final bool reduces;
}

String _dbLabel(double v) => v == double.negativeInfinity
    ? '−∞ dB'
    : '${v < -0.05 ? '−' : ''}${v.abs().toStringAsFixed(1)} dB';

/// The room over 0 dB an output raised by [db] asks for: steps of 6, up
/// to 24.
double _headroom(double db) =>
    db <= 0.05 ? 0 : math.min(24, (db / 6).ceil() * 6);

/// The transfer curve of [e], or of its band [item] where it has several;
/// null for a stage that has none.
StageTransfer? stageTransfer(AudioEffect e, {int item = 0}) {
  double level(double linear) => amplitudeToDb(linear);
  double lin(double db, double min, double max) =>
      _lin(_tenth(db)).clamp(min, max);
  switch (e) {
    case AcompressorEffect c:
      final t = level(c.threshold), k = level(c.knee), m = level(c.makeup);
      final li = level(c.levelIn);
      final up = c.mode == AcompressorMode.upward;
      double out(double x, [double makeup = 0]) => compressorDb(
        x,
        threshold: t,
        ratio: c.ratio,
        knee: k,
        makeup: makeup,
        levelIn: li,
        mix: c.mix,
        upward: up,
      );
      // The slope's handle: past the knee, where there is room for it.
      final x0 = t - li;
      final at = up
          ? math.min(-54.0, (x0 - k / 2 - 60) / 2)
          : math.max(-6.0, math.min(x0 + k / 2, 0) / 2);
      final room = up ? x0 - at : at - x0;
      return StageTransfer(
        out: (x) => out(x, m),
        bare: c.makeup > 1.0001 ? out : null,
        headroom: _headroom(m + li + (up ? 0 : 0)),
        knee: (x0 - k / 2, x0 + k / 2),
        widenKnee: (turn) => c.copyWith(
          knee: _lin(
            k + turn * 0.5,
          ).clamp(AcompressorEffect.kneeMin, AcompressorEffect.kneeMax),
        ),
        handles: [
          TransferHandle(
            kind: HandleKind.threshold,
            name: 'Threshold',
            x: x0,
            y: out(x0, m),
            label: _dbLabel(t),
            move: (x, _) => c.copyWith(
              threshold: lin(
                math.min(0, x + li),
                AcompressorEffect.thresholdMin,
                AcompressorEffect.thresholdMax,
              ),
            ),
          ),
          TransferHandle(
            kind: HandleKind.slope,
            name: 'Ratio',
            x: at,
            y: out(at, m),
            label: '${c.ratio.toStringAsFixed(1)}:1',
            move: (_, y) {
              // How far the curve is over the threshold there, without
              // the makeup and the input gain.
              final over = (up ? -1 : 1) * (y - m - t);
              final r = over > 0.05 && room > 0 ? room / over : 20.0;
              return c.copyWith(ratio: _tenth(r).clamp(1.0, 20.0));
            },
          ),
        ],
      );
    case AgateEffect g:
      final t = level(g.threshold), k = level(g.knee), m = level(g.makeup);
      final li = level(g.levelIn);
      final range = g.range <= 0 ? -200.0 : level(g.range);
      final rms = g.detection == AgateDetection.rms;
      final up = g.mode == AgateMode.upward;
      double out(double x, [double makeup = 0]) => gateDb(
        x,
        threshold: t,
        ratio: g.ratio,
        knee: k,
        range: range,
        makeup: makeup,
        levelIn: li,
        rms: rms,
        upward: up,
      );
      final x0 = t - li;
      // In RMS mode the filter's knee is half as wide in dB.
      final half = k / (rms ? 4 : 2);
      const floor = -80.0;
      return StageTransfer(
        out: (x) => out(x, m),
        bare: g.makeup > 1.0001 ? out : null,
        floor: floor,
        headroom: _headroom(m + li),
        knee: (x0 - half, x0 + half),
        widenKnee: (turn) => g.copyWith(
          knee: _lin(
            k + turn * 0.5,
          ).clamp(AgateEffect.kneeMin, AgateEffect.kneeMax),
        ),
        handles: [
          TransferHandle(
            kind: HandleKind.threshold,
            name: 'Threshold',
            x: x0,
            y: out(x0, m),
            label: _dbLabel(t),
            move: (x, _) => g.copyWith(
              threshold: lin(
                math.min(0, x + li),
                AgateEffect.thresholdMin,
                AgateEffect.thresholdMax,
              ),
            ),
          ),
          // How far down the gate shuts: where the curve runs beside the
          // unity line again, at the foot.
          if (!up)
            TransferHandle(
              kind: HandleKind.point,
              name: 'Range',
              x: math.max(floor + 8, _rangeAt(out, x0 - half, range, li)),
              y: out(
                math.max(floor + 8, _rangeAt(out, x0 - half, range, li)),
                m,
              ),
              label: _dbLabel(g.range <= 0 ? double.negativeInfinity : range),
              move: (x, y) => g.copyWith(
                range: lin(
                  (y - m - li - x).clamp(-90.0, 0.0),
                  AgateEffect.rangeMin,
                  AgateEffect.rangeMax,
                ),
              ),
            ),
        ],
      );
    case AlimiterEffect l:
      final limit = level(l.limit);
      final li = level(l.levelIn), lo = level(l.levelOut);
      final ceiling = (l.level ? 0 : limit) + lo;
      return StageTransfer(
        out: (x) => limiterDb(
          x,
          limit: limit,
          level: l.level,
          levelIn: li,
          levelOut: lo,
        ),
        bare: l.level && limit < -0.05
            ? (x) => limiterDb(x, limit: limit, level: false, levelIn: li)
            : null,
        headroom: _headroom(ceiling),
        handles: [
          TransferHandle(
            kind: HandleKind.threshold,
            name: 'Ceiling',
            x: limit - li,
            y: ceiling,
            label: _dbLabel(limit),
            move: (x, _) => l.copyWith(
              limit: lin(
                math.min(0, x + li),
                AlimiterEffect.limitMin,
                AlimiterEffect.limitMax,
              ),
            ),
          ),
        ],
      );
    case CompandEffect c:
      final points = compandPoints(c);
      final curve = CompandCurve(
        [for (final p in points) (p.inDb, p.outDb)],
        softKnee: c.softKnee,
        gain: c.gain,
      );
      return StageTransfer(
        out: curve.out,
        floor: -90,
        headroom: _headroom(curve.out(0)),
        reduces: false,
        widenKnee: (turn) => c.withSoftKnee(
          math.max(kCompandSoftKneeDefault, _tenth(c.softKnee + turn * 0.5)),
        ),
        handles: [
          for (final (i, p) in points.indexed)
            if (p.inDb >= -90 && p.inDb <= 0)
              TransferHandle(
                kind: HandleKind.point,
                name: 'Point ${i + 1}',
                x: p.inDb,
                y: p.outDb + c.gain,
                label: '${_dbLabel(p.inDb)} → ${_dbLabel(p.outDb)}',
                move: (x, y) {
                  final lo = i == 0 ? -90.0 : points[i - 1].inDb + 1;
                  final hi = i == points.length - 1 ? 0.0 : points[i + 1].inDb;
                  return c.withTransferPoints(
                    [...points]
                      ..[i] = CompandPoint(
                        inDb: _tenth(x).clamp(lo, math.max(lo, hi - 1)),
                        outDb: _tenth(y - c.gain).clamp(-90.0, 24.0),
                      ),
                  );
                },
              ),
        ],
      );
    case McompandEffect m:
      return _bandTransfer(m, item);
    default:
      return null;
  }
}

/// The curve of one band of mcompand, from its text: attack and decay,
/// soft knee, points, crossover, then its delay, first level and gain.
StageTransfer? _bandTransfer(McompandEffect m, int item) {
  final parts = m.args.split('|');
  if (item < 0 || item >= parts.length) return null;
  final f = parts[item].trim().split(RegExp(r'\s+'));
  if (f.length < 4) return null;
  final points = <(double, double)>[];
  for (final p in f[2].split(',')) {
    final v = p.split('/');
    final x = v.length == 2 ? double.tryParse(v[0]) : null;
    final y = v.length == 2 ? double.tryParse(v[1]) : null;
    if (x == null || y == null) return null;
    points.add((x, y));
  }
  final gain = f.length > 6 ? double.tryParse(f[6]) ?? 0 : 0.0;
  final curve = CompandCurve(
    points,
    softKnee: math.max(double.tryParse(f[1]) ?? 0.01, 0.01),
    gain: gain,
  );
  return StageTransfer(
    out: curve.out,
    floor: -90,
    headroom: _headroom(curve.out(0)),
    reduces: false,
  );
}

/// Where a gate's curve reaches its [range], going down from [from].
double _rangeAt(
  double Function(double) out,
  double from,
  double range,
  double levelIn,
) {
  for (var x = from; x > -80; x -= 0.5) {
    if (out(x) - x - levelIn <= range + 0.05) return x;
  }
  return -80;
}

/// The points of [e]'s curve by ascending input: apart by spaces or, as
/// in FFmpeg's own default, by bars.
List<CompandPoint> compandPoints(CompandEffect e) => [
  for (final pair in e.points.trim().split(RegExp(r'[\s|]+')))
    if (pair.split('/') case [final x, final y])
      if ((double.tryParse(x), double.tryParse(y)) case (final x?, final y?))
        CompandPoint(inDb: x, outDb: y),
]..sort((a, b) => a.inDb.compareTo(b.inDb));

/// Whether points can be added to [e]'s transfer curve and taken away.
bool canAddPoints(AudioEffect e) => e is CompandEffect;

/// [e] with a point more on its transfer curve.
AudioEffect withPoint(AudioEffect e, double x, double y) {
  if (e is! CompandEffect) return e;
  return e.withTransferPoints(
    [
      ...compandPoints(e),
      CompandPoint(inDb: _tenth(x), outDb: _tenth(y - e.gain)),
    ]..sort((a, b) => a.inDb.compareTo(b.inDb)),
  );
}

/// [e] without the handle [i] of its transfer curve; [e] itself when it
/// needs it (two points make the least curve).
AudioEffect withoutPoint(AudioEffect e, int i) {
  if (e is! CompandEffect) return e;
  final points = compandPoints(e);
  if (points.length <= 2) return e;
  final shown = [
    for (final (k, p) in points.indexed)
      if (p.inDb >= -90 && p.inDb <= 0) k,
  ];
  return e.withTransferPoints([...points]..removeAt(shown[i]));
}

/// The detector of a dynamics filter and the gain it asks for, run on the
/// samples that go in, as FFmpeg runs them.
class StageDetector {
  double _state = 0;

  /// What the filter's detector reads, in dB before its input gain; and
  /// the gain it asks for now, 0 or below.
  double level = -120, reduction = 0;

  /// The deepest gain within the last frame.
  double deepest = 0;

  void push(PcmFrame f, AudioEffect e) {
    final s = f.samples;
    final ch = f.channels;
    if (ch < 1 || s.isEmpty) return;
    final fs = f.sampleRate.toDouble();
    double rate(double ms) => math.min(1, 4000 / (ms * fs));
    switch (e) {
      case AcompressorEffect c:
        final rms = c.detection == AcompressorDetection.rms;
        final max = _follow(
          s,
          ch,
          gain: c.levelIn,
          rms: rms,
          loudest: c.link == AcompressorLink.maximum,
          up: rate(c.attack),
          down: rate(c.release),
        );
        final t = amplitudeToDb(c.threshold), k = amplitudeToDb(c.knee);
        final upward = c.mode == AcompressorMode.upward;
        double bend(double v) => compressorBendDb(
          v,
          threshold: t,
          ratio: c.ratio,
          knee: k,
          upward: upward,
        );
        final now = _read(rms);
        level = now - amplitudeToDb(c.levelIn);
        reduction = math.min(0, bend(now));
        deepest = math.min(0, bend(upward ? now : max));
      case AgateEffect g:
        final rms = g.detection == AgateDetection.rms;
        _follow(
          s,
          ch,
          gain: g.levelIn,
          rms: rms,
          loudest: g.link == AgateLink.maximum,
          up: rate(g.attack),
          down: rate(g.release),
        );
        final li = amplitudeToDb(g.levelIn);
        level = math.max(-120, _read(rms) - li);
        final moved = gateDb(
          level,
          threshold: amplitudeToDb(g.threshold),
          ratio: g.ratio,
          knee: amplitudeToDb(g.knee),
          range: g.range <= 0 ? -200 : amplitudeToDb(g.range),
          levelIn: li,
          rms: rms,
          upward: g.mode == AgateMode.upward,
        );
        reduction = deepest = (moved - level - li).clamp(-200, 0).toDouble();
      case AlimiterEffect l:
        var peak = 0.0;
        for (var i = 0; i < s.length; i++) {
          final a = s[i].abs();
          if (a > peak) peak = a;
        }
        level = amplitudeToDb(peak);
        reduction = deepest = math.min(
          0,
          amplitudeToDb(l.limit) - level - amplitudeToDb(l.levelIn),
        );
      default:
        var peak = 0.0;
        for (var i = 0; i < s.length; i++) {
          final a = s[i].abs();
          if (a > peak) peak = a;
        }
        level = amplitudeToDb(peak);
        reduction = deepest = 0;
    }
  }

  double _read(bool rms) => rms
      ? (_state <= 1e-12 ? -120 : 10 * math.log(_state) / math.ln10)
      : amplitudeToDb(_state);

  /// Runs the one-pole detector over [s]; the highest it read, in dB.
  double _follow(
    List<double> s,
    int ch, {
    required double gain,
    required bool rms,
    required bool loudest,
    required double up,
    required double down,
  }) {
    var top = 0.0;
    for (var i = 0; i + ch <= s.length; i += ch) {
      var a = 0.0;
      for (var c = 0; c < ch; c++) {
        final v = s[i + c].abs();
        a = loudest ? math.max(a, v) : a + v;
      }
      if (!loudest) a /= ch;
      a *= gain;
      if (rms) a *= a;
      _state += (a - _state) * (a > _state ? up : down);
      if (_state > top) top = _state;
    }
    return rms
        ? (top <= 1e-12 ? -120 : 10 * math.log(top) / math.ln10)
        : amplitudeToDb(top);
  }
}
