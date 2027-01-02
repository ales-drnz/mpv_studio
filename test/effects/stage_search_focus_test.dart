import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/features/effects/board/stage_browser.dart';

import '../support/fake_engine.dart';
import '../support/layout_harness.dart';
import 'rack_harness.dart';

/// The search of "Add stage" takes the keys as it opens: they command the
/// player otherwise.
void main() {
  setUpAll(loadStudioFonts);

  Future<void> open(
    WidgetTester tester,
    Future<void> Function() how, {
    List<AudioEffect> stages = const [],
  }) async {
    await pumpRack(tester, FakeEngine(stages), size: const Size(1440, 900));
    await tester.pump(const Duration(milliseconds: 300));
    await how();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(StageBrowser), findsOneWidget);
    expect(tester.testTextInput.hasAnyClients, isTrue);
    // And the page has them back once it closes.
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(StageBrowser), findsNothing);
    expect(
      FocusManager.instance.primaryFocus?.context?.widget,
      isNot(isA<EditableText>()),
    );
  }

  testWidgets('opened with the button', (tester) async {
    await open(tester, () => tester.tap(find.text('Add stage…').last));
  });

  testWidgets('opened with /', (tester) async {
    await open(
      tester,
      () => tester.sendKeyEvent(LogicalKeyboardKey.slash),
      stages: const [BassEffect(gain: 4)],
    );
  });

  testWidgets('/ typed in a field is only a letter', (tester) async {
    await pumpRack(
      tester,
      FakeEngine(const [BassEffect(gain: 4)]),
      size: const Size(1440, 900),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.sendKeyEvent(LogicalKeyboardKey.slash);
    await tester.pump(const Duration(milliseconds: 500));
    final field = FocusManager.instance.primaryFocus;
    expect(await tester.sendKeyEvent(LogicalKeyboardKey.slash), isFalse);
    expect(FocusManager.instance.primaryFocus, field);
  });
}
