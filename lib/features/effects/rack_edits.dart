import 'package:flutter/foundation.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import 'rack_catalog.dart';
import 'rack_chain.dart';
import 'rack_controller.dart';

/// A change just made to the rack: what the status line says of it, and
/// the way back its Undo takes.
///
/// The way back does nothing once the chain has moved on: Ctrl+Z may have
/// taken the change back already, or a later one is not the note's.
typedef RackEdit = ({String message, VoidCallback undo});

/// The place [n] of a stage, from 1, as the board writes it.
String placeText(int n) => n.toString().padLeft(2, '0');

/// Moves the stage at [from] to [to].
RackEdit moveStage(RackController rack, int from, int to) {
  final s = rack.chain.stages[from];
  rack.move(from, to);
  final after = rack.chain.effects;
  final place = rack.chain.shown.indexWhere((x) => x.id == s.id) + 1;
  return (
    message: isMeterStage(s.effect)
        ? 'Moved the meter tap'
        : 'Moved ${stageTitle(s.effect)} to ${placeText(place)}',
    undo: () {
      final at = rack.chain.indexOf(s.id);
      if (at >= 0 && listEquals(rack.chain.effects, after)) {
        rack.move(at, from);
      }
    },
  );
}

/// Every setting of stage [id] back to the filter's own, on or off as it
/// is; null for a stage with no settings of its own.
RackEdit? resetStage(RackController rack, int id) {
  final before = rack.chain.stage(id)?.effect;
  final d = before == null ? null : descriptorOf(before.filter);
  if (before == null || d == null) return null;
  rack.edit(id, d.setEnabled(d.create(), before.enabled));
  final after = rack.chain.stage(id)?.effect;
  return (
    message: '${stageTitle(before)} reset',
    undo: () {
      if (rack.chain.stage(id)?.effect == after) rack.edit(id, before);
    },
  );
}

/// Plays [chain], from the clipboard, in place of the rack's.
RackEdit pasteChain(RackController rack, List<AudioEffect> chain) {
  final before = rack.chain.effects;
  rack.replaceAll(chain);
  final after = rack.chain.effects;
  return (
    message: 'Pasted a chain of ${chain.length}',
    undo: () {
      if (listEquals(rack.chain.effects, after)) rack.replaceAll(before);
    },
  );
}

/// A stage just removed: where it was, its title, and the way back. That
/// one works whatever changed since, unless the chain already is what it
/// was.
typedef RemovedStage = ({int index, String title, VoidCallback undo});

/// Removes stage [id]; null when there is none.
RemovedStage? removeStage(RackController rack, int id) {
  final stage = rack.chain.stage(id);
  if (stage == null) return null;
  final index = rack.chain.indexOf(id);
  final before = rack.chain.effects;
  final open = rack.isExpanded(id);
  rack.remove(id);
  return (
    index: index,
    title: stageTitle(stage.effect),
    undo: () {
      if (listEquals(rack.chain.effects, before)) return;
      rack.putBack(stage.effect, index, open: open);
    },
  );
}

/// Where the meter tap measures: "at input" or "after 02"; empty without
/// one.
String meterPlace(RackChain chain) {
  final i = chain.meterIndex;
  if (i < 0) return '';
  final before = chain.shownBefore(i);
  return before == 0 ? 'at input' : 'after ${placeText(before)}';
}
