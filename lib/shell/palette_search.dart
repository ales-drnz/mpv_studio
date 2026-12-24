import 'dart:async';

import 'package:flutter/foundation.dart';

import '../ui/commands.dart';

/// The id of the command that opens the palette.
const String paletteCommandId = 'palette.open';

/// A row of the result list: a group's heading, an entry, or one of the
/// choices of the open entry.
sealed class PaletteRow {
  const PaletteRow();
}

class PaletteHeading extends PaletteRow {
  const PaletteHeading(this.group);

  final PaletteGroup group;
}

class PaletteEntry extends PaletteRow {
  const PaletteEntry(this.item);

  final PaletteItem item;
}

class PaletteOption extends PaletteRow {
  const PaletteOption(this.choice);

  final PaletteChoice choice;
}

/// What the command palette finds and which row is picked: the commands of
/// the [registry] at once, then what its sources answer, laid out as
/// [rows].
///
/// The sources are asked [debounce] after the last change, one after the
/// other, and only for the last query: an answer to an earlier one is
/// dropped. What they last said stays in the list until they answer again.
class PaletteSearch extends ChangeNotifier {
  PaletteSearch(this.registry);

  /// How long the query rests before the sources are asked.
  static const debounce = Duration(milliseconds: 120);

  CommandRegistry registry;

  String _query = '';
  PaletteScope _scope = PaletteScope.everything;
  List<PaletteGroup> _commandGroups = const [];
  final Map<PaletteSource, PaletteGroup?> _found = {};
  int _generation = 0;
  Timer? _timer;
  bool _asking = false;
  String? _expanded;
  List<PaletteRow> _rows = const [];
  int _index = 0;
  bool _disposed = false;

  /// The query, trimmed.
  String get query => _query;
  PaletteScope get scope => _scope;

  /// The sources have not all answered the query yet.
  bool get asking => _asking;
  List<PaletteRow> get rows => _rows;

  /// The row picked, an index in [rows].
  int get index => _index;

  /// Whether the choices of [item] show under it.
  bool isOpen(PaletteItem item) => item.title == _expanded;

  /// How many entries show, and how many there are to find.
  int get shown => _rows.whereType<PaletteEntry>().length;
  int get total =>
      registry.all.length -
      1 +
      registry.sources.fold(0, (sum, s) => sum + (s.size ?? 0));

  /// Searches for [text] in [scope], or again for what it had: the
  /// commands now, the sources once the query rests.
  void search({String? text, PaletteScope? scope}) {
    _query = text?.trim() ?? _query;
    _scope = scope ?? _scope;
    _commandGroups = _commands();
    _expanded = null;
    _asking = registry.sources.isNotEmpty;
    _layOut(resetIndex: true);
    _timer?.cancel();
    final generation = ++_generation;
    _timer = Timer(debounce, () => _ask(generation));
  }

  /// Asks nothing more until the next [search].
  void stop() => _timer?.cancel();

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    super.dispose();
  }

  bool _wants(PaletteScope s) =>
      _scope == PaletteScope.everything || _scope == s;

  /// The commands for the query: "?" lists the keys, ">" leaves them to
  /// mpv.
  List<PaletteGroup> _commands() {
    if (_query.startsWith('>') || !_wants(PaletteScope.commands)) {
      return const [];
    }
    if (_query == '?') {
      return [
        PaletteGroup('Shortcuts', [
          for (final c in registry.all)
            if (c.id != paletteCommandId && c.shortcut != null) _itemOf(c),
        ]),
      ];
    }
    final found = [
      for (final c in registry.search(_query))
        if (c.id != paletteCommandId) _itemOf(c),
    ];
    return found.isEmpty ? const [] : [PaletteGroup('Commands', found)];
  }

  static PaletteItem _itemOf(StudioCommand c) {
    final a = c.shortcut;
    return PaletteItem(
      title: c.label,
      detail: c.detail?.call() ?? c.group,
      glyph: c.glyph,
      keys: a == null
          ? const []
          : shortcutLabel(a).replaceAll('+', ' ').split(' '),
      value: c.value?.call(),
      choices: c.choices,
      enabled: c.enabled,
      run: c.run,
    );
  }

  Future<void> _ask(int generation) async {
    final q = _query;
    for (final source in registry.sources) {
      if (!_wants(source.scope) &&
          !(q.startsWith('>') && source.scope == PaletteScope.mpv)) {
        _found.remove(source);
        continue;
      }
      PaletteGroup? group;
      try {
        group = await source.search(q);
      } catch (_) {
        group = null;
      }
      if (_disposed || generation != _generation) return;
      _found[source] = group;
      _layOut();
    }
    _asking = false;
    _layOut();
  }

  /// Lays the groups out as rows, the open entry's choices under it.
  void _layOut({bool resetIndex = false}) {
    if (_disposed) return;
    final rows = <PaletteRow>[];
    for (final group in [
      ..._commandGroups,
      for (final s in registry.sources)
        if (_found[s] case final g? when g.items.isNotEmpty) g,
    ]) {
      rows.add(PaletteHeading(group));
      for (final item in group.items) {
        rows.add(PaletteEntry(item));
        if (isOpen(item) && item.choices != null) {
          rows.addAll(item.choices!().map(PaletteOption.new));
        }
      }
    }
    _rows = rows;
    if (resetIndex || _index >= rows.length || rows[_index] is PaletteHeading) {
      _index = rows
          .indexWhere((r) => r is PaletteEntry && r.item.enabled)
          .clamp(0, rows.isEmpty ? 0 : rows.length - 1);
    }
    notifyListeners();
  }

  /// Runs the row [i] through [run], or opens and closes its choices in
  /// place; with [alt] what the entry does on Ctrl+Enter, where it has
  /// that.
  void activate(
    int i,
    void Function(VoidCallback action) run, {
    bool alt = false,
  }) {
    if (i < 0 || i >= _rows.length) return;
    switch (_rows[i]) {
      case PaletteEntry(:final item):
        if (!item.enabled) return;
        if (item.choices != null) {
          _expanded = isOpen(item) ? null : item.title;
          _layOut();
          return;
        }
        run(alt ? (item.runAlt ?? item.run) : item.run);
      case PaletteOption(:final choice):
        run(choice.run);
      case PaletteHeading():
        return;
    }
  }

  static bool _selectable(PaletteRow r) => switch (r) {
    PaletteEntry(:final item) => item.enabled,
    PaletteOption() => true,
    PaletteHeading() => false,
  };

  /// Picks the row [i], under the pointer.
  void pick(int i) {
    if (i == _index) return;
    _index = i;
    notifyListeners();
  }

  /// Picks the next row that can be, [delta] at a time, around the ends.
  void move(int delta) {
    if (_rows.isEmpty) return;
    var i = _index;
    for (var n = 0; n < _rows.length; n++) {
      i = (i + delta) % _rows.length;
      if (_selectable(_rows[i])) break;
    }
    pick(i);
  }

  /// Picks the first entry of the next group.
  void nextGroup() {
    for (var n = 1; n <= _rows.length; n++) {
      final i = (_index + n) % _rows.length;
      if (_rows[i] is! PaletteHeading) continue;
      final k = _rows.indexWhere(_selectable, i + 1);
      if (k >= 0) return pick(k);
    }
  }
}
