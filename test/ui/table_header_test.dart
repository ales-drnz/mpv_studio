import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_studio/features/queue/widgets/queue_table.dart';
import 'package:mpv_studio/ui/widgets/table_columns.dart';

import '../support/layout_harness.dart';

const _gap = 12.0;
const _padding = EdgeInsets.only(left: 20, right: 16);

/// A head over one row, on the same columns: a fixed and resized column,
/// the one taking the room, another resized one, then one with no
/// heading (a row's actions).
Widget _table() => const _Table();

class _Table extends StatefulWidget {
  const _Table();

  @override
  State<_Table> createState() => _TableState();
}

class _TableState extends State<_Table> {
  final _w = <int, double>{0: 90, 2: 70};

  List<TableColumn> get _columns => [
    TableColumn('Alpha', width: _w[0], initial: 90, min: 40, max: 300),
    const TableColumn('Bravo'),
    TableColumn('Charlie', width: _w[2], initial: 70, min: 40, max: 300),
    const TableColumn('', width: 40),
  ];

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TableHeader(
          columns: _columns,
          gap: _gap,
          padding: _padding,
          onResize: (i, w) => setState(() => _w[i] = w),
        ),
        Padding(
          padding: _padding,
          child: TableCells(
            columns: _columns,
            gap: _gap,
            children: const [Text('a0'), Text('b0'), Text('c0'), Text('d0')],
          ),
        ),
      ],
    ),
  );
}

void main() {
  setUpAll(loadStudioFonts);

  final edges = find.byType(ColumnEdge);
  Finder line(int i) =>
      find.descendant(of: edges.at(i), matching: find.byType(Container)).first;

  testWidgets('each edge sits in the middle of the gap, the next heading '
      'half a gap after it, over its cells', (tester) async {
    await pumpStudio(tester, _table());
    // Two edges: none in front of the column with no heading.
    expect(edges, findsNWidgets(2));
    final headings = ['Bravo', 'Charlie'];
    final cells = ['b0', 'c0'];
    final ends = ['a0', 'b0'];
    for (var i = 0; i < 2; i++) {
      final at = tester.getCenter(edges.at(i)).dx;
      final heading = tester.getTopLeft(find.text(headings[i])).dx;
      final cell = tester.getTopLeft(find.text(cells[i])).dx;
      // The heading starts where its cells do.
      expect(heading, cell, reason: headings[i]);
      // Half the gap from the column's start, the same for each column.
      expect(heading - at, _gap / 2, reason: headings[i]);
      // And half the gap from the end of the column before it.
      final before = find.text(ends[i]);
      final start = tester.getTopLeft(before).dx;
      final width = i == 0
          ? 90.0
          : tester.getTopLeft(find.text('c0')).dx - _gap - start;
      expect(at - (start + width), _gap / 2, reason: ends[i]);
    }
    // The first heading starts at the padding, as the first cell.
    expect(tester.getTopLeft(find.text('Alpha')).dx, _padding.left);
    expect(tester.getTopLeft(find.text('a0')).dx, _padding.left);
  });

  testWidgets('the distance stays the same as a column is dragged', (
    tester,
  ) async {
    await pumpStudio(tester, _table());
    await tester.drag(
      find.bySemanticsLabel('Alpha column width'),
      const Offset(37, 0),
    );
    await tester.pump();
    await tester.drag(
      find.bySemanticsLabel('Charlie column width'),
      const Offset(-23, 0),
    );
    await tester.pump();
    for (final (i, h) in ['Bravo', 'Charlie'].indexed) {
      final at = tester.getCenter(edges.at(i)).dx;
      expect(tester.getTopLeft(find.text(h)).dx - at, _gap / 2, reason: h);
    }
    expect(
      tester.getTopLeft(find.text('Bravo')).dx,
      tester.getTopLeft(find.text('b0')).dx,
    );
    await tester.pump(kDoubleTapTimeout);
  });

  testWidgets('the line is short, centred in the head, lit when caught', (
    tester,
  ) async {
    await pumpStudio(tester, _table());
    final head = tester.getRect(find.byType(TableHeader));
    expect(head.height, TableHeader.defaultHeight);
    final rest = tester.getRect(line(0));
    expect(rest.width, 1);
    expect(rest.height, ColumnEdge.lineHeight);
    expect(rest.center.dy, head.center.dy);
    expect(rest.top - head.top, greaterThanOrEqualTo(8));
    expect(head.bottom - rest.bottom, greaterThanOrEqualTo(8));

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(tester.getCenter(edges.at(0)));
    await tester.pump();
    expect(
      RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1),
      SystemMouseCursors.resizeColumn,
    );
    final lit = tester.getRect(line(0));
    // A handle wider and taller than the line, still within the head.
    expect(lit.width, greaterThan(rest.width));
    expect(lit.height, greaterThan(rest.height));
    expect(lit.center.dy, head.center.dy);
    expect(lit.top, greaterThan(head.top));
    expect(lit.bottom, lessThan(head.bottom));
    expect(lit.center.dx, rest.center.dx);
  });

  test('the edges fall in the middle of each gap', () {
    const cols = [
      TableColumn('A', width: 50),
      TableColumn('B'),
      TableColumn('C', width: 30),
    ];
    // 50 + 12 + flex + 12 + 30 = 300: flex is 196.
    expect(TableHeader.edges(cols, 12, 300), [56, 50 + 12 + 196 + 6]);
    expect(TableHeader.hasEdge(cols, 0), isTrue);
    expect(TableHeader.hasEdge(cols, 1), isTrue);
    expect(TableHeader.hasEdge(cols, 2), isFalse);
    // A column with no heading has no line in front of it.
    expect(
      TableHeader.hasEdge(const [
        TableColumn('A', width: 50),
        TableColumn('', width: 20),
      ], 0),
      isFalse,
    );
  });

  testWidgets('the queue\'s head is the same head: a line between its '
      'headings, none before the handle', (tester) async {
    await pumpStudio(tester, const Scaffold(body: QueueTableHead()));
    expect(tester.getSize(find.byType(TableHeader)).height, 30);
    expect(edges, findsNWidgets(4));
    for (final (i, h) in ['Title, artist', 'Album', 'Format'].indexed) {
      final at = tester.getCenter(edges.at(i)).dx;
      expect(
        tester.getTopLeft(find.text(h)).dx - at,
        QueueTable.gap / 2,
        reason: h,
      );
    }
  });
}
