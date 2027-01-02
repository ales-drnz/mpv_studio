import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:material_ui/material_ui.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../shell/ui_memory.dart';
import '../../../ui/tokens.dart';
import '../../../ui/widgets/empty_state.dart';
import '../../../ui/widgets/table_columns.dart';
import '../console_line.dart';
import '../log_search.dart';
import 'console_toolbar.dart';

/// The columns of the log: time, module, then the message. Time and
/// Module start at the board's widths and the user can drag them. The
/// level's badge opens the Module column, under its heading: a column
/// with no heading of its own would leave a line with nothing after it.
const double _levelW = 26;
const double kTimeWidth = 100, kModuleWidth = 104;
const double _minColumn = 48, _maxColumn = 480;

/// Between two columns, the edge in its middle.
const double _gap = 12;

/// The least width a wrapped message is given.
const double _wrapMessage = 240;
const _rowPadding = EdgeInsets.only(left: 24, right: 20);

/// A row of the log, without wrapping.
const double kLogRowHeight = 22;

/// The log's columns for a Time [time] wide and a module's name
/// [module] wide (after the level's badge).
List<TableColumn> _columns(double time, double module) => [
  TableColumn(
    'Time',
    width: time,
    initial: kTimeWidth,
    min: _minColumn,
    max: _maxColumn,
  ),
  TableColumn(
    'Module',
    width: _levelW + module,
    initial: _levelW + kModuleWidth,
    min: _levelW + _minColumn,
    max: _levelW + _maxColumn,
  ),
  const TableColumn('Message'),
];

TextStyle get _mono => TextStyle(
  fontFamily: Tokens.mono,
  fontSize: 12.3,
  height: 1.3,
  fontWeight: FontWeight.w400,
  color: Tokens.fg,
  fontFeatures: const [FontFeature.tabularFigures()],
);

/// The head of the log's columns, with a handle at the right edge of
/// Time and Module to drag them wider or narrower, as in a spreadsheet;
/// a double click puts a column back to its width.
class LogHeader extends StatelessWidget {
  const LogHeader({
    super.key,
    required this.time,
    required this.module,
    required this.onTime,
    required this.onModule,
    required this.onDone,
  });

  /// Time's width, and the module's name's (after the level's badge).
  final double time, module;
  final ValueChanged<double> onTime, onModule;

  /// A drag or a reset ended: the widths to keep.
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) => TableHeader(
    padding: _rowPadding,
    gap: _gap,
    columns: _columns(time, module),
    onResize: (i, w) => i == 0 ? onTime(w) : onModule(w - _levelW),
    onDone: onDone,
  );
}

/// The log as the board's table: columns in mono, a light stripe, errors
/// with a red bar, the search hits in amber and the current one filled.
/// A click selects a row, Shift extends; a click on a module shows that
/// module only. Long lines scroll sideways, with the header, on a bar at
/// the foot; Time and Module are resized from the header.
class LogTable extends StatefulWidget {
  const LogTable({
    super.key,
    required this.lines,
    required this.controller,
    required this.matches,
    required this.current,
    required this.selected,
    required this.onTapRow,
    required this.onTapModule,
    required this.wrap,
    required this.emptyTitle,
    this.emptyMessage,
    this.stacked = false,
  });

  /// Each line on two rows, its level, module and time over its message,
  /// with no columns: the log of a phone held upright.
  final bool stacked;

  final List<ConsoleLine> lines;
  final ScrollController controller;

  /// The hits by line index.
  final Map<int, List<LogMatch>> matches;
  final LogMatch? current;

  /// Whether the row at an index is selected.
  final bool Function(int index) selected;
  final ValueChanged<int> onTapRow;
  final ValueChanged<String> onTapModule;

  /// Long messages wrap instead of scrolling sideways.
  final bool wrap;
  final String emptyTitle;
  final String? emptyMessage;

  @override
  State<LogTable> createState() => _LogTableState();
}

class _LogTableState extends State<LogTable> {
  final _across = ScrollController();
  // Kept widths within the drag's bounds, as the Lab's columns recall
  // theirs.
  late double _time = _recall('consoleTimeWidth', kTimeWidth);
  late double _module = _recall('consoleModuleWidth', kModuleWidth);

