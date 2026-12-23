import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// One change that can be taken back.
class UndoEntry {
  const UndoEntry({
    required this.label,
    required this.undo,
    required this.redo,
    this.coalesceKey,
  });

  /// What the change did, said after "Undo" and "Redo" ("Removed 2
  /// tracks", "Gain 4.5 dB").
  final String label;
  final VoidCallback undo;
  final VoidCallback redo;

  /// Entries pushed one after another with the same key (a gain dragged
  /// in steps) become one: undo goes back to before the first, redo to
  /// after the last. [UndoStack.seal] ends the run.
  final Object? coalesceKey;
}

/// The app's undo history: a stack of [UndoEntry] with redo, which
/// replaces confirmation dialogs. Every destructive or bulk action runs at
/// once and pushes an entry; the status bar (a snackbar on phones) shows
/// the [latest] with an Undo button, and Ctrl+Z and Ctrl+Shift+Z walk the
/// history ([UndoShortcuts]).
///
/// One stack per document the user edits: the queue, the rack, the
/// settings. It keeps at most [limit] entries.
class UndoStack extends ChangeNotifier {
  UndoStack({this.limit = 100}) : assert(limit > 0);

  final int limit;
  final List<UndoEntry> _done = [];
  final List<UndoEntry> _undone = [];
  bool _sealed = true;
  bool _replaying = false;

  bool get canUndo => _done.isNotEmpty;
  bool get canRedo => _undone.isNotEmpty;

  /// The entry Undo would take back, or null.
  UndoEntry? get latest => _done.isEmpty ? null : _done.last;

  /// The entry Redo would apply again, or null.
  UndoEntry? get nextRedo => _undone.isEmpty ? null : _undone.last;

  /// Records a change that has already happened. A change made while an
  /// entry is being undone or redone (the callbacks themselves) is not
  /// recorded.
  void push(UndoEntry entry) {
    if (_replaying) return;
    _undone.clear();
    final top = latest;
    if (!_sealed &&
        top != null &&
        entry.coalesceKey != null &&
        entry.coalesceKey == top.coalesceKey) {
      _done[_done.length - 1] = UndoEntry(
        label: entry.label,
        undo: top.undo,
        redo: entry.redo,
        coalesceKey: entry.coalesceKey,
      );
    } else {
      _done.add(entry);
      if (_done.length > limit) _done.removeAt(0);
    }
    _sealed = entry.coalesceKey == null;
    notifyListeners();
  }

  /// Ends a run of coalescing entries: the next push starts a new entry
  /// even with the same key (a slider released, a field left).
  void seal() => _sealed = true;

  /// Forgets the latest entry without undoing it: what it did has been put
  /// back already (a drag given up with Escape).
  void discard() {
    if (_done.isEmpty) return;
    _done.removeLast();
    _sealed = true;
    notifyListeners();
  }

  /// Takes back the latest change; returns it, or null when there is none.
  UndoEntry? undo() {
    if (_done.isEmpty) return null;
    final entry = _done.last;
    // Moved only once it has worked: a callback that throws leaves the
    // history as it was.
    _replay(entry.undo);
    _done.removeLast();
    _undone.add(entry);
    _sealed = true;
    notifyListeners();
    return entry;
  }

  /// Applies the latest undone change again; returns it, or null.
  UndoEntry? redo() {
    if (_undone.isEmpty) return null;
    final entry = _undone.last;
    _replay(entry.redo);
    _undone.removeLast();
    _done.add(entry);
    _sealed = true;
    notifyListeners();
    return entry;
  }

  /// Forgets the history (a new document loaded).
  void clear() {
    if (_done.isEmpty && _undone.isEmpty) return;
    _done.clear();
    _undone.clear();
    _sealed = true;
    notifyListeners();
  }

  void _replay(VoidCallback action) {
    _replaying = true;
    try {
      action();
    } finally {
      _replaying = false;
    }
  }
}

/// Whether the keyboard focus is in an editable text field (not a
/// read-only one): app-wide shortcuts on keys that edit text stand aside
/// while it is.
bool isEditingText() {
  final focused = FocusManager.instance.primaryFocus?.context;
  if (focused == null) return false;
  final field = focused.widget is EditableText
      ? focused.widget as EditableText
      : focused.findAncestorWidgetOfExactType<EditableText>();
  return field != null && !field.readOnly;
}

/// Asks the nearest [UndoShortcuts] to undo.
class UndoIntent extends Intent {
  const UndoIntent();
}

/// Asks the nearest [UndoShortcuts] to redo.
class RedoIntent extends Intent {
  const RedoIntent();
}

/// Binds Ctrl+Z (Cmd+Z on Apple platforms) to undo and Ctrl+Shift+Z or
/// Ctrl+Y to redo on [stack], for the part of the app below it. A text
/// field with focus keeps those keys for its own text: the bindings stand
/// aside while one is being edited.
class UndoShortcuts extends StatelessWidget {
  const UndoShortcuts({super.key, required this.stack, required this.child});

  final UndoStack stack;
  final Widget child;

  static bool get _apple =>
      defaultTargetPlatform == TargetPlatform.macOS ||
      defaultTargetPlatform == TargetPlatform.iOS;

  @override
  Widget build(BuildContext context) {
    final apple = _apple;
    return Shortcuts(
      shortcuts: {
        SingleActivator(LogicalKeyboardKey.keyZ, control: !apple, meta: apple):
            const UndoIntent(),
        SingleActivator(
          LogicalKeyboardKey.keyZ,
          control: !apple,
          meta: apple,
          shift: true,
        ): const RedoIntent(),
        if (!apple)
          const SingleActivator(LogicalKeyboardKey.keyY, control: true):
              const RedoIntent(),
      },
      child: Actions(
        actions: {
          UndoIntent: _StackAction<UndoIntent>(
            () => stack.canUndo,
            () => stack.undo(),
          ),
          RedoIntent: _StackAction<RedoIntent>(
            () => stack.canRedo,
            () => stack.redo(),
          ),
        },
        child: child,
      ),
    );
  }
}

class _StackAction<T extends Intent> extends ContextAction<T> {
  _StackAction(this._can, this._run);

  final bool Function() _can;
  final void Function() _run;

  @override
  bool isEnabled(T intent, [BuildContext? context]) =>
      !isEditingText() && _can();

  // Disabled, the key falls through to the text field's own undo.
  @override
  bool consumesKey(T intent) => !isEditingText();

  @override
  Object? invoke(T intent, [BuildContext? context]) {
    _run();
    return null;
  }
}
