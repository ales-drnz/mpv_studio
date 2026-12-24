import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../shell/status_notes.dart';
import '../../ui/undo.dart';
import 'setting_values.dart';
import 'settings_catalog.dart';
import 'settings_scope.dart';

/// The changes made in Settings. The rows write straight to the player, so
/// what changed is read back: every [check] compares each value with the
/// last one seen, records a change for undo and says it in the status bar.
class SettingsHistory {
  SettingsHistory({
    required SettingsScope scope,
    required this.write,
    required this.onChanged,
    DateTime Function()? clock,
  }) : _scope = scope,
       _clock = clock ?? DateTime.now {
    for (final MapEntry(:key, :value) in kSettingValues.entries) {
      _seen[key] = value.read(scope);
    }
    undo.addListener(_noteFollows);
  }

  SettingsScope _scope;

  set scope(SettingsScope v) => _scope = v;

  /// Sets the setting of an id to a value, as its row does.
  final void Function(String id, Object? value) write;

  /// Told once for each [check] that found a change.
  final VoidCallback onChanged;
  final DateTime Function() _clock;

  final undo = UndoStack(limit: 200);
  final _seen = <String, Object?>{};
  Timer? _seal;
  bool _disposed = false;

  /// Undo and redo write a value the player shows a moment later: until
  /// it does (or [_settle] passes) the check leaves that row alone, so the
  /// old value is not taken for a new change.
  final _writes = <String, ({Object? value, DateTime until})>{};
  static const _settle = Duration(seconds: 2);

  /// The note this history showed, and the entry its Undo takes back.
  StatusNotes? _notes;
  StatusNote? _note;
  UndoEntry? _noted;

  /// Reads every value. What changed while Settings is not [shown] (the
  /// transport's shuffle, the speed) is not its to record or to say.
  void check({required bool shown, StatusNotes? notes}) {
    var changed = false;
    for (final MapEntry(key: id, :value) in kSettingValues.entries) {
      final now = value.read(_scope);
      if (_writes[id] case final w?) {
        final landed = sameSettingValue(now, w.value);
        if (!landed && _clock().isBefore(w.until)) continue;
        _writes.remove(id);
        // Never landed (refused): the value stays as the player has it.
        if (!landed) {
          _seen[id] = now;
          continue;
        }
      }
      final before = _seen[id];
      if (sameSettingValue(now, before)) continue;
      _seen[id] = now;
      if (!shown) continue;
      changed = true;
      _record(
        id,
        '${SettingsCatalog.byId(id)!.title} '
        '${describeChange(value.show(before), value.show(now))}',
        before: before,
        now: now,
        notes: notes,
      );
    }
    if (changed) onChanged();
  }

  void _record(
    String id,
    String label, {
    required Object? before,
    required Object? now,
    required StatusNotes? notes,
  }) {
    undo.push(
      UndoEntry(
        label: label,
        undo: () => _put(id, before),
        redo: () => _put(id, now),
        coalesceKey: id,
      ),
    );
    _seal?.cancel();
    _seal = Timer(const Duration(milliseconds: 700), undo.seal);
    final pushed = undo.latest;
    notes?.show(
      label,
      onUndo: () {
        // Only this change, and only while it is still the latest.
        if (!_disposed && identical(undo.latest, pushed)) undo.undo();
      },
    );
    _notes = notes;
    _note = notes?.note;
    _noted = pushed;
  }

  void _put(String id, Object? v) {
    _seen[id] = v;
    _writes[id] = (value: v, until: _clock().add(_settle));
    write(id, v);
  }

  /// The note goes once its change is no longer the one to undo (undone
  /// from the toolbar, or with Ctrl+Z).
  void _noteFollows() {
    if (_noted == null || identical(undo.latest, _noted)) return;
    _noted = null;
    _dropNote();
  }

  void _dropNote() {
    if (_note != null && identical(_notes?.note, _note)) _notes!.clear();
    _note = null;
  }

  void dispose() {
    _disposed = true;
    _seal?.cancel();
    // The note's Undo is this history's: it goes with it.
    _dropNote();
    undo.dispose();
  }
}

/// "60 → 30 s": the unit once when both share it.
String describeChange(String from, String to) {
  final unit = RegExp(r'\s(\S+)$');
  final a = unit.firstMatch(from)?.group(1);
  if (a != null && a == unit.firstMatch(to)?.group(1)) {
    return '${from.substring(0, from.length - a.length - 1)} → $to';
  }
  return '$from → $to';
}
