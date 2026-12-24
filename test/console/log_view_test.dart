import 'package:flutter/services.dart' show TextRange;
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/features/console/console_line.dart';
import 'package:mpv_studio/features/console/log_search.dart';
import 'package:mpv_studio/features/console/log_view.dart';

/// The Console's log without its page: what shows, the hits, the counts
/// and the lines picked.
void main() {
  ConsoleLine line(
    String text, {
    LogLevel level = LogLevel.info,
    String module = 'ao',
  }) => ConsoleLine(ConsoleLineKind.log, text, level: level, prefix: module);

  late LogView log;
  setUp(() {
    log = LogView()
      ..addAll([
        line('opened pipewire'),
        line('buffer empty', level: LogLevel.warn),
        line('gone', level: LogLevel.fatal, module: 'stream'),
        line('chatter', level: LogLevel.debug, module: 'demux'),
        const ConsoleLine(ConsoleLineKind.input, 'get volume'),
      ]);
  });
  List<String> texts() => [for (final l in log.shown.lines) l.text];

  test('the level is a threshold; one alone counts fatal with errors', () {
    expect(texts(), ['opened pipewire', 'buffer empty', 'gone', 'get volume']);
    log.level = LogLevel.warn;
    expect(texts(), ['buffer empty', 'gone', 'get volume']);
    log.only = LogLevel.error;
    expect(texts(), ['gone', 'get volume']);
    log
      ..only = null
      ..level = LogLevel.off;
    expect(texts(), ['get volume']);
  });

  test('the counts and the modules are of every line', () {
    log.level = LogLevel.off;
    expect(log.counts, {
      LogLevel.info: 1,
      LogLevel.warn: 1,
      LogLevel.error: 1,
      LogLevel.debug: 1,
    });
    expect(log.moduleNames, ['ao', 'console', 'demux', 'stream']);
    log.add(line('more'));
    expect(log.counts[LogLevel.info], 2);
  });

  test('the modules picked show alone', () {
    log.modules = {'stream'};
    expect(texts(), ['gone']);
  });

  test('the search marks, and hides only when asked', () {
    log.search = const LogSearch('e');
    expect(texts(), hasLength(4));
    log
      ..search = const LogSearch('pipe')
      ..onlyMatching = true;
    expect(texts(), ['opened pipewire']);
    expect(log.shown.byLine[0], [
      const LogMatch(0, LogField.message, TextRange(start: 7, end: 11)),
    ]);
  });

  test('the hit goes round, and stays on its line as others drop off', () {
    final small = LogView(max: 3)
      ..addAll([line('a1'), line('a2'), line('a3')])
      ..search = const LogSearch('a', caseSensitive: true)
      ..modules = null;
    // The module matches too: the hits alternate "ao" and the text.
    expect(small.shown.matches, hasLength(6));
    expect(small.step(-1), 2);
    expect(small.step(1), 0);
    expect(small.step(1), 0);
    expect(small.step(1), 1);
    final on = small.shown.lines[1];
    small.add(line('a4'));
    expect(small.shown.lines[small.shown.current!.line], same(on));
    small.search = const LogSearch('nothing');
    expect(small.step(1), isNull);
  });

  test('cleared lines come back before those that came since', () {
    final cleared = log.clear();
    expect(log.isEmpty, isTrue);
    log
      ..add(line('new'))
      ..restore(cleared);
    expect(texts().first, 'opened pipewire');
    expect(texts().last, 'new');
  });

  test('picking: a run with extend, the only one again drops it', () {
    log.pick(2);
    log.pick(0, extend: true);
    expect(log.selection, (0, 2));
    expect(log.picked, hasLength(3));
    log.pick(1);
    expect(log.selection, (1, 1));
    log.pick(1);
    expect(log.selection, isNull);
    expect(log.picked, isEmpty);
  });

  test('picking by touch: the lines between, the first drops them', () {
    log
      ..pickByTouch(1)
      ..pickByTouch(3);
    expect(log.selection, (1, 3));
    log.pickByTouch(1);
    expect(log.selection, isNull);
  });

  test('a picked line that is filtered away is not picked', () {
    log
      ..pick(0)
      ..level = LogLevel.warn;
    expect(log.selection, isNull);
  });

  test('what shows is worked out once for each change', () {
    expect(log.shown, same(log.shown));
    final before = log.shown;
    log.add(line('x'));
    expect(log.shown, isNot(same(before)));
  });
}
