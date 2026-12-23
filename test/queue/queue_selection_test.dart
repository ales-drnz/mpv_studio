import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_studio/ui/widgets/button_group.dart';

import '../support/layout_harness.dart';
import 'queue_fixture.dart';

/// The 0.5 queue: several entries picked at once, removed together with
/// one undo, from a floating toolbar.
void main() {
  setUpAll(loadStudioFonts);

  Future<void> withKey(
    WidgetTester tester,
    LogicalKeyboardKey key,
    Future<void> Function() action,
  ) async {
    await tester.sendKeyDownEvent(key);
    await action();
    await tester.sendKeyUpEvent(key);
    await tester.pumpAndSettle();
  }

  testWidgets('Ctrl click picks entries and Remove takes them with one undo', (
    tester,
  ) async {
    final (player, details) = await threeEntries(() => tester.pump());
    await pumpQueue(tester, player, details);
    await tester.tap(find.text('Kveld'));
    await tester.pumpAndSettle();
    expect(find.byType(FloatingToolbar), findsNothing);
    await withKey(
      tester,
      LogicalKeyboardKey.controlLeft,
      () => tester.tap(find.text('Paper Lanterns')),
    );
    expect(find.text('2 selected'), findsOneWidget);
    await tester.tap(
      find.descendant(
        of: find.byType(FloatingToolbar),
        matching: find.text('Remove'),
      ),
    );
    await tester.pumpAndSettle();
    expect(player.items, [webSong]);
    expect(find.textContaining('Removed 2 tracks'), findsOneWidget);
    expect(find.byType(FloatingToolbar), findsNothing);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(player.items, [localSong, webSong, serverSong]);
  });

  testWidgets('Shift click picks a range; Escape lets it go', (tester) async {
    final (player, details) = await threeEntries(() => tester.pump());
    await pumpQueue(tester, player, details);
    await tester.tap(find.text('Kveld'));
    await tester.pumpAndSettle();
    await withKey(
      tester,
      LogicalKeyboardKey.shiftLeft,
      () => tester.tap(find.text('Paper Lanterns')),
    );
    expect(find.text('3 selected'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(FloatingToolbar), findsNothing);
    expect(player.items, hasLength(3));
  });

  testWidgets('Ctrl+A and Delete empty the queue, with one undo', (
    tester,
  ) async {
    final (player, details) = await threeEntries(() => tester.pump());
    await pumpQueue(tester, player, details);
    await tester.tap(find.text('Kveld'));
    await tester.pumpAndSettle();
    await withKey(
      tester,
      LogicalKeyboardKey.controlLeft,
      () => tester.sendKeyEvent(LogicalKeyboardKey.keyA),
    );
    expect(find.text('3 selected'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.delete);
    await tester.pumpAndSettle();
    expect(player.items, isEmpty);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(player.items, [localSong, webSong, serverSong]);
  });
}
