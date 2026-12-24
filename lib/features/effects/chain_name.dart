import 'package:flutter/foundation.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import 'chain_library.dart';
import 'rack_controller.dart';

/// The name of the chain the rack plays: the saved chain it came from,
/// or null while it is untitled. [follow] keeps it on the rack.
class ChainName {
  ChainName(this._rack, this.library) {
    _start();
  }

  RackController _rack;

  /// Where the chains are saved; none without.
  ChainLibrary? library;

  String? _name;
  String? get value => _name;

  /// The chain as last seen, and its stages' ids.
  List<AudioEffect> _was = const [];
  Set<int> _wasIds = const {};

  /// Chains shown before, with the name each had then, the latest last:
  /// an undo that brings one back brings its name back.
  final _namesOf = <(List<AudioEffect>, String?)>[];

  set rack(RackController next) {
    if (next == _rack) return;
    _rack = next;
    _namesOf.clear();
    _start();
  }

  void _start() {
    _look();
    // A chain that is none of the saved ones is untitled.
    _name = _matching();
  }

  void _look() {
    _was = _rack.chain.effects;
    _wasIds = {for (final s in _rack.chain.stages) s.id};
  }

  Map<String, List<AudioEffect>> get _chains => library?.chains ?? const {};

  /// The names saved, in their order.
  List<String> get saved => _chains.keys.toList();

  /// Whether the chain is not as it was saved: changed since, or never
  /// saved at all.
  bool get modified {
    if (_name == null) return !_rack.chain.isEmpty;
    final kept = _chains[_name];
    return kept != null && !listEquals(kept, _rack.chain.effects);
  }

  /// Follows a change of the rack. An edit keeps the name. A chain
  /// replaced whole (loaded, pasted, an undo) takes the name of the
  /// saved chain it is, else the name it had when last shown, else
  /// keeps it when only values changed, else is untitled.
  void follow() {
    final now = _rack.chain.effects;
    if (listEquals(now, _was)) return;
    final was = _was;
    final wasIds = _wasIds;
    _look();
    final replaced =
        _wasIds.isNotEmpty &&
        wasIds.isNotEmpty &&
        !_wasIds.any(wasIds.contains);
    final reshaped = !_sameFilters(was, now);
    if (replaced || reshaped) {
      _namesOf.add((was, _name));
      if (_namesOf.length > 64) _namesOf.removeAt(0);
    }
    final match = _matching();
    // Stages into an empty rack: a saved chain loaded, or the first added.
    if (was.isEmpty && match != null) {
      _name = match;
      return;
    }
    if (!replaced) return;
    if (match != null) {
      _name = match;
      return;
    }
    for (final (fx, name) in _namesOf.reversed) {
      if (listEquals(fx, now)) {
        _name = name != null && _chains.containsKey(name) ? name : null;
        return;
      }
    }
    if (reshaped) _name = null;
  }

  /// Follows a change of the library: a chain deleted there takes its
  /// name with it.
  void followLibrary() {
    if (_name != null && !_chains.containsKey(_name)) _name = _matching();
  }

  /// The saved chain the rack plays now, if any: the one named now
  /// first.
  String? _matching() {
    final now = _rack.chain.effects;
    if (_name case final n? when listEquals(_chains[n], now)) return n;
    for (final e in _chains.entries) {
      if (listEquals(e.value, now)) return e.key;
    }
    return null;
  }

  static bool _sameFilters(List<AudioEffect> a, List<AudioEffect> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].filter != b[i].filter) return false;
    }
    return true;
  }

  /// Plays the chain saved as [name].
  void load(String name) {
    final chain = _chains[name];
    if (chain == null) return;
    _rack.replaceAll(chain);
    _name = name;
  }

  /// Plays the saved chain [by] places from this one, round the end.
  void step(int by) {
    final names = saved;
    if (names.isEmpty) return;
    final at = _name == null ? -1 : names.indexOf(_name!);
    load(names[(at + by) % names.length]);
  }

  /// Saves the chain as [text], its name from now on. Returns the name
  /// taken, or null for a blank one.
  String? saveAs(String text) {
    final name = text.trim();
    if (name.isEmpty) return null;
    library?.save(name, _rack.chain.effects);
    return _name = name;
  }

  /// Gives the saved chain the name in [text], keeping what it holds.
  /// Returns the two names, or null when there is nothing to rename or
  /// no new name.
  ({String from, String to})? rename(String text) {
    final library = this.library;
    final old = _name;
    final name = text.trim();
    if (library == null || old == null || name.isEmpty || name == old) {
      return null;
    }
    final kept = library.chains[old];
    if (kept == null) return null;
    library
      ..delete(old)
      ..save(name, kept);
    for (var i = 0; i < _namesOf.length; i++) {
      if (_namesOf[i].$2 == old) _namesOf[i] = (_namesOf[i].$1, name);
    }
    _name = name;
    return (from: old, to: name);
  }
}
