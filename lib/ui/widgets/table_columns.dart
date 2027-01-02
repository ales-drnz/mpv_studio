import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:material_ui/material_ui.dart';

import '../tokens.dart';

/// One column of a board table (the Console's log, the Lab's streams,
/// the queue): its heading, and its [width], or none for the one that
/// takes the room left. A column with an [initial] width is resized from
/// the header and a double click puts it back.
@immutable
class TableColumn {
  const TableColumn(
    this.label, {
    this.width,
    this.initial,
    this.end = false,
    this.min = 24,
    this.max = 480,
    this.heading,
  });

  /// The heading's text, and the name its edge is read by; empty for a
  /// column with no heading (a row's actions).
  final String label;

  /// Null for the column that takes the room.
  final double? width;

  /// The width a double click puts back; null when the column is not
  /// resized.
  final double? initial;

  /// The heading at the end of the column (a figure's).
  final bool end;
  final double min, max;

  /// A heading drawn in place of [label] (a glyph), which still names it.
  final Widget? heading;

  bool get resizable => width != null && initial != null;

  /// Whether the column shows a heading.
  bool get headed => heading != null || label.isNotEmpty;
}

/// [children] laid out on [columns]: a fixed width each, the one without
/// a width taking the room, [gap] between them. The rows and the header
/// of a table share it, so they line up.
class TableCells extends StatelessWidget {
  const TableCells({
    super.key,
    this.columns,
    required this.children,
    this.gap,
    this.crossAxisAlignment = CrossAxisAlignment.center,
  });

  /// Null for the [TableColumns] above.
  final List<TableColumn>? columns;
  final List<Widget> children;
  final double? gap;
  final CrossAxisAlignment crossAxisAlignment;

  @override
  Widget build(BuildContext context) {
    final scope = columns == null ? TableColumns.of(context) : null;
    final cols = columns ?? scope!.columns;
    final gap = this.gap ?? scope?.gap ?? 0;
    return Row(
      crossAxisAlignment: crossAxisAlignment,
      children: [
        for (final (i, c) in cols.indexed) ...[
          if (i > 0 && gap > 0) SizedBox(width: gap),
          if (c.width == null)
            Expanded(child: children[i])
          else
            SizedBox(width: c.width, child: children[i]),
        ],
      ],
    );
  }
}

/// The head of a board table: the headings over [columns], laid out as
/// the rows' [TableCells] lay theirs, so each starts where its cells do;
/// between two headed columns a short line in the middle of the [gap],
/// half the gap from each, and on the edge of a column with an initial
/// width a handle to drag it wider or narrower, as in a spreadsheet; a
/// double click puts it back. [onResize] reports a column's new width,
/// [onDone] that a drag or a reset ended (the widths to keep).
class TableHeader extends StatelessWidget {
  const TableHeader({
    super.key,
    this.columns,
    this.onResize,
    this.onDone,
    this.gap,
    this.padding = EdgeInsets.zero,
    this.height = TableHeader.defaultHeight,
  });

  /// The height of every table's head.
  static const double defaultHeight = 30;

  /// Null for the [TableColumns] above, its resize and keep with it.
  final List<TableColumn>? columns;
  final void Function(int column, double width)? onResize;
  final VoidCallback? onDone;
  final double? gap;
  final double height;
  final EdgeInsetsGeometry padding;

  /// The headings' type: 11.5, semibold, faint.
  static TextStyle get style => Tokens.body.copyWith(
    fontSize: 11.5,
    height: 16 / 11.5,
    fontWeight: FontWeight.w600,
    color: Tokens.fgFaint,
  );

  /// The column an edge after column [i] resizes: the one on the side
  /// away from the column that takes the room, so the edge stays under
  /// the pointer as it is dragged (before that column the one on its
  /// left, after it the one on its right).
  static int resizedBy(List<TableColumn> columns, int i) {
    final flex = columns.indexWhere((c) => c.width == null);
    return flex >= 0 && flex <= i && i < columns.length - 1 ? i + 1 : i;
  }

  /// Whether there is an edge after column [i]: between two headed
  /// columns, or where a column resizes. A column with no heading has no
  /// line of its own.
  static bool hasEdge(List<TableColumn> columns, int i, {bool resizes = true}) {
    if (i >= columns.length - 1) return false;
    if (resizes && columns[resizedBy(columns, i)].resizable) return true;
    return columns[i].headed && columns[i + 1].headed;
  }