  double _recall(String key, double initial) =>
      (UiMemory.recall<double>(context, key) ?? initial).clamp(
        _minColumn,
        _maxColumn,
      );

  @override
  void dispose() {
    _across.dispose();
    super.dispose();
  }

  void _keep() {
    UiMemory.keep(context, 'consoleTimeWidth', _time);
    UiMemory.keep(context, 'consoleModuleWidth', _module);
  }

  /// The width of the longest message, in the log's mono.
  double _longest() {
    var most = 0;
    for (final l in widget.lines) {
      if (l.text.length > most) most = l.text.length;
    }
    final p = TextPainter(
      text: TextSpan(text: '0' * 10, style: _mono),
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    final width = p.width / 10 * most;
    p.dispose();
    return width;
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      if (widget.stacked) return _rows(across: false);
      // The rows end the scroll bar's gutter short of the table's edge.
      final fixed =
          _rowPadding.horizontal +
          _time +
          _gap +
          _levelW +
          _module +
          _gap +
          Tokens.scrollGutter;
      // Wrapped, the message keeps a column of its own however wide Time
      // and Module are made: past the page, the table scrolls across.
      final width = widget.wrap
          ? math.max(c.maxWidth, fixed + _wrapMessage)
          : (fixed + _longest() + 8).clamp(c.maxWidth, double.infinity);
      // Scrolling across, the rows end the gutter above the foot, where
      // the sideways bar runs.
      final across = width > c.maxWidth;
      final table = SizedBox(
        width: width,
        height: c.maxHeight,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            LogHeader(
              time: _time,
              module: _module,
              onTime: (w) => setState(() => _time = w),
              onModule: (w) => setState(() => _module = w),
              onDone: _keep,
            ),
            Container(height: 1, color: Tokens.line),
            Expanded(
              child: Padding(
                padding: EdgeInsets.only(
                  bottom: across ? Tokens.scrollGutter : 0,
                ),
                child: _rows(across: across),
              ),
            ),
          ],
        ),
      );
      if (width <= c.maxWidth) return table;
      return Scrollbar(
        controller: _across,
        thumbVisibility: true,
        child: SingleChildScrollView(
          controller: _across,
          scrollDirection: Axis.horizontal,
          child: table,
        ),
      );
    },
  );

  Widget _rows({required bool across}) {
    final lines = widget.lines;
    if (lines.isEmpty) {
      return EmptyState(
        compact: true,
        icon: Icons.terminal_rounded,
        title: widget.emptyTitle,
        message: widget.emptyMessage,
      );
    }
    return ListView.builder(
      controller: widget.controller,
      // The rows keep the vertical bar's gutter on the right, and at the
      // foot the sideways bar's, unless the table already leaves it.
      padding: EdgeInsets.only(
        top: 4,
        right: Tokens.scrollGutter,
        bottom: across ? 0 : Tokens.scrollGutter,
      ),
      itemExtent: widget.wrap || widget.stacked ? null : kLogRowHeight,
      // A row has nothing to keep alive off screen.
      addAutomaticKeepAlives: false,
      itemCount: lines.length,
      itemBuilder: (context, i) {
        final line = lines[i];
        final key = _RowInputs(
          time: _time,
          module: _module,
          stripe: i.isOdd,
          selected: widget.selected(i),
          matches: widget.matches[i] ?? const [],
          current: widget.current?.line == i ? widget.current : null,
          wrap: widget.wrap,
          stacked: widget.stacked,
        );
        // The row built for this line with the same inputs is handed back
        // as it was, which Flutter does not build again: lines arriving
        // build their own rows only, not every one in view.
        final was = _built[line];
        if (was != null && was.$1 == key) return was.$2;
        final row = _LogRow(
          line: line,
          time: key.time,
          module: key.module,
          stripe: key.stripe,
          selected: key.selected,
          matches: key.matches,
          current: key.current,
          wrap: key.wrap,
          stacked: key.stacked,
          // The row may outlive its place: lines dropped at the top move
          // it up, so the tap asks where its line is now.
          onTap: () => widget.onTapRow(widget.lines.indexOf(line)),
          onTapModule: () => widget.onTapModule(line.module),
        );
        _built[line] = (key, row);
        return row;
      },
    );
  }

  /// The rows last built, by their line.
  final _built = Expando<(_RowInputs, _LogRow)>('log rows');
}

