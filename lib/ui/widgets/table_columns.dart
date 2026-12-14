import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/material.dart';

import '../tokens.dart';

/// One column of a board table (the Console's log, the Lab's streams):
/// its heading, and its [width], or none for the one that takes the room
/// left. A column with an [initial] width is resized from the header and
/// a double click puts it back.
@immutable
class TableColumn {
  const TableColumn(
    this.label, {
    this.width,
    this.initial,
    this.end = false,
    this.min = 24,
    this.max = 480,
  });

  final String label;

  /// Null for the column that takes the room.
  final double? width;

  /// The width a double click puts back; null when the column is not
  /// resized.
  final double? initial;

  /// The heading at the end of the column (a figure's).
  final bool end;
  final double min, max;

  bool get resizable => width != null && initial != null;
}

/// [children] laid out on [columns]: a fixed width each, the one without
/// a width taking the room, [gap] between them. The rows and the header
/// of a table share it, so they line up.
class TableCells extends StatelessWidget {
  const TableCells({super.key, this.columns, required this.children, this.gap});

  /// Null for the [TableColumns] above.
  final List<TableColumn>? columns;
  final List<Widget> children;
  final double? gap;

  @override
  Widget build(BuildContext context) {
    final scope = columns == null ? TableColumns.of(context) : null;
    final cols = columns ?? scope!.columns;
    final gap = this.gap ?? scope?.gap ?? 0;
    return Row(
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

/// The head of a board table: the headings over [columns], a hairline
/// between each two, and on the edge of a column with an initial width a
/// handle to drag it wider or narrower, as in a spreadsheet; a double
/// click puts it back. [onResize] reports a column's new width, [onDone]
/// that a drag or a reset ended (the widths to keep).
class TableHeader extends StatelessWidget {
  const TableHeader({
    super.key,
    this.columns,
    this.onResize,
    this.onDone,
    this.gap,
    this.padding = EdgeInsets.zero,
    this.height = 30,
  });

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

  @override
  Widget build(BuildContext context) {
    final style = TableHeader.style;
    final scope = this.columns == null ? TableColumns.of(context) : null;
    final columns = this.columns ?? scope!.columns;
    final gap = this.gap ?? scope?.gap ?? 0;
    final onResize = this.onResize ?? scope?.onResize;
    final onDone = this.onDone ?? scope?.onDone;
    final last = columns.length - 1;
    // A line between two headings, or where a column resizes: none in
    // front of a column without one (a row's actions).
    // An edge resizes the column on the side away from the one that
    // takes the room, so it stays under the pointer as it is dragged:
    // before that column the one on its left, after it the one on its
    // right.
    final flex = columns.indexWhere((c) => c.width == null);
    int target(int i) => flex >= 0 && flex <= i && i < last ? i + 1 : i;
    bool edge(int i) =>
        i < last &&
        (columns[target(i)].resizable || columns[i + 1].label.isNotEmpty);
    return Container(
      height: height,
      padding: padding,
      // Each column but the last holds the gap after it, the edge in the
      // middle of the gap: inside the column, where it can be caught.
      child: Row(
        children: [
          for (final (i, c) in columns.indexed)
            if (c.width == null)
              Expanded(
                child: _column(
                  columns,
                  i,
                  target(i),
                  edge(i),
                  style,
                  gap,
                  onResize,
                  onDone,
                ),
              )
            else
              SizedBox(
                width: c.width! + (i < last ? gap : 0),
                child: _column(
                  columns,
                  i,
                  target(i),
                  edge(i),
                  style,
                  gap,
                  onResize,
                  onDone,
                ),
              ),
        ],
      ),
    );
  }

  Widget _column(
    List<TableColumn> columns,
    int i,
    int t,
    bool edge,
    TextStyle style,
    double gap,
    void Function(int, double)? onResize,
    VoidCallback? onDone,
  ) {
    final c = columns[i], r = columns[t];
    return Stack(
      children: [
        Positioned.fill(
          right: edge ? gap : 0,
          child: Align(
            alignment: c.end ? Alignment.centerRight : Alignment.centerLeft,
            child: ExcludeSemantics(
              child: Text(
                c.label,
                maxLines: 1,
                overflow: TextOverflow.clip,
                softWrap: false,
                style: style,
              ),
            ),
          ),
        ),
        if (edge)
          Positioned(
            right: gap > ColumnEdge.catchWidth
                ? (gap - ColumnEdge.catchWidth) / 2
                : 0,
            top: 0,
            bottom: 0,
            child: r.resizable && onResize != null
                ? ColumnEdge(
                    label: '${r.label} column width',
                    width: r.width!,
                    initial: r.initial!,
                    min: r.min,
                    max: r.max,
                    grows: t == i ? 1 : -1,
                    onChanged: (w) => onResize(t, w),
                    onDone: onDone ?? () {},
                  )
                : const ColumnEdge.fixed(),
          ),
      ],
    );
  }
}

/// The edge between two headings: a hairline that divides them, and on
/// a column that resizes a resize cursor, a brighter line while hovered
/// or dragged, drag to resize, double click to reset.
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

  /// How wide an edge catches the pointer.
  static const double catchWidth = 8;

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

  Widget _line(bool lit) => SizedBox(
    width: ColumnEdge.catchWidth,
    child: Center(
      child: Container(
        width: 1,
        height: 16,
        color: lit ? Tokens.fgFaint : Tokens.line2,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final w = widget.width;
    if (w == null) return ExcludeSemantics(child: _line(false));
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
          child: _line(_hover || _drag),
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
    this.restored,
    this.onKeep,
  });

  final List<TableColumn> columns;
  final Widget child;
  final double gap, inset, flexMin;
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
            ),
        ],
        onResize: (i, w) => setState(() => _widths[i] = w),
        onDone: () => widget.onKeep?.call([for (final w in _widths) w ?? 0]),
        child: widget.child,
      );
    },
  );
}