  /// Where the edges between [columns] fall, from the start of a row
  /// [width] wide: the middle of the gap after each column.
  static List<double> edges(
    List<TableColumn> columns,
    double gap,
    double width,
  ) {
    final fixed = columns.fold<double>(0, (a, c) => a + (c.width ?? 0));
    final flex = math.max(0.0, width - fixed - gap * (columns.length - 1));
    final out = <double>[];
    var x = 0.0;
    for (final c in columns.take(columns.length - 1)) {
      x += c.width ?? flex;
      out.add(x + gap / 2);
      x += gap;
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final style = TableHeader.style;
    final scope = this.columns == null ? TableColumns.of(context) : null;
    final columns = this.columns ?? scope!.columns;
    final gap = this.gap ?? scope?.gap ?? 0;
    final onResize = this.onResize ?? scope?.onResize;
    final onDone = this.onDone ?? scope?.onDone;
    return Container(
      height: height,
      padding: padding,
      child: LayoutBuilder(
        builder: (context, box) {
          final at = edges(columns, gap, box.maxWidth);
          return Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned.fill(
                child: ExcludeSemantics(
                  child: TableCells(
                    columns: columns,
                    gap: gap,
                    children: [
                      for (final c in columns)
                        Align(
                          alignment: c.end
                              ? AlignmentDirectional.centerEnd
                              : AlignmentDirectional.centerStart,
                          child:
                              c.heading ??
                              Text(
                                c.label,
                                maxLines: 1,
                                overflow: TextOverflow.clip,
                                softWrap: false,
                                style: style,
                              ),
                        ),
                    ],
                  ),
                ),
              ),
              for (var i = 0; i < columns.length - 1; i++)
                if (hasEdge(columns, i, resizes: onResize != null))
                  PositionedDirectional(
                    start: at[i] - ColumnEdge.catchWidth / 2,
                    width: ColumnEdge.catchWidth,
                    top: 0,
                    bottom: 0,
                    child: _edge(columns, i, onResize, onDone),
                  ),
            ],
          );
        },
      ),
    );
  }

  Widget _edge(
    List<TableColumn> columns,
    int i,
    void Function(int, double)? onResize,
    VoidCallback? onDone,
  ) {
    final t = resizedBy(columns, i);
    final r = columns[t];
    if (!r.resizable || onResize == null) return const ColumnEdge.fixed();
    return ColumnEdge(
      label: '${r.label} column width',
      width: r.width!,
      initial: r.initial!,
      min: r.min,
      max: r.max,
      grows: t == i ? 1 : -1,
      onChanged: (w) => onResize(t, w),
      onDone: onDone ?? () {},
    );
  }
}

/// The edge between two headings: a short line in the middle of the
/// head's height that divides them, and on a column that resizes a
/// resize cursor; hovered, the line brightens on a faint handle, and
/// dragged, it turns the accent; drag to resize, double click to reset.
class ColumnEdge extends StatefulWidget {
  const ColumnEdge({
    super.key,
    required String this.label,
    required double this.width,
    required this.initial,
    required ValueChanged<double> this.onChanged,
    required VoidCallback this.onDone,
    this.min = 24,
    this.max = 480,
    this.grows = 1,
  });

  /// A divider only: the column does not resize.
  const ColumnEdge.fixed({super.key})
    : label = null,
      width = null,
      initial = 0,
      onChanged = null,
      onDone = null,
      min = 0,
      max = 0,
      grows = 1;

  /// How wide an edge catches the pointer, centred on its line.
  static const double catchWidth = 12;

  /// The line's height at rest, and lit (hovered or dragged).
  static const double lineHeight = 12, litHeight = 18;

  final String? label;

  /// The column's width; null for a divider only.
  final double? width;
  final double initial, min, max;
  final ValueChanged<double>? onChanged;
  final VoidCallback? onDone;

  /// 1 when a drag to the right widens the column (it is on the left of
  /// the edge), -1 when it narrows it (on the right).
  final double grows;

  @override
  State<ColumnEdge> createState() => _ColumnEdgeState();
}

class _ColumnEdgeState extends State<ColumnEdge> {
  bool _hover = false, _drag = false;
  late double _from;
  double _dx = 0;

  double _clamp(double w) => w.clamp(widget.min, widget.max).toDouble();