/// What a row of the log is built from, besides its line.
@immutable
class _RowInputs {
  const _RowInputs({
    required this.time,
    required this.module,
    required this.stripe,
    required this.selected,
    required this.matches,
    required this.current,
    required this.wrap,
    required this.stacked,
  });

  final double time, module;
  final bool stripe, selected, wrap, stacked;
  final List<LogMatch> matches;
  final LogMatch? current;

  @override
  bool operator ==(Object other) =>
      other is _RowInputs &&
      other.time == time &&
      other.module == module &&
      other.stripe == stripe &&
      other.selected == selected &&
      other.wrap == wrap &&
      other.stacked == stacked &&
      other.current == current &&
      listEquals(other.matches, matches);

  @override
  int get hashCode =>
      Object.hash(time, module, stripe, selected, wrap, stacked, current);
}

class _LogRow extends StatelessWidget {
  const _LogRow({
    required this.line,
    required this.time,
    required this.module,
    required this.stripe,
    required this.selected,
    required this.matches,
    required this.current,
    required this.wrap,
    required this.stacked,
    required this.onTap,
    required this.onTapModule,
  });

  final ConsoleLine line;
  final double time, module;
  final bool stripe, selected, wrap, stacked;
  final List<LogMatch> matches;
  final LogMatch? current;
  final VoidCallback onTap, onTapModule;

  bool get _quiet =>
      line.kind == ConsoleLineKind.log &&
      logSeverity(line.level) > logSeverity(LogLevel.info);

  bool get _error =>
      line.kind == ConsoleLineKind.error ||
      (line.kind == ConsoleLineKind.log &&
          logSeverity(line.level) <= logSeverity(LogLevel.error));

  Color get _messageColor {
    if (_error) return Tokens.red;
    return switch (line.kind) {
      ConsoleLineKind.input => Tokens.fg,
      ConsoleLineKind.output => Tokens.fgDim,
      ConsoleLineKind.routed => Tokens.green,
      ConsoleLineKind.error => Tokens.red,
      ConsoleLineKind.log => switch (line.level) {
        LogLevel.warn => Tokens.amber,
        LogLevel.info => Tokens.fg,
        _ => Tokens.fgFaint,
      },
    };
  }

  Widget get _badge => switch (line.kind) {
    ConsoleLineKind.log => LevelBadge(line.level),
    ConsoleLineKind.input => Text(
      '›',
      style: _mono.copyWith(
        fontSize: 13,
        height: 1,
        fontWeight: FontWeight.w700,
        color: Tokens.accent,
      ),
    ),
    _ => const SizedBox.shrink(),
  };

