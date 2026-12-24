import 'dart:math' as math;

import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import 'stage_curve.dart' show bandsAlike;

double _tenth(double v) => (v * 10).round() / 10;

double _hzStep(double hz) => hz.roundToDouble();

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
