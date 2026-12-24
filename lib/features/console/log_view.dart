import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show TextRange;
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import 'console_line.dart';
import 'log_search.dart';

/// What the log shows: the lines, the search hits in them and the
/// current one.
@immutable
class ShownLog {
  const ShownLog(this.lines, this.matches, this.hit, this.byLine);

  final List<ConsoleLine> lines;
  final List<LogMatch> matches;

  /// The current hit, an index in [matches].
  final int? hit;

  /// The hits of each line, by its index in [lines].
  final Map<int, List<LogMatch>> byLine;

  LogMatch? get current => hit == null ? null : matches[hit!];
}

/// The Console's log and how it is looked at: its last [max] lines, the
/// level, the modules, the search with its current hit, and the lines
/// picked.
class LogView extends ChangeNotifier {
  LogView({LogLevel level = LogLevel.info, this.max = 2000}) : _level = level;

  final int max;
  final _lines = Queue<ConsoleLine>();

  bool get isEmpty => _lines.isEmpty;

  ShownLog? _shown;

  /// Worked out once for each change, however many times it is asked.
  ShownLog get shown => _shown ??= _filter();

  void _changed() {
    _shown = null;
    notifyListeners();
  }

  // ---- the lines ----------------------------------------------------

  void addAll(Iterable<ConsoleLine> lines) {
    _lines.addAll(lines);
    while (_lines.length > max) {
      _lines.removeFirst();
    }
    _changed();
  }

  void add(ConsoleLine line) => addAll([line]);

  /// Empties the log and gives back what it held, for [restore].
  List<ConsoleLine> clear() {
    final cleared = List.of(_lines);
    _lines.clear();
    _anchor = _extent = null;
    _changed();
    return cleared;
  }

  /// Puts [cleared] back before the lines that came since.
  void restore(List<ConsoleLine> cleared) {
    final since = List.of(_lines);
    _lines
      ..clear()
      ..addAll(cleared);
    addAll(since);
  }

  // ---- the filters --------------------------------------------------

  /// The least severe level shown.
  LogLevel get level => _level;
  LogLevel _level;

  set level(LogLevel v) {
    _level = v;
    _changed();
  }

  /// One level shown alone, or null.
  LogLevel? get only => _only;
  LogLevel? _only;

  set only(LogLevel? v) {
    _only = v;
    _changed();
  }

  /// The modules shown; null for all.
  Set<String>? get modules => _modules;
  Set<String>? _modules;

  set modules(Set<String>? v) {
    _modules = v;
    _changed();
  }

  /// Whether the search hides the lines without a hit.
  bool get onlyMatching => _onlyMatching;
  bool _onlyMatching = false;

  set onlyMatching(bool v) {
    _onlyMatching = v;
    _changed();
  }

  LogSearch get search => _search;
  LogSearch _search = LogSearch.none;

  /// A new search starts from its first hit.
  set search(LogSearch v) {
    _search = v;
    _hit = 0;
    _hitOn = null;
    _changed();
  }

  bool _levelShows(ConsoleLine l) {
    if (l.kind != ConsoleLineKind.log) return true;
    if (_only case final only?) {
      return logSeverity(l.level).clamp(1, 8) == logSeverity(only);
    }
    if (_level == LogLevel.off) return false;
    return logSeverity(l.level) <= logSeverity(_level);
  }

  ShownLog _filter() {
    final modules = _modules;
    var lines = [
      for (final l in _lines)
        if (_levelShows(l) && (modules == null || modules.contains(l.module)))
          l,
    ];
    var matches = _search.matchesIn(lines);
    if (_onlyMatching && !_search.isEmpty) {
      final keep = {for (final m in matches) m.line};
      lines = [
        for (final (i, l) in lines.indexed)
          if (keep.contains(i)) l,
      ];
      matches = _search.matchesIn(lines);
    }
    final byLine = <int, List<LogMatch>>{};
    for (final m in matches) {
      (byLine[m.line] ??= []).add(m);
    }
    return ShownLog(lines, matches, _hitIn(lines, matches), byLine);
  }

