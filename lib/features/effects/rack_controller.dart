import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../studio/app_settings.dart';
import 'impulse_stages.dart';
import 'rack_catalog.dart';
import 'rack_chain.dart';
import 'runtime_params.dart';

/// Where the rack's chain plays: the player, or a fake in tests.
abstract interface class EffectsEngine {
  /// The chain the engine holds now.
  List<AudioEffect> get current;

  /// The chain, on every change: the rack's own writes, rollbacks after a
  /// refused write, and writes from elsewhere.
  Stream<List<AudioEffect>> get changes;

  /// Plays [effects]. Throws [MpvCommandException] when mpv refuses them,
  /// with [current] back on the last chain it accepted.
  Future<void> apply(List<AudioEffect> effects);
}

/// [EffectsEngine] over a [PlayerApi].
class PlayerEffectsEngine implements EffectsEngine {
  final PlayerApi player;
  const PlayerEffectsEngine(this.player);

  @override
  List<AudioEffect> get current => player.state.settings.audioEffects;

  @override
  Stream<List<AudioEffect>> get changes => player.stream.audioEffects;

  @override
  Future<void> apply(List<AudioEffect> effects) =>
      player.setAudioEffects(effects);
}

/// The state behind the Signal chain rack: the user's ordered chain, the
/// global bypass, which stages are open (in the order they were opened),
/// and the last error. The player
/// stays the source of truth: the rack writes through [EffectsEngine.apply]
/// and follows what the engine reports.
///
/// Slider drags call [edit] with `live: true`: the rack shows the value
/// at once and, when the change moves only options the running graph
/// takes live ([changesLive]), sends the chain at most once per
/// [throttle], so the drag is heard as it moves. Any other drag (an
/// equalizer band, a loudnorm target) would rebuild the filter on every
/// write, so it waits for [flush], which sends the last value on release.
///
/// When mpv refuses a chain, the rack goes back to the last chain mpv
/// accepted and [error] says why.
///
/// The rack's [bypass] is the app's only FX bypass: the mini-player
/// toggle and the Engine panel use it too, through the rack the studio
/// owns ([forSettings]).
class RackController extends ChangeNotifier {
  RackController(
    this._engine, {
    this.throttle = const Duration(milliseconds: 40),
    this.maxTappedStages = 6,
    void Function(List<AudioEffect>)? onRecord,
    void Function(bool hold)? onHold,
  }) : _onRecord = onRecord,
       _onHold = onHold {
    _chain = RackChain.of(_engine.current);
    _accepted = _chain;
    _sub = _engine.changes.listen(_onEngine);
  }

  /// The rack of [player], recording its chain in [settings] and holding
  /// that record while bypassed. The studio creates one for the life of
  /// the app, so the bypass and the open stages survive leaving the page.
  factory RackController.forSettings(PlayerApi player, AppSettings settings) =>
      RackController(
        PlayerEffectsEngine(player),
        onRecord: settings.recordEffects,
        onHold: (hold) => settings.holdEffects = hold,
      );

  final EffectsEngine _engine;
  final void Function(List<AudioEffect>)? _onRecord;
  final void Function(bool hold)? _onHold;

  /// The shortest gap between two live writes.
  final Duration throttle;

  /// How many open stages get their before and after meters: libmpv taps
  /// at most eight stages at once across the process, so the stages
  /// opened last get them and the others say so.
  final int maxTappedStages;

  late final StreamSubscription<List<AudioEffect>> _sub;

  late RackChain _chain;

  /// The last chain mpv accepted, to go back to on a refusal.
  late RackChain _accepted;

  /// Whether that chain was accepted with every stage off, so nothing is
  /// known of the stages themselves.
  bool _acceptedMuted = false;

  bool _bypass = false;
  String? _error;

  /// How often the chain was replaced whole.
  int _replaced = 0;

  /// The open stages, oldest first (a set literal keeps insertion order).
  final Set<int> _expanded = {};

  Timer? _throttleTimer;
  bool _dirty = false;
  int _inFlight = 0;
  int _seq = 0;
  int _acceptedSeq = 0;
  bool _disposed = false;

  RackChain get chain => _chain;
  bool get bypass => _bypass;
  bool get meterOn => _chain.meterOn;

  /// A readable message for the last refused chain, until [clearError].
  String? get error => _error;

  bool isExpanded(int id) => _expanded.contains(id);

