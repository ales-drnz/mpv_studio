import 'dart:math' as math;

import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/material.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../shell/ui_memory.dart';
import '../../../ui/tokens.dart';
import '../../../ui/widgets/empty_state.dart';
import '../log_search.dart';
import '../widgets/console_log_view.dart';
import 'console_toolbar.dart';

/// The columns of the log: time, level, module, then the message. Time
/// and Module start at the board's widths and the user can drag them.
const double _levelW = 26;
const double kTimeWidth = 100, kModuleWidth = 104;
const double _minColumn = 48, _maxColumn = 480;

/// The least width a wrapped message is given.
const double _wrapMessage = 240;
const _rowPadding = EdgeInsets.only(left: 20, right: 16);

/// A row of the log, without wrapping.
const double kLogRowHeight = 22;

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

  final double time, module;
  final ValueChanged<double> onTime, onModule;

  /// A drag or a reset ended: the widths to keep.
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    final style = Tokens.body.copyWith(
      fontSize: 11.5,
      fontWeight: FontWeight.w600,
      color: Tokens.fgFaint,
    );
    return Container(
      height: 30,
      padding: _rowPadding,
      child: Row(
        children: [
          SizedBox(
            width: time,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: ExcludeSemantics(child: Text('Time', style: style)),
                ),
                Positioned(
                  right: 0,
                  top: 0,
                  bottom: 0,
                  child: _ResizeHandle(
                    label: 'Time column width',
                    width: time,
                    initial: kTimeWidth,
                    onChanged: onTime,
                    onDone: onDone,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: _levelW),
          SizedBox(
            width: module,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: ExcludeSemantics(child: Text('Module', style: style)),
                ),
                Positioned(
                  right: 0,
                  top: 0,
                  bottom: 0,
                  child: _ResizeHandle(
                    label: 'Module column width',
                    width: module,
                    initial: kModuleWidth,
                    onChanged: onModule,
                    onDone: onDone,
                  ),
                ),
              ],
            ),
          ),
          ExcludeSemantics(child: Text('Message', style: style)),
        ],
      ),
    );
  }
}

/// The edge of a column in the header: a resize cursor, a hairline while
/// hovered or dragged, drag to resize, double click to reset.
class _ResizeHandle extends StatefulWidget {
  const _ResizeHandle({
    required this.label,
    required this.width,
    required this.initial,
    required this.onChanged,
    required this.onDone,
  });

  final String label;
  final double width, initial;
  final ValueChanged<double> onChanged;
  final VoidCallback onDone;

  @override
  State<_ResizeHandle> createState() => _ResizeHandleState();
}

class _ResizeHandleState extends State<_ResizeHandle> {
  bool _hover = false, _drag = false;
  late double _from;
  double _dx = 0;

  @override
  Widget build(BuildContext context) => Semantics(
    label: widget.label,
    value: '${widget.width.round()}',
    increasedValue: '${(widget.width + 8).round()}',
    decreasedValue: '${(widget.width - 8).round()}',
    onIncrease: () {
      widget.onChanged((widget.width + 8).clamp(_minColumn, _maxColumn));
      widget.onDone();
    },
    onDecrease: () {
      widget.onChanged((widget.width - 8).clamp(_minColumn, _maxColumn));
      widget.onDone();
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
          _from = widget.width;
          _dx = 0;
        }),
        onHorizontalDragUpdate: (d) {
          _dx += d.delta.dx;
          widget.onChanged((_from + _dx).clamp(_minColumn, _maxColumn));
        },
        onHorizontalDragEnd: (_) {
          setState(() => _drag = false);
          widget.onDone();
        },
        onDoubleTap: () {
          widget.onChanged(widget.initial);
          widget.onDone();
        },
        child: SizedBox(
          width: 8,
          child: Center(
            child: Container(
              width: 1,
              height: 16,
              color: _hover || _drag ? Tokens.line2 : Colors.transparent,
            ),
          ),
        ),
      ),
    ),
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
  });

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
  late double _time =
      UiMemory.recall<double>(context, 'consoleTimeWidth') ?? kTimeWidth;
  late double _module =
      UiMemory.recall<double>(context, 'consoleModuleWidth') ?? kModuleWidth;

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
      final fixed = _rowPadding.horizontal + _time + _levelW + _module;
      // Wrapped, the message keeps a column of its own however wide Time
      // and Module are made: past the page, the table scrolls across.
      final width = widget.wrap
          ? math.max(c.maxWidth, fixed + _wrapMessage)
          : (fixed + _longest() + 8).clamp(c.maxWidth, double.infinity);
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
            Expanded(child: _rows()),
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

  Widget _rows() {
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
      // Room at the foot for the sideways bar.
      padding: const EdgeInsets.only(top: 4, bottom: 12),
      itemExtent: widget.wrap ? null : kLogRowHeight,
      itemCount: lines.length,
      itemBuilder: (context, i) => _LogRow(
        line: lines[i],
        time: _time,
        module: _module,
        stripe: i.isOdd,
        selected: widget.selected(i),
        matches: widget.matches[i] ?? const [],
        current: widget.current?.line == i ? widget.current : null,
        wrap: widget.wrap,
        onTap: () => widget.onTapRow(i),
        onTapModule: () => widget.onTapModule(lines[i].module),
      ),
    );
  }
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
    required this.onTap,
    required this.onTapModule,
  });

  final ConsoleLine line;
  final double time, module;
  final bool stripe, selected, wrap;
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
                  child: Row(
                    crossAxisAlignment: wrap
                        ? CrossAxisAlignment.start
                        : CrossAxisAlignment.center,
                    children: [
                      SizedBox(
                        width: time,
                        child: Text(
                          at == null ? '' : consoleTime(at),
                          maxLines: 1,
                          softWrap: false,
                          style: mono.copyWith(color: Tokens.fgFaint),
                        ),
                      ),
                      SizedBox(
                        width: _levelW,
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: _badge,
                        ),
                      ),
                      SizedBox(
                        width: this.module,
                        child: MouseRegion(
                          cursor: SystemMouseCursors.click,
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: onTapModule,
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: Padding(
                                padding: const EdgeInsets.only(right: 8),
                                child: module,
                              ),
                            ),
                          ),
                        ),
                      ),
                      Expanded(child: message),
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
