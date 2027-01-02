import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_studio/features/console/board/console_side.dart';
import 'package:mpv_studio/features/console/console_log.dart';

import '../console/console_fixture.dart';
import '../queue/queue_fake.dart';
import '../support/layout_harness.dart';

/// A desktop window has the Console's side panel, whose History lists the
/// commands run, and a tap brings one back.
void main() {
  setUpAll(loadStudioFonts);

  Future<void> pump(WidgetTester tester, Size size) async {
    final player = QueueFakePlayer();
    final log = ConsoleLog()..attach(player);
    addTearDown(log.dispose);
    await pumpConsole(tester, player, log, size: size);
  }

  testWidgets('a wide window lists the commands run', (tester) async {
    await pump(tester, const Size(2560, 1080));
    expect(find.byType(ConsoleSide), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, 'help');
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pumpAndSettle();
    await tester.tap(find.text('History'));
    await tester.pumpAndSettle();
    final ran = find.descendant(
      of: find.byType(ConsoleSide),
      matching: find.text('help'),
    );
    expect(ran, findsOneWidget);
    await tester.tap(ran);
    await tester.pump();
    final field = tester.widget<TextField>(
      find.descendant(
        of: find.byKey(const ValueKey('console-input')),
        matching: find.byType(TextField),
      ),
    );
    expect(field.controller?.text, 'help');
  });

  testWidgets('a narrow window has its tabs instead', (tester) async {
    await pump(tester, const Size(800, 900));
    expect(find.byType(ConsoleSide), findsNothing);
    expect(find.byType(ConsoleTabs), findsOneWidget);
  });
}
