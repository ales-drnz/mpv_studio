import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../audio/level_difference.dart';
import 'rack_catalog.dart';
import 'rack_chain.dart';
import 'rack_controller.dart';
import 'rack_environment.dart';

/// Plays the sides of a comparison (the chain and its bypass, A and B of
/// a stage) at one loudness, so the louder one does not win for being
/// louder.
///
/// How much louder each chain plays is measured, in LUFS, on the same
/// three seconds before its first stage and after its last. Every side is
/// then lowered to the quietest: nothing is ever raised, so nothing
/// clips. The figure holds while the chain and the track stay the same.
///
/// The gain is a stage of the app's own after the user's chain
/// ([RackController.tail]). It is off at each launch.
class LevelMatch extends ChangeNotifier {
  LevelMatch(this._rack, this._taps, {Stream<void>? tracks}) {
    _rack.addListener(_onRack);
    _tracks = tracks?.listen((_) => _onTrack());
  }

  final RackController _rack;
  final TapSource _taps;
  StreamSubscription<void>? _tracks;

  /// The other chains the page can turn to: the waiting side of each A/B.
  List<List<AudioEffect>> Function()? alternates;

  bool get on => _on;
  bool _on = false;

  /// How much louder than its input each chain plays, in dB, by its
  /// stages that play. One that cannot be measured is there as null.
  final _measured = <_Sides, double?>{};

  /// The gain on the chain and on its bypass, in dB, never above 0.
  double _wet = 0, _dry = 0;

  double get _gain => _rack.bypass ? _dry : _wet;

  /// Turns the match on, to measure afresh, or off.
  void set(bool on) {
    if (on == _on) return;
    _on = on;
    _measured.clear();
    _wet = _dry = _sent = 0;
    _ramp?.cancel();
    _ramp = null;
    _drop();
    _rack.trim = on ? _trim : null;
    if (on) _follow();
    notifyListeners();
  }

  /// How much what plays now is lowered, in dB; null while it is measured
  /// or where it cannot be.
  double? get lowering => _loudness(_rack.chain.effects) == null ? null : _gain;

  /// How much [chain] is lowered when it plays; null until measured.
  double? loweringOf(List<AudioEffect> chain) {
    final v = _loudness(chain);
    return v == null ? null : _quietest - v;
  }

  /// Whether the chain has no reading to give: a stage at one of its ends
  /// has no tap, or the chain reads too far ahead.
  bool get unmeasurable {
    final key = _Sides(_rack.chain.effects);
    return _measured.containsKey(key) && _measured[key] == null;
  }

  double? _loudness(List<AudioEffect> chain) {
    final key = _Sides(chain);
    return key.stages.isEmpty ? 0 : _measured[key];
  }

  /// The quietest side known, the untouched sound among them.
  double get _quietest => [
    0.0,
    ?_loudness(_rack.chain.effects),
    for (final other in alternates?.call() ?? const <List<AudioEffect>>[])
      ?_loudness(other),
  ].reduce(math.min);

  AudioEffect _trim() => BiquadEffect(b0: _amplitude(_sent));

  static double _amplitude(double db) =>
      db == 0 ? 1 : math.pow(10, db / 20).toDouble();

  /// The gain the engine has, on its way to [_gain].
  double _sent = 0;
  Timer? _ramp;

  // ---- What plays ------------------------------------------------------

  /// The side that plays changed: its gain goes with the same write.
  void _onRack() {
    if (!_on) return;
    _settle();
    _ramp?.cancel();
    _ramp = null;
    _sent = _gain;
    _follow();
    notifyListeners();
  }

  /// A new track is another passage: measured again, the gains as they
  /// are meanwhile.
  void _onTrack() {
    if (!_on) return;
    _measured.clear();
    _drop();
    _follow();
    notifyListeners();
  }

  /// The gains for what is known; those of a chain not measured yet stay.
  void _settle() {
    final v = _loudness(_rack.chain.effects);
    if (v == null) return;
    final to = _quietest;
    _wet = to - v;
    _dry = to;
  }

  /// Goes to [_gain] in steps too small to hear.
  void _glide() {
    if (_sent == _gain || _ramp != null) return;
    final step = math.max(0.25, (_gain - _sent).abs() / 24);
    _ramp = Timer.periodic(const Duration(milliseconds: 40), (t) {
      final left = _gain - _sent;
      _sent = left.abs() <= step ? _gain : _sent + step * left.sign;
      if (_sent == _gain) {
        t.cancel();
        _ramp = null;
      }
      _rack.pushTail();
    });
  }

  // ---- The measure -----------------------------------------------------

  _Sides? _measuring;
  (AudioFilter, int, AudioFilter, int)? _ends;
  LevelDifference? _difference;
  StreamSubscription<PcmFrame>? _in, _out;

  /// Where in the track the measure starts: what the chain played before
  /// a change still passes for a moment after it.
  Duration? _from;
  static const _settling = Duration(milliseconds: 500);

  /// Measures the chain that plays, where it is not known.
  void _follow() {
    final chain = _rack.chain;
    final key = _Sides(chain.effects);
    // A bypassed chain has nothing to read.
    if (_rack.bypass || key.stages.isEmpty || _measured.containsKey(key)) {
      _drop();
      return;
    }
    bool plays(RackStage s) => s.effect.enabled && !isMeterStage(s.effect);
    final first = chain.stages.firstWhere(plays);
    final last = chain.stages.lastWhere(plays);
    final (a, b) = (first.effect.filter, last.effect.filter);
    if (a == null || b == null) {
      _drop();
      _measured[key] = null;
      return;
    }
    if (key != _measuring) {
      _measuring = key;
      _difference = LevelDifference();
      _from = null;
    }
    final ends = (
      a,
      chain.tapInstance(first.id) ?? 0,
      b,
      chain.tapInstance(last.id) ?? 0,
    );
    if (ends == _ends) return;
    _in?.cancel();
    _out?.cancel();
    _ends = ends;
    _in = _taps(a, ends.$2, TapSide.pre).listen((f) {
      if (_counts(f)) _difference?.addInput(f);
    });
    _out = _taps(b, ends.$4, TapSide.post).listen(_onOutput);
  }

  bool _counts(PcmFrame f) {
    final from = _from;
    // The first frame, or a jump back: from here on.
    if (from == null || f.timestamp + _settling < from) {
      _from = f.timestamp + _settling;
      return false;
    }
    return f.timestamp >= from;
  }

  void _onOutput(PcmFrame f) {
    final d = _difference, key = _measuring;
    if (d == null || key == null || !_counts(f)) return;
    d.addOutput(f);
    if (!d.ready && !d.hopeless) return;
    _measured[key] = d.value;
    _drop();
    _settle();
    _glide();
    notifyListeners();
  }

  void _drop() {
    _in?.cancel();
    _out?.cancel();
    _in = _out = null;
    _ends = null;
    _measuring = null;
    _difference = null;
    _from = null;
  }

  @override
  void dispose() {
    _rack.removeListener(_onRack);
    _tracks?.cancel();
    _ramp?.cancel();
    _drop();
    super.dispose();
  }
}

/// The stages of a chain that change the sound: what its loudness hangs
/// on. The meters and the stages switched off do not count.
@immutable
class _Sides {
  _Sides(List<AudioEffect> chain)
    : stages = [
        for (final e in chain)
          if (e.enabled && !isMeterStage(e)) e,
      ];

  final List<AudioEffect> stages;

  @override
  bool operator ==(Object other) =>
      other is _Sides && listEquals(other.stages, stages);

  @override
  int get hashCode => Object.hashAll(stages);
}
