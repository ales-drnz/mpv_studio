import 'package:flutter/services.dart';

/// What a key does to the queue's list.
sealed class QueueKeyAction {
  const QueueKeyAction();
}

/// The key is the list's, but there is nothing to do now.
class NoQueueKey extends QueueKeyAction {
  const NoQueueKey();
}

class PickAllRows extends QueueKeyAction {
  const PickAllRows();
}

class ClearPicks extends QueueKeyAction {
  const ClearPicks();
}

class RemovePicks extends QueueKeyAction {
  const RemovePicks();
}

/// Moves the entry at [from] so that it ends up at [to].
class MoveEntry extends QueueKeyAction {
  const MoveEntry(this.from, this.to);
  final int from, to;
}

class SelectEntry extends QueueKeyAction {
  const SelectEntry(this.index);
  final int index;
}

class PlayEntry extends QueueKeyAction {
  const PlayEntry(this.index);
  final int index;
}

class RemoveEntry extends QueueKeyAction {
  const RemoveEntry(this.index);
  final int index;
}

class OpenEntryMenu extends QueueKeyAction {
  const OpenEntryMenu(this.index);
  final int index;
}

/// The keys held with another one.
typedef HeldKeys = ({bool control, bool alt, bool shift});

/// What [key] does in a queue of [count] entries that shows [rows], null
/// when the key is not the list's.
///
/// The arrows, Home and End move the [selected] entry among the rows
/// shown, Alt with an arrow moves the entry itself, Enter plays it and
/// Delete removes it, or the picked ones while [anyPicked]. A key
/// [onButton] of a row belongs to that button, but for the arrows. A
/// [repeated] key removes nothing.
QueueKeyAction? queueKeyAction(
  LogicalKeyboardKey key, {
  required HeldKeys held,
  required bool repeated,
  required bool onButton,
  required List<int> rows,
  required int count,
  required int? selected,
  required bool anyPicked,
  required bool filtering,
}) {
  if (rows.isEmpty) return null;
  // Where the selection is among the rows shown; -1 when it is hidden.
  final at = selected == null ? -1 : rows.indexOf(selected);
  if (key == LogicalKeyboardKey.keyA && held.control && !onButton) {
    return const PickAllRows();
  }
  if (anyPicked && key == LogicalKeyboardKey.escape) return const ClearPicks();
  if (anyPicked && key == LogicalKeyboardKey.delete && !repeated && !onButton) {
    return const RemovePicks();
  }
  final up = key == LogicalKeyboardKey.arrowUp;
  final down = key == LogicalKeyboardKey.arrowDown;
  if ((up || down) && held.alt) {
    // Reordering waits while a filter hides rows.
    if (selected == null || selected >= count || filtering) {
      return const NoQueueKey();
    }
    final to = (selected + (up ? -1 : 1)).clamp(0, count - 1);
    return to == selected ? const NoQueueKey() : MoveEntry(selected, to);
  }
  if (down) {
    return SelectEntry(
      at < 0 ? rows.first : rows[(at + 1).clamp(0, rows.length - 1)],
    );
  }
  if (up) {
    return SelectEntry(
      at < 0 ? rows.last : rows[(at - 1).clamp(0, rows.length - 1)],
    );
  }
  if (key == LogicalKeyboardKey.home) return SelectEntry(rows.first);
  if (key == LogicalKeyboardKey.end) return SelectEntry(rows.last);
  // Nothing runs on an entry the filter hides.
  if (selected == null || at < 0) return null;
  // Enter and Delete belong to a focused row button: Enter runs it.
  if (onButton) return null;
  if (key == LogicalKeyboardKey.enter ||
      key == LogicalKeyboardKey.numpadEnter) {
    return PlayEntry(selected);
  }
  // Delete only: Backspace is normal speed everywhere in the app. One
  // entry per press: a held key would remove from a selection that has
  // not caught up yet.
  if (key == LogicalKeyboardKey.delete) {
    return repeated ? const NoQueueKey() : RemoveEntry(selected);
  }
  if (key == LogicalKeyboardKey.contextMenu ||
      (key == LogicalKeyboardKey.f10 && held.shift)) {
    return OpenEntryMenu(selected);
  }
  return null;
}
