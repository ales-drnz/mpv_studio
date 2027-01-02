import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/features/settings/setting_anchor.dart';
import 'package:mpv_studio/features/settings/settings_board.dart';
import 'package:mpv_studio/features/settings/settings_catalog.dart';
import 'package:mpv_studio/features/settings/settings_groups.dart';
import 'package:mpv_studio/features/settings/settings_page.dart';
import 'package:mpv_studio/shell/status_notes.dart';
import 'package:mpv_studio/shell/ui_memory.dart';
import 'package:mpv_studio/ui/layout/layout.dart';
import 'package:mpv_studio/ui/widgets/controls/board_rows.dart';

import '../support/finders.dart';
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

  Finder inOutline(String label) => find.descendant(
    of: find.byKey(const ValueKey('settings-outline')),
    matching: find.bySemanticsLabel(RegExp('^$label')),
  );

  /// The section named in the heading, after the group.
  Finder crumb(String section) => find.descendant(
    of: find.byWidgetPredicate(
      (w) => w is Semantics && w.properties.header == true,
    ),
    matching: find.text(section),
  );

  testWidgets('a group opens in place, at its first section; the one open '
      'before closes', (tester) async {
    await pump(tester);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: tester.getCenter(inOutline('General')));
    await tester.pump();
    // General is open; Loudness, below it, is clicked.
    expect(inOutline('Appearance'), findsOneWidget);
    final top = tester.getTopLeft(inOutline('Loudness').first).dy;
    final at = tester.getCenter(inOutline('Loudness').first);
    await mouse.moveTo(at);
    await mouse.down(at);
    await mouse.up();
    await tester.pump(const Duration(milliseconds: 400));
    // General closed with the mouse still on the list: Loudness moved up,
    // its sections under it.
    expect(inOutline('Appearance'), findsNothing);
    expect(inOutline('ReplayGain'), findsOneWidget);
    expect(tester.getTopLeft(inOutline('Loudness').first).dy, lessThan(top));
    // Its first section, alone.
    expect(crumb(SettingsSections.loudness), findsOneWidget);
    expect(shown(tester), contains(SettingsCatalog.normalize.title));
    expect(
      shown(tester),
      isNot(contains(SettingsCatalog.replayGainMode.title)),
    );
    await end(tester);
  });

  testWidgets('nothing in the outline moves as a group opens or a section '
      'is picked', (tester) async {
    await pump(tester);
    Finder text(String t) => find.descendant(
      of: find.byKey(const ValueKey('settings-outline')),
      matching: find.text(t),
    );
    // The open group's frame: General is open at first.
    final closed = tester.getTopLeft(text('Network'));
    final closedW = tester.getSize(text('Network')).width;
    await network(tester);
    final open = tester.getTopLeft(text('Network'));
    // Not a pixel to the side; down only by what opened above (nothing:
    // General, above it, closed and Network took its place higher).
    expect(open.dx, closed.dx);
    expect(tester.getSize(text('Network')).width, closedW);
    // A section's label keeps its place and width as it is picked.
    final before = tester.getRect(text(SettingsSections.streaming));
    await tester.tap(inOutline(SettingsSections.streaming));
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.getRect(text(SettingsSections.streaming)), before);
    // And the group header sits at the same height inside the frame as a
    // closed header would: the frame adds nothing above it.
    final frame = find.byKey(const ValueKey('open-group'));
    expect(tester.getTopLeft(frame).dx, closed.dx - 12 - 18 - 12);
    // The picked section's fill keeps 4 from the frame at its sides, and
    // the last section 4 from its bottom.
    final box = tester.getRect(frame);
    Rect fill(String section) => tester.getRect(
      find
          .descendant(
            of: find.byKey(ValueKey('section $section')),
            matching: find.byType(Material),
          )
          .first,
    );
    final picked = fill(SettingsSections.streaming);
    expect(picked.left - box.left, 4);
    expect(box.right - picked.right, 4);
    expect(box.bottom - fill(SettingsSections.serverQuality).bottom, 4);
    await end(tester);
  });

  testWidgets('the pointer on the open group lights its whole frame, not '
      'when it is on a section', (tester) async {
    await pump(tester);
    await network(tester);
    final frame = find.byKey(const ValueKey('open-group'));
    Color fill() =>
        ((tester.widget<AnimatedContainer>(frame).decoration!
                as ShapeDecoration)
            .color)!;
    final rest = fill();
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(tester.getCenter(inOutline('Network').first));
    await tester.pump(const Duration(milliseconds: 300));
    final lit = fill();
    expect(lit.a, greaterThan(rest.a));
    // The header row draws no fill of its own over the lit frame.
    final header = find.ancestor(
      of: find.descendant(of: frame, matching: find.text('Network')).first,
      matching: find.byType(InkWell),
    );
    expect(tester.widget<InkWell>(header.first).hoverColor, Colors.transparent);
    // On a section, the frame is at rest: only the section's pill lights.
    await mouse.moveTo(tester.getCenter(inOutline(SettingsSections.cache)));
    await tester.pump(const Duration(milliseconds: 300));
    expect(fill(), rest);
    await end(tester);
  });

  testWidgets('a section is a page of its own', (tester) async {
    await pump(tester);
    await network(tester);
    expect(crumb(SettingsSections.connection), findsOneWidget);
    expect(shown(tester), contains('Network timeout'));
    expect(shown(tester), isNot(contains('HLS variant')));
    await tester.tap(inOutline(SettingsSections.streaming));
    await tester.pump(const Duration(milliseconds: 400));
    expect(crumb(SettingsSections.streaming), findsOneWidget);
    expect(shown(tester), contains('HLS variant'));
    expect(shown(tester), isNot(contains('Network timeout')));
    expect(shown(tester), isNot(contains('Read-ahead memory')));
    // Its own heading names it: no second one over its card.
    expect(find.text(SettingsSections.streaming), findsNWidgets(2));
    // Another group starts at its first page.
    await tester.tap(inOutline('Advanced'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(crumb(SettingsSections.logging), findsOneWidget);
    expect(shown(tester), isNot(contains('HLS variant')));
    await end(tester);
  });

  testWidgets('Enter in the search opens the first result on its page', (
    tester,
  ) async {
    await pump(tester);
    await tester.enterText(find.byType(TextField).first, 'read-ahead');
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Results'), findsOneWidget);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
    expect(find.text('Results'), findsNothing);
    expect(crumb(SettingsSections.demuxer), findsOneWidget);
    expect(shown(tester), contains('Read-ahead memory'));
    expect(shown(tester), isNot(contains('Network timeout')));
    // The keyboard is on the row's control.
    final focused = FocusManager.instance.primaryFocus?.context;
    expect(focused, isNotNull);
    expect(
      find.descendant(
        of: row('Read-ahead memory'),
        matching: find.byWidget(focused!.widget),
      ),
      findsOneWidget,
    );
    await end(tester);
  });

  testWidgets('the page left is the one Settings opens on', (tester) async {
    final values = <String, Object?>{
      'settingsGroup': 'network',
      'settingsSection': SettingsSections.cache,
    };
    h = await SettingsHarness.create(live: true);
    await pumpStudio(
      tester,
      Scaffold(
        body: TransportPresence(
          barShown: true,
          child: MapUiMemory(
            values: values,
            child: h.wrap(const SettingsPage()),
          ),
        ),
      ),
      size: const Size(1440, 900),
    );
    await tester.pump(const Duration(milliseconds: 400));
    expect(crumb(SettingsSections.cache), findsOneWidget);
    await tester.tap(inOutline(SettingsSections.demuxer));
    await tester.pump(const Duration(milliseconds: 400));
    expect(values['settingsSection'], SettingsSections.demuxer);
    await end(tester);
  });

  for (final web in [false, true]) {
    test('every card of a group is on one of its pages (web: $web)', () {
      for (final g in SettingsGroupId.values) {
        final pages = settingsPages(g, web: web);
        expect(
          [for (final p in pages) ...p.cards.map((c) => c.runtimeType)]
            ..sort((a, b) => '$a'.compareTo('$b')),
          [for (final c in settingsSections(g, web: web)) c.runtimeType]
            ..sort((a, b) => '$a'.compareTo('$b')),
        );
        final sections = [for (final p in pages) p.section];
        expect(sections, [
          for (final s in g.sections)
            if (sections.contains(s)) s,
        ]);
      }
    });
  }

  testWidgets('a change shows its dot, its note, and undoes', (tester) async {
    await pump(tester);
    await network(tester);
    expect(dot('Network timeout'), findsNothing);
    await h.player.setNetworkTimeout(const Duration(seconds: 30));
    await tester.pump(const Duration(milliseconds: 400));
    expect(dot('Network timeout'), findsOneWidget);
    expect(notes.note?.message, 'Network timeout 15 → 30 s');
    await tester.tap(find.bySemanticsLabel(RegExp('^Undo')).first);
    await tester.pump(const Duration(milliseconds: 400));
    expect(h.player.state.settings.networkTimeout, const Duration(seconds: 15));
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
    await tester.tap(find.bySemanticsLabel('Reset to default: 15 s'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(h.player.state.settings.networkTimeout, const Duration(seconds: 15));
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
      findMeta(['Enter or leaving the field applies', 'Esc reverts']),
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
    await tester.tap(inOutline(SettingsSections.streaming));
    await tester.pump(const Duration(milliseconds: 400));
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
      // The filter let go: Advanced shows the reset's page.
      expect(find.text('Results'), findsNothing);
      expect(crumb(SettingsSections.player), findsOneWidget);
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
    expect(notes.note?.message, 'Network timeout 15 → 30 s');
    await tester.tap(find.bySemanticsLabel(RegExp('^Undo')).first);
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 250));
    }
    expect(h.player.state.settings.networkTimeout, const Duration(seconds: 15));
    // Neither a note nor a new entry: the redo is still there.
    expect(notes.note, isNull);
    expect(find.bySemanticsLabel(RegExp('^Redo: ')), findsOneWidget);
    // Landed, the row is back to its default: its dot goes with it.
    expect(dot('Network timeout'), findsNothing);
    await end(tester);
  });
}
