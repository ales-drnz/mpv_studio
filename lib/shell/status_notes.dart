import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../ui/undo.dart';

/// A short note at the right end of the status bar ("Removed 2 tracks
/// from the queue"), with an Undo when the change can be taken back.
@immutable
class StatusNote {
  const StatusNote(this.message, {this.onUndo, this.onGone, this.undoLabel});

  final String message;
  final VoidCallback? onUndo;

  /// What the undo button says when not "Undo" ("Restore previous
  /// settings").
  final String? undoLabel;

  /// Called when the note goes without its undo (replaced, timed out).
  final VoidCallback? onGone;
}

/// The status bar's note: a change said where the user's eye already
/// goes, instead of a toast over the page. It stays [lasts], then goes;
/// Undo (the button, or Ctrl+Z while it shows) takes the change back.
class StatusNotes extends ChangeNotifier {
  StatusNotes({this.lasts = const Duration(seconds: 8)});

  final Duration lasts;
  StatusNote? _note;
  Timer? _timer;

  StatusNote? get note => _note;

  /// Shows [message]; a [sticky] note stays until another replaces it.
  void show(
    String message, {
    VoidCallback? onUndo,
    VoidCallback? onGone,
    String? undoLabel,
    bool sticky = false,
  }) {
    _timer?.cancel();
    _note?.onGone?.call();
    _note = StatusNote(
      message,
      onUndo: onUndo,
      onGone: onGone,
      undoLabel: undoLabel,
    );
    _timer = sticky ? null : Timer(lasts, clear);
    notifyListeners();
  }

  /// Runs the note's undo and lets it go; false when it has none.
  bool undo() {
    final run = _note?.onUndo;
    if (run == null) return false;
    _timer?.cancel();
    _note = null;
    notifyListeners();
    run();
    return true;
  }

  void clear() {
    _timer?.cancel();
    _timer = null;
    final gone = _note;
    if (gone == null) return;
    _note = null;
    gone.onGone?.call();
    notifyListeners();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}

/// Hands the shell's [StatusNotes] down; none where there is no status
/// bar (a phone, which keeps its toasts).
class StatusNotesScope extends InheritedNotifier<StatusNotes> {
  const StatusNotesScope({
    super.key,
    required StatusNotes? notes,
    required super.child,
  }) : super(notifier: notes);

  static StatusNotes? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<StatusNotesScope>()?.notifier;

  /// [maybeOf] without listening.
  static StatusNotes? read(BuildContext context) =>
      context.getInheritedWidgetOfExactType<StatusNotesScope>()?.notifier;
}

/// The queue entries picked on the Queue page, for the side panel to
/// follow; empty for none.
class QueueSelection extends ValueNotifier<List<Media>> {
  QueueSelection() : super(const []);
}

class QueueSelectionScope extends InheritedNotifier<QueueSelection> {
  const QueueSelectionScope({
    super.key,
    required QueueSelection? selection,
    required super.child,
  }) : super(notifier: selection);

  static QueueSelection? maybeOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<QueueSelectionScope>()
      ?.notifier;

  static QueueSelection? read(BuildContext context) =>
      context.getInheritedWidgetOfExactType<QueueSelectionScope>()?.notifier;
}

/// Ctrl+Z (Cmd+Z) takes back the change the status bar's note offers to
/// undo, while it shows and no text is being edited; a page's own undo
/// history (the rack's) is nearer the focus and comes first.
class StatusNoteShortcuts extends StatelessWidget {
  const StatusNoteShortcuts({
    super.key,
    required this.notes,
    required this.child,
  });

  final StatusNotes notes;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final apple =
        defaultTargetPlatform == TargetPlatform.macOS ||
        defaultTargetPlatform == TargetPlatform.iOS;
    return Shortcuts(
      shortcuts: {
        SingleActivator(LogicalKeyboardKey.keyZ, control: !apple, meta: apple):
            const UndoIntent(),
      },
      child: Actions(
        actions: {UndoIntent: _NoteUndoAction(notes)},
        child: child,
      ),
    );
  }
}

class _NoteUndoAction extends Action<UndoIntent> {
  _NoteUndoAction(this.notes);

  final StatusNotes notes;

  @override
  bool isEnabled(UndoIntent intent) =>
      notes.note?.onUndo != null && !isEditingText();

  @override
  Object? invoke(UndoIntent intent) => notes.undo();
}