  Widget _line() {
    final lit = _hover || _drag;
    return SizedBox(
      width: ColumnEdge.catchWidth,
      child: Center(
        child: Container(
          width: lit ? 8 : 1,
          height: lit ? ColumnEdge.litHeight + 4 : ColumnEdge.lineHeight,
          alignment: Alignment.center,
          // The handle: a faint pill under the line while it is caught.
          decoration: ShapeDecoration(
            color: lit ? Tokens.fg.withValues(alpha: 0.07) : Tokens.line2,
            shape: Tokens.shape(4),
          ),
          child: lit
              ? Container(
                  width: 2,
                  height: ColumnEdge.litHeight,
                  decoration: ShapeDecoration(
                    color: _drag ? Tokens.accent : Tokens.fgDim,
                    shape: Tokens.shape(1),
                  ),
                )
              : null,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final w = widget.width;
    if (w == null) return ExcludeSemantics(child: _line());
    final step = 8.0;
    return Semantics(
      label: widget.label,
      value: '${w.round()}',
      increasedValue: '${_clamp(w + step).round()}',
      decreasedValue: '${_clamp(w - step).round()}',
      onIncrease: () {
        widget.onChanged!(_clamp(w + step));
        widget.onDone!();
      },
      onDecrease: () {
        widget.onChanged!(_clamp(w - step));
        widget.onDone!();
      },
      child: MouseRegion(
        cursor: SystemMouseCursors.resizeColumn,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          // From where the press began: the edge follows the pointer.
          dragStartBehavior: DragStartBehavior.down,
          onHorizontalDragStart: (_) => setState(() {
            _drag = true;
            _from = w;
            _dx = 0;
          }),
          onHorizontalDragUpdate: (d) {
            _dx += d.delta.dx * widget.grows;
            widget.onChanged!(_clamp(_from + _dx));
          },
          onHorizontalDragEnd: (_) {
            setState(() => _drag = false);
            widget.onDone!();
          },
          onDoubleTap: () {
            widget.onChanged!(widget.initial);
            widget.onDone!();
          },
          child: _line(),
        ),
      ),
    );
  }
}

/// The columns a table's header and rows share, below it: [TableHeader]
/// and [TableCells] without columns of their own read them here.
class TableColumns extends InheritedWidget {
  const TableColumns({
    super.key,
    required this.columns,
    this.gap = 0,
    this.onResize,
    this.onDone,
    required super.child,
  });

  final List<TableColumn> columns;
  final double gap;
  final void Function(int column, double width)? onResize;
  final VoidCallback? onDone;

  static TableColumns of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<TableColumns>()!;

  @override
  bool updateShouldNotify(TableColumns old) =>
      !listEquals(
        old.columns.map((c) => c.width).toList(),
        columns.map((c) => c.width).toList(),
      ) ||
      old.gap != gap;
}

/// A table whose columns with an initial width the user resizes from
/// its [TableHeader]: it holds the widths, gives them to the header and
/// the rows below through [TableColumns], and gives up width from the
/// widest ones when the room left for the column without a width would
/// fall under [flexMin] of the [inset]-less room. [restored] are the
/// widths kept from before, [onKeep] is told the widths to keep when a
/// drag or a reset ends.
class ResizableColumns extends StatefulWidget {
  const ResizableColumns({
    super.key,
    required this.columns,
    required this.child,
    this.gap = 0,
    this.inset = 0,
    this.flexMin = 160,
    this.flexMax = double.infinity,
    this.restored,
    this.onKeep,
  });

  final List<TableColumn> columns;
  final Widget child;
  final double gap, inset, flexMin;

  /// The widest the column without a width gets: on a wide window what is
  /// over goes to the last column, and the others stay close to it.
  final double flexMax;
  final List<double?>? restored;
  final ValueChanged<List<double>>? onKeep;

  @override
  State<ResizableColumns> createState() => _ResizableColumnsState();
}

class _ResizableColumnsState extends State<ResizableColumns> {
  late final List<double?> _widths = [
    for (final (i, c) in widget.columns.indexed)
      c.width == null
          ? null
          : (c.resizable ? widget.restored?.elementAtOrNull(i) : null)
                    ?.clamp(c.min, c.max)
                    .toDouble() ??
                c.width,
  ];

  /// The widths that fit [room]: past it, the widest columns give up
  /// what is over, down to their least.
  List<double?> _fit(double room) {
    final w = [..._widths];
    final gaps = widget.gap * (w.length - 1);
    double over() =>
        w.fold<double>(0, (a, b) => a + (b ?? 0)) +
        gaps +
        widget.flexMin -
        room;
    var guard = 0;
    while (over() > 0.5 && guard++ < 64) {
      var widest = -1;
      for (final (i, c) in widget.columns.indexed) {
        final v = w[i];
        if (v == null || !c.resizable || v <= c.min) continue;
        if (widest < 0 || v > w[widest]!) widest = i;
      }
      if (widest < 0) break;
      final c = widget.columns[widest];
      w[widest] = (w[widest]! - over()).clamp(c.min, c.max).toDouble();
    }
    // Counted on the widths a table opens with, so a column dragged wider
    // still takes from the flexible one, its edge under the pointer.
    final opening = widget.columns.fold<double>(
      0,
      (a, c) => a + (c.initial ?? c.width ?? 0),
    );
    final spare = math.min(room - gaps - opening - widget.flexMax, -over());
    if (spare > 0 && w.last != null) w.last = w.last! + spare;
    return w;
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final fitted = box.hasBoundedWidth
          ? _fit(box.maxWidth - widget.inset)
          : _widths;
      return TableColumns(
        gap: widget.gap,
        columns: [
          for (final (i, c) in widget.columns.indexed)
            TableColumn(
              c.label,
              width: fitted[i],
              initial: c.initial,
              end: c.end,
              min: c.min,
              max: c.max,
              heading: c.heading,
            ),
        ],
        onResize: (i, w) => setState(() => _widths[i] = w),
        onDone: () => widget.onKeep?.call([for (final w in _widths) w ?? 0]),
        child: widget.child,
      );
    },
  );
}
