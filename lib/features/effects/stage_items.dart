import 'dart:math' as math;

import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../generated/filter_catalog.dart';
import 'stage_curve.dart';

// The filters whose settings are lists FFmpeg takes as one line of text
// (bands, points, repeats, voices): each item with parameters of its own,
// edited like any other. The line itself stays under "Advanced".

/// The items a stage is made of.
class StageItems {
  const StageItems({
    required this.noun,
    required this.count,
    required this.params,
    required this.add,
    required this.remove,
    this.least = 0,
    this.locked = false,
  });

  /// What one is: "Band", "Point".
  final String noun;
  final int count;

  /// The fewest the filter takes.
  final int least;

  /// Whether they can only be looked at: their text says more than the
  /// controls could write back.
  final bool locked;

  /// The parameters of item [i].
  final List<ParamSpec> Function(int i) params;

  /// The stage with one more, or without item [i].
  final AudioEffect Function() add;
  final AudioEffect Function(int i) remove;
}

DoubleParam _p<E extends AudioEffect>(
  String name,
  double min,
  double max,
  double def,
  double Function(E) get,
  AudioEffect Function(E, double) set,
) => DoubleParam(
  name,
  min: min,
  max: max,
  def: def,
  get: (e) => get(e as E),
  set: (e, v) => set(e as E, v),
);

List<T> _with<T>(List<T> l, int i, T v) => [...l]..[i] = v;

/// The options that hold a stage's items as text.
const Map<String, Set<String>> kItemText = {
  'anequalizer': {'params'},
  'firequalizer': {'gain_entry'},
  'aecho': {'delays', 'decays'},
  'chorus': {'delays', 'decays', 'depths', 'speeds'},
  'compand': {'points'},
  'mcompand': {'args'},
};

