import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../ui/undo.dart';
import 'rack_controller.dart';

/// The rack's history: every change to the chain, its parameters
/// included, undoable with Ctrl+Z or the header's arrows. A run of
/// parameter changes (a slider dragged) is one entry.
class RackHistory {
  RackHistory(this._rack) {
    _look();
    _rack.addListener(_onRack);
  }

  /// How long the chain rests before a run of edits is one entry.
  static const Duration editRun = Duration(milliseconds: 600);

  /// The entries, to walk and to show.
  final stack = UndoStack(limit: 200);

  RackController _rack;
  RackController get rack => _rack;

  /// Follows another rack, with nothing to undo yet.
  set rack(RackController next) {
    if (next == _rack) return;
    _rack.removeListener(_onRack);
    _rack = next;
    _rack.addListener(_onRack);
    _look();
    stack.clear();
  }

  late List<AudioEffect> _last;

  /// The stages' ids as last seen: a move keeps the effects but not
  /// their order of ids, and is a step of its own.
  List<int> _lastIds = const [];
  Timer? _seal;

  /// The undos and redos under way: one that brings a file back ends later.
  int _replaying = 0;
  bool _disposed = false;

  /// The chain as a control was taken, and whether the hold has changed it.
  List<AudioEffect>? _gripFrom;
  bool _gripChanged = false;

  void _look() {
    _last = _rack.chain.effects;
    _lastIds = [for (final s in _rack.chain.stages) s.id];
  }

  /// A hold is an entry of its own, from its start to its end; one that
  /// leaves everything as it was is none.
  void _onGrip() {
    if (_rack.gripped == (_gripFrom != null)) return;
    _seal?.cancel();
    stack.seal();
    if (_rack.gripped) {
      _gripFrom = _last;
      _gripChanged = false;
      return;
    }
    if (_gripChanged && listEquals(_gripFrom, _last)) stack.discard();
    _gripFrom = null;
  }

  void _onRack() {
    _onGrip();
    final before = _last;
    final idsBefore = _lastIds;
    _look();
    final now = _last;
    if (listEquals(now, before) || _replaying > 0) return;
    // Values changed in the same stages: a run of them is one step. A
    // move, even of two stages alike, is not.
    final sameStages =
        before.length == now.length &&
        listEquals(_lastIds, idsBefore) &&
        [for (var i = 0; i < now.length; i++) before[i].filter == now[i].filter]
            .every((same) => same);
    stack.push(
      UndoEntry(
        label: sameStages ? 'Edit a stage' : 'Change the chain',
        undo: () => _restore(before),
        redo: () => _restore(now),
        coalesceKey: sameStages ? 'params' : null,
      ),
    );
    _seal?.cancel();
    if (_gripFrom != null) {
      _gripChanged = true;
    } else {
      _seal = Timer(editRun, stack.seal);
    }
  }

  void _restore(List<AudioEffect> effects) {
    // The open stages stay open, by their place in the chain: replacing
    // the chain gives every stage a new id.
    final stages = _rack.chain.stages;
    final open = [
      for (var i = 0; i < stages.length; i++)
        if (_rack.isExpanded(stages[i].id)) i,
    ];
    final focused = _rack.focused == null
        ? null
        : _rack.chain.indexOf(_rack.focused!);
    final rack = _rack;
    void done() {
      _replaying--;
      if (_disposed || rack != _rack) return;
      final now = _rack.chain.stages;
      for (final i in open) {
        if (i < now.length && i != focused) _rack.open(now[i].id);
      }
      if (focused != null && focused >= 0 && focused < now.length) {
        _rack.open(now[focused].id, only: true);
      }
      _look();
    }

    _replaying++;
    final wait = rack.replaceAll(effects);
    wait == null ? done() : unawaited(wait.whenComplete(done));
  }

  void dispose() {
    _disposed = true;
    _seal?.cancel();
    _rack.removeListener(_onRack);
    stack.dispose();
  }
}
