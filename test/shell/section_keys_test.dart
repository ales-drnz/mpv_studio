import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_studio/shell/sections.dart';
import 'package:mpv_studio/ui/layout/layout.dart';

import '../settings/settings_page_test.dart' show pumpSettings;
import '../support/demo_page.dart';
import '../support/layout_harness.dart';

Future<void> _ctrl(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await tester.sendKeyEvent(key);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(loadStudioFonts);

  testWidgets('Ctrl+3 opens the Queue and Tab goes into it', (tester) async {
    await pumpShell(
      tester,
      size: const Size(1440, 900),
      section: Section.nowPlaying,
    );
    await _ctrl(tester, LogicalKeyboardKey.digit3);
    expect(find.text('page queue'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    final focused = FocusManager.instance.primaryFocus!.context!;
    final page = focused.findAncestorWidgetOfExactType<DemoPage>();
    expect(page?.section, Section.queue);
  });

  testWidgets('Ctrl+1 to 8 follow the sidebar, top to bottom', (tester) async {
    await pumpShell(tester, size: const Size(1440, 900));
    const digits = [
      LogicalKeyboardKey.digit1,
      LogicalKeyboardKey.digit2,
      LogicalKeyboardKey.digit3,
      LogicalKeyboardKey.digit4,
      LogicalKeyboardKey.digit5,
      LogicalKeyboardKey.digit6,
      LogicalKeyboardKey.digit7,
      LogicalKeyboardKey.digit8,
    ];
    final order = [
      Section.nowPlaying,
      Section.stream,
      Section.queue,
      Section.effects,
      Section.engine,
      Section.console,
      Section.lab,
      Section.settings,
    ];
    // The sidebar shows them in this order, top to bottom.
    final tops = [
      for (final s in order) tester.getTopLeft(find.text(s.title).first).dy,
    ];
    for (var i = 1; i < tops.length; i++) {
      expect(tops[i], greaterThan(tops[i - 1]), reason: order[i].name);
    }
    for (final (i, s) in order.indexed) {
      await _ctrl(tester, digits[i]);
      expect(find.text('page ${s.name}'), findsOneWidget, reason: '${i + 1}');
    }
  });

  testWidgets('Escape closes a group pushed over the settings list', (
    tester,
  ) async {
    await pumpSettings(tester, size: '800x1280', input: InputMode.pointer);
    await tester.tap(find.text('Advanced').first);
    await tester.pumpAndSettle();
    expect(find.text('Engine log level').hitTestable(), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Engine log level').hitTestable(), findsNothing);
  });
}