  /// The stage opened last that is still open: the one a detail pane
  /// shows when the rack edits one stage at a time.
  int? get focused => _expanded.isEmpty ? null : _expanded.last;

  /// The user's stages as the engine plays them for the current state.
  List<AudioEffect> get playedChain =>
      _bypass ? _chain.bypassed : _chain.effects;

  /// The list the engine plays: [playedChain], then the app's own [tail].
  List<AudioEffect> get engineChain => [...playedChain, ...tail];

  // ---- The app's own stages --------------------------------------------

  /// What the app plays after the user's chain to compare or to listen,
  /// never a part of it: not shown as a stage, not saved, not a step of
  /// the history.
  List<AudioEffect> get tail => [?_band, ?_trim?.call()];

  /// The band listened to alone, as the filter that lets it through.
  AudioEffect? get band => _band;
  AudioEffect? _band;

  /// Lets only [filter]'s band through, after the chain; null for all.
  void listenTo(AudioEffect? filter) {
    if (filter == _band) return;
    _band = filter;
    notifyListeners();
    pushTail();
  }

  /// The gain that ends the chain while two sides are compared, asked for
  /// at every write, so it lands with the change it belongs to.
  set trim(AudioEffect? Function()? next) {
    _trim = next;
    pushTail();
  }

  AudioEffect? Function()? _trim;

  /// Sends the [tail] as it is now. A drag waiting for its release takes
  /// it along then.
  void pushTail() {
    if (_disposed || (_dirty && _throttleTimer == null)) return;
    if (_inFlight == 0 && listEquals(_engine.current, engineChain)) return;
    _push();
  }

  /// Whether the engine plays something other than the user's chain:
  /// what is saved is then the rack's word, not the engine's.
  bool _held = false;

  void _hold() {
    final now = _bypass || tail.isNotEmpty;
    if (now && !_held) {
      _held = true;
      _onHold?.call(true);
    }
    if (_held) _onRecord?.call(_chain.effects);
  }

  /// Gives the saving back once the engine plays the chain itself.
  void _release() {
    if (!_held || _bypass || tail.isNotEmpty) return;
    _onRecord?.call(_chain.effects);
    _held = false;
    _onHold?.call(false);
  }

  // ---- Edits ----------------------------------------------------------

  /// Replaces stage [id] with [effect]. With [live] the write is throttled,
  /// for a control that moves continuously; call [flush] when it stops.
  void edit(int id, AudioEffect effect, {bool live = false}) {
    final old = _chain.stage(id)?.effect;
    if (old == null) return;
    final next = _chain.replace(id, effect);
    if (live && !changesLive(old, effect)) {
      _wait(next);
    } else {
      _set(next, live: live);
    }
  }

  /// Shows [next] and keeps it for [flush] without sending it.
  void _wait(RackChain next) {
    if (next == _chain) return;
    _chain = next;
    if (_held) _onRecord?.call(_chain.effects);
    _throttleTimer?.cancel();
    _throttleTimer = null;
    _dirty = true;
    notifyListeners();
  }

  /// Whether a control is held: everything until [flush] is one step for
  /// the history, however long it rests on the way.
  bool get gripped => _gripped;
  bool _gripped = false;

  /// A control is taken: [flush] when it is let go.
  void grip() {
    if (_gripped) return;
    _gripped = true;
    notifyListeners();
  }

  /// Sends a pending live write now, and lets go of a held control.
  void flush() {
    if (_gripped) {
      _gripped = false;
      notifyListeners();
    }
    if (_throttleTimer == null && !_dirty) return;
    _throttleTimer?.cancel();
    _throttleTimer = null;
    _push();
  }

  void setEnabled(int id, bool on) => _set(_chain.setEnabled(id, on));

  /// Adds [effect], at the end or at [index], opens it and returns its id.
  /// A stage added after the meter goes before it, so the meter stays the
  /// last stage unless the user moves it.
  int add(AudioEffect effect, {int? index}) {
    final (next, id) = _chain.insert(effect, index: index ?? _chain.end);
    _expanded.add(id);
    _set(next);
    return id;
  }

  void remove(int id) {
    _expanded.remove(id);
    _set(_chain.remove(id));
  }

