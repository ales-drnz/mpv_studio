import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_studio/features/settings/settings_page.dart';
import 'package:mpv_studio/shell/nav_parts.dart';
import 'package:mpv_studio/studio/app_info.dart';
import 'package:mpv_studio/ui/layout/layout.dart';
import 'package:mpv_studio/ui/palette.dart';

import '../settings/studio_fakes.dart';
import '../support/layout_harness.dart';

/// The sidebar keeps the app's own mark and says the whole version; its
/// items stand apart, and so do the Settings outline's, whose section
/// names sit on the middle of their bar.
void main() {
  setUpAll(loadStudioFonts);

  testWidgets('the sidebar shows the app mark and the whole version', (
    tester,
  ) async {
    await pumpShell(tester, size: const Size(1440, 900));
    expect(find.byType(StudioMark), findsOneWidget);
    expect(find.text(appVersion), findsOneWidget);
  });

  for (final (brightness, disc) in [
    (Brightness.dark, Palette.logoGraphite),
    (Brightness.light, Palette.logoWhite),
  ]) {
    testWidgets('the app mark has a ${brightness.name} look', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(brightness: brightness),
          home: const Center(child: StudioMark()),
        ),
      );
      final mark = find.descendant(
        of: find.byType(StudioMark),
        matching: find.byType(CustomPaint),
      );
      // At its real size: Impeller on OpenGL ES draws a circle of 256 or
      // more as a square, even when the canvas scales it down.
      expect(mark, paints..circle(x: 16, y: 16, radius: 16, color: disc));
    });
  }

  testWidgets('sidebar items stand 4 apart', (tester) async {
    await pumpShell(tester, size: const Size(1440, 900));
    final engine = tester.getRect(find.text('Engine').first);
    final console = tester.getRect(find.text('Console').first);
    final rows = [
      for (final f in [find.text('Engine'), find.text('Console')])
        tester.getRect(
          find.ancestor(of: f.first, matching: find.byType(Semantics)).first,
        ),
    ];
    expect(console.top, greaterThan(engine.top));
    expect(rows[1].top - rows[0].bottom, 4);
  });

  testWidgets('a Settings section name sits on the middle of its bar', (
    tester,
  ) async {
    final h = await SettingsHarness.create(live: true);
    await pumpStudio(
      tester,
      Scaffold(
        body: TransportPresence(
          barShown: true,
          child: h.wrap(const SettingsPage()),
        ),
      ),
      size: const Size(1440, 900),
    );
    await tester.tap(find.bySemanticsLabel(RegExp('^Advanced')).first);
    await tester.pump(const Duration(milliseconds: 400));
    final label = find.text('Logging').first;
    final row = find.ancestor(of: label, matching: find.byType(SizedBox)).first;
    expect(
      tester.getCenter(label).dy,
      moreOrLessEquals(tester.getCenter(row).dy, epsilon: 0.5),
    );
    await tester.pump(const Duration(seconds: 9));
  });

  testWidgets('the open Settings group holds its sections in one box', (
    tester,
  ) async {
    final h = await SettingsHarness.create(live: true);
    await pumpStudio(
      tester,
      Scaffold(
        body: TransportPresence(
          barShown: true,
          child: h.wrap(const SettingsPage()),
        ),
      ),
      size: const Size(1440, 900),
    );
    await tester.tap(find.bySemanticsLabel(RegExp('^Advanced')).first);
    await tester.pump(const Duration(milliseconds: 400));
    final box = find.byKey(const ValueKey('open-group'));
    expect(box, findsOneWidget);
    for (final name in ['Logging', 'Engine options']) {
      expect(
        find.descendant(of: box, matching: find.text(name)),
        findsOneWidget,
      );
    }
    expect(
      find.descendant(of: box, matching: find.text('Playback')),
      findsNothing,
    );
    await tester.pump(const Duration(seconds: 9));
  });
}