  @override
  Widget build(BuildContext context) {
    final mono = _mono;
    final module = Text.rich(
      _spans(
        line.module,
        LogField.module,
        mono.copyWith(color: _quiet ? Tokens.fgFaint : Tokens.fgDim),
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      softWrap: false,
    );
    final message = Text.rich(
      _spans(
        line.text,
        LogField.message,
        mono.copyWith(
          color: _messageColor,
          fontWeight: line.kind == ConsoleLineKind.input
              ? FontWeight.w500
              : FontWeight.w400,
        ),
      ),
      maxLines: wrap ? null : 1,
      overflow: wrap ? null : TextOverflow.ellipsis,
      softWrap: wrap,
    );
    final at = line.at;
    if (stacked) return _stacked(module, message, at);
    return Semantics(
      selected: selected,
      label: line.plain,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: ColoredBox(
          color: selected
              ? Tokens.accentWash
              : stripe
              ? Tokens.fg.withValues(alpha: 0.018)
              : Colors.transparent,
          child: Stack(
            children: [
              Padding(
                padding: _rowPadding.add(
                  EdgeInsets.symmetric(vertical: wrap ? 3 : 0),
                ),
                child: SizedBox(
                  height: wrap ? null : kLogRowHeight,
                  child: TableCells(
                    columns: _columns(time, this.module),
                    gap: _gap,
                    crossAxisAlignment: wrap
                        ? CrossAxisAlignment.start
                        : CrossAxisAlignment.center,
                    children: [
                      Text(
                        at == null ? '' : consoleTime(at),
                        maxLines: 1,
                        softWrap: false,
                        style: mono.copyWith(color: Tokens.fgFaint),
                      ),
                      Row(
                        children: [
                          SizedBox(
                            width: _levelW,
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: _badge,
                            ),
                          ),
                          Expanded(
                            child: MouseRegion(
                              cursor: SystemMouseCursors.click,
                              child: GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: onTapModule,
                                child: Align(
                                  alignment: Alignment.centerLeft,
                                  child: module,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      message,
                    ],
                  ),
                ),
              ),
              if (_error)
                Positioned(
                  left: 0,
                  top: 0,
                  bottom: 0,
                  width: 3,
                  child: ColoredBox(color: Tokens.red),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// The line on two rows; a command and its answers on one, under the
  /// messages.
  Widget _stacked(Widget module, Widget message, DateTime? at) {
    final time = at == null
        ? null
        : Text(
            consoleTime(at),
            maxLines: 1,
            softWrap: false,
            style: _mono.copyWith(fontSize: 11, color: Tokens.fgFaint),
          );
    final log = line.kind == ConsoleLineKind.log;
    final input = line.kind == ConsoleLineKind.input;
    return Semantics(
      selected: selected,
      button: true,
      label: line.plain,
      excludeSemantics: true,
      onTap: onTap,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: ColoredBox(
          color: selected ? Tokens.accentWash : Colors.transparent,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: _levelW,
                  height: 16,
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: _badge,
                  ),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (log)
                        ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 18),
                          child: Row(
                            spacing: 8,
                            children: [
                              Expanded(child: module),
                              ?time,
                            ],
                          ),
                        ),
                      message,
                    ],
                  ),
                ),
                if (input && time != null)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(start: 8),
                    child: time,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// [text] with its hits marked: amber under, the current one filled.
  TextSpan _spans(String text, LogField field, TextStyle style) {
    final hits = [
      for (final m in matches)
        if (m.field == field) m,
    ];
    if (hits.isEmpty) return TextSpan(text: text, style: style);
    final out = <InlineSpan>[];
    var at = 0;
    for (final m in hits) {
      if (m.range.start < at || m.range.end > text.length) continue;
      if (m.range.start > at) {
        out.add(TextSpan(text: text.substring(at, m.range.start)));
      }
      final cur = m == current;
      out.add(
        WidgetSpan(
          alignment: PlaceholderAlignment.baseline,
          baseline: TextBaseline.alphabetic,
          child: _Hit(
            text: text.substring(m.range.start, m.range.end),
            current: cur,
            style: style.copyWith(
              color: cur
                  ? (Tokens.palette.isDark ? Tokens.onAccent : Tokens.fg)
                  : Tokens.fg,
            ),
          ),
        ),
      );
      at = m.range.end;
    }
    if (at < text.length) out.add(TextSpan(text: text.substring(at)));
    return TextSpan(style: style, children: out);
  }
}

/// A search hit: its text on amber, rounded, the current one filled and
/// a little larger than its text.
class _Hit extends StatelessWidget {
  const _Hit({required this.text, required this.current, required this.style});

  final String text;
  final bool current;
  final TextStyle style;

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _HitPainter(
      Tokens.amber.withValues(alpha: current ? 1 : 0.18),
      current ? 2 : 0,
    ),
    child: Text(text, style: style, maxLines: 1, softWrap: false),
  );
}

class _HitPainter extends CustomPainter {
  const _HitPainter(this.color, this.spread);

  final Color color;
  final double spread;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        (Offset.zero & size).inflate(spread),
        Radius.circular(3 + spread),
      ),
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(_HitPainter old) =>
      old.color != color || old.spread != spread;
}
