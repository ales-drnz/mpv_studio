import 'dart:async';

import 'package:flutter/gestures.dart' show kSecondaryButton;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_studio/ui/layout/layout.dart';

import '../support/finders.dart';
import '../support/layout_harness.dart';
import 'queue_fake.dart';
import 'queue_fixture.dart';
import '../support/find_tooltip.dart';

void main() {
  setUpAll(loadStudioFonts);

  group('empty queue', () {
    testWidgets('offers the ways to fill it', (tester) async {
      final (player, details) = emptyQueue();
      await pumpQueue(tester, player, details, picked: ['/m/a.flac']);
      expect(find.text('The queue is empty'), findsOneWidget);
      expect(buttonWithText<FilledButton>('Add files'), findsWidgets);
      expect(find.text('Load playlist'), findsWidgets);

      await tester.tap(buttonWithText<FilledButton>('Add files').last);
      await tester.pumpAndSettle();
      expect(player.calls, contains('openAll 1 play=true'));
      expect(find.text('a'), findsWidgets);
      expect(find.text('1 track'), findsWidgets);
    });

    testWidgets('the header leaves the ways in to the empty state', (
      tester,
    ) async {
      final (player, details) = emptyQueue();
      await pumpQueue(tester, player, details);
      // Once, in the empty state; not twice with the header's.
      expect(find.text('Add files'), findsOneWidget);
      expect(find.text('Clear'), findsNothing);
    });
  });

  group('header', () {
    testWidgets('on touch Add opens the ways in, More what cleans up', (
      tester,
    ) async {
      final (player, details) = await threeEntries(() => tester.pump());
      await pumpQueue(
        tester,
        player,
        details,
        size: const Size(800, 1280),
        input: InputMode.touch,
      );
      await tester.tap(find.byTooltip('Add to the queue'));
      await tester.pumpAndSettle();
      for (final t in ['Files…', 'Folder…', 'URL…', 'Playlist file…']) {
        expect(find.text(t), findsOneWidget, reason: t);
      }
      await tester.tap(find.text('URL…'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'https://x.test/a.mp3');
      await tester.tap(find.text('Add'));
      await tester.pumpAndSettle();
      expect(player.items.last.uri, 'https://x.test/a.mp3');

      await tester.tap(find.byTooltip('More').first);
      await tester.pumpAndSettle();
      for (final t in ['Remove failed', 'Remove duplicates', 'Shuffle once']) {
        expect(find.text(t), findsOneWidget, reason: t);
      }
      await tester.tap(find.text('Clear'));
      await tester.pumpAndSettle();
      expect(find.text('Queue cleared'), findsOneWidget);
    });
  });

  group('rows', () {
    testWidgets('label every row the same way', (tester) async {
      final (player, details) = await threeEntries(() => tester.pump());
      await pumpQueue(
        tester,
        player,
        details,
        size: const Size(412, 915),
        input: InputMode.touch,
      );
      expect(find.text('Kveld'), findsOneWidget);
      expect(findMeta(['Local file', 'FLAC']), findsOneWidget);
      // The current row: tags and artist; its icon says the source.
      expect(find.text('Departures'), findsOneWidget);
      expect(findMeta(['Juniper Avenue', 'MP3']), findsOneWidget);
      // The failed row: a red dot and a dim label; the reason is the
      // label's tooltip (and the details'), not a second line of red.
      expect(find.text('Failed'), findsOneWidget);
      expect(find.byKey(const ValueKey('failed-dot')), findsOneWidget);
      expect(find.text('Could not open the file or stream'), findsNothing);
      expect(
        find.byTooltip('Could not open the file or stream'),
        findsOneWidget,
      );
      expect(findMeta(['3 tracks', 'at least 14:59']), findsOneWidget);
      expect(find.text('1 failed'), findsOneWidget);
    });

    testWidgets('a pointer gets a context menu, touch one too', (tester) async {
      final (player, details) = await threeEntries(() => tester.pump());
      await pumpQueue(tester, player, details);
      await tester.tap(find.text('Kveld'), buttons: kSecondaryButton);
      await tester.pumpAndSettle();
      expect(find.text('Play next'), findsOneWidget);
      expect(find.byType(BottomSheet), findsNothing);
      await tester.tap(find.text('Play next'));
      await tester.pumpAndSettle();
      expect(player.calls.last, 'move 0 2');
      expect(player.items.first, webSong);
      expect(player.items[1], localSong);

      final (touchPlayer, touchDetails) = await threeEntries(
        () => tester.pump(),
      );
      await pumpQueue(
        tester,
        touchPlayer,
        touchDetails,
        size: const Size(412, 915),
        input: InputMode.touch,
      );
      await tester.longPress(find.text('Kveld'));
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsNothing, reason: 'a menu');
      await tester.tap(find.text('Move to bottom'));
      await tester.pumpAndSettle();
      expect(touchPlayer.calls.last, 'move 0 3');
      expect(touchPlayer.items.last, localSong);
    });

    testWidgets('keyboard selects, plays and removes', (tester) async {
      final (player, details) = await threeEntries(() => tester.pump());
      await pumpQueue(tester, player, details);
      await tester.tap(find.text('Kveld'));
      await tester.pumpAndSettle();
      // One click selects (and does not play).
      expect(player.calls, isNot(contains('jump 0')));
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(player.calls.last, 'jump 1');
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.delete);
      await tester.pumpAndSettle();
      expect(player.calls.last, 'remove 2');
      expect(player.items, [localSong, webSong]);
    });

    testWidgets('a double click plays', (tester) async {
      final (player, details) = await threeEntries(() => tester.pump());
      await pumpQueue(tester, player, details);
      await tester.tap(find.text('Kveld'));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(find.text('Kveld').first);
      await tester.pumpAndSettle();
      expect(player.calls.last, 'jump 0');
    });

    testWidgets('a tap plays on touch and a swipe removes with undo', (
      tester,
    ) async {
      final (player, details) = await threeEntries(() => tester.pump());
      await pumpQueue(
        tester,
        player,
        details,
        size: const Size(412, 915),
        input: InputMode.touch,
      );
      await tester.tap(find.text('Kveld'));
      await tester.pumpAndSettle();
      expect(player.calls.last, 'jump 0');

      await tester.drag(find.text('Paper Lanterns'), const Offset(-400, 0));
      await tester.pumpAndSettle();
      expect(player.calls.last, 'remove 2');
      expect(find.text('Removed "Paper Lanterns"'), findsOneWidget);
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(player.items.last, serverSong);
    });

    testWidgets('the details show a location without the token', (
      tester,
    ) async {
      final (player, details) = await threeEntries(() => tester.pump());
      await pumpQueue(
        tester,
        player,
        details,
        size: const Size(412, 915),
        input: InputMode.touch,
      );
      await tester.longPress(find.text('Paper Lanterns'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Show info'));
      await tester.pumpAndSettle();
      expect(find.text('https://jf.example.test/Audio/42/stream'), findsOne);
      expect(find.textContaining('secret'), findsNothing);
      expect(find.text('Failed: Could not open the file or stream'), findsOne);
    });
  });

  group('on a phone', () {
    Future<QueueFakePlayer> pump(WidgetTester tester) async {
      final (player, details) = await threeEntries(() => tester.pump());
      await pumpQueue(
        tester,
        player,
        details,
        size: const Size(412, 915),
        input: InputMode.touch,
      );
      return player;
    }

    testWidgets('Find in queue keeps the rows that match', (tester) async {
      await pump(tester);
      await tester.tap(find.byTooltip('Find in queue'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'juniper');
      await tester.pumpAndSettle();
      expect(find.text('Departures'), findsOneWidget);
      expect(find.text('Kveld'), findsNothing);
      await tester.tap(find.byTooltip('Close the search'));
      await tester.pumpAndSettle();
      expect(find.text('Kveld'), findsOneWidget);
    });

    testWidgets('each source has its header and its menu', (tester) async {
      final player = await pump(tester);
      expect(find.text('Files'), findsOneWidget);
      expect(find.text('Web streams'), findsOneWidget);
      await tester.tap(find.byTooltip('More').last);
      await tester.pumpAndSettle();
      expect(find.text('Copy as playlist'), findsOneWidget);
      await tester.tap(find.text('Remove these'));
      await tester.pumpAndSettle();
      expect(player.items, hasLength(2));
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(player.items, hasLength(3));
    });

    testWidgets('Select picks rows, to move or remove together', (
      tester,
    ) async {
      final player = await pump(tester);
      await tester.longPress(find.text('Kveld'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Select'));
      await tester.pumpAndSettle();
      // Now a tap picks rather than plays.
      await tester.tap(find.text('Paper Lanterns'));
      await tester.pumpAndSettle();
      expect(player.calls, isNot(contains('jump 2')));
      expect(find.bySemanticsLabel('2 selected'), findsOneWidget);
      for (final t in ['Select all', 'Play next', 'Copy as playlist']) {
        expect(find.byTooltip(t), findsOneWidget, reason: t);
      }
      await tester.tap(find.byTooltip('Move'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('To the bottom'));
      await tester.pumpAndSettle();
      expect(player.items.first, webSong);

      await tester.longPress(find.text('Kveld'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Select'));
      await tester.pumpAndSettle();
      // Back lets them go, and the next tap plays.
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(findTooltip('Clear the selection'), findsNothing);

      await tester.longPress(find.text('Kveld'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Select'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Select all'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Remove'));
      await tester.pumpAndSettle();
      expect(player.items, isEmpty);
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(player.items, hasLength(3));
    });
  });

  group('selection follows the entry', () {
    testWidgets('through a move made elsewhere', (tester) async {
      final (player, details) = await threeEntries(() => tester.pump());
      await pumpQueue(tester, player, details);
      await tester.tap(find.text('Kveld').first);
      await tester.pump(const Duration(milliseconds: 400));
      // The Console (or a shuffle) moves it to the end.
      await player.move(0, 3);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(player.calls.last, 'jump 2');
    });

    testWidgets('through a removal above it', (tester) async {
      final (player, details) = await threeEntries(() => tester.pump());
      await pumpQueue(tester, player, details);
      await tester.tap(find.text('Paper Lanterns').first);
      await tester.pump(const Duration(milliseconds: 400));
      await player.remove(0);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.delete);
      await tester.pumpAndSettle();
      expect(player.calls.last, 'remove 1');
      expect(player.items, [webSong]);
    });

    testWidgets('to the next entry when it is removed', (tester) async {
      final (player, details) = await threeEntries(() => tester.pump());
      await pumpQueue(tester, player, details);
      await tester.tap(find.text('Kveld').first);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.sendKeyEvent(LogicalKeyboardKey.delete);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      // The next track is now first and selected.
      expect(player.calls.last, 'jump 0');
    });
  });

  testWidgets('the info sheet follows its entry', (tester) async {
    final (player, details) = await threeEntries(() => tester.pump());
    await pumpQueue(
      tester,
      player,
      details,
      size: const Size(412, 915),
      input: InputMode.touch,
    );
    await tester.longPress(find.text('Paper Lanterns'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Show info'));
    await tester.pumpAndSettle();
    expect(find.text('3 of 3'), findsOneWidget);
    await player.move(2, 0);
    await tester.pumpAndSettle();
    expect(find.text('1 of 3'), findsOneWidget);
    await tester.tap(buttonWithText<FilledButton>('Play'));
    await tester.pumpAndSettle();
    expect(player.calls.last, 'jump 0');
  });

  testWidgets('rows expose their tap and menu to screen readers', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final (player, details) = await threeEntries(() => tester.pump());
    await pumpQueue(
      tester,
      player,
      details,
      size: const Size(412, 915),
      input: InputMode.touch,
    );
    final row = find.bySemanticsLabel(RegExp('^Track 1, Kveld'));
    expect(
      tester.getSemantics(row),
      isSemantics(isButton: true, hasTapAction: true, hasLongPressAction: true),
    );
    final node = find.semantics.byLabel(RegExp('^Track 1, Kveld'));
    tester.semantics.tap(node);
    await tester.pumpAndSettle();
    expect(player.calls.last, 'jump 0');
    tester.semantics.longPress(node);
    await tester.pumpAndSettle();
    expect(find.text('Move to bottom'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('the summary shows files being added to an empty queue', (
    tester,
  ) async {
    final (player, details) = emptyQueue();
    player.openGate = Completer();
    await pumpQueue(
      tester,
      player,
      details,
      size: const Size(800, 900),
      picked: ['/m/a.flac', '/m/b.flac'],
    );
    await tester.tap(buttonWithText<FilledButton>('Add files').last);
    await tester.pump();
    expect(find.text('Adding 2 files'), findsOneWidget);
    player.openGate!.complete();
    await tester.pumpAndSettle();
    expect(find.text('Adding 2 files'), findsNothing);
    expect(find.text('2 tracks'), findsOneWidget);
  });
}
