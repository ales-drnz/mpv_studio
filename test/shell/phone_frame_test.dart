import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/shell/phone_more.dart';
import 'package:mpv_studio/shell/mobile_shell.dart';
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

  testWidgets('the mini player is the board card: 64, play 48 by 40', (
    tester,
  ) async {
    await pump(tester, player: demoPlayer());
    final play = find.descendant(
      of: find.bySemanticsLabel(RegExp(r'^(Play|Pause)$')),
      matching: find.byType(InkWell),
    );
    expect(tester.getSize(play.first), const Size(48, 40));
    final progress = find.byKey(const ValueKey('mini-progress'));
    expect(tester.getSize(progress).height, 3);
    // 8 above the bar, the bar 80 to the screen's foot.
    expect(tester.getBottomLeft(progress).dy, phone.height - 80 - 8);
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
}
