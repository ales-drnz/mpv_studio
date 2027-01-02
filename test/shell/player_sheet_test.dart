import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_studio/shell/mini_player.dart';
import 'package:mpv_studio/shell/mobile_shell.dart';
import 'package:mpv_studio/shell/player_sheet.dart';
import 'package:mpv_studio/shell/sections.dart';
import 'package:mpv_studio/ui/layout/layout.dart';
import 'package:mpv_studio/ui/widgets/fade_switch.dart';

import '../support/demo_page.dart';
import '../support/layout_harness.dart';

/// How the sections come and go, and the phone's Now Playing rises out of
/// the mini-player and goes back into it.
void main() {
  setUpAll(loadStudioFonts);

  Future<void> pumpPhone(WidgetTester tester) => pumpShell(
    tester,
    size: const Size(412, 915),
    input: InputMode.touch,
    page: (s) => DemoPage(section: s),
  );

  Finder page(Section s) => find.text('page ${s.name}');
  final mini = find.byKey(const ValueKey('mini-info'));
  double top(WidgetTester tester) => tester
      .getTopLeft(
        find.byWidgetPredicate(
          (w) => w is DemoPage && w.section == Section.nowPlaying,
        ),
      )
      .dy;

  testWidgets('Now Playing rises over the section and goes back', (
    tester,
  ) async {
    await pumpPhone(tester);
    await tester.tap(mini);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    // Both show on the way.
    expect(page(Section.queue), findsOneWidget);
    expect(top(tester), inExclusiveRange(0, 915));
    final half = top(tester);
    await tester.pump(const Duration(milliseconds: 60));
    expect(top(tester), lessThan(half));
    await tester.pumpAndSettle();
    expect(top(tester), 0);
    expect(page(Section.queue), findsNothing);
    expect(find.byType(MiniPlayer), findsNothing);

    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(page(Section.nowPlaying), findsOneWidget);
    expect(page(Section.queue), findsOneWidget);
    await tester.pumpAndSettle();
    expect(page(Section.nowPlaying), findsNothing);
    expect(page(Section.queue), findsOneWidget);
    expect(mini, findsOneWidget);
  });

  testWidgets('open, it reaches the foot of the screen', (tester) async {
    await pumpShell(
      tester,
      size: const Size(412, 915),
      input: InputMode.touch,
      padding: const EdgeInsets.only(top: 32, bottom: 24),
      section: Section.nowPlaying,
      page: (s) => DemoPage(section: s),
    );
    final page = find.byWidgetPredicate(
      (w) => w is DemoPage && w.section == Section.nowPlaying,
    );
    expect(tester.getRect(page), const Rect.fromLTRB(0, 32, 412, 915));
    // The page ends its own content above the home indicator.
    expect(MediaQuery.paddingOf(tester.element(page)).bottom, 24);
  });

  testWidgets('it follows the finger up from the mini-player', (tester) async {
    await pumpPhone(tester);
    final finger = await tester.startGesture(tester.getCenter(mini));
    await finger.moveBy(const Offset(0, -30));
    await tester.pump();
    await finger.moveBy(const Offset(0, -100));
    await tester.pump();
    await tester.pump();
    final at = top(tester);
    await finger.moveBy(const Offset(0, -100));
    await tester.pump();
    expect(top(tester), moreOrLessEquals(at - 100, epsilon: 12));
    // Back down where it was: it stays closed.
    await finger.moveBy(const Offset(0, 330));
    await tester.pump(const Duration(seconds: 1));
    await finger.moveBy(const Offset(0, 1));
    await finger.up();
    await tester.pumpAndSettle();
    expect(page(Section.queue), findsOneWidget);
    expect(page(Section.nowPlaying), findsNothing);

    // Let go on the way, it goes on up.
    final again = await tester.startGesture(tester.getCenter(mini));
    for (var i = 0; i < 2; i++) {
      await again.moveBy(const Offset(0, -100));
      await tester.pump(const Duration(milliseconds: 200));
    }
    await again.up();
    await tester.pumpAndSettle();
    expect(top(tester), 0);
    expect(page(Section.queue), findsNothing);
  });

  testWidgets('a quick swipe up opens it', (tester) async {
    await pumpPhone(tester);
    await tester.fling(mini, const Offset(0, -80), 1200);
    await tester.pumpAndSettle();
    expect(top(tester), 0);
  });

  testWidgets('another section fades in, with nothing of the last', (
    tester,
  ) async {
    await pumpPhone(tester);
    await tester.tap(find.widgetWithText(PhoneTab, 'Effects'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 40));
    expect(page(Section.queue), findsNothing);
    final fade = find.ancestor(
      of: page(Section.effects),
      matching: find.descendant(
        of: find.byType(FadeSwitch),
        matching: find.byType(FadeTransition),
      ),
    );
    double lowest() => tester
        .widgetList<FadeTransition>(fade)
        .map((f) => f.opacity.value)
        .reduce((a, b) => a < b ? a : b);
    expect(lowest(), inExclusiveRange(0, 1));
    await tester.pumpAndSettle();
    expect(lowest(), 1);
  });

  testWidgets('with reduced motion both are there at once', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await pumpPhone(tester);
    await tester.tap(mini);
    await tester.pump();
    await tester.pump();
    expect(top(tester), 0);
    expect(page(Section.queue), findsNothing);
  });

  testWidgets('a section behind another knows it is hidden', (tester) async {
    final shows = <Section, bool>{};
    final field = FocusNode(), player = FocusNode();
    addTearDown(field.dispose);
    addTearDown(player.dispose);
    Widget page(Section s) => Builder(
      builder: (context) {
        shows[s] = Visibility.of(context);
        return s == Section.effects
            ? Focus(focusNode: field, child: const SizedBox())
            : s == Section.nowPlaying
            ? Focus(focusNode: player, child: const SizedBox())
            : const SizedBox();
      },
    );
    Future<void> show(Section s) async {
      await tester.pumpWidget(
        MaterialApp(
          home: SectionStack(
            index: s.index,
            children: [for (final s in Section.values) page(s)],
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    // Effects, Engine, Settings and Console stop their meters, taps and
    // readings by it.
    await show(Section.effects);
    expect(shows[Section.effects], isTrue);
    expect(shows[Section.console], isFalse);
    field.requestFocus();
    await tester.pump();
    expect(field.hasFocus, isTrue);
    await show(Section.console);
    expect(field.hasFocus, isFalse, reason: 'what is typed goes there');
    expect(shows[Section.effects], isFalse);
    expect(shows[Section.console], isTrue);
    await show(Section.nowPlaying);
    expect(shows[Section.console], isFalse);
    expect(shows[Section.nowPlaying], isTrue);
    player.requestFocus();
    await tester.pump();
    expect(player.hasFocus, isTrue);
    await show(Section.queue);
    expect(player.hasFocus, isFalse);
  });
}
