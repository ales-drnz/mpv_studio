import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../audio/spectrum.dart' show SpectrumView;
import '../rack_catalog.dart';
import '../rack_chain.dart';
import '../rack_controller.dart';
import '../rack_environment.dart';
import '../stage_curve.dart';
import 'stage_levels.dart';

/// The levels the board shows: before and after the stages libmpv has a
/// tap for, into the chain and out of it, and the loudness. [sync] opens
/// what the rack as it stands needs, and closes the rest.
class BoardLevels {
  BoardLevels(this._rack);

  RackController _rack;

  set rack(RackController next) {
    if (next == _rack) return;
    _rack = next;
    followMeter();
  }

  /// The levels of the stages, by id, with what they were made for.
  final _stages = <int, (_StageTap, StageLevels)>{};

  /// The level the player puts out, after the volume: what the ends read
  /// where the chain has no tap for them.
  StreamLevels? _played;
  Stream<PcmFrame>? _playedOf;
  StageLevels? _out;
  (AudioFilter, int, TapSource)? _outOf;
  StageLevels? _in;
  (AudioFilter, int, TapSource)? _inOf;

  StreamSubscription<Loudness>? _loudnessSub;
  Stream<Loudness>? _loudnessOf;

  /// The loudness reading, about ten a second: a notifier, so only what
  /// shows it rebuilds, not the board.
  final _reading = ValueNotifier<Loudness?>(null);
  late final _shown = _ShownReading(_reading, () => _rack.meterOn);

  /// The loudness reading while the meter is on, null while off.
  ValueListenable<Loudness?> get reading => _shown;

  /// Its short-term figure.
  late final ValueListenable<double?> shortTerm = _ShortTerm(_shown);

  /// The levels of stage [id]; null for one without a tap.
  StageLevels? of(int id) => _stages[id]?.$2;

  /// The levels of every stage with a tap, by id.
  Map<int, StageLevels> get stages => {
    for (final MapEntry(:key, :value) in _stages.entries) key: value.$2,
  };

  /// The levels into the chain and out of it, both before the volume, so
  /// that a chain that changes nothing reads the same on both: with no
  /// stage to read the input before, the output is the input.
  SideLevels? get input => _in?.pre ?? output;
  SideLevels? get output => _out?.post ?? _played?.side;

  /// Where the two are read, in words. For want of a tap at the end of
  /// the chain the output is the player's own, after the volume.
  String get place => switch ((_in, _out)) {
    (_, StageLevels()) => 'before the volume',
    (null, null) => 'after the volume',
    _ => 'OUT after the volume',
  };

  /// Tells when [input] or [output] moved.
  Listenable get ends => Listenable.merge([?_out, ?_played, ?_in]);

  /// The held peaks and the clip lights start over.
  void resetHolds() {
    for (final (_, levels) in _stages.values) {
      levels.resetHolds();
    }
    _in?.resetHolds();
    _out?.resetHolds();
    _played?.resetHolds();
  }

  /// Tells the readings when the meter went on or off.
  void followMeter() => _shown.follow();

  /// Opens the taps for the rack as it is, stage [selected] in the
  /// inspector, reading from [env]; without one (the page hidden, or no
  /// player) nothing runs.
  void sync(RackEnvironment? env, int? selected) {
    if (env == null) {
      _close();
      return;
    }
    _syncStages(env, selected);
    _syncInput(env);
    _syncOutput(env);
    if (_loudnessOf != env.loudness) {
      _loudnessSub?.cancel();
      _loudnessOf = env.loudness;
      _loudnessSub = env.loudness.listen((l) => _reading.value = l);
    }
  }

