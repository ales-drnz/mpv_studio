import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_studio/features/console/command_history.dart';
import 'package:mpv_studio/features/console/console_runner.dart';

/// The lines run in the Console: Up and Down, and how each went.
void main() {
  test('Up and Down walk the lines, the one being typed kept', () {
    final h = CommandHistory()
      ..add('seek 30')
      ..add('stop');
    expect(h.recall(-1, 'draft'), 'stop');
    expect(h.recall(-1, 'stop'), 'seek 30');
    expect(h.recall(-1, 'seek 30'), isNull);
    expect(h.recall(1, 'seek 30'), 'stop');
    expect(h.recall(1, 'stop'), 'draft');
    expect(h.recall(1, 'draft'), isNull);
  });

  test('each line once, the newest kept', () {
    final h = CommandHistory(max: 2)
      ..add('a')
      ..add('b')
      ..add('a')
      ..add('c');
    expect(h.recall(-1, ''), 'c');
    expect(h.recall(-1, ''), 'a');
    expect(h.recall(-1, ''), isNull);
  });

  test('a run says how it went, newest first', () {
    final at = DateTime(2026);
    final h = CommandHistory(max: 2)
      ..record('stop', at, const [])
      ..record('get x', at, const [
        ConsoleResult.output('one'),
        ConsoleResult.error('two'),
      ])
      ..record('nope', at, const [ConsoleResult.error('unknown')]);
    expect(h.runs.map((r) => r.line), ['nope', 'get x']);
    expect(h.runs.map((r) => r.ok), [false, false]);
    expect(h.runs[1].summary, 'one (+1 lines)');
  });

  test('pins turn on and off', () {
    final h = CommandHistory()..togglePin('a');
    expect(h.pinned, ['a']);
    h.togglePin('a');
    expect(h.pinned, isEmpty);
  });
}
