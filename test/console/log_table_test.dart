import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/features/console/board/console_toolbar.dart';
import 'package:mpv_studio/features/console/board/log_table.dart';
import 'package:mpv_studio/features/console/widgets/console_log_view.dart';
import 'package:mpv_studio/shell/ui_memory.dart';
import 'package:mpv_studio/ui/widgets/table_columns.dart';

import '../support/layout_harness.dart';

void main() {
  setUpAll(loadStudioFonts);

  testWidgets('kept column widths come back within the drag bounds', (
    tester,
  ) async {
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await pumpStudio(
      tester,
      MapUiMemory(
        values: {'consoleTimeWidth': 5000.0, 'consoleModuleWidth': 1.0},
        child: Scaffold(
          body: LogTable(
            lines: const [],
            controller: scroll,
            matches: const {},
            current: null,
            selected: (_) => false,
            onTapRow: (_) {},
            onTapModule: (_) {},
            wrap: false,
            emptyTitle: 'No lines',
          ),
        ),
      ),
    );
    final header = tester.widget<LogHeader>(find.byType(LogHeader));
    expect(header.time, 480);
    expect(header.module, 48);
  });

  testWidgets('the headings start over their cells, half a gap after a '
      'line, and the level has no line of its own', (tester) async {
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await pumpStudio(
      tester,
      MapUiMemory(
        values: const {},
        child: Scaffold(
          body: LogTable(
            lines: [
              ConsoleLine(
                ConsoleLineKind.log,
                'audio device opened',
                level: LogLevel.error,
                prefix: 'ao',
                at: DateTime(2026, 12, 16, 9, 30, 12, 345),
              ),
            ],
            controller: scroll,
            matches: const {},
            current: null,
            selected: (_) => false,
            onTapRow: (_) {},
            onTapModule: (_) {},
            wrap: false,
            emptyTitle: 'No lines',
          ),
        ),
      ),
    );
    final edges = find.descendant(
      of: find.byType(LogHeader),
      matching: find.byType(ColumnEdge),
    );
    // Time | Module | Message: two lines, none for the level alone.
    expect(edges, findsNWidgets(2));
    double x(Finder f) => tester.getTopLeft(f).dx;
    // Time over the time, Module over the level's badge it opens with,
    // Message over the message.
    expect(x(find.text('Time')), x(find.text('09:30:12.345')));
    expect(x(find.text('Module')), x(find.byType(LevelBadge)));
    expect(
      x(find.text('Message')),
      x(find.text('audio device opened', findRichText: true)),
    );
    // Each heading as far from the line before it.
    for (final (i, h) in ['Module', 'Message'].indexed) {
      final at = tester.getCenter(edges.at(i)).dx;
      expect(x(find.text(h)) - at, 6, reason: h);
    }
  });
}
