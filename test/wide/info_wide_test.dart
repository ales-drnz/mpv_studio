import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import '../now_playing/playback_fake.dart';
import '../now_playing/playback_harness.dart';
import '../support/layout_harness.dart';

/// Without the shell's side panel, Track info opens on a page of its own
/// (never a dialog): its sections side by side as the width allows.
void main() {
  setUpAll(loadStudioFonts);

  Future<void> open(WidgetTester tester, String size) async {
    await pumpPlayback(tester, playingTrack(), size: studioSize(size));
    await tester.tap(find.bySemanticsLabel('More actions'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Track info'));
    await tester.pumpAndSettle();
  }

  testWidgets('a tablet shows two', (tester) async {
    await open(tester, '800x1280');
    expect(find.byType(Dialog), findsNothing);
    final source = tester.getRect(find.text('Source').last);
    final stream = tester.getRect(find.text('Stream').last);
    expect(stream.left, greaterThan(source.left + 300));
  });

  testWidgets('a phone keeps one column', (tester) async {
    // The phone's page has Track info in its menu.
    await pumpPlayback(tester, playingTrack(), size: studioSize('412x915'));
    await tester.tap(find.bySemanticsLabel('More actions'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Track info'));
    await tester.pumpAndSettle();
    final source = tester.getRect(find.text('Source').last);
    final stream = tester.getRect(find.text('Stream').last);
    expect(stream.left, source.left);
  });
}
