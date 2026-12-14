import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_studio/features/console/log_search.dart';
import 'package:mpv_studio/features/console/widgets/console_log_view.dart';

/// The Console's search: a text or an expression, compiled once and
/// matched in the module and the message of every line.
void main() {
  ConsoleLine line(String text) => ConsoleLine(ConsoleLineKind.log, text);

  test('each search has its own pattern', () {
    const s = LogSearch('ao', regex: true);
    expect(s.pattern!.pattern, 'ao');
    expect(s.copyWith(query: 'af').pattern!.pattern, 'af');
    expect(s.copyWith(caseSensitive: true).pattern!.isCaseSensitive, isTrue);
  });

  test('a text query is taken as it is, without case', () {
    const s = LogSearch('A.B');
    expect(s.rangesIn('xa.b axb'), hasLength(1));
    expect(const LogSearch('[', regex: true).invalid, isTrue);
    expect(const LogSearch('[').invalid, isFalse);
  });

  test('a pattern matching everything stops at the most hits', () {
    final lines = [for (var i = 0; i < 3000; i++) line('abcdef')];
    final hits = const LogSearch('.', regex: true).matchesIn(lines);
    expect(hits, hasLength(LogSearch.most));
    expect(hits.first.line, 0);
  });
}
