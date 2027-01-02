import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/features/console/board/console_toolbar.dart';
import 'package:mpv_studio/features/console/board/log_table.dart';
import 'package:mpv_studio/features/console/console_page.dart';
import 'package:mpv_studio/ui/layout/layout.dart';

import '../queue/queue_fake.dart';
import '../support/layout_harness.dart';
import 'console_fixture.dart';

/// The Console on a phone does what it does on a desktop: the levels with
/// their counts, the modules, the search and its hits, the lines picked
/// and copied, the Reference, the History and the watches.
void main() {
  setUpAll(loadStudioFonts);

  Future<QueueFakePlayer> pump(
    WidgetTester tester, {
    Size size = const Size(412, 915),
    double textScale = 1,
    int more = 0,
  }) async {
    final player = consolePlayer();
    player.rawProperties.addAll({
      'property-list': 'volume,pause,playlist-pos',
      'volume': '70.000000',
      'option-info/volume/type': 'Double',
      'option-info/volume/min': '0.000000',
      'option-info/volume/max': '1000.000000',
    });
    final log = consoleLog(player);
    for (var i = 0; i < more; i++) {
      player.log.add(
        MpvLogEntry(
          prefix: 'demux',
          level: LogLevel.info,
          text: i == 40
              ? 'the one looked for'
              : 'line $i ${'word ' * (i % 30)}',
        ),
      );
    }
    await pumpConsole(
      tester,
      player,
      log,
      size: size,
      input: InputMode.touch,
      textScale: textScale,
    );
    return player;
  }

  Finder command() => find.byType(TextField).last;

  Future<void> type(WidgetTester tester, String text) async {
    await tester.enterText(command(), text);
    await tester.pumpAndSettle();
  }

  Future<void> run(WidgetTester tester, String line) async {
    await type(tester, line);
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pumpAndSettle();
  }

  Future<void> tab(WidgetTester tester, String name) async {
    await tester.tap(find.text(name));
    await tester.pump(const Duration(milliseconds: 100));
  }

  /// Leaves the page, so its watches stop reading.
  Future<void> end(WidgetTester tester) =>
      tester.pumpWidget(const SizedBox.shrink());

  testWidgets('the levels count their lines and set the threshold', (
    tester,
  ) async {
    final player = await pump(tester);
    expect(find.bySemanticsLabel('Warn, 1'), findsOneWidget);
    expect(find.textContaining('Audio device: pipewire'), findsOneWidget);
    expect(find.textContaining('Detected file format'), findsNothing);
    await tester.tap(find.text('Verbose'));
    await tester.pumpAndSettle();
    expect(player.logLevel, LogLevel.v);
    expect(find.textContaining('Detected file format'), findsOneWidget);
    // A long press is the desktop's Alt-click: that level alone.
    await tester.longPress(find.text('Warn'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Header missing'), findsOneWidget);
    expect(find.textContaining('Audio device'), findsNothing);
  });

  testWidgets('the search opens under the title and steps through its hits', (
    tester,
  ) async {
    await pump(tester);
    expect(find.byType(LogSearchBox), findsNothing);
    await tester.tap(find.byTooltip('Search the log'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'm[pP]');
    await tester.tap(find.byTooltip('Regular expression'));
    await tester.pumpAndSettle();
    final hits = find.textContaining(RegExp(r'^1/\d+$'));
    expect(hits, findsOneWidget);
    await tester.tap(find.byTooltip('Next match'));
    await tester.pumpAndSettle();
    expect(find.textContaining(RegExp(r'^2/\d+$')), findsOneWidget);
    await tester.tap(find.byTooltip('Close the search'));
    await tester.pumpAndSettle();
    expect(find.byType(LogSearchBox), findsNothing);
  });

  testWidgets('a hit far off comes into view among lines of any height', (
    tester,
  ) async {
    await pump(tester, more: 400);
    expect(find.textContaining('looked for'), findsNothing);
    await tester.tap(find.byTooltip('Search the log'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'the one looked');
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Next match'));
    await tester.pumpAndSettle();
    final hit = find.descendant(
      of: find.byType(LogTable),
      matching: find.text('the one looked'),
    );
    expect(hit.hitTestable(), findsOneWidget);
  });

  testWidgets('taps pick lines to copy, or their module alone', (tester) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    await pump(tester);
    await tester.tap(find.textContaining('Audio device'));
    await tester.pumpAndSettle();
    expect(find.text('1 line'), findsOneWidget);
    await tester.tap(find.textContaining('Failed to open'));
    await tester.pumpAndSettle();
    expect(find.text('3 lines'), findsOneWidget);
    await tester.tap(find.text('Copy'));
    await tester.pumpAndSettle();
    expect(copied!.split('\n'), hasLength(3));
    await tester.tap(find.byTooltip('Drop the selection'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Audio device'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Only ao'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Audio device'), findsOneWidget);
    expect(find.textContaining('Header missing'), findsNothing);
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('a suggestion is a finger tall and completes the line', (
    tester,
  ) async {
    await pump(tester, size: const Size(360, 780));
    await type(tester, 'get vol');
    final row = find.ancestor(
      of: find.text('volume'),
      matching: find.byType(InkWell),
    );
    expect(tester.getSize(row.first).height, greaterThanOrEqualTo(48));
    await tester.tap(find.text('volume'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(command()).controller!.text, 'get volume ');
  });

  testWidgets('the Reference explains the word typed, without the keys', (
    tester,
  ) async {
    await pump(tester);
    await type(tester, 'set volume 50');
    await tab(tester, 'Reference');
    await tester.pumpAndSettle();
    expect(find.text('0 – 1000'), findsOneWidget);
    expect(find.text('Keys'), findsNothing);
    expect(find.text('Quoting, hooks, Player API routing'), findsOneWidget);
  });

  testWidgets('the History runs a line again and shows its answer', (
    tester,
  ) async {
    final player = await pump(tester);
    await run(tester, 'seek 10');
    await tab(tester, 'History');
    expect(find.text('seek 10'), findsOneWidget);
    await tester.tap(find.byTooltip('Pin'));
    await tester.pumpAndSettle();
    expect(find.text('Pinned'), findsOneWidget);
    await tester.tap(find.text('Run').first);
    await tester.pumpAndSettle();
    expect(player.rawCommands, hasLength(2));
    // Back on the log, where the answer comes.
    expect(find.text('Pinned'), findsNothing);
    expect(find.textContaining('Audio device'), findsOneWidget);
  });

  testWidgets('the watches read while they show, and a tap has the menu', (
    tester,
  ) async {
    await pump(tester);
    await tab(tester, 'Watches');
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('70'), findsOneWidget);
    await tester.tap(find.text('volume'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Stop watching'), findsOneWidget);
    await tester.tap(find.text('Set it…'));
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(tester.widget<TextField>(command()).controller!.text, 'set volume ');
    await end(tester);
  });

  testWidgets('More clears the log, wraps its lines and copies it', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(find.byTooltip('More'));
    await tester.pumpAndSettle();
    for (final t in [
      'Copy visible lines',
      'Only matching lines',
      'Wrap long lines',
      'Level: Trace',
    ]) {
      expect(find.text(t), findsOneWidget, reason: t);
    }
    await tester.tap(find.text('Clear the log'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Audio device'), findsNothing);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Audio device'), findsOneWidget);
  });

  testWidgets('a wide tablet has the side panel beside the log', (
    tester,
  ) async {
    await pump(tester, size: const Size(1200, 800));
    expect(find.text('Log'), findsNothing);
    expect(find.text('Under the cursor'), findsOneWidget);
    expect(find.textContaining('Audio device'), findsOneWidget);
  });

  testWidgets('a routed command says its route in the log', (tester) async {
    final player = await pump(tester);
    await run(tester, 'loadfile "https://x.test/a b.mp3" append-play');
    expect(find.text('via Player.add(), Player.jump(0)'), findsOneWidget);
    expect(player.items.single.uri, 'https://x.test/a b.mp3');
    expect(player.state.playback.playWhenReady, isTrue);
  });

  testWidgets('keyboard: history, Tab completion, Escape and Ctrl+L', (
    tester,
  ) async {
    final player = consolePlayer();
    await pumpConsole(
      tester,
      player,
      consoleLog(player),
      size: const Size(800, 900),
    );
    String text() => tester.widget<TextField>(command()).controller!.text;
    await run(tester, 'seek 10');
    await run(tester, 'seek 20');
    expect(player.rawCommands, [
      ['seek', '10'],
      ['seek', '20'],
    ]);
    await tester.tap(command());
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pumpAndSettle();
    expect(text(), 'seek 20');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pumpAndSettle();
    expect(text(), 'seek 10');
    await type(tester, 'getno');
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    expect(text(), 'getnode ');
    expect(find.text('playlist-pos'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('playlist-pos'), findsNothing);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyL);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(find.textContaining('Audio device'), findsNothing);
    expect(ConsoleView.historyMax, greaterThan(2));
  });
}
