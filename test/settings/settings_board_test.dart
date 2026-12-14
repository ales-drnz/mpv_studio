import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/features/settings/setting_anchor.dart';
import 'package:mpv_studio/features/settings/settings_board.dart';
import 'package:mpv_studio/features/settings/settings_catalog.dart';
import 'package:mpv_studio/features/settings/settings_page.dart';
import 'package:mpv_studio/shell/status_notes.dart';
import 'package:mpv_studio/ui/layout/layout.dart';
import 'package:mpv_studio/ui/widgets/controls/board_rows.dart';

import '../support/layout_harness.dart';
import 'studio_fakes.dart';

/// Settings on a desktop, as the design board draws it: the seven
/// groups, the changed dot and reset, every change undoable with its
/// note, the search and the filters keeping the real rows, a text field
/// committed as a whole, the anchored menu, the restart bar.
void main() {
  setUpAll(loadStudioFonts);

  late SettingsHarness h;
  late StatusNotes notes;

  /// Whether the page is on show (the shell keeps hidden pages built).
  late ValueNotifier<bool> onShow;

  Future<void> pump(
    WidgetTester tester, {
    void Function(SettingsHarness h)? before,
  }) async {
    onShow = ValueNotifier(true);
    addTearDown(onShow.dispose);
    h = await SettingsHarness.create(live: true);
    before?.call(h);
    notes = StatusNotes();
    addTearDown(notes.dispose);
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
              child: h.wrap(const SettingsPage()),
            ),
          ),
        ),
      ),
      size: const Size(1440, 900),
    );
  }

  Future<void> network(WidgetTester tester) async {
    await tester.tap(find.bySemanticsLabel(RegExp('^Network')).first);
    await tester.pump(const Duration(milliseconds: 400));
  }

  Finder row(String title) => find.ancestor(
    of: find.text(title),
    matching: find.byType(BoardSettingRow),
  );

  Finder dot(String title) => find.descendant(
    of: row(title),
    matching: find.bySemanticsLabel('Changed'),
  );

  /// The titles of the rows that show (the others are kept but empty).
  List<String> shown(WidgetTester tester) => [
    for (final e in find.byType(BoardSettingRow).evaluate())
      if ((e.renderObject as RenderBox?)?.size.height case final h? when h > 0)
        (e.widget as BoardSettingRow).title,
  ];

  Future<void> end(WidgetTester tester) =>
      tester.pump(const Duration(seconds: 9));

  testWidgets('seven groups; a group shows its sections', (tester) async {
    await pump(tester);
    for (final g in [
      'General',
      'Playback',
      'Loudness',
      'Output',
      'Network',
      'Visuals',
      'Advanced',
    ]) {
      expect(find.bySemanticsLabel(RegExp('^$g')), findsWidgets);
    }
    await network(tester);
    expect(find.text('Network timeout'), findsOneWidget);
    expect(find.text('Connection'), findsWidgets);
    expect(find.text('Demuxer'), findsWidgets);
    await end(tester);
  });

  testWidgets('a group clicked stays under the mouse; the last closes '
      'when it leaves the list', (tester) async {
    await pump(tester);
    Finder item(String g) => find.descendant(
      of: find.byKey(const ValueKey('settings-outline')),
      matching: find.bySemanticsLabel(RegExp('^$g')),
    );
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: tester.getCenter(item('General')));
    await mouse.moveTo(tester.getCenter(item('General')));
    await tester.pump();
    // General is open; Loudness, below it, is clicked.
    expect(find.bySemanticsLabel('Appearance'), findsWidgets);
    final at = tester.getCenter(item('Loudness').first);
    final top = tester.getTopLeft(item('Loudness').first);
    await mouse.moveTo(at);
    await mouse.down(at);
    await mouse.up();
    await tester.pump(const Duration(milliseconds: 400));
    // It did not move: General's sections stay while the mouse is here,
    // Loudness's open under it.
    expect(tester.getTopLeft(item('Loudness').first).dy, top.dy);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('settings-outline')),
        matching: find.bySemanticsLabel('Appearance'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('settings-outline')),
        matching: find.bySemanticsLabel('ReplayGain'),
      ),
      findsOneWidget,
    );
    // A section of the group left open goes to it.
    await mouse.moveTo(
      tester.getCenter(
        find
            .descendant(
              of: find.byKey(const ValueKey('settings-outline')),
              matching: find.bySemanticsLabel('Resume'),
            )
            .first,
      ),
    );
    await mouse.down(
      tester.getCenter(
        find
            .descendant(
              of: find.byKey(const ValueKey('settings-outline')),
              matching: find.bySemanticsLabel('Resume'),
            )
            .first,
      ),
    );
    await mouse.up();
    await tester.pumpAndSettle();
    expect(find.text('Resume from last position'), findsWidgets);
    // Out of the list, the groups no longer current close.
    await mouse.moveTo(const Offset(900, 450));
    await tester.pump();
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('settings-outline')),
        matching: find.bySemanticsLabel('ReplayGain'),
      ),
      findsNothing,
    );
    await end(tester);
  });

  testWidgets('a change shows its dot, its note, and undoes', (tester) async {
    await pump(tester);
    await network(tester);
    expect(dot('Network timeout'), findsNothing);
    await h.player.setNetworkTimeout(const Duration(seconds: 30));
    await tester.pump(const Duration(milliseconds: 400));
    expect(dot('Network timeout'), findsOneWidget);
    expect(notes.note?.message, 'Network timeout 60 → 30 s');
    await tester.tap(find.bySemanticsLabel(RegExp('^Undo')).first);
    await tester.pump(const Duration(milliseconds: 400));
    expect(h.player.state.settings.networkTimeout, const Duration(seconds: 60));
    expect(dot('Network timeout'), findsNothing);
    await end(tester);
  });

  testWidgets('a change made while Settings is hidden is not its own', (
    tester,
  ) async {
    await pump(tester);
    await network(tester);
    onShow.value = false;
    await tester.pump();
    // The transport, a key, another page: not a change to undo here.
    await h.player.setNetworkTimeout(const Duration(seconds: 30));
    await tester.pump(const Duration(milliseconds: 400));
    expect(notes.note, isNull);
    onShow.value = true;
    await tester.pump(const Duration(milliseconds: 400));
    expect(notes.note, isNull);
    await h.player.setNetworkTimeout(const Duration(seconds: 20));
    await tester.pump(const Duration(milliseconds: 400));
    expect(notes.note?.message, 'Network timeout 30 → 20 s');
    await end(tester);
  });

  testWidgets('the reset brings the default back', (tester) async {
    await pump(
      tester,
      before: (h) => h.player.setNetworkTimeout(const Duration(seconds: 30)),
    );
    await network(tester);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.bySemanticsLabel('Reset to default · 60 s'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(h.player.state.settings.networkTimeout, const Duration(seconds: 60));
    await end(tester);
  });

  testWidgets('the search keeps the matching rows, in every group', (
    tester,
  ) async {
    await pump(tester);
    await tester.enterText(find.byType(TextField).first, 'proxy');
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Results'), findsOneWidget);
    expect(shown(tester), ['HTTP proxy']);
    expect(find.text('HTTP proxy'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, '');
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Results'), findsNothing);
    await end(tester);
  });

  testWidgets('Modified keeps the changed rows only', (tester) async {
    await pump(
      tester,
      before: (h) => h.player.setNetworkTimeout(const Duration(seconds: 30)),
    );
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.bySemanticsLabel(RegExp('^Modified')));
    await tester.pump(const Duration(milliseconds: 300));
    final titles = shown(tester);
    expect(titles, contains('Network timeout'));
    expect(titles, isNot(contains('Cookies')));
    await end(tester);
  });

  testWidgets('a text field applies on Enter, reverts on Esc', (tester) async {
    await pump(tester);
    await network(tester);
    final proxy = find.descendant(
      of: row('HTTP proxy'),
      matching: find.byType(TextField),
    );
    await tester.enterText(proxy, 'http://10.0.0.2:3128');
    await tester.pump();
    expect(
      find.text('Enter or leaving the field applies · Esc reverts'),
      findsOneWidget,
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(h.player.state.settings.httpProxy, '');
    await tester.enterText(proxy, 'http://10.0.0.2:3128');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump(const Duration(milliseconds: 400));
    expect(h.player.state.settings.httpProxy, 'http://10.0.0.2:3128');
    await end(tester);
  });

  testWidgets('the HLS variant picks from an anchored menu', (tester) async {
    await pump(tester);
    await network(tester);
    await tester.tap(find.byWidgetPredicate((w) => w is BoardDropdown));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('Pick a rendition by bitrate'), findsOneWidget);
    await tester.tap(find.text('Lowest bitrate'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(h.player.state.settings.hlsBitrate, HlsBitrate.min);
    expect(find.text('Pick a rendition by bitrate'), findsNothing);
    await end(tester);
  });

  testWidgets('what waits for a restart shows in the bar', (tester) async {
    await pump(tester, before: (h) => h.settings.recordForceSeekable(true));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('1 change applies after a player restart'), findsOne);
    await tester.tap(find.bySemanticsLabel('Restart player'));
    await tester.pump();
    expect(h.restarts, 1);
    await tester.tap(find.bySemanticsLabel('Review'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(shown(tester), ['Force seeking']);
    expect(kRestartIds, contains('forceSeeking'));
    await end(tester);
  });

  group('a row asked for shows through the search and the filters', () {
    Future<void> modifiedOn(WidgetTester tester) async {
      await pump(
        tester,
        before: (h) => h.player.setNetworkTimeout(const Duration(seconds: 30)),
      );
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.bySemanticsLabel(RegExp('^Modified')));
      await tester.pump(const Duration(milliseconds: 300));
      expect(shown(tester), isNot(contains(SettingsCatalog.logLevel.title)));
    }

    testWidgets('More, Reset all settings', (tester) async {
      await modifiedOn(tester);
      await tester.tap(find.bySemanticsLabel('More'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      await tester.tap(find.text('Reset all settings…'));
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 300));
      }
      // The filter let go: Advanced shows whole, the reset among it.
      expect(shown(tester), contains(SettingsCatalog.logLevel.title));
      expect(find.bySemanticsLabel('Reset').hitTestable(), findsOneWidget);
      expect(SettingsFocus.requested.value, isNull);
      await end(tester);
    });

    testWidgets('from the palette or the Console', (tester) async {
      await modifiedOn(tester);
      await tester.enterText(find.byType(TextField).first, 'proxy');
      await tester.pump(const Duration(milliseconds: 300));
      SettingsFocus.requested.value = 'cookies';
      await tester.pump(const Duration(milliseconds: 600));
      expect(shown(tester), contains('Cookies'));
      expect(shown(tester), contains('Network timeout'));
      expect(find.text('Results'), findsNothing);
      await end(tester);
    });
  });

  testWidgets('the note undoes its own change, only while it is the last', (
    tester,
  ) async {
    await pump(tester);
    await network(tester);
    await h.player.setNetworkTimeout(const Duration(seconds: 30));
    await tester.pump(const Duration(milliseconds: 400));
    await h.player.setHttpProxy('http://10.0.0.2:3128');
    await tester.pump(const Duration(milliseconds: 400));
    expect(notes.note?.message, startsWith('HTTP proxy'));
    // Undone from the toolbar: the note has nothing left to undo.
    await tester.tap(find.bySemanticsLabel(RegExp('^Undo')).first);
    await tester.pump(const Duration(milliseconds: 400));
    expect(h.player.state.settings.httpProxy, '');
    notes.undo();
    await tester.pump(const Duration(milliseconds: 400));
    expect(h.player.state.settings.networkTimeout, const Duration(seconds: 30));
    expect(notes.note, isNull);
    await end(tester);
  });

  testWidgets('the note goes with the board', (tester) async {
    await pump(tester);
    await network(tester);
    await h.player.setNetworkTimeout(const Duration(seconds: 30));
    await tester.pump(const Duration(milliseconds: 400));
    expect(notes.note, isNotNull);
    await tester.pumpWidget(const SizedBox());
    expect(notes.note, isNull);
    expect(notes.undo(), isFalse);
  });

  testWidgets('an undo the player shows late is not a new change', (
    tester,
  ) async {
    await pump(tester);
    await network(tester);
    (h.player as LiveStudioPlayer).lag = const Duration(milliseconds: 700);
    await h.player.setNetworkTimeout(const Duration(seconds: 30));
    await tester.pump(const Duration(seconds: 1));
    expect(notes.note?.message, 'Network timeout 60 → 30 s');
    await tester.tap(find.bySemanticsLabel(RegExp('^Undo')).first);
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 250));
    }
    expect(h.player.state.settings.networkTimeout, const Duration(seconds: 60));
    // Neither a note nor a new entry: the redo is still there.
    expect(notes.note, isNull);
    expect(find.bySemanticsLabel(RegExp('^Redo: ')), findsOneWidget);
    // Landed, the row is back to its default: its dot goes with it.
    expect(dot('Network timeout'), findsNothing);
    await end(tester);
  });
}
