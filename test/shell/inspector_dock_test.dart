import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/shell/inspector_dock.dart';
import 'package:mpv_studio/shell/transport_bar.dart';

import '../support/fake_player.dart';
import '../support/layout_harness.dart';
import '../support/find_tooltip.dart';

/// The 0.5 side panel: Up next, Info and Chapters beside the page.
void main() {
  setUpAll(loadStudioFonts);

  FakePlayer queued() => FakePlayer(
    const PlayerState(
      playback: PlaybackState(
        playlist: Playlist([
          Media('file:///music/one.flac', extras: {'title': 'Kveld'}),
          Media('file:///music/two.flac', extras: {'title': 'Departures'}),
          Media('file:///music/three.flac', extras: {'title': 'Low Tide'}),
        ], index: 1),
      ),
      file: FileState(
        chapters: [
          Chapter(time: Duration.zero, title: 'Intro'),
          Chapter(time: Duration(minutes: 1, seconds: 24), title: 'Theme'),
        ],
      ),
    ),
  );

  testWidgets('the transport bar toggle opens it beside the page', (
    tester,
  ) async {
    await pumpShell(tester, size: const Size(1440, 900), dock: true);
    expect(find.text('Now playing'), findsNothing);
    await tester.tap(find.byTooltip('Side panel'));
    await tester.pumpAndSettle();
    expect(find.text('Up next'), findsWidgets);
    expect(
      tester.getTopLeft(find.text('Now playing')).dx,
      greaterThan(1440 - DockController.maxWidth),
      reason: 'on the right of the window',
    );
    expectNoOverflow(tester);

    // Ctrl+I, a command of the palette, closes it again.
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyI);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(find.text('Now playing'), findsNothing);
  });

  testWidgets('a narrow window has no side panel or toggle', (tester) async {
    await pumpShell(tester, size: const Size(1100, 800), dock: true);
    expect(findTooltip('Side panel'), findsNothing);
  });

  testWidgets('the transport bar under 1200 has no panel toggle', (
    tester,
  ) async {
    // The bar shows, but the panel would not: no button for it.
    await pumpShell(tester, size: const Size(1160, 800), dock: true);
    expect(find.byType(TransportBar), findsOneWidget);
    expect(findTooltip('Side panel'), findsNothing);
  });

  testWidgets('a shell without a panel shows no toggle', (tester) async {
    await pumpShell(tester, size: const Size(1440, 900));
    expect(findTooltip('Side panel'), findsNothing);
  });

  group('InspectorDock', () {
    Future<(FakePlayer, DockController)> pumpDock(
      WidgetTester tester, {
      DockTab tab = DockTab.upNext,
    }) async {
      final player = queued();
      final dock = DockController(open: true, tab: tab);
      addTearDown(dock.dispose);
      await pumpStudio(
        tester,
        Scaffold(
          body: Center(
            child: SizedBox(
              width: 340,
              height: 600,
              child: InspectorDock(controller: dock, player: player),
            ),
          ),
        ),
      );
      return (player, dock);
    }

    testWidgets('Up next lists what follows and jumps there', (tester) async {
      final (player, _) = await pumpDock(tester);
      expect(find.text('Departures'), findsOneWidget);
      expect(find.text('Low Tide'), findsOneWidget);
      expect(find.text('Kveld'), findsNothing, reason: 'played already');
      await tester.tap(find.text('Low Tide'));
      expect(player.calls, contains('jump 2'));
    });

    testWidgets('Chapters lists them and seeks to one', (tester) async {
      final (player, dock) = await pumpDock(tester);
      await tester.tap(find.text('Chapters'));
      await tester.pumpAndSettle();
      expect(dock.tab, DockTab.chapters);
      expect(find.text('Theme'), findsOneWidget);
      expect(find.text('1:24'), findsOneWidget);
      await tester.tap(find.text('Theme'));
      expect(player.calls, contains('setChapter 1'));
    });

    testWidgets('the close button closes it', (tester) async {
      final (_, dock) = await pumpDock(tester);
      await tester.tap(find.byTooltip('Close the side panel'));
      expect(dock.isOpen, isFalse);
    });
  });

  test('the width stays within its bounds', () {
    final dock = DockController(width: 900);
    expect(dock.width, DockController.maxWidth);
    dock.resize(-1000);
    expect(dock.width, DockController.minWidth);
    dock.dispose();
  });
}