/// The items of [e]; null for a stage without a list, or whose text says
/// more than items can (bands that differ by channel, a curve by hand).
/// [channels] is how many the source has.
StageItems? stageItems(AudioEffect e, {int channels = 2}) {
  switch (e) {
    case AnequalizerEffect s when bandsAlike(s.params):
      final n = math.max(channels, bandChannels(s.params));
      AudioEffect put(
        AnequalizerEffect s,
        int i,
        AnequalizerBand Function(AnequalizerBand) f,
      ) => s.withBands(_with(s.bands, i, f(s.bands[i])), channels: n);
      return StageItems(
        noun: 'Band',
        count: s.bands.length,
        params: (i) => [
          _p<AnequalizerEffect>(
            'frequency',
            1,
            24000,
            1000,
            (s) => s.bands[i].frequency,
            (s, v) => put(
              s,
              i,
              // The same Q wherever it goes.
              (b) => b.copyWith(frequency: v, bandwidth: v / b.q),
            ),
          ),
          _p<AnequalizerEffect>(
            'gain',
            -90,
            90,
            0,
            (s) => s.bands[i].gain,
            (s, v) => put(s, i, (b) => b.copyWith(gain: v)),
          ),
          _p<AnequalizerEffect>(
            'q',
            0.05,
            100,
            1,
            (s) => s.bands[i].q,
            (s, v) => put(s, i, (b) => b.withQ(v)),
          ),
          EnumParam(
            'shape',
            options: const [
              (label: 'Butterworth', value: AnequalizerBandType.butterworth),
              (label: 'Chebyshev 1', value: AnequalizerBandType.chebyshev1),
              (label: 'Chebyshev 2', value: AnequalizerBandType.chebyshev2),
            ],
            get: (e) => (e as AnequalizerEffect).bands[i].type,
            set: (e, v) => put(
              e as AnequalizerEffect,
              i,
              (b) => b.copyWith(type: v as AnequalizerBandType),
            ),
          ),
        ],
        add: () => withNode(
          s,
          _nextHz([for (final b in s.bands) b.frequency]),
          0,
          channels: channels,
        ),
        remove: (i) => withoutNode(s, i),
      );
    case FirequalizerEffect s when s.gain == 'gain_interpolate(f)':
      return StageItems(
        noun: 'Point',
        count: s.gainEntries.length,
        params: (i) => [
          _p<FirequalizerEffect>(
            'frequency',
            1,
            24000,
            1000,
            (s) => s.gainEntries[i].frequencyHz,
            (s, v) {
              final l = s.gainEntries;
              // Between its neighbours: the list is kept in order.
              final lo = i == 0 ? 1.0 : l[i - 1].frequencyHz + 0.1;
              final hi = i == l.length - 1
                  ? 24000.0
                  : l[i + 1].frequencyHz - 0.1;
              return s.withGainEntries(
                _with(
                  l,
                  i,
                  l[i].copyWith(frequencyHz: v.clamp(lo, math.max(lo, hi))),
                ),
              );
            },
          ),
          _p<FirequalizerEffect>(
            'gain',
            -90,
            90,
            0,
            (s) => s.gainEntries[i].gainDb,
            (s, v) => s.withGainEntries(
              _with(s.gainEntries, i, s.gainEntries[i].copyWith(gainDb: v)),
            ),
          ),
        ],
        add: () => withNode(
          s,
          _nextHz([for (final g in s.gainEntries) g.frequencyHz]),
          0,
        ),
        remove: (i) => withoutNode(s, i),
      );
    case AechoEffect s when s.taps.isNotEmpty:
      return StageItems(
        noun: 'Repeat',
        count: s.taps.length,
        least: 1,
        params: (i) => [
          _p<AechoEffect>(
            'delay',
            1,
            90000,
            500,
            (s) => s.taps[i].delayMs,
            (s, v) =>
                s.withTaps(_with(s.taps, i, s.taps[i].copyWith(delayMs: v))),
          ),
          _p<AechoEffect>(
            'decay',
            0.001,
            1,
            0.5,
            (s) => s.taps[i].decay,
            (s, v) =>
                s.withTaps(_with(s.taps, i, s.taps[i].copyWith(decay: v))),
          ),
        ],
        add: () => s.withTaps([
          ...s.taps,
          AechoTap(
            delayMs: math.min(90000, s.taps.last.delayMs * 2),
            decay: s.taps.last.decay / 2,
          ),
        ]),
        remove: (i) => s.withTaps([...s.taps]..removeAt(i)),
      );
    case ChorusEffect s when s.voices.isNotEmpty:
      AudioEffect put(
        ChorusEffect s,
        int i,
        ChorusVoice Function(ChorusVoice) f,
      ) => s.withVoices(_with(s.voices, i, f(s.voices[i])));
      return StageItems(
        noun: 'Voice',
        count: s.voices.length,
        least: 1,
        params: (i) => [
          _p<ChorusEffect>(
            'delay',
            1,
            1000,
            50,
            (s) => s.voices[i].delayMs,
            (s, v) => put(s, i, (x) => x.copyWith(delayMs: v)),
          ),
          _p<ChorusEffect>(
            'decay',
            0.001,
            1,
            0.4,
            (s) => s.voices[i].decay,
            (s, v) => put(s, i, (x) => x.copyWith(decay: v)),
          ),
          _p<ChorusEffect>(
            'speed',
            0.01,
            20,
            0.25,
            (s) => s.voices[i].speedHz,
            (s, v) => put(s, i, (x) => x.copyWith(speedHz: v)),
          ),
          _p<ChorusEffect>(
            'depth',
            0.01,
            50,
            2,
            (s) => s.voices[i].depthMs,
            (s, v) => put(s, i, (x) => x.copyWith(depthMs: v)),
          ),
        ],
        add: () => s.withVoices([
          ...s.voices,
          s.voices.last.copyWith(
            delayMs: math.min(1000, s.voices.last.delayMs + 10),
          ),
        ]),
        remove: (i) => s.withVoices([...s.voices]..removeAt(i)),
      );
    case CompandEffect s when compandPoints(s).isNotEmpty:
      return StageItems(
        noun: 'Point',
        count: compandPoints(s).length,
        least: 2,
        params: (i) => [
          _p<CompandEffect>('in', -90, 0, 0, (s) => compandPoints(s)[i].inDb, (
            s,
            v,
          ) {
            final l = compandPoints(s);
            final lo = i == 0 ? -900.0 : l[i - 1].inDb + 0.1;
            final hi = i == l.length - 1 ? 24.0 : l[i + 1].inDb - 0.1;
            return s.withTransferPoints(
              _with(l, i, l[i].copyWith(inDb: v.clamp(lo, math.max(lo, hi)))),
            );
          }),
          _p<CompandEffect>(
            'out',
            -90,
            24,
            0,
            (s) => compandPoints(s)[i].outDb,
            (s, v) => s.withTransferPoints(
              _with(
                compandPoints(s),
                i,
                compandPoints(s)[i].copyWith(outDb: v),
              ),
            ),
          ),
        ],
        add: () {
          // In the widest gap, on the curve as it is.
          final l = compandPoints(s);
          var at = 1;
          for (var i = 2; i < l.length; i++) {
            if (l[i].inDb - l[i - 1].inDb > l[at].inDb - l[at - 1].inDb) {
              at = i;
            }
          }
          if (l.length < 2) return withPoint(s, -30, -30 + s.gain);
          return s.withTransferPoints([
            ...l.take(at),
            CompandPoint(
              inDb: (l[at - 1].inDb + l[at].inDb) / 2,
              outDb: (l[at - 1].outDb + l[at].outDb) / 2,
            ),
            ...l.skip(at),
          ]);
        },
        remove: (i) => s.withTransferPoints([...compandPoints(s)]..removeAt(i)),
      );
    case McompandEffect s when _plainBands(s):
      AudioEffect put(
        McompandEffect s,
        int i,
        McompandBand Function(McompandBand) f,
      ) => s.withBands(_with(s.bands, i, f(s.bands[i])));
      return StageItems(
        noun: 'Band',
        count: s.bands.length,
        least: 1,
        params: (i) => [
          _p<McompandEffect>(
            'crossover',
            20,
            24000,
            1000,
            (s) => s.bands[i].crossoverHz,
            (s, v) {
              final l = s.bands;
              final lo = i == 0 ? 20.0 : l[i - 1].crossoverHz + 1;
              final hi = i == l.length - 1 ? 24000.0 : l[i + 1].crossoverHz - 1;
              return put(
                s,
                i,
                (b) => b.copyWith(crossoverHz: v.clamp(lo, math.max(lo, hi))),
              );
            },
          ),
          _p<McompandEffect>(
            'threshold',
            -60,
            0,
            -24,
            (s) => s.bands[i].thresholdDb,
            (s, v) => put(s, i, (b) => b.copyWith(thresholdDb: v)),
          ),
          _p<McompandEffect>(
            'ratio',
            1,
            20,
            1,
            (s) => s.bands[i].ratio,
            (s, v) => put(s, i, (b) => b.copyWith(ratio: v)),
          ),
          _p<McompandEffect>(
            'attack',
            0.0001,
            1,
            0.005,
            (s) => s.bands[i].attackSeconds,
            (s, v) => put(s, i, (b) => b.copyWith(attackSeconds: v)),
          ),
          _p<McompandEffect>(
            'release',
            0.001,
            5,
            0.1,
            (s) => s.bands[i].releaseSeconds,
            (s, v) => put(s, i, (b) => b.copyWith(releaseSeconds: v)),
          ),
          _p<McompandEffect>(
            'knee',
            0,
            20,
            6,
            (s) => s.bands[i].kneeDb,
            (s, v) => put(s, i, (b) => b.copyWith(kneeDb: v)),
          ),
          _p<McompandEffect>(
            'makeup',
            -24,
            24,
            0,
            (s) => s.bands[i].makeupDb,
            (s, v) => put(s, i, (b) => b.copyWith(makeupDb: v)),
          ),
        ],
        add: () {
          final l = s.bands;
          final low = l.length < 2 ? 20.0 : l[l.length - 2].crossoverHz;
          return s.withBands([
            ...l,
            l.last.copyWith(
              crossoverHz: math.sqrt(low * l.last.crossoverHz).roundToDouble(),
            ),
          ]);
        },
        remove: (i) => s.withBands([...s.bands]..removeAt(i)),
      );
    case McompandEffect s:
      return StageItems(
        noun: 'Band',
        count: s.args.split('|').length,
        params: (_) => const [],
        locked: true,
        add: () => s,
        remove: (_) => s,
      );
    default:
      return null;
  }
}

