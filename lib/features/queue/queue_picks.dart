/// The entries picked for a bulk action (Ctrl or Shift click, Ctrl+A, a
/// finger after Select), by index; empty for none. They stand beside the
/// single selected entry.
class QueuePicks {
  final _picked = <int>{};

  bool get isEmpty => _picked.isEmpty;
  bool get isNotEmpty => _picked.isNotEmpty;
  int get length => _picked.length;
  bool contains(int index) => _picked.contains(index);

  /// The picked entries as the queue has them.
  List<int> get inOrder => _picked.toList()..sort();

  void clear() => _picked.clear();

  void addAll(Iterable<int> rows) => _picked.addAll(rows);

  /// Picks [index], or lets go of it.
  void toggle(int index) {
    if (!_picked.remove(index)) _picked.add(index);
  }

  /// A Ctrl click on [index]: the first one picks the [selected] entry
  /// along.
  void toggleBeside(int? selected, int index) {
    if (_picked.isEmpty && selected != null) _picked.add(selected);
    toggle(index);
  }

  /// A Shift click on [index]: the run from [anchor], over the [rows]
  /// shown and not the ones a filter hides. An anchor out of sight picks
  /// [index] alone.
  void pickRun(List<int> rows, {required int anchor, required int index}) {
    final b = rows.indexOf(index);
    final at = rows.indexOf(anchor);
    final a = at < 0 ? b : at;
    final (from, to) = a <= b ? (a, b) : (b, a);
    pickOnly(rows.sublist(from, to + 1));
  }

  void pickOnly(Iterable<int> rows) => _picked
    ..clear()
    ..addAll(rows);

  /// Lets go of what is not among the [rows] shown.
  void keepOnly(Iterable<int> rows) =>
      _picked.retainWhere(rows.toSet().contains);
}
