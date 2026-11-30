import 'package:flutter/material.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../ui/tokens.dart';
import '../../../ui/widgets/empty_state.dart';
import '../log_search.dart';
import '../widgets/console_log_view.dart';
import 'console_toolbar.dart';

/// The columns of the log: time, level, module, then the message.
const double _timeW = 100, _levelW = 26, _moduleW = 104;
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

/// The head of the log's columns.
class LogHeader extends StatelessWidget {
  const LogHeader({super.key});

  @override
  Widget build(BuildContext context) {
    final style = Tokens.body.copyWith(
      fontSize: 11.5,
      fontWeight: FontWeight.w600,
      color: Tokens.fgFaint,
    );
    return ExcludeSemantics(
      child: Container(
        height: 30,
        padding: _rowPadding,
        child: Row(
          children: [
            SizedBox(
              width: _timeW,
              child: Text('Time', style: style),
            ),
            const SizedBox(width: _levelW),
            SizedBox(
              width: _moduleW,
              child: Text('Module', style: style),
            ),
            Text('Message', style: style),
          ],
        ),
      ),
    );
  }
}

/// The log as the board's table: fixed columns in mono, a light stripe,
/// errors with a red bar, the search hits in amber and the current one
/// filled. A click selects a row, Shift extends; a click on a module
/// shows that module only.
class LogTable extends StatelessWidget {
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

  /// Long messages wrap instead of ending in an ellipsis.
  final bool wrap;
  final String emptyTitle;
  final String? emptyMessage;

  @override
  Widget build(BuildContext context) {
    if (lines.isEmpty) {
      return EmptyState(
        compact: true,
        icon: Icons.terminal_rounded,
        title: emptyTitle,
        message: emptyMessage,
      );
    }
    return ListView.builder(
      controller: controller,
      padding: const EdgeInsets.symmetric(vertical: 4),
      itemExtent: wrap ? null : kLogRowHeight,
      itemCount: lines.length,
      itemBuilder: (context, i) => _LogRow(
        line: lines[i],
        stripe: i.isOdd,
        selected: selected(i),
        matches: matches[i] ?? const [],
        current: current?.line == i ? current : null,
        wrap: wrap,
        onTap: () => onTapRow(i),
        onTapModule: () => onTapModule(lines[i].module),
      ),
    );
  }
}

class _LogRow extends StatelessWidget {
  const _LogRow({
    required this.line,
    required this.stripe,
    required this.selected,
    required this.matches,
    required this.current,
    required this.wrap,
    required this.onTap,
    required this.onTapModule,
  });

  final ConsoleLine line;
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
                        width: _timeW,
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
                        width: _moduleW,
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
