import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/features/settings/licenses_panel.dart';
import 'package:mpv_studio/features/settings/settings_catalog.dart';
import 'package:mpv_studio/features/settings/settings_page.dart';
import 'package:mpv_studio/shell/status_notes.dart';
import 'package:mpv_studio/studio/settings_restore.dart';
import 'package:mpv_studio/ui/layout/layout.dart';
import 'package:mpv_studio/ui/widgets/controls/board_rows.dart';

import '../support/layout_harness.dart';
import 'studio_fakes.dart';

/// Advanced on a desktop, as the design board draws it: the log level as
/// buttons, the engine options checked line by line and applied on the
/// next start, the reset armed in place with the settings kept to put
/// back, and the licenses as a page inside Settings.
void main() {
  setUpAll(loadStudioFonts);
  shellStartTests();

  late SettingsHarness h;
  late StatusNotes notes;

  Future<void> pump(WidgetTester tester, {Map<String, Object?>? stored}) async {
    h = await SettingsHarness.create(live: true, stored: stored);
    notes = StatusNotes();
    addTearDown(notes.dispose);
    await pumpStudio(
      tester,
      Scaffold(
        body: StatusNotesScope(
          notes: notes,
          child: TransportPresence(
            barShown: true,
            child: h.wrap(const SettingsPage()),
          ),
        ),
      ),
      size: const Size(1440, 900),
    );
    await tester.tap(find.bySemanticsLabel(RegExp('^Advanced')).first);
    await tester.pump(const Duration(milliseconds: 400));
  }

  Future<void> end(WidgetTester tester) =>
      tester.pump(const Duration(seconds: 9));

  /// Opens Advanced's [section], a page of its own.
  Future<void> page(WidgetTester tester, String section) async {
    await tester.tap(
      find.descendant(
        of: find.byKey(const ValueKey('settings-outline')),
        matching: find.bySemanticsLabel(section),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));
  }

  Finder editor() => find.descendant(
    of: find.bySemanticsLabel('Raw engine options'),
    matching: find.byType(EditableText),
  );

  Finder button(String label) =>
      find.byWidgetPredicate((w) => w is BoardTextButton && w.label == label);

  testWidgets('the log level is a row of buttons', (tester) async {
    await pump(tester);
    await tester.tap(find.bySemanticsLabel('Debug'));
    await tester.pump();
    expect(h.settings.logLevel, LogLevel.debug);
    expect(h.player.calls, contains('setLogLevel LogLevel.debug'));
    await end(tester);
  });

  testWidgets('a bad line says why on its line and blocks Apply', (
    tester,
  ) async {
    await pump(tester);
    await page(tester, SettingsSections.engineOptions);
    await tester.enterText(editor(), 'volume-max 150\nreplaygain-clip=maybe');
    await tester.pump();
    expect(find.text('Missing "=": write volume-max=150'), findsOneWidget);
    expect(find.text('replaygain-clip takes yes or no'), findsOneWidget);
    expect(find.text('Fix lines 1 and 2 to apply'), findsOneWidget);
    expect(
      tester.widget<BoardTextButton>(button('Apply on restart')).onTap,
      isNull,
    );
    await end(tester);
  });

  testWidgets('a line Settings already sets warns, naming the row', (
    tester,
  ) async {
    await pump(tester);
    await page(tester, SettingsSections.engineOptions);
    await h.player.setAudioBuffer(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.enterText(editor(), 'audio-buffer=0.25');
    await tester.pump();
    expect(
      find.textContaining('Also set in Output › Output buffer'),
      findsOneWidget,
    );
    // A warning does not block.
    expect(
      tester.widget<BoardTextButton>(button('Apply on restart')).onTap,
      isNotNull,
    );
    await end(tester);
  });

  testWidgets('the warning follows a row changed after the text', (
    tester,
  ) async {
    await pump(tester);
    await page(tester, SettingsSections.engineOptions);
    await tester.enterText(editor(), 'user-agent=mine');
    await tester.pump();
    await tester.tap(button('Apply on restart'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('Also set in'), findsNothing);
    // The user agent set in its own row while the text stays: the line
    // now warns.
    h.settings.recordUserAgent('theirs');
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('Also set in Network'), findsOneWidget);
    await end(tester);
  });

  testWidgets('a hint with no room after its line goes under the editor', (
    tester,
  ) async {
    await pump(tester);
    await page(tester, SettingsSections.engineOptions);
    final long = 'replaygain-clip=${'maybe' * 24}';
    await tester.enterText(editor(), 'volume-max 150\n$long');
    await tester.pump();
    // The short line keeps its hint on the line, the long one under.
    expect(find.text('Missing "=": write volume-max=150'), findsOneWidget);
    expect(
      find.text('Line 2: replaygain-clip takes yes or no'),
      findsOneWidget,
    );
    expect(find.text('replaygain-clip takes yes or no'), findsNothing);
    expect(tester.takeException(), isNull);
    await end(tester);
  });

  testWidgets('Apply keeps the text and waits for the restart', (tester) async {
    await pump(tester);
    await page(tester, SettingsSections.engineOptions);
    h.player.calls.clear();
    await tester.enterText(editor(), '# mine\naudio-pitch-correction=no');
    await tester.pump();
    await tester.tap(button('Apply on restart'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(h.settings.rawOptions, [('audio-pitch-correction', 'no')]);
    expect(h.settings.rawOptionsText, '# mine\naudio-pitch-correction=no');
    // Not set on the running player: it applies when it starts again.
    expect(
      h.player.calls.where((c) => c.startsWith('setRawProperty')),
      isEmpty,
    );
    expect(h.settings.rawOptionsPending, isTrue);
    expect(find.textContaining('after a player restart'), findsOneWidget);
    // The change is said, with its undo, as every change on the page.
    expect(notes.note?.message, startsWith('Raw engine options'));
    expect(notes.note?.onUndo, isNotNull);
    await end(tester);
  });

  testWidgets('Revert puts the applied text back', (tester) async {
    await pump(
      tester,
      stored: {
        'rawOptions': [
          ['speed', '1.0'],
        ],
      },
    );
    await page(tester, SettingsSections.engineOptions);
    await tester.enterText(editor(), 'speed=2');
    await tester.pump();
    await tester.tap(button('Revert'));
    await tester.pump();
    expect(tester.widget<EditableText>(editor()).controller.text, 'speed=1.0');
    await end(tester);
  });

  testWidgets('the reset arms first, then resets keeping a snapshot', (
    tester,
  ) async {
    await pump(tester);
    await page(tester, SettingsSections.player);
    await h.player.setNetworkTimeout(const Duration(seconds: 30));
    h.settings.recordUserAgent('mine');
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.bySemanticsLabel('Reset'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.bySemanticsLabel('Click again to reset'), findsOneWidget);
    expect(find.textContaining('A snapshot of the current'), findsOneWidget);
    expect(h.restarts, 0);
    expect(h.settings.userAgent, 'mine');
    // A double click's second click does not reset.
    await tester.tap(find.bySemanticsLabel('Click again to reset'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(h.restarts, 0);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.bySemanticsLabel('Click again to reset'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(h.restarts, 1);
    expect(h.settings.userAgent, isEmpty);
    final held = SettingsRestore.take();
    expect(held?['userAgent'], 'mine');
    await end(tester);
  });

  testWidgets('the reset disarms on Cancel, on Escape and in time', (
    tester,
  ) async {
    await pump(tester);
    await page(tester, SettingsSections.player);
    Finder armed() => find.bySemanticsLabel('Click again to reset');
    await tester.tap(find.bySemanticsLabel('Reset'));
    await tester.pump();
    await tester.tap(button('Cancel'));
    await tester.pump();
    expect(armed(), findsNothing);
    await tester.tap(find.bySemanticsLabel('Reset'));
    await tester.pump();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(armed(), findsNothing);
    await tester.tap(find.bySemanticsLabel('Reset'));
    await tester.pump();
    // Armed for six seconds, the seconds left counting down.
    await tester.pump(const Duration(milliseconds: 5500));
    expect(armed(), findsOneWidget);
    expect(find.text('1 s'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 600));
    expect(armed(), findsNothing);
    expect(h.restarts, 0);
    await end(tester);
  });

  testWidgets('the licenses open inside Settings and Escape goes back', (
    tester,
  ) async {
    addTearDown(LicenseRegistry.reset);
    LicenseRegistry.reset();
    LicenseRegistry.addLicense(
      () => Stream.fromIterable(const [
        LicenseEntryWithLineBreaks(
          ['go_router'],
          'Permission is hereby '
          'granted, free of charge',
        ),
        LicenseEntryWithLineBreaks(['FFmpeg'], 'FFmpeg: LGPL-2.1-or-later'),
      ]),
    );
    await pump(tester);
    await page(tester, SettingsSections.about);
    await tester.ensureVisible(find.text('View'));
    await tester.tap(find.text('View'));
    for (var i = 0; i < 3; i++) {
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump();
    }
    expect(find.byType(LicensesPanel), findsOneWidget);
    expect(find.text('Engine, native'), findsOneWidget);
    expect(find.text('Dart packages'), findsOneWidget);
    // FFmpeg first and open, its license read from the text.
    expect(find.text('LGPL-2.1-or-later'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('go_router'));
    await tester.pump();
    expect(find.text('Dart package'), findsOneWidget);
    await tester.enterText(
      find
          .descendant(
            of: find.byType(LicensesPanel),
            matching: find.byType(EditableText),
          )
          .first,
      'ff',
    );
    await tester.pump();
    // The list keeps FFmpeg alone; the text shown stays.
    expect(
      find.descendant(
        of: find.byType(ListView),
        matching: find.text('go_router'),
      ),
      findsNothing,
    );
    expect(
      find.descendant(of: find.byType(ListView), matching: find.text('FFmpeg')),
      findsOneWidget,
    );
    await tester.tap(find.bySemanticsLabel('Back to Advanced'));
    await tester.pump();
    expect(find.byType(LicensesPanel), findsNothing);
    await tester.ensureVisible(find.text('View'));
    await tester.tap(find.text('View'));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(find.byType(LicensesPanel), findsNothing);
    await end(tester);
  });

  test('a snapshot restores every value', () async {
    final h = await SettingsHarness.create(
      stored: {'userAgent': 'mine', 'networkTimeout': 30.0},
    );
    final snapshot = h.settings.snapshot();
    await h.settings.resetToDefaults();
    expect(h.settings.userAgent, isEmpty);
    await h.settings.restore(snapshot);
    expect(h.settings.userAgent, 'mine');
  });

  testWidgets('a sticky note stays, naming its own action', (tester) async {
    final notes = StatusNotes();
    addTearDown(notes.dispose);
    var restored = 0;
    notes.show(
      'Settings reset',
      undoLabel: 'Restore previous settings',
      sticky: true,
      onUndo: () => restored++,
    );
    await tester.pump(const Duration(seconds: 30));
    expect(notes.note?.undoLabel, 'Restore previous settings');
    expect(notes.undo(), isTrue);
    expect(restored, 1);
    notes.show('Plain');
    await tester.pump(const Duration(seconds: 9));
    expect(notes.note, isNull);
  });
}

/// What a restart left to say reaches the new shell: the status bar's
/// notes where there is one, none on a phone.
void shellStartTests() {
  testWidgets('the shell hands its notes to onStart with a status bar', (
    tester,
  ) async {
    StatusNotes? got;
    var called = 0;
    await pumpShell(
      tester,
      size: const Size(1440, 900),
      statusBar: (_) => const SizedBox(height: 28),
      onStart: (_, notes) {
        called++;
        got = notes;
      },
    );
    expect(called, 1);
    expect(got, isNotNull);
  });

  testWidgets('without a status bar onStart gets no notes', (tester) async {
    var called = 0;
    StatusNotes? got = StatusNotes();
    await pumpShell(
      tester,
      size: const Size(412, 915),
      input: InputMode.touch,
      onStart: (_, notes) {
        called++;
        got = notes;
      },
    );
    expect(called, 1);
    expect(got, isNull);
  });
}
