import 'package:material_ui/material_ui.dart';

import '../../../shell/ui_memory.dart';
import '../../../ui/tokens.dart';
import '../../../ui/widgets/table_columns.dart';
import 'lab_parts.dart';

/// The table's columns: the name takes the room, then codec, bitrate,
/// channels, kind and host, which the user resizes, then the actions.
const _columns = [
  TableColumn('Stream'),
  TableColumn('Codec', width: 84, initial: 84, min: 48, max: 240),
  TableColumn('Bitrate', width: 78, initial: 78, min: 56, max: 160),
  TableColumn('Ch', width: 24, initial: 24, min: 24, max: 80),
  TableColumn('Kind', width: 78, initial: 78, min: 56, max: 160),
  TableColumn('Host', width: 132, initial: 132, min: 80, max: 280),
  // What is over on a wide window; the actions of a row lie on its end.
  TableColumn('', width: 0),
];

const _gap = 12.0;

/// The streams table's columns, shared by its header and rows below,
/// resized from the header and kept between sessions.
class LabColumns extends StatelessWidget {
  const LabColumns({super.key, required this.child});

  final Widget child;

  static String _key(TableColumn c) => 'labColumn.${c.label}';

  @override
  Widget build(BuildContext context) => ResizableColumns(
    columns: _columns,
    gap: _gap,
    // The rows' insets: 24 at the start, 20 at the end (the row's 12
    // off the edge, the scroll bar's gutter, and its own 8).
    inset: 44,
    flexMin: 220,
    flexMax: 440,
    restored: [
      for (final c in _columns)
        c.resizable ? UiMemory.recall<double>(context, _key(c)) : null,
    ],
    onKeep: (widths) {
      for (final (i, c) in _columns.indexed) {
        if (c.resizable) UiMemory.keep(context, _key(c), widths[i]);
      }
    },
    child: child,
  );
}

/// The row of column names over the table, between two hairlines, with
/// a line between each two and the edges to resize them. Below a
/// [LabColumns].
class LabTableHeader extends StatelessWidget {
  const LabTableHeader({super.key});

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Container(height: 1, color: Tokens.line),
      const TableHeader(padding: EdgeInsets.only(left: 24, right: 20)),
      Container(height: 1, color: Tokens.line),
    ],
  );
}

/// A group's name over its rows, with how many it holds.
class LabGroupHeader extends StatelessWidget {
  const LabGroupHeader(
    this.name,
    this.count, {
    super.key,
    this.stacked = false,
    this.centred = false,
  });

  /// In a line with a button: its middle.
  final bool centred;

  /// On a narrow page, which has the margin already.
  final bool stacked;

  final String name;
  final int count;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: Container(
      height: stacked ? 40 : 30,
      alignment: centred ? Alignment.centerLeft : Alignment.bottomLeft,
      padding: EdgeInsets.only(
        left: stacked ? 4 : 24,
        bottom: centred
            ? 0
            : stacked
            ? 8
            : 5,
      ),
      child: Text.rich(
        TextSpan(
          text: name,
          children: [
            TextSpan(
              text: '  $count',
              style: Tokens.numeric.copyWith(
                fontSize: 11,
                color: Tokens.fgFaint,
              ),
            ),
          ],
        ),
        style: labHeading,
      ),
    ),
  );
}
