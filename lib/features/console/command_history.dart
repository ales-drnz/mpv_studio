import 'console_runner.dart';
import 'console_values.dart';

/// A line run in the Console, with how it went.
class HistoryItem {
  const HistoryItem({
    required this.line,
    required this.at,
    required this.ok,
    required this.summary,
  });

  final String line;
  final DateTime at;
  final bool ok;

  /// What it answered, in a few words.
  final String summary;
}

/// The lines run: each once for Up and Down, every run with how it went,
/// and the ones pinned.
class CommandHistory {
  CommandHistory({this.max = 200});

  /// The most lines and the most runs kept.
  final int max;

  final _lines = <String>[];

  /// Where Up and Down are: `_lines.length` is the line being typed.
  int _at = 0;

  /// The line being typed when Up went into the history, back on Down.
  String _draft = '';

  final _runs = <HistoryItem>[];
  final _pinned = <String>[];

  /// Newest first.
  List<HistoryItem> get runs => List.unmodifiable(_runs);
  List<String> get pinned => List.unmodifiable(_pinned);

  /// Keeps [line] as the newest to recall.
  void add(String line) {
    _lines
      ..remove(line)
      ..add(line);
    if (_lines.length > max) _lines.removeRange(0, _lines.length - max);
    leave();
  }

  /// Back to the line being typed.
  void leave() => _at = _lines.length;

  /// The line [delta] away, over [typed] in the field; null when there is
  /// none that way.
  String? recall(int delta, String typed) {
    final next = (_at + delta).clamp(0, _lines.length);
    if (next == _at) return null;
    if (_at == _lines.length) _draft = typed;
    _at = next;
    return next == _lines.length ? _draft : _lines[next];
  }

  /// Keeps how the run of [line] went.
  void record(String line, DateTime at, List<ConsoleResult> results) {
    final first = results.isEmpty ? 'done' : answerSummary(results.first);
    _runs.insert(
      0,
      HistoryItem(
        line: line,
        at: at,
        ok: !results.any((r) => r.kind == ConsoleResultKind.error),
        summary: results.length > 1
            ? '$first (+${results.length - 1} lines)'
            : first,
      ),
    );
    if (_runs.length > max) _runs.removeLast();
  }

  void togglePin(String line) {
    if (!_pinned.remove(line)) _pinned.add(line);
  }
}
