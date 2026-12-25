import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import 'rack_chain.dart';

/// What the page remembers of each stage beside the chain itself: its
/// settings A and B, and the preset it last took.
class StageMemory {
  StageMemory(RackChain chain) {
    look(chain);
  }

  /// A and B of each stage: which one plays, and the other's setting.
  final _ab = <int, (int, AudioEffect)>{};
  final _presets = <int, String>{};

  /// The stages as last seen, to follow them when the chain is
  /// replaced whole (an undo gives every stage a new id).
  List<(int, AudioFilter?)> _seen = const [];

  /// Which of A (0) and B (1) stage [id] plays.
  int slotOf(int id) => _ab[id]?.$1 ?? 0;

  /// The setting of stage [id] that waits, once it has been compared.
  AudioEffect? waitingOf(int id) => _ab[id]?.$2;

  /// Every setting that waits, with its stage.
  Iterable<(int, AudioEffect)> get waiting => [
    for (final MapEntry(:key, :value) in _ab.entries) (key, value.$2),
  ];

  /// The preset stage [id] last took, if any.
  String? presetOf(int id) => _presets[id];

  void tookPreset(int id, String name) => _presets[id] = name;

  /// Turns stage [id], now set as [now], to [slot]: the setting to play,
  /// while [now] waits; null when that slot plays already. B starts as A
  /// is.
  AudioEffect? turnTo(int id, int slot, AudioEffect now) {
    final (current, other) = _ab[id] ?? (0, now);
    if (slot == current) return null;
    _ab[id] = (slot, now);
    return other;
  }

  /// Takes [chain] as it is, with no stage followed into it.
  void look(RackChain chain) =>
      _seen = [for (final s in chain.stages) (s.id, s.effect.filter)];

  /// Follows the stages into [chain]: where ids went and others came, the
  /// same filters in the same order are the same stages. Returns the new
  /// id of each one that changed it.
  Map<int, int> follow(RackChain chain) {
    final was = _seen;
    look(chain);
    final ids = {for (final (id, _) in _seen) id};
    final old = {for (final (id, _) in was) id};
    final gone = [
      for (final s in was)
        if (!ids.contains(s.$1)) s,
    ];
    final fresh = [
      for (final s in _seen)
        if (!old.contains(s.$1)) s,
    ];
    var from = 0;
    final moved = <int, int>{};
    for (final (id, filter) in gone) {
      final k = fresh.indexWhere((f) => f.$2 == filter, from);
      if (k < 0) continue;
      moved[id] = fresh[k].$1;
      from = k + 1;
    }
    for (final MapEntry(key: before, value: after) in moved.entries) {
      if (_ab.remove(before) case final v?) _ab[after] = v;
      if (_presets.remove(before) case final v?) _presets[after] = v;
    }
    return moved;
  }
}