  void _syncStages(RackEnvironment env, int? selected) {
    bool tappable(RackStage s) =>
        s.effect.filter != null && s.effect.enabled && !isMeterStage(s.effect);
    final stages = _rack.chain.stages.where(tappable);
    // The stage selected gets its meters first, wherever it is; the
    // others in chain order while taps are left.
    final picked = _rack.bypass
        ? const <RackStage>[]
        : [
            ...stages.where((s) => s.id == selected),
            ...stages.where((s) => s.id != selected),
          ].take(_rack.maxTappedStages).toList();
    final wanted = <int, _StageTap>{
      for (final s in picked)
        s.id: (
          filter: s.effect.filter!,
          instance: _rack.chain.tapInstance(s.id) ?? 0,
          both: s.id == selected || (stageTransfer(s.effect)?.reduces ?? false),
          spectrum: s.id == selected,
          taps: env.taps,
          settings: env.spectrum,
          view: env.view,
        ),
    };
    for (final id in _stages.keys.toList()) {
      final (tap, levels) = _stages[id]!;
      if (wanted[id] != tap) {
        levels.dispose();
        _stages.remove(id);
      }
    }
    for (final s in picked) {
      final tap = wanted[s.id]!;
      final (_, levels) = _stages[s.id] ??= (
        tap,
        StageLevels(
          taps: tap.taps,
          filter: tap.filter,
          instance: tap.instance,
          spectrum: tap.spectrum ? tap.settings : null,
          view: tap.view,
          sides: tap.both
              ? const {TapSide.pre, TapSide.post}
              : const {TapSide.post},
        ),
      );
      levels.effect = s.effect;
    }
  }

  /// The chain's input: before its first stage that plays (a stage
  /// switched off emits nothing). With none, bypassed or not, the
  /// output is the input, and the bridge reads it there.
  void _syncInput(RackEnvironment env) {
    final playing = _rack.playedChain;
    final at = playing.indexWhere((e) => e.enabled && e.filter != null);
    final first = at < 0
        ? null
        : (
            playing[at].filter!,
            _rack.chain.tapInstance(_rack.chain.stages[at].id) ?? 0,
            env.taps,
          );
    if (first == _inOf) return;
    _in?.dispose();
    _in = first == null
        ? null
        : StageLevels(
            taps: first.$3,
            filter: first.$1,
            instance: first.$2,
            sides: const {TapSide.pre},
          );
    _inOf = first;
  }

  /// The chain's output: after its last stage that plays, the meter among
  /// them. A stage without a tap at the end leaves the player's own output.
  void _syncOutput(RackEnvironment env) {
    final playing = _rack.playedChain;
    final at = playing.lastIndexWhere((e) => e.enabled);
    final last = at < 0 || playing[at].filter == null
        ? null
        : (
            playing[at].filter!,
            _rack.chain.tapInstance(_rack.chain.stages[at].id) ?? 0,
            env.taps,
          );
    if (last != _outOf) {
      _out?.dispose();
      _out = last == null
          ? null
          : StageLevels(
              taps: last.$3,
              filter: last.$1,
              instance: last.$2,
              sides: const {TapSide.post},
            );
      _outOf = last;
    }
    final played = last == null ? env.pcm : null;
    if (played != _playedOf) {
      _played?.dispose();
      _played = played == null ? null : StreamLevels(played);
      _playedOf = played;
    }
  }

  void _close() {
    for (final (_, levels) in _stages.values) {
      levels.dispose();
    }
    _stages.clear();
    _in?.dispose();
    _in = null;
    _inOf = null;
    _out?.dispose();
    _out = null;
    _outOf = null;
    _played?.dispose();
    _played = null;
    _playedOf = null;
    _loudnessSub?.cancel();
    _loudnessSub = null;
    _loudnessOf = null;
  }

  void dispose() {
    _close();
    _shown.dispose();
    _reading.dispose();
  }
}

/// What a stage's levels are made for: another of it needs new ones.
typedef _StageTap = ({
  AudioFilter filter,
  int instance,
  bool both,
  bool spectrum,
  TapSource taps,
  SpectrumSettings settings,
  SpectrumView view,
});

/// The board's loudness reading while the meter is on, null while off.
class _ShownReading extends ChangeNotifier
    implements ValueListenable<Loudness?> {
  _ShownReading(this._of, this._on) : _was = _on() {
    _of.addListener(notifyListeners);
  }

  final ValueNotifier<Loudness?> _of;
  final bool Function() _on;
  bool _was;

  void follow() {
    final on = _on();
    if (on != _was) notifyListeners();
    _was = on;
  }

  @override
  Loudness? get value => _on() ? _of.value : null;

  @override
  void dispose() {
    _of.removeListener(notifyListeners);
    super.dispose();
  }
}

/// The short-term figure of [_ShownReading].
class _ShortTerm implements ValueListenable<double?> {
  _ShortTerm(this._of);

  final ValueListenable<Loudness?> _of;

  @override
  double? get value => _of.value?.shortTerm;

  @override
  void addListener(VoidCallback l) => _of.addListener(l);

  @override
  void removeListener(VoidCallback l) => _of.removeListener(l);
}
