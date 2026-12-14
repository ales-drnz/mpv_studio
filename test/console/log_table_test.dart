import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_studio/features/console/board/log_table.dart';
import 'package:mpv_studio/shell/ui_memory.dart';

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
}
