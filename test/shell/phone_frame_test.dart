import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/shell/floating_pill.dart';
import 'package:mpv_studio/shell/mobile_shell.dart';
import 'package:mpv_studio/shell/phone_more.dart';
import 'package:mpv_studio/shell/sections.dart';
import 'package:mpv_studio/ui/layout/layout.dart';
import 'package:mpv_studio/ui/tokens.dart';

import '../support/fake_player.dart';
import '../support/layout_harness.dart';

/// The phone's frame as the design board draws it: the mini player only
/// while something plays, the tab bar, the chrome tone behind it all.
void main() {
  setUpAll(loadStudioFonts);

  const phone = Size(412, 915);
  const insets = EdgeInsets.only(top: 32, bottom: 12);

  Future<void> pump(
    WidgetTester tester, {
    FakePlayer? player,
    Section section = Section.queue,
  }) => pumpShell(
    tester,
    size: phone,
    padding: insets,
    input: InputMode.touch,
    section: section,
    player: player,
  );

  testWidgets('no mini player until something plays', (tester) async {
    final empty = FakePlayer();
    await pump(tester, player: empty);
    expect(find.byKey(const ValueKey('mini-progress')), findsNothing);
    expect(find.bySemanticsLabel('Next'), findsNothing);
    empty.emit(
      (s) => s.copyWith(
        playlist: const Playlist([Media('https://example.test/a.flac')]),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('mini-progress')), findsOneWidget);
  });

  testWidgets('the mini player is a pill: 64, play a circle of 48', (
    tester,
  ) async {
    await pump(tester, player: demoPlayer());
    final play = find.descendant(
      of: find.bySemanticsLabel(RegExp(r'^(Play|Pause)$')),
      matching: find.byType(InkWell),
    );
    expect(tester.getSize(play.first), const Size.square(48));
    final progress = find.byKey(const ValueKey('mini-progress'));
    expect(tester.getSize(progress).height, 3);
    // 8 between the two pills, 24 under them, 16 at their sides.
    final pills = find.byType(FloatingPill);
    final mini = tester.getRect(pills.first);
    final bar = tester.getRect(pills.last);
    expect(mini.height, 64);
    expect(bar.height, 64);
    expect(bar.top - mini.bottom, 8);
    expect(phone.height - bar.bottom, 24);
    expect(bar.left, 16);
    expect(mini.left, 16);
  });

  testWidgets('four tabs, the chrome tone behind the page', (tester) async {
    await pump(tester, player: demoPlayer());
    for (final t in ['Library', 'Queue', 'Effects', 'More']) {
      expect(find.widgetWithText(PhoneTab, t), findsOneWidget);
    }
    final active = tester.widget<PhoneTab>(
      find.widgetWithText(PhoneTab, 'Queue'),
    );
    expect(active.active, isTrue);
    final box = tester.widget<ColoredBox>(
      find
          .descendant(
            of: find.byType(MobileShell),
            matching: find.byType(ColoredBox),
          )
          .first,
    );
    expect(box.color, Tokens.surface2);
  });

  testWidgets('More is the active tab on its sections, and opens More', (
    tester,
  ) async {
    await pump(tester, player: demoPlayer(), section: Section.engine);
    expect(
      tester.widget<PhoneTab>(find.widgetWithText(PhoneTab, 'More')).active,
      isTrue,
    );
    await tester.tap(find.widgetWithText(PhoneTab, 'More'));
    await tester.pumpAndSettle();
    expect(find.byType(PhoneMore), findsOneWidget);
  });

  testWidgets('a hovered tab tints its pill, with no tooltip over it', (
    tester,
  ) async {
    await pump(tester, player: demoPlayer());
    final library = find.widgetWithText(PhoneTab, 'Library');
    Color pill() =>
        (tester
                    .widget<AnimatedContainer>(
                      find.descendant(
                        of: library,
                        matching: find.byType(AnimatedContainer),
                      ),
                    )
                    .decoration!
                as ShapeDecoration)
            .color!;
    expect(pill().a, 0);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(tester.getCenter(library));
    await tester.pumpAndSettle(const Duration(seconds: 2));
    expect(pill(), Tokens.accentWash);
    // Not the ink's wide oval over the pill and the label.
    final ink = tester.widget<InkWell>(
      find.descendant(of: library, matching: find.byType(InkWell)),
    );
    expect(
      ink.overlayColor?.resolve({WidgetState.hovered}),
      Colors.transparent,
    );
    // The label is under the pill: no tooltip repeats it.
    expect(
      find.descendant(of: library, matching: find.byType(Tooltip)),
      findsNothing,
    );
    // More says more than its label.
    expect(
      find.descendant(
        of: find.widgetWithText(PhoneTab, 'More'),
        matching: find.byType(Tooltip),
      ),
      findsOneWidget,
    );
  });
}