  // ---- the current hit ----------------------------------------------

  int _hit = 0;

  /// The hit stepped to, by its line: it stays when old lines drop off
  /// the top and the hits' numbers move.
  ({ConsoleLine line, LogField field, TextRange range})? _hitOn;

  int? _hitIn(List<ConsoleLine> lines, List<LogMatch> matches) {
    if (matches.isEmpty) return null;
    final on = _hitOn;
    final i = on == null
        ? -1
        : matches.indexWhere(
            (m) =>
                identical(lines[m.line], on.line) &&
                m.field == on.field &&
                m.range == on.range,
          );
    return i >= 0 ? i : _hit.clamp(0, matches.length - 1);
  }

  /// Moves to the next hit ([delta] 1) or the previous one (-1), round
  /// the ends; gives the line it is on, or null without a hit.
  int? step(int delta) {
    final ShownLog(:lines, :matches, :hit) = shown;
    if (matches.isEmpty) return null;
    final next = ((hit ?? 0) + delta) % matches.length;
    final m = matches[next];
    _hit = next;
    _hitOn = (line: lines[m.line], field: m.field, range: m.range);
    _changed();
    return m.line;
  }

  // ---- the counts ---------------------------------------------------

  /// What [_lines] held when they were last counted, and the counts.
  (int, ConsoleLine?, ConsoleLine?) _talliedFor = (-1, null, null);
  Map<LogLevel, int> _counts = const {};
  List<String> _names = const [];

  /// The log lines by level, fatal counted with the errors.
  Map<LogLevel, int> get counts {
    _tally();
    return _counts;
  }

  /// The modules heard from, by name.
  List<String> get moduleNames {
    _tally();
    return _names;
  }

  /// Counts again only when the lines changed: the first, the last or how
  /// many.
  void _tally() {
    final first = _lines.firstOrNull, last = _lines.lastOrNull;
    final (n, f, l) = _talliedFor;
    if (n == _lines.length && identical(f, first) && identical(l, last)) {
      return;
    }
    _talliedFor = (_lines.length, first, last);
    final counts = <LogLevel, int>{};
    final modules = <String>{};
    for (final l in _lines) {
      modules.add(l.module);
      if (l.kind != ConsoleLineKind.log) continue;
      final level = l.level == LogLevel.fatal ? LogLevel.error : l.level;
      counts[level] = (counts[level] ?? 0) + 1;
    }
    _counts = counts;
    _names = modules.toList()..sort();
  }

  // ---- the lines picked ---------------------------------------------

  ConsoleLine? _anchor, _extent;

  /// The rows picked, first and last, as indices in the lines [shown].
  (int, int)? get selection {
    final anchor = _anchor;
    if (anchor == null) return null;
    final lines = shown.lines;
    final a = lines.indexOf(anchor);
    final b = lines.indexOf(_extent ?? anchor);
    if (a < 0 || b < 0) return null;
    return a <= b ? (a, b) : (b, a);
  }

  List<ConsoleLine> get picked => switch (selection) {
    (final a, final b) => shown.lines.sublist(a, b + 1),
    null => const [],
  };

  /// Picks row [i] alone, or up to it from the first one picked with
  /// [extend]; the only one picked again is dropped.
  void pick(int i, {bool extend = false}) {
    final l = shown.lines[i];
    if (extend && _anchor != null) {
      _extent = l;
    } else if (_anchor == l && _extent == l) {
      _anchor = _extent = null;
    } else {
      _anchor = _extent = l;
    }
    _changed();
  }

  /// As a tap does on a phone, where there is no Shift: the first picks a
  /// line, one on another takes in the lines between, one on the first
  /// drops them.
  void pickByTouch(int i) {
    final l = shown.lines[i];
    if (_anchor == null) {
      _anchor = _extent = l;
    } else if (_anchor == l) {
      _anchor = _extent = null;
    } else {
      _extent = l;
    }
    _changed();
  }

  void dropPicked() {
    _anchor = _extent = null;
    _changed();
  }
}
