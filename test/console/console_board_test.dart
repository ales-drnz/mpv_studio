import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/features/console/board/console_toolbar.dart';
import 'package:mpv_studio/features/console/console_log.dart';
import 'package:mpv_studio/features/console/console_page.dart';
import 'package:mpv_studio/features/console/log_search.dart';
import 'package:mpv_studio/shell/status_notes.dart';
import 'package:mpv_studio/ui/layout/layout.dart';

import '../queue/queue_fake.dart';
import '../support/layout_harness.dart';
import 'console_fixture.dart';
import '../support/find_tooltip.dart';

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

  /// Whether the page is on show (the shell keeps hidden pages built).
  late ValueNotifier<bool> onShow;

  Future<void> pump(
    WidgetTester tester, {
    Size size = const Size(1440, 900),
  }) async {
    onShow = ValueNotifier(true);
    addTearDown(onShow.dispose);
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
            child: ValueListenableBuilder(
              valueListenable: onShow,
              builder: (context, visible, child) =>
                  Visibility.maintain(visible: visible, child: child!),
              child: ConsoleView(
                player: player,
                log: log,
                onLevel: levels.add,
                onSetting: opened.add,
              ),
            ),
          ),
        ),
      ),
      size: size,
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
    // A line more counts at once.
    player.log.add(
      const MpvLogEntry(prefix: 'ao', level: LogLevel.error, text: 'Gone'),
    );
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.bySemanticsLabel('Error, 2'), findsOneWidget);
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

  testWidgets('a row tapped after the oldest lines go selects its own', (
    tester,
  ) async {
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
    void say(int n) => player.log.add(
      MpvLogEntry(prefix: 'demux', level: LogLevel.info, text: 'line $n'),
    );
    // The log full, its rows built, then two more lines: the two oldest
    // go, and every row in view moves up two places.
    for (var n = 0; n < 2000; n++) {
      say(n);
    }
    // Until the log has followed to its end.
    for (var k = 0; k < 6; k++) {
      await tester.pump();
    }
    say(2000);
    say(2001);
    await tester.pump();
    await tester.pump();
    await tester.tap(find.text('line 1990'));
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(copied, endsWith('[demux] line 1990'));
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

  testWidgets('an empty line shows its hint alone, no pick over it', (
    tester,
  ) async {
    await pump(tester);
    await tester.showKeyboard(field());
    await tester.enterText(field(), 'g');
    await tester.enterText(field(), '');
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('mpv command, or help'), findsOneWidget);
    final line = find.ancestor(of: field(), matching: find.byType(Stack)).first;
    expect(
      find.descendant(
        of: line,
        matching: find.byWidgetPredicate(
          (w) => w is RichText && w.text.toPlainText() == 'get',
        ),
      ),
      findsNothing,
    );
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
    expect(notes.note?.message, 'Log cleared, 6 lines');
    notes.note!.onUndo!();
    await tester.pump();
    expect(find.text('Audio device: pipewire'), findsOneWidget);
    await end(tester);
  });

  testWidgets('the watches read only while the Console shows', (tester) async {
    await pump(tester);
    await tester.tap(find.bySemanticsLabel(RegExp('^Watches')));
    await tester.pump(const Duration(milliseconds: 600));
    expect(player.rawReads, contains('time-pos'));
    // The position rounds whole: 59.999 s is a minute.
    player.rawProperties['time-pos'] = '59.999000';
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('1:00.00'), findsOneWidget);
    // Another page in front: the Console stays built, the reading stops.
    onShow.value = false;
    await tester.pump();
    player.rawReads.clear();
    await tester.pump(const Duration(seconds: 2));
    expect(player.rawReads, isEmpty);
    onShow.value = true;
    await tester.pump(const Duration(milliseconds: 600));
    expect(player.rawReads, contains('time-pos'));
    // A window too narrow for the board: no watches, no reading.
    setStudioView(tester, const Size(700, 900));
    await tester.pump();
    player.rawReads.clear();
    await tester.pump(const Duration(seconds: 2));
    expect(player.rawReads, isEmpty);
    await end(tester);
  });

  testWidgets('a slow engine is not asked again before it answers', (
    tester,
  ) async {
    await pump(tester);
    player.rawGate = Completer<void>();
    await tester.tap(find.bySemanticsLabel(RegExp('^Watches')));
    await tester.pump();
    player.rawReads.clear();
    await tester.pump(const Duration(seconds: 2));
    // The first reading still waits: no other started over it.
    expect(player.rawReads, isEmpty);
    player.rawGate!.complete();
    player.rawGate = null;
    await tester.pump(const Duration(milliseconds: 600));
    expect(player.rawReads.length, greaterThan(1));
    await end(tester);
  });

  testWidgets('a watch\'s name takes a W as a letter', (tester) async {
    await pump(tester);
    await tester.tap(find.bySemanticsLabel(RegExp('^Watches')));
    await tester.pump();
    await tester.tap(find.bySemanticsLabel('Watch a property').last);
    await tester.pump();
    await tester.pump();
    final typed = tester
        .widgetList<EditableText>(find.byType(EditableText))
        .where((e) => e.focusNode.hasFocus);
    expect(typed, hasLength(1));
    // The field open for the name: W is left to it, a letter (no
    // shortcut takes the key).
    expect(await tester.sendKeyEvent(LogicalKeyboardKey.keyW), isFalse);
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

  testWidgets('the narrowest board fits its toolbar', (tester) async {
    await pump(tester, size: const Size(860, 800));
    expect(tester.takeException(), isNull);
    await tester.enterText(search(), 'pipewire');
    await tester.pump();
    expect(tester.takeException(), isNull);
    // The levels as their letters, the names in tooltips: the search
    // keeps room.
    expect(find.text('Warn'), findsNothing);
    expect(find.byTooltip('Warn'), findsOneWidget);
    expect(tester.getSize(search()).width, greaterThan(80));
    await end(tester);
  });

  testWidgets('a narrow search box leaves the stepping to Enter and F3', (
    tester,
  ) async {
    final controller = TextEditingController(text: 'ao');
    final focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);
    await pumpStudio(
      tester,
      Scaffold(
        body: Center(
          child: SizedBox(
            width: 150,
            child: LogSearchBox(
              controller: controller,
              focus: focus,
              search: const LogSearch('ao'),
              current: 0,
              total: 3,
              onPrevious: () {},
              onNext: () {},
              onCase: () {},
              onRegex: () {},
            ),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(findTooltip('Next match'), findsNothing);
    expect(find.byTooltip('Regular expression'), findsOneWidget);
  });

  testWidgets('a 1000 px page keeps the search room to type', (tester) async {
    await pump(tester, size: const Size(1000, 800));
    expect(tester.takeException(), isNull);
    // The page's name goes to the sidebar's care.
    expect(find.text('Console'), findsNothing);
    expect(tester.getSize(search()).width, greaterThan(60));
    await tester.enterText(search(), 'pipewire');
    await tester.pump();
    expect(tester.takeException(), isNull);
    await end(tester);
  });

  testWidgets('wrapped lines keep room for the message by wide columns', (
    tester,
  ) async {
    await pump(tester, size: const Size(1000, 800));
    await tester.drag(
      find.bySemanticsLabel('Time column width'),
      const Offset(400, 0),
    );
    await tester.pump();
    await tester.drag(
      find.bySemanticsLabel('Module column width'),
      const Offset(400, 0),
    );
    await tester.pump();
    await tester.tap(find.byTooltip('More'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Wrap long lines'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    // The message keeps a column of its own, the table scrolls across.
    expect(
      tester.getSize(find.text('Audio device: pipewire')).width,
      greaterThan(100),
    );
    await end(tester);
  });

  testWidgets('the hit stays on its line as old lines drop off', (
    tester,
  ) async {
    await pump(tester);
    void add(String text) => player.log.add(
      MpvLogEntry(prefix: 'ao', level: LogLevel.info, text: text),
    );
    add('needle A');
    for (var i = 0; i < 1980; i++) {
      add('filler $i');
    }
    add('needle B');
    await tester.pump();
    await tester.enterText(search(), 'needle');
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.f3);
    await tester.pump();
    expect(find.text('2/2'), findsOneWidget);
    // Thirty lines more: needle A drops off the top, B stays the hit.
    for (var i = 0; i < 30; i++) {
      add('more $i');
    }
    add('needle C');
    await tester.pump();
    expect(find.text('1/2'), findsOneWidget);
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

  testWidgets('on a narrow page the search runs the line under the bar', (
    tester,
  ) async {
    await pump(tester, size: const Size(860, 700));
    final box = tester.getRect(find.byType(LogSearchBox));
    // 24 in on the left as the bar, 12 on the right under its last button.
    expect(box.left, 24);
    expect(box.right, 860 - 12);
    await end(tester);
  });

  testWidgets('a command and its answer show without credentials', (
    tester,
  ) async {
    await pump(tester);
    player.rawProperties['path'] = 'smb2://me:secret@nas/a.flac';
    await tester.enterText(
      find.byType(TextField).last,
      'loadfile smb2://me:secret@nas/b.flac',
    );
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pump();
    await tester.enterText(find.byType(TextField).last, 'get path');
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pumpAndSettle();
    expect(find.textContaining('nas/a.flac', findRichText: true), findsWidgets);
    expect(find.textContaining('nas/b.flac', findRichText: true), findsWidgets);
    expect(find.textContaining('secret', findRichText: true), findsNothing);
  });

  testWidgets('the Reference still opens its setting after a run', (
    tester,
  ) async {
    await pump(tester);
    await tester.enterText(find.byType(TextField).last, 'set volume 60');
    await tester.pumpAndSettle();
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel(RegExp(r'^Open .* in Settings$')));
    expect(opened, hasLength(1));
  });

  testWidgets('the Watches open with none left', (tester) async {
    await pump(tester);
    await tester.tap(find.text('Watches'));
    await tester.pumpAndSettle();
    for (final name in const [
      'time-pos',
      'audio-params',
      'demuxer-cache-duration',
      'cache-buffering-state',
      'volume',
    ]) {
      await tester.tap(
        find.bySemanticsLabel(RegExp('^$name, ')),
        buttons: kSecondaryButton,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Stop watching'));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text('History'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Watches'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
