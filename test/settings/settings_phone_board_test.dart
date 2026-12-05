import 'package:flutter/material.dart';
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

  Future<void> pump(WidgetTester tester, {bool restart = false}) async {
    h = await SettingsHarness.create(live: true);
    if (restart) h.settings.recordForceSeekable(true);
    await pumpStudio(
      tester,
      Scaffold(body: h.wrap(const SettingsPage())),
      size: const Size(412, 915),
      input: InputMode.touch,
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
}
