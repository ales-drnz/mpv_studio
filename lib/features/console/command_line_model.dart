import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import 'command_catalog.dart';
import 'command_history.dart';
import 'completion_engine.dart';
import 'console_reference.dart';

/// The Console's command line: what is typed, the completion at the
/// caret, the lines recalled, and the keys that move among them.
class CommandLineModel extends ChangeNotifier {
  CommandLineModel(PlayerApi player, {required this.reference, int max = 200})
    : _completion = CompletionEngine(player)..warmUp(),
      history = CommandHistory(max: max);

  final CompletionEngine _completion;

  /// Follows the word under the caret.
  final ConsoleReference reference;
  final CommandHistory history;

  final input = TextEditingController();
  late final FocusNode focus = FocusNode(onKeyEvent: _onKey);

  CompletionResult _result = CompletionResult.empty;
  CompletionResult get result => _result;

  int _selected = 0;
  int get selected => _selected;

  int _computeSeq = 0;
  bool _disposed = false;

  /// Whether the popup came from typing: then Up and Down move in it.
  /// A popup from a click or a recalled line leaves them to the history.
  bool _typed = false;

  bool get _open => _result.suggestions.isNotEmpty;

  /// The command whose arguments are being typed.
  MpvCommand? get active => _completion.activeCommand(input.text);

  int get _caret => input.selection.baseOffset < 0
      ? input.text.length
      : input.selection.baseOffset;

  /// The argument the caret is in: -1 on the command, then 0, 1…
  int get argument {
    final at = _caret;
    final words = commandWords(input.text);
    final i = words.indexWhere((t) => t.start <= at && at <= t.end);
    return (i >= 0 ? i : words.where((t) => t.end < at).length) - 1;
  }

  /// The rest of the suggestion picked, after what is typed.
  String get ghost {
    if (!_open) return '';
    final insert = _picked!.insertText;
    final typed = _result.tokenSoFar;
    if (input.selection.baseOffset != _result.tokenEnd) return '';
    if (!insert.toLowerCase().startsWith(typed.toLowerCase())) return '';
    return insert.substring(typed.length);
  }

  Suggestion? get _picked {
    final list = _result.suggestions;
    return list.isEmpty ? null : list[_selected.clamp(0, list.length - 1)];
  }

  // ---- completion ---------------------------------------------------

  /// The field was clicked, or changed as [typed].
  void touched({required bool typed}) {
    _typed = typed;
    _recompute();
  }

  Future<void> _recompute({
    bool acceptSingle = false,
    VoidCallback? onNone,
  }) async {
    final text = input.text;
    final cursor = _caret;
    final seq = ++_computeSeq;
    // Empty input is valid: it lists every command.
    final result = await _completion.compute(text, cursor);
    if (_disposed || seq != _computeSeq) return; // a newer keystroke won
    reference.readGists(result.suggestions);
    _follow(text, cursor, result);
    if (onNone != null && result.suggestions.isEmpty) {
      onNone();
      return;
    }
    _result = result;
    if (acceptSingle && result.suggestions.length == 1) {
      accept(0);
      return;
    }
    if (_selected >= result.suggestions.length || _selected < 0) {
      _selected = 0;
    }
    notifyListeners();
  }

  void _follow(String text, int cursor, CompletionResult result) {
    final list = result.suggestions;
    reference.follow(
      referenceSubject(
        text,
        cursor,
        list.isEmpty ? null : list[_selected.clamp(0, list.length - 1)],
      ),
      () => active,
    );
  }

  void close() {
    if (_result.isEmpty) return;
    _result = CompletionResult.empty;
    _selected = 0;
    notifyListeners();
  }

  /// A tap outside the field and the popup: close the popup and drop the
  /// focus.
  void dismiss() {
    close();
    if (focus.hasFocus) focus.unfocus();
  }

  void _moveSelection(int delta) {
    _selected = (_selected + delta) % _result.suggestions.length;
    _follow(input.text, input.selection.baseOffset, _result);
    notifyListeners();
  }

  void accept(int index) {
    final s = _result.suggestions[index];
    final text = input.text;
    // Values usually end the line; commands and properties get a space so
    // the next argument can be typed (or completed) straight away.
    final trailing = s.kind == SuggestionKind.value ? '' : ' ';
    final before =
        '${text.substring(0, _result.tokenStart)}${s.insertText}$trailing';
    input.value = TextEditingValue(
      text: '$before${text.substring(_result.tokenEnd)}',
      selection: TextSelection.collapsed(offset: before.length),
    );
    focus.requestFocus();
    _recompute();
  }

  // ---- lines put in -------------------------------------------------

  /// Puts [line] in the field to edit or run, the caret after it.
  void put(String line) {
    history.leave();
    _show(line);
    focus.requestFocus();
  }

  void _recall(int delta) {
    if (history.recall(delta, input.text) case final line?) _show(line);
  }

  /// The hint and the Reference follow a line put in the field.
  void _show(String line) {
    input.value = TextEditingValue(
      text: line,
      selection: TextSelection.collapsed(offset: line.length),
    );
    _typed = false;
    _recompute();
  }

  /// Takes [line] as run: into the history, the field empty for the next.
  void sent(String line) {
    history.add(line);
    input.clear();
    close();
    focus.requestFocus();
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.tab) {
      if (HardwareKeyboard.instance.isShiftPressed) {
        return KeyEventResult.ignored;
      }
      if (_open) {
        accept(_selected);
      } else if (input.text.trim().isEmpty) {
        // An empty line has nothing to complete: Tab moves on.
        node.nextFocus();
      } else {
        // Nothing to complete: Tab moves on, like everywhere else.
        _recompute(acceptSingle: true, onNone: node.nextFocus);
      }
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.escape && _open) {
      close();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.enter && _open) {
      // Enter runs the line; the suggestions are not picked by it.
      close();
      return KeyEventResult.ignored;
    }
    final inPopup = _open && _typed;
    if (key == LogicalKeyboardKey.arrowDown) {
      inPopup ? _moveSelection(1) : _recall(1);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowUp) {
      inPopup ? _moveSelection(-1) : _recall(-1);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.space &&
        HardwareKeyboard.instance.isControlPressed) {
      // The full list on demand, to move through with the arrows.
      touched(typed: true);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  void dispose() {
    _disposed = true;
    input.dispose();
    focus.dispose();
    super.dispose();
  }
}
