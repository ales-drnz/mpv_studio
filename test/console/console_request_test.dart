import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_studio/features/console/console_page.dart';
import 'package:mpv_studio/shell/player_sheet.dart';
import 'package:mpv_studio/shell/sections.dart';

import '../support/layout_harness.dart';
import 'console_fixture.dart';

void main() {
  setUpAll(loadStudioFonts);

  testWidgets(
    'a line sent from another section leaves the command line ready',
    (tester) async {
      final player = consolePlayer(), log = consoleLog(player);
      late StateSetter go;
      var at = Section.console;
      await pumpStudio(
        tester,
        Scaffold(
          body: StatefulBuilder(
            builder: (context, set) {
              go = set;
              return SectionStack(
                index: at.index,
                children: [
                  for (final s in Section.values)
                    s == Section.console
                        ? ConsoleView(player: player, log: log)
                        : const SizedBox(),
                ],
              );
            },
          ),
        ),
        size: const Size(1280, 800),
      );
      await tester.pump(const Duration(milliseconds: 300));
      go(() => at = Section.effects);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      ConsoleRequest.pending.value = 'get volume';
      go(() => at = Section.console);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(ConsoleRequest.pending.value, isNull);
      expect(
        tester
            .stateList<EditableTextState>(find.byType(EditableText))
            .any((e) => e.widget.focusNode.hasFocus),
        isTrue,
      );
      await tester.pumpWidget(const SizedBox());
    },
  );
}