  /// Puts back [effect] at [index] (an undo of [remove]), open when
  /// [open], and returns its id; null when it was the meter and the
  /// chain has one again.
  int? putBack(AudioEffect effect, int index, {bool open = false}) {
    // The meter came back meanwhile: there is one meter, not two.
    if (isMeterStage(effect) && _chain.effects.any(isMeterStage)) return null;
    final (next, id) = _chain.insert(
      effect,
      index: index.clamp(0, _chain.length),
    );
    if (open) _expanded.add(id);
    _set(next);
    return id;
  }

  /// Swaps stage [id] for [effect] in its place, in one change (one
  /// undo step), and returns the new stage's id; null without [id].
  int? swap(int id, AudioEffect effect) {
    final index = _chain.indexOf(id);
    if (index < 0) return null;
    _expanded.remove(id);
    final (next, added) = _chain.remove(id).insert(effect, index: index);
    _expanded.add(added);
    _set(next);
    return added;
  }

  /// Plays [effects] as the whole chain (a saved chain loaded), every
  /// stage closed.
  ///
  /// A bundled response whose copy the system cleared is copied out
  /// again first, and a stage whose own file is gone comes in off.
  ///
  /// Null when the chain is in place already, else the wait for its files.
  Future<void>? replaceAll(List<AudioEffect> effects) {
    _expanded.clear();
    final turn = ++_replaced;
    if (!impulseFilesMissing(effects)) {
      _set(RackChain.of(effects));
      return null;
    }
    return restoreImpulseFiles(effects, onGone: _gone).then((back) {
      // A chain put in place meanwhile is the newer one.
      if (!_disposed && turn == _replaced) _set(RackChain.of(back));
    });
  }

  void _gone(String path) => reportError(
    'The file ${path.split(RegExp(r'[/\\]')).last} is gone: '
    'its stage is off.',
  );

  /// Copies stage [id] right after it and returns the copy's id.
  int? duplicate(int id) {
    final r = _chain.duplicate(id);
    if (r == null) return null;
    if (_expanded.contains(id)) _expanded.add(r.$2);
    _set(r.$1);
    return r.$2;
  }

  /// Moves the stage at [from] so it ends up at index [to].
  void move(int from, int to) => _set(_chain.move(from, to));

  void setMeter(bool on) => _set(_chain.withMeter(on));

  /// Starts the integrated reading of the meter over: it does when its
  /// stage is made anew, so the stage changes and changes back. The other
  /// stages play on.
  void restartMeter() {
    if (!meterOn || _disposed || _dirty) return;
    _inFlight++;
    unawaited(
      _engine
          .apply([
            for (final e in engineChain)
              // The target only moves the scale of a picture nobody sees.
              if (e is Ebur128Effect && isMeterStage(e))
                e.copyWith(target: e.target == 0 ? -1 : e.target + 1)
              else
                e,
          ])
          .catchError((Object _) {})
          .whenComplete(() {
            _inFlight--;
            if (!_disposed) _push();
          }),
    );
  }

  /// Plays the chain with every stage off (the meters stay on), or the
  /// chain again. The rack keeps showing and editing the chain meanwhile.
  ///
  /// The muted copy keeps the shape of the chain (the stage taps stay
  /// valid and the meter stays on), and AppSettings is held meanwhile, so
  /// what is saved is always the user's chain.
  void setBypass(bool on) {
    if (on == _bypass) return;
    _bypass = on;
    _throttleTimer?.cancel();
    _throttleTimer = null;
    notifyListeners();
    _push();
  }

  /// Whether the bypass would change what you hear: a stage other than
  /// the meter is switched on, or the bypass is already on.
  bool get canBypass =>
      _bypass || _chain.effects.any((e) => e.enabled && !isMeterStage(e));

  /// Opens stage [id] and makes it [focused]. With [only], every other
  /// stage closes: the detail layouts edit one stage at a time.
  void open(int id, {bool only = false}) {
    if (_chain.stage(id) == null) return;
    if (only) _expanded.clear();
    _expanded
      ..remove(id)
      ..add(id);
    notifyListeners();
  }

  /// Closes every open stage.
  void closeAll() {
    if (_expanded.isEmpty) return;
    _expanded.clear();
    notifyListeners();
  }

  /// Shows [message] as the rack's [error], for a failure next to the
  /// chain (a model file that could not be copied, a file picker error).
  void reportError(String message) {
    _error = message;
    _errorSeq = _seq;
    notifyListeners();
  }

  /// The last write sent when [error] was set: a later write the engine
  /// accepts clears it.
  int _errorSeq = 0;

