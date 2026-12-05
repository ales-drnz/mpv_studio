import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_studio/shell/desktop_shell.dart';
import 'package:mpv_studio/shell/mobile_shell.dart';
import 'package:mpv_studio/shell/nav_parts.dart';
import 'package:mpv_studio/shell/phone_more.dart';
import 'package:mpv_studio/shell/sections.dart';
import 'package:mpv_studio/shell/status_bar.dart';
import 'package:mpv_studio/studio/app_info.dart';
import 'package:mpv_studio/ui/layout/layout.dart';

import '../support/demo_page.dart';
import '../support/layout_harness.dart';

/// The phone's More as the design board draws it: a destination of the
/// tab bar, in place, with the bar and the mini-player still there.
void main() {
  setUpAll(loadStudioFonts);

  Future<ShellHarness> pump(
    WidgetTester tester, {
    Size size = const Size(412, 915),
    Section section = Section.queue,
  }) => pumpShell(tester, size: size, input: InputMode.touch, section: section);

  Finder tab(String label) => find.widgetWithText(PhoneTab, label);

  Future<void> openMore(WidgetTester tester) async {
    await tester.tap(tab('More'));
    await tester.pumpAndSettle();
  }

  Section shown(WidgetTester tester) => tester
      .widget<DemoPage>(
        find.byWidgetPredicate((w) => w is DemoPage, skipOffstage: true),
      )
      .section;

  testWidgets('the More tab opens it in place, the bar still there', (
    tester,
  ) async {
    await pump(tester);
    await openMore(tester);
    expect(find.byType(PhoneMore), findsOneWidget);
    expect(find.byType(MorePage), findsNothing);
    expect(tab('Queue'), findsOneWidget);
    expect(tester.widget<PhoneTab>(tab('More')).active, isTrue);
    expect(tester.widget<PhoneTab>(tab('Queue')).active, isFalse);
    // The page under it waits, hidden.
    expect(find.byType(DemoPage), findsNothing);
    for (final t in ['Engine', 'Console', 'Lab', 'Settings', 'Theme']) {
      expect(find.text(t), findsOneWidget);
    }
    expect(
      find.text('$appName $appVersion · mpv_audio_kit $kitVersion'),
      findsOneWidget,
    );
  });

  testWidgets('Back closes it on the page it was opened on', (tester) async {
    await pump(tester);
    await openMore(tester);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(PhoneMore), findsNothing);
    expect(shown(tester), Section.queue);
  });

  testWidgets('a row opens its section and closes More', (tester) async {
    await pump(tester);
    await openMore(tester);
    await tester.tap(find.text('Console'));
    await tester.pumpAndSettle();
    expect(find.byType(PhoneMore), findsNothing);
    expect(shown(tester), Section.console);
    // More stays the tab of its sections.
    expect(tester.widget<PhoneTab>(tab('More')).active, isTrue);
  });

  testWidgets('a tab leaves it for that tab', (tester) async {
    await pump(tester);
    await openMore(tester);
    await tester.tap(tab('Effects'));
    await tester.pumpAndSettle();
    expect(find.byType(PhoneMore), findsNothing);
    expect(shown(tester), Section.effects);
  });

  testWidgets('the tab of the page under it closes it there', (tester) async {
    await pump(tester);
    await openMore(tester);
    await tester.tap(tab('Queue'));
    await tester.pumpAndSettle();
    expect(find.byType(PhoneMore), findsNothing);
    expect(shown(tester), Section.queue);
  });

  testWidgets('the theme is a connected group that switches it', (
    tester,
  ) async {
    final app = await pump(tester);
    await openMore(tester);
    expect(app.theme.mode, ThemeMode.dark);
    await tester.tap(find.bySemanticsLabel('Theme: Light'));
    await tester.pumpAndSettle();
    expect(app.theme.mode, ThemeMode.light);
    await tester.tap(find.bySemanticsLabel('Theme: System'));
    await tester.pumpAndSettle();
    expect(app.theme.mode, ThemeMode.system);
  });

  testWidgets('Licenses opens the license page', (tester) async {
    await pump(tester);
    await openMore(tester);
    await tester.tap(find.bySemanticsLabel('Open source licenses'));
    await tester.pumpAndSettle();
    expect(find.byType(LicensePage), findsOneWidget);
  });

  testWidgets('the mini-player opening Now Playing leaves More', (
    tester,
  ) async {
    final app = await pump(tester);
    await openMore(tester);
    app.router.go(Section.nowPlaying.path);
    await tester.pumpAndSettle();
    expect(find.byType(PhoneMore), findsNothing);
  });

  testWidgets("a row says what the app gives, else what it holds", (
    tester,
  ) async {
    await pumpStudio(
      tester,
      Scaffold(
        body: PhoneMore(
          current: Section.queue,
          onSelect: (_) {},
          notes: (context, s) =>
              s == Section.engine ? const Text('mpv 0.40') : null,
          trailing: (context, s) =>
              s == Section.console ? const SidebarBadge(2) : null,
        ),
      ),
      size: const Size(412, 915),
      input: InputMode.touch,
    );
    expect(find.text('mpv 0.40'), findsOneWidget);
    expect(find.text('Log and mpv commands'), findsOneWidget);
    // The board's larger badge.
    expect(tester.getSize(find.byType(SidebarBadge)).height, 22);
  });

  testWidgets("the Console's errors ride on its row", (tester) async {
    await pumpShell(
      tester,
      size: const Size(412, 915),
      input: InputMode.touch,
      sidebarTrailing: (context, s) =>
          s == Section.console ? const SidebarBadge(2) : null,
    );
    await openMore(tester);
    expect(
      find.descendant(
        of: find.byType(PhoneMore),
        matching: find.byType(SidebarBadge),
      ),
      findsOneWidget,
    );
  });

  test('the engine in a line', () {
    final state = demoPlayer().state;
    expect(engineLine(state, 3), 'PipeWire 48 kHz · 3 filters');
    expect(engineLine(state, 1), 'PipeWire 48 kHz · 1 filter');
    expect(engineLine(state, 0), 'PipeWire 48 kHz');
  });

  for (final size in const [Size(320, 568), Size(360, 640), Size(412, 915)]) {
    testWidgets('no overflow at $size', (tester) async {
      await pump(tester, size: size);
      await openMore(tester);
      expect(find.byType(PhoneMore), findsOneWidget);
      expectNoOverflow(tester);
    });
  }

  testWidgets('Settings goes back to More in place', (tester) async {
    await pump(tester, section: Section.settings);
    expect(find.byType(MobileShell), findsOneWidget);
    final scope = tester.element(find.byType(DemoPage));
    PhoneMoreScope.maybeOf(scope)!();
    await tester.pumpAndSettle();
    expect(find.byType(PhoneMore), findsOneWidget);
  });
}
