import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:mpv_studio/studio/playback_issues.dart';
import 'package:mpv_studio/studio/settings_restore.dart';

import '../support/layout_harness.dart';
import 'settings_page_test.dart' show pumpSettings, tapVisible;

void main() {
  setUpAll(loadStudioFonts);

  testWidgets('Restart says when the player is back', (tester) async {
    final h = await pumpSettings(tester);
    await tester.tap(find.text('Advanced').first);
    await tester.pumpAndSettle();
    await tapVisible(tester, find.text('Restart'));
    expect(h.restarts, 1);
    // The page goes with the restart: the next studio says it.
    expect(PlaybackIssues.takeCarriedOver(), 'Player restarted');
  });

  testWidgets('Reset all asks twice in place and says it is done', (
    tester,
  ) async {
    final h = await pumpSettings(tester);
    await tester.tap(find.text('Advanced').first);
    await tester.pumpAndSettle();
    // No dialog: the button arms on the first press, resets on the second.
    await tapVisible(tester, find.text('Reset'));
    await tester.pump();
    expect(h.restarts, 0);
    expect(find.byType(Dialog), findsNothing);
    await tester.tap(find.textContaining('Press again to reset'));
    await tester.pumpAndSettle();
    expect(h.restarts, 1);
    // The settings before it are held: the studio the restart brings up
    // says "Settings reset" and offers them back.
    expect(SettingsRestore.take(), isNotNull);
    expect(PlaybackIssues.takeCarriedOver(), isNull);
  });
}