  void clearError() {
    if (_error == null) return;
    _error = null;
    notifyListeners();
  }

  // ---- Engine ---------------------------------------------------------

  void _set(RackChain next, {bool live = false}) {
    if (next == _chain) return;
    _chain = next;
    if (_held) _onRecord?.call(_chain.effects);
    notifyListeners();
    if (live) {
      _dirty = true;
      if (_throttleTimer == null) {
        _push();
        _throttleTimer = Timer(throttle, _onThrottle);
      }
    } else {
      _throttleTimer?.cancel();
      _throttleTimer = null;
      _push();
    }
  }

  void _onThrottle() {
    _throttleTimer = null;
    if (_dirty) {
      _push();
      _throttleTimer = Timer(throttle, _onThrottle);
    } else if (_inFlight == 0) {
      _onEngine(_engine.current);
    }
  }

  void _push() {
    _dirty = false;
    _hold();
    final sent = _chain, muted = _bypass;
    final seq = ++_seq;
    _inFlight++;
    _engine
        .apply(engineChain)
        .then(
          (_) {
            if (seq > _acceptedSeq) {
              _acceptedSeq = seq;
              _accepted = sent;
              _acceptedMuted = muted;
            }
            _refused = 0;
            // The problem is behind: a chain sent after it played.
            if (_error != null && seq > _errorSeq && !_disposed) {
              _error = null;
              notifyListeners();
            }
          },
          onError: (Object e) {
            if (_disposed) return;
            _refused++;
            // Edited while bypassed, and refused when it had to play: the
            // edits stay and so does the bypass, for the user to mend it.
            final stays = _acceptedMuted && !_bypass;
            final after = stays
                ? 'It stays bypassed.'
                : 'Back to the last chain that played.';
            if (e is MpvCommandException) {
              _error = 'mpv refused the chain (${e.message}). $after';
            } else if (e is PlayerDisposedException) {
              return;
            } else if (e is ImpulseResponseException) {
              _error =
                  'A response file cannot be opened (${e.message}). $after';
            } else {
              _error = 'The chain could not be applied: $e';
            }
            _errorSeq = _seq;
            // A later write already replaced this one: it decides.
            if (seq == _seq) {
              _throttleTimer?.cancel();
              _throttleTimer = null;
              _dirty = false;
              if (stays) {
                _bypass = true;
                _hold();
              } else {
                _chain = _accepted;
              }
              if (_held) _onRecord?.call(_chain.effects);
            }
            notifyListeners();
          },
        )
        .whenComplete(() {
          _inFlight--;
          if (_disposed || _inFlight > 0 || _throttleTimer != null) return;
          _onEngine(_engine.current);
        });
  }

  void _onEngine(List<AudioEffect> fx) {
    // Our own writes in flight or held: their echoes are older than the
    // rack.
    if (_disposed || _inFlight > 0 || _throttleTimer != null || _dirty) {
      return;
    }
    if (listEquals(fx, engineChain)) {
      _release();
      return;
    }
    // Changed elsewhere. While bypassed the engine plays a copy, so the
    // rack's chain stays as the user left it.
    final own = _withoutTail(fx);
    if (!_bypass && !listEquals(own, _chain.effects)) {
      _chain = _chain.reconcile(own);
      _accepted = _chain;
      _expanded.removeWhere((id) => _chain.stage(id) == null);
      if (_held) _onRecord?.call(_chain.effects);
      notifyListeners();
    }
    // The app's own stages went with the change, or are behind it. Not
    // over and over when mpv refuses them.
    if (_refused < 2 && !listEquals(_tailOf(fx), tail)) _push();
  }

  /// How many writes in a row mpv refused.
  int _refused = 0;

  /// The stages at the end of [fx] that are the app's own.
  List<AudioEffect> _tailOf(List<AudioEffect> fx) {
    final mine = tail;
    final from = fx.length - mine.length;
    if (from < 0) return const [];
    for (final (i, e) in mine.indexed) {
      if (fx[from + i].filter != e.filter) return const [];
    }
    return fx.sublist(from);
  }

  List<AudioEffect> _withoutTail(List<AudioEffect> fx) =>
      fx.sublist(0, fx.length - _tailOf(fx).length);

  @override
  void dispose() {
    _disposed = true;
    _throttleTimer?.cancel();
    _sub.cancel();
    super.dispose();
  }
}
