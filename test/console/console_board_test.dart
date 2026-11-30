import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/features/console/console_log.dart';
import 'package:mpv_studio/features/console/console_page.dart';
import 'package:mpv_studio/shell/status_notes.dart';
import 'package:mpv_studio/ui/layout/layout.dart';

import '../queue/queue_fake.dart';
import '../support/layout_harness.dart';
import 'console_fixture.dart';

/// The Console on a desktop, as the design board draws it: the level as a
/// row with counts, a search that finds without filtering, the modules,
/// rows to select and copy, the Reference following the caret with its
/// link to Settings, the History, and the feedback in the status bar.
void main() {
  setUpAll(loadStudioFonts);

  late QueueFakePlayer player;
  late StatusNotes notes;
  late List<LogLevel> levels;
  late List<String> opened;

  Future<void> pump(WidgetTester tester) async {
    player = consolePlayer();
    player.rawProperties.addAll({
      'property-list': 'volume,volume-max,pause,audio-samplerate',
      'volume': '70.000000',
      'option-info/volume/type': 'Double',
      'option-info/volume/min': '0.000000',
      'option-info/volume/max': '1000.000000',
    });
    final log = consoleLog(player);
    notes = StatusNotes();
    addTearDown(notes.dispose);
    levels = [];
    opened = [];
    await pumpStudio(
      tester,
      Scaffold(
        body: StatusNotesScope(
          notes: notes,
          child: TransportPresence(
            barShown: true,
            child: ConsoleView(
              player: player,
              log: log,
              onLevel: levels.add,
              onSetting: opened.add,
            ),
          ),
        ),
      ),
      size: const Size(1440, 900),
    );
    await tester.pump(const Duration(milliseconds: 100));
  }

  Future<void> end(WidgetTester tester) =>
      tester.pump(const Duration(seconds: 9));

  Finder field() => find.byType(EditableText).last;
  Finder search() => find.byType(EditableText).first;

  testWidgets('the level row counts its lines and sets the threshold', (
    tester,
  ) async {
    await pump(tester);
    // Info and errors, each with its count.
    expect(find.bySemanticsLabel('Info, 3'), findsOneWidget);
    expect(find.bySemanticsLabel('Error, 1'), findsOneWidget);
    expect(find.text('Audio device: pipewire'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel(RegExp('^Warn')));
    await tester.pump();
    expect(levels, [LogLevel.warn]);
    expect(player.logLevel, LogLevel.warn);
    expect(find.text('Audio device: pipewire'), findsNothing);
    expect(find.text('mp3float: Header missing'), findsOneWidget);
    await end(tester);
  });

  testWidgets('Alt-click shows that level only', (tester) async {
    await pump(tester);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await tester.tap(find.bySemanticsLabel(RegExp('^Error')));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await tester.pump();
    expect(
      find.text('Failed to open https://example.test/gone.mp3.'),
      findsOneWidget,
    );
    expect(find.text('mp3float: Header missing'), findsNothing);
    expect(find.text('Audio device: pipewire'), findsNothing);
    // The threshold stays where it was.
    expect(levels, isEmpty);
    await end(tester);
  });

  testWidgets('the search finds without filtering, F3 moves on', (
    tester,
  ) async {
    await pump(tester);
    await tester.enterText(search(), 'mpv');
    await tester.pump();
    expect(find.text('1/3'), findsOneWidget);
    // Every line still shows.
    expect(find.text('mp3float: Header missing'), findsOneWidget);
    expect(find.text('Audio device: pipewire'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.f3);
    await tester.pump();
    expect(find.text('2/3'), findsOneWidget);
    await end(tester);
  });

  testWidgets('the regex toggle reads the query as an expression', (
    tester,
  ) async {
    await pump(tester);
    await tester.enterText(search(), '(ffmpeg|stream)');
    await tester.pump();
    expect(find.text('0/0'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Regular expression'));
    await tester.pump();
    expect(find.text('1/2'), findsOneWidget);
    await tester.enterText(search(), '(ffmpeg');
    await tester.pump();
    expect(find.text('bad regex'), findsOneWidget);
    await end(tester);
  });

  testWidgets('Only matching lines filters to the hits', (tester) async {
    await pump(tester);
    await tester.enterText(search(), 'pipewire');
    await tester.pump();
    expect(find.text('mp3float: Header missing'), findsOneWidget);
    await tester.tap(find.byTooltip('More'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Only matching lines'));
    await tester.pumpAndSettle();
    expect(find.text('mp3float: Header missing'), findsNothing);
    expect(find.textContaining('pipewire'), findsWidgets);
    await end(tester);
  });

  testWidgets('a click on a module shows that module only', (tester) async {
    await pump(tester);
    await tester.tap(find.text('ffmpeg').first);
    await tester.pump();
    expect(find.text('mp3float: Header missing'), findsOneWidget);
    expect(find.text('Audio device: pipewire'), findsNothing);
    expect(find.bySemanticsLabel('Modules, ffmpeg'), findsOneWidget);
    await end(tester);
  });

  testWidgets('a selected row copies with its time and module', (tester) async {
    await pump(tester);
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
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await tester.tap(find.text('mp3float: Header missing'));
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(
      copied,
      matches(
        RegExp(r'^\d\d:\d\d:\d\d\.\d{3} \[ffmpeg\] mp3float: Header missing$'),
      ),
    );
    expect(notes.note?.message, 'Line copied');
    await end(tester);
  });

  testWidgets('the Reference follows the caret and links to Settings', (
    tester,
  ) async {
    await pump(tester);
    await tester.enterText(field(), 'set volume ');
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('volume'), findsWidgets);
    expect(
      find.text('The player volume in percent, before the device.'),
      findsOneWidget,
    );
    expect(find.text('0 – 1000'), findsOneWidget);
    expect(find.text('Playback › Volume limit'), findsOneWidget);
    await tester.tap(find.text('Playback › Volume limit'));
    await tester.pump();
    expect(opened, ['volumeLimit']);
    await end(tester);
  });

  testWidgets('the completion shows the rest of the pick as ghost text', (
    tester,
  ) async {
    await pump(tester);
    await tester.showKeyboard(field());
    await tester.enterText(field(), 'set volume-m');
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('1 of 1'), findsOneWidget);
    final ghost = find.byWidgetPredicate(
      (w) =>
          w is RichText &&
          w.text.toPlainText() == 'set volume-max' &&
          w.text is TextSpan,
    );
    expect(ghost, findsOneWidget);
    await end(tester);
  });

  testWidgets('History keeps each line with how it went, and pins', (
    tester,
  ) async {
    await pump(tester);
    await tester.enterText(field(), 'get volume');
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.enterText(field(), 'af add lavfi=[aecho]');
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.bySemanticsLabel(RegExp('^History')));
    await tester.pump();
    expect(find.bySemanticsLabel('History, 2'), findsOneWidget);
    expect(find.text('volume = 70.000000'), findsWidgets);
    final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(gesture.removePointer);
    await gesture.addPointer(location: Offset.zero);
    await gesture.moveTo(tester.getCenter(find.text('get volume').last));
    await tester.pump();
    await tester.tap(find.byTooltip('Pin'));
    await tester.pump();
    expect(find.text('Pinned'), findsOneWidget);
    // Pinned, in Today, and in the log.
    expect(find.text('get volume'), findsNWidgets(3));
    await end(tester);
  });

  testWidgets('Ctrl+L clears into the status bar, Undo puts it back', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(find.text('Audio device: pipewire'));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyL);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(find.text('Audio device: pipewire'), findsNothing);
    expect(notes.note?.message, 'Log cleared · 6 lines');
    notes.note!.onUndo!();
    await tester.pump();
    expect(find.text('Audio device: pipewire'), findsOneWidget);
    await end(tester);
  });

  testWidgets('the side panel hides from the toolbar', (tester) async {
    await pump(tester);
    expect(find.text('Under the cursor'), findsOneWidget);
    await tester.tap(find.byTooltip('Hide the side panel'));
    await tester.pump();
    expect(find.text('Under the cursor'), findsNothing);
    expect(find.byTooltip('Show the side panel'), findsOneWidget);
    await end(tester);
  });

  testWidgets('a long line scrolls sideways on a bar at the foot', (
    tester,
  ) async {
    await pump(tester);
    expect(
      find.byWidgetPredicate(
        (w) =>
            w is SingleChildScrollView && w.scrollDirection == Axis.horizontal,
      ),
      findsNothing,
    );
    player.log.add(
      MpvLogEntry(prefix: 'demux', level: LogLevel.info, text: 'long ' * 80),
    );
    // The log hands it over a microtask later, then a frame shows it.
    await tester.pump();
    await tester.pump();
    expect(find.textContaining('long long'), findsOneWidget);
    final across = find.byWidgetPredicate(
      (w) => w is SingleChildScrollView && w.scrollDirection == Axis.horizontal,
    );
    expect(across, findsOneWidget);
    expect(
      find.ancestor(of: across, matching: find.byType(Scrollbar)),
      findsOneWidget,
    );
    await end(tester);
  });

  testWidgets('Time and Module resize from the header, as a spreadsheet', (
    tester,
  ) async {
    await pump(tester);
    final before = tester.getTopLeft(find.text('Module')).dx;
    final handle = find.bySemanticsLabel('Time column width');
    await tester.drag(handle, const Offset(40, 0));
    await tester.pump();
    expect(tester.getTopLeft(find.text('Module')).dx, before + 40);
    // A row follows the header.
    final message = tester.getTopLeft(find.text('Audio device: pipewire')).dx;
    final module = find.bySemanticsLabel('Module column width');
    await tester.drag(module, const Offset(-30, 0));
    await tester.pump();
    expect(
      tester.getTopLeft(find.text('Audio device: pipewire')).dx,
      message - 30,
    );
    // A double click puts Time back.
    await tester.tap(handle);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(handle);
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.getTopLeft(find.text('Module')).dx, before);
    await end(tester);
  });

  testWidgets('a log line keeps the time it came', (tester) async {
    final log = ConsoleLog(clock: () => DateTime(2026, 11, 30, 16, 42, 7, 112));
    addTearDown(log.dispose);
    log.add(
      const MpvLogEntry(prefix: 'cplayer', level: LogLevel.info, text: 'x'),
    );
    expect(log.backlog.single.at, DateTime(2026, 11, 30, 16, 42, 7, 112));
  });
}
