import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_studio/features/settings/settings_page.dart';
import 'package:mpv_studio/shell/nav_parts.dart';
import 'package:mpv_studio/shell/phone_more.dart';
import 'package:mpv_studio/ui/layout/layout.dart';
import 'package:mpv_studio/ui/widgets/controls/phone_rows.dart';

import '../support/layout_harness.dart';
import 'studio_fakes.dart';

/// Settings on a phone, as the design board draws it: the list of the
/// groups under the search and the filters, a group's page of rows with
/// the value on the right opening in place one at a time, the search
/// keeping the real rows, and the restart bar.
void main() {
  setUpAll(loadStudioFonts);

  late SettingsHarness h;

  Future<void> pump(
    WidgetTester tester, {
    bool restart = false,
    Size size = const Size(412, 915),
    double textScale = 1,
  }) async {
    h = await SettingsHarness.create(live: true);
    if (restart) h.settings.recordForceSeekable(true);
    await pumpStudio(
      tester,
      Scaffold(body: h.wrap(const SettingsPage())),
      size: size,
      input: InputMode.touch,
      textScale: textScale,
    );
  }

  Future<void> end(WidgetTester tester) =>
      tester.pump(const Duration(seconds: 9));

  Future<void> open(WidgetTester tester, String group) async {
    await tester.tap(find.bySemanticsLabel(RegExp('^$group,')));
    await tester.pump(const Duration(milliseconds: 400));
  }

  testWidgets('the list shows the seven groups and opens one', (tester) async {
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
      expect(find.bySemanticsLabel(RegExp('^$g,')), findsOneWidget);
    }
    await open(tester, 'Network');
    expect(find.byType(PhoneSettingRow), findsWidgets);
    expect(find.text('Network timeout'), findsOneWidget);
    // Back returns to the list.
    await tester.tap(find.bySemanticsLabel('Back'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.bySemanticsLabel(RegExp('^General,')), findsOneWidget);
    await end(tester);
  });

  testWidgets('a section rounds its outer corners on the rows that show '
      'first and last, in the order they show', (tester) async {
    await pump(tester);
    await open(tester, 'Network');
    // Streaming shows HLS variant first, before the catalog's first entry;
    // Cache ends on its live rows, a second card's.
    for (final (section, top, bottom) in [
      ('Streaming', 'HLS variant', 'Force seeking'),
      ('Cache', 'Cache', 'Paused for cache'),
    ]) {
      final label = find.text(section).first;
      await tester.ensureVisible(label);
      await tester.pump();
      final clip = find
          .descendant(
            of: find.ancestor(of: label, matching: find.byType(Column)).first,
            matching: find.byWidgetPredicate(
              (w) => w is ClipPath && w.clipper is PhoneSectionClip,
            ),
          )
          .first;
      Rect surface(String title) => tester.getRect(
        find
            .ancestor(
              of: find
                  .descendant(
                    of: clip,
                    matching: find.byWidgetPredicate(
                      (w) =>
                          w is RichText &&
                          w.text.toPlainText().startsWith(title),
                    ),
                  )
                  .first,
              matching: find.byType(Material),
            )
            .first,
      );
      final box = tester.getRect(clip);
      // The clip's rounded rectangle starts under the first row's 2.
      expect(surface(top).top, box.top + 2, reason: section);
      expect(surface(bottom).bottom, box.bottom, reason: section);
      // Every row inside is a middle one: only the clip rounds.
      for (final m in tester.widgetList<Material>(
        find.descendant(of: clip, matching: find.byType(Material)),
      )) {
        if (m.shape case RoundedRectangleBorder(
          :final BorderRadius borderRadius,
        ) when borderRadius.topLeft.x > 6) {
          fail('$section: a row rounds its own outer corners');
        }
      }
    }
    await end(tester);
  });

  testWidgets('the list\'s arrow goes back to More', (tester) async {
    await pump(tester);
    expect(find.byType(MorePage), findsNothing);
    await tester.tap(find.bySemanticsLabel('Back to More'));
    await tester.pumpAndSettle();
    expect(find.byType(MorePage), findsOneWidget);
    await end(tester);
  });

  testWidgets('in the phone shell the arrow opens More in place', (
    tester,
  ) async {
    h = await SettingsHarness.create(live: true);
    var opened = 0;
    await pumpStudio(
      tester,
      PhoneMoreScope(
        open: () => opened++,
        child: Scaffold(body: h.wrap(const SettingsPage())),
      ),
      size: const Size(412, 915),
      input: InputMode.touch,
    );
    await tester.tap(find.bySemanticsLabel('Back to More'));
    await tester.pumpAndSettle();
    expect(opened, 1);
    expect(find.byType(MorePage), findsNothing);
    await end(tester);
  });

  testWidgets('a row opens in place, one at a time, and picks', (tester) async {
    await pump(tester);
    await open(tester, 'Network');
    expect(find.text('Lowest bitrate'), findsNothing);
    await tester.tap(find.text('HLS variant'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Lowest bitrate'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Lowest bitrate'));
    await tester.pump(const Duration(milliseconds: 200));
    expect(h.player.calls, contains('setHlsBitrate HlsBitrate.min'));
    // Another row opening closes this one.
    await tester.tap(find.text('Network timeout'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Lowest bitrate'), findsNothing);
    expect(find.bySemanticsLabel('More Network timeout'), findsOneWidget);
    await end(tester);
  });

  testWidgets('an open number steps with its big buttons', (tester) async {
    await pump(tester);
    await open(tester, 'Network');
    await tester.tap(find.text('Network timeout'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
    final before = h.player.state.settings.networkTimeout;
    await tester.tap(find.bySemanticsLabel('More Network timeout'));
    await tester.pump(const Duration(milliseconds: 200));
    expect(h.player.state.settings.networkTimeout, greaterThan(before));
    await end(tester);
  });

  testWidgets('a switch row toggles on a tap, with no opening', (tester) async {
    await pump(tester);
    await open(tester, 'Network');
    final before = h.player.state.settings.prefetchPlaylist;
    await tester.tap(find.text('Prefetch next track'));
    await tester.pump(const Duration(milliseconds: 200));
    expect(h.player.state.settings.prefetchPlaylist, !before);
    await end(tester);
  });

  testWidgets('the search keeps the real rows and says why each is there', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(find.bySemanticsLabel(RegExp('^Search')));
    await tester.pump(const Duration(milliseconds: 200));
    // Each row once: a second search would build the rows again on the
    // fake's single-listener streams.
    await tester.enterText(find.byType(EditableText).first, 'latency');
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('settings in'), findsOneWidget);
    expect(find.text('Network timeout'), findsNothing);
    expect(find.textContaining('Output buffer'), findsWidgets);
    // A row matched by its keywords alone says so.
    expect(find.textContaining('Matched keyword: latency'), findsWidgets);
    // Escape clears the words, then closes the search.
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(
      tester
          .widget<EditableText>(find.byType(EditableText).first)
          .controller
          .text,
      isEmpty,
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.bySemanticsLabel(RegExp('^General,')), findsOneWidget);
    await end(tester);
  });

  testWidgets('Modified keeps the changed rows', (tester) async {
    await pump(tester);
    await h.player.setNetworkTimeout(const Duration(seconds: 30));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.bySemanticsLabel(RegExp('^Modified')));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Network timeout'), findsOneWidget);
    expect(find.text('Verify TLS certificates'), findsNothing);
    await end(tester);
  });

  testWidgets('what waits for a restart shows in the bar, and restarts', (
    tester,
  ) async {
    await pump(tester, restart: true);
    expect(find.text('1 change needs a restart'), findsOneWidget);
    expect(find.text('Force seeking'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Restart'));
    await tester.pump();
    expect(h.restarts, 1);
    await end(tester);
  });

  testWidgets('a pointer phone-width window gets the phone board too', (
    tester,
  ) async {
    h = await SettingsHarness.create(live: true);
    await pumpStudio(
      tester,
      Scaffold(body: h.wrap(const SettingsPage())),
      size: const Size(400, 800),
    );
    expect(find.bySemanticsLabel(RegExp('^Network,')), findsOneWidget);
    await end(tester);
  });

  for (final scale in [1.0, 1.3]) {
    testWidgets('the engine options fit a 320 phone at text scale $scale', (
      tester,
    ) async {
      await pump(tester, size: const Size(320, 568), textScale: scale);
      await tester.scrollUntilVisible(
        find.bySemanticsLabel(RegExp('^Advanced,')),
        200,
        scrollable: find
            .ancestor(
              of: find.text('General'),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.ensureVisible(find.bySemanticsLabel(RegExp('^Advanced,')));
      await tester.pump();
      await open(tester, 'Advanced');
      final editor = find.descendant(
        of: find.bySemanticsLabel('Raw engine options'),
        matching: find.byType(EditableText),
      );
      // The row opens in place, the editor in it.
      await tester.tap(find.text('0 options'));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.ensureVisible(editor);
      await tester.pump();
      await tester.enterText(
        editor,
        'volume-max 150\nreplaygain-clip=maybe\naudio-buffer=0.25',
      );
      await tester.pump();
      await tester.ensureVisible(find.text('Apply on restart'));
      await tester.pump();
      // Every hint, the counts, what to fix and the buttons, nothing cut.
      expect(tester.takeException(), isNull);
      expect(find.textContaining('replaygain-clip takes yes or no'), findsOne);
      expect(find.textContaining('Fix lines 1 and 2'), findsOneWidget);
      // One line at a time: the counts, what to fix, then the buttons.
      final counts = tester.getRect(find.text('3 lines'));
      final fix = tester.getRect(find.textContaining('Fix lines 1 and 2'));
      final apply = tester.getRect(find.text('Apply on restart'));
      expect(fix.top, greaterThanOrEqualTo(counts.bottom));
      expect(apply.top, greaterThanOrEqualTo(fix.bottom));
      await end(tester);
    });
  }
}