/// Whether every band of [s] is a plain compressor, so that writing its
/// bands back keeps all its text says.
bool _plainBands(McompandEffect s) {
  final bands = s.bands;
  if (bands.isEmpty) return false;
  final parts = s.args.split('|');
  if (parts.length != bands.length) return false;
  for (final part in parts) {
    final f = part.trim().split(RegExp(r'\s+'));
    if (f.length < 4) return false;
    // A delay or a first volume of its own has no control.
    if (f.length > 4 && (double.tryParse(f[4]) ?? 1) != 0) return false;
    if (f.length > 5 && (double.tryParse(f[5]) ?? 1) != 0) return false;
    final points = [
      for (final p in f[2].split(','))
        [for (final v in p.split('/')) double.tryParse(v)],
    ];
    if (points.length > 3 || points.length < 2) return false;
    for (final p in points) {
      if (p.length != 2 || p.contains(null)) return false;
    }
    // Unity up to the last point, which is at 0 dB in.
    for (final p in points.take(points.length - 1)) {
      if ((p[0]! - p[1]!).abs() > 0.05) return false;
    }
    if (points.last[0]!.abs() > 0.05) return false;
  }
  return true;
}

/// Where a new node goes: the middle of the widest gap between [taken],
/// in octaves; 1 kHz for the first.
double _nextHz(List<double> taken) {
  if (taken.isEmpty) return 1000;
  final l = [20.0, ...taken.map((f) => f.clamp(20.0, 20000.0)), 20000.0]
    ..sort();
  var at = 1;
  for (var i = 2; i < l.length; i++) {
    if (l[i] / l[i - 1] > l[at] / l[at - 1]) at = i;
  }
  return math.sqrt(l[at - 1] * l[at]).roundToDouble();
}

/// Which item of [after] is the one [before] had not; null when none sits
/// anywhere new. A point goes in where its place puts it, not at the end.
int? addedItem(AudioEffect before, AudioEffect after) {
  final taken = _itemKeys(before);
  final at = _itemKeys(after).indexWhere((k) => !taken.contains(k));
  return at < 0 ? null : at;
}

/// Where each item of [e] sits, in their order: what tells them apart.
List<Object> _itemKeys(AudioEffect e) => switch (e) {
  CompandEffect c => [for (final p in c.transferPoints) p.inDb],
  McompandEffect m => [for (final b in m.bands) b.crossoverHz],
  _ => [for (final n in stageNodes(e)) n.hz],
};
