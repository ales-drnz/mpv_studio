import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/shell/phone_more.dart';
import 'package:mpv_studio/shell/inspector_dock.dart';
import 'package:mpv_studio/shell/sections.dart';

import '../support/fake_player.dart';
import '../support/layout_harness.dart';

/// Regressions found by the adversarial review of the 0.5 shell.
void main() {
  setUpAll(loadStudioFonts);

  Future<void> ctrl(WidgetTester tester, LogicalKeyboardKey key) async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(key);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
  }

  Future<bool> back(WidgetTester tester) async {
    final handled = await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    return handled;
  }

  testWidgets('the keys work again once the palette closes', (tester) async {
    await pumpShell(
      tester,
      size: const Size(1440, 900),
      section: Section.engine,
    );
    await ctrl(tester, LogicalKeyboardKey.keyK);
    expect(find.text('Go to Queue'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await ctrl(tester, LogicalKeyboardKey.digit3);
    expect(find.text('page queue'), findsOneWidget);

    // Also after a click outside it.
    await ctrl(tester, LogicalKeyboardKey.keyK);
    final palette = tester.getRect(
      find.bySemanticsLabel('Command palette'),
    );
    final outside = Offset(palette.right + 40, palette.center.dy);
    expect(palette.contains(outside), isFalse);
    await tester.tapAt(outside);
    await tester.pumpAndSettle();
    expect(find.text('Go to Queue'), findsNothing);
    await ctrl(tester, LogicalKeyboardKey.keyK);
    expect(find.text('Go to Queue'), findsOneWidget);
  });

  testWidgets('a section key with the palette open closes it', (tester) async {
    await pumpShell(tester, size: const Size(1440, 900));
    await ctrl(tester, LogicalKeyboardKey.keyK);
    await ctrl(tester, LogicalKeyboardKey.digit5);
    expect(find.text('page engine'), findsOneWidget);
    expect(find.bySemanticsLabel('Command palette'), findsNothing);
  });

  testWidgets('Escape closes a popover before the page detail', (tester) async {
    await pumpShell(tester, size: const Size(1440, 900));
    Navigator.of(
      tester.element(find.text('page queue')),
    ).push(MaterialPageRoute<void>(builder: (_) => const Text('detail')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('1.00×'));
    await tester.pumpAndSettle();
    expect(find.text('Keep pitch'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Keep pitch'), findsNothing);
    expect(find.text('detail'), findsOneWidget);
  });

  testWidgets('the More page closes when the window turns wide', (
    tester,
  ) async {
    await pumpShell(tester, size: const Size(360, 780));
    await tester.tap(find.text('More'));
    await tester.pumpAndSettle();
    expect(find.byType(PhoneMore), findsOneWidget);
    setStudioView(tester, const Size(1440, 900));
    await tester.pumpAndSettle();
    expect(find.byType(PhoneMore), findsNothing);
    expect(find.text('Search or run…'), findsOneWidget);
  });

  testWidgets('Back on a More section goes to the tab it came from', (
    tester,
  ) async {
    await pumpShell(tester, size: const Size(360, 780));
    await tester.tap(find.text('More'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Engine'));
    await tester.pumpAndSettle();
    expect(find.text('page engine'), findsOneWidget);
    expect(await back(tester), isTrue);
    expect(find.text('page queue'), findsOneWidget);
  });

  testWidgets('the side panel commands do nothing where it cannot show', (
    tester,
  ) async {
    final shell = await pumpShell(
      tester,
      size: const Size(1100, 800),
      dock: true,
    );
    await ctrl(tester, LogicalKeyboardKey.keyI);
    // Widened, it has not opened by itself.
    setStudioView(tester, const Size(1440, 900));
    await tester.pumpAndSettle();
    expect(find.text('Now playing'), findsNothing);
    expect(shell.router, isNotNull);
  });

  testWidgets('a queue not yet started lists every entry as up next', (
    tester,
  ) async {
    final player = FakePlayer(
      const PlayerState(
        playback: PlaybackState(
          playlist: Playlist([
            Media('file:///a.flac', extras: {'title': 'First'}),
            Media('file:///b.flac', extras: {'title': 'Second'}),
          ], index: -1),
        ),
      ),
    );
    final dock = DockController(open: true);
    addTearDown(dock.dispose);
    await pumpStudio(
      tester,
      Scaffold(
        body: SizedBox(
          width: 340,
          height: 600,
          child: InspectorDock(controller: dock, player: player),
        ),
      ),
    );
    expect(find.text('First'), findsOneWidget);
    expect(find.text('Second'), findsOneWidget);
  });

  testWidgets('the palette fits a low window', (tester) async {
    await pumpShell(tester, size: const Size(1000, 380));
    await ctrl(tester, LogicalKeyboardKey.keyK);
    final panel = tester.getRect(find.bySemanticsLabel('Command palette'));
    expect(panel.bottom, lessThanOrEqualTo(380));
    expectNoOverflow(tester);
  });
}
