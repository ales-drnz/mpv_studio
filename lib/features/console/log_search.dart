import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show TextRange;

import 'widgets/console_log_view.dart';

/// Where a search hit is in a line: its module or its message.
enum LogField { module, message }

/// One hit of a [LogSearch]: the [line] (an index in the lines searched),
/// the [field] and the [range] in it.
@immutable
class LogMatch {
  const LogMatch(this.line, this.field, this.range);

  final int line;
  final LogField field;
  final TextRange range;

  @override
  bool operator ==(Object other) =>
      other is LogMatch &&
      other.line == line &&
      other.field == field &&
      other.range == range;

  @override
  int get hashCode => Object.hash(line, field, range);
}

/// The Console's search: a text or a regular expression, matched with or
/// without case in the module and the message of every line. It finds;
/// it does not filter (the ⋯ menu's "Only matching lines" does).
@immutable
class LogSearch {
  const LogSearch(this.query, {this.caseSensitive = false, this.regex = false});

  static const none = LogSearch('');

  final String query;
  final bool caseSensitive;
  final bool regex;

  bool get isEmpty => query.isEmpty;

  /// The most hits [matchesIn] gives: a pattern that matches everything
  /// (".") in a full log does not build a million of them.
  static const most = 10000;

  /// The compiled pattern of each search, kept: a search is matched
  /// against every line at every build.
  static final _compiled = Expando<(RegExp?,)>('LogSearch.pattern');

  /// The pattern, or null when there is no query or the expression does
  /// not compile.
  RegExp? get pattern => (_compiled[this] ??= (_compile(),)).$1;

  RegExp? _compile() {
    if (query.isEmpty) return null;
    try {
      return RegExp(
        regex ? query : RegExp.escape(query),
        caseSensitive: caseSensitive,
      );
    } on FormatException {
      return null;
    }
  }

  /// A regular expression that does not compile.
  bool get invalid => query.isNotEmpty && pattern == null;

  /// The hits in [text], empty ones left out.
  List<TextRange> rangesIn(String text) {
    final p = pattern;
    if (p == null) return const [];
    return [
      for (final m in p.allMatches(text))
        if (m.end > m.start) TextRange(start: m.start, end: m.end),
    ];
  }

  /// Every hit in [lines], in reading order: module before message, the
  /// first [most] of them.
  List<LogMatch> matchesIn(List<ConsoleLine> lines) {
    if (pattern == null) return const [];
    final out = <LogMatch>[];
    for (final (i, l) in lines.indexed) {
      for (final r in rangesIn(l.module)) {
        out.add(LogMatch(i, LogField.module, r));
      }
      for (final r in rangesIn(l.text)) {
        out.add(LogMatch(i, LogField.message, r));
      }
      if (out.length >= most) return out.sublist(0, most);
    }
    return out;
  }

  LogSearch copyWith({String? query, bool? caseSensitive, bool? regex}) =>
      LogSearch(
        query ?? this.query,
        caseSensitive: caseSensitive ?? this.caseSensitive,
        regex: regex ?? this.regex,
      );
}
