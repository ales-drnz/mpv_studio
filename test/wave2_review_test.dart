import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/features/effects/rack_catalog.dart';
import 'package:mpv_studio/features/now_playing/widgets/info_sheet.dart';
import 'package:mpv_studio/features/queue/queue_page.dart';
import 'package:mpv_studio/features/queue/widgets/queue_list.dart';
import 'package:mpv_studio/shell/sections.dart';

import 'effects/rack_harness.dart';
import 'now_playing/playback_fake.dart';
import 'queue/queue_fixture.dart';
import 'support/fake_engine.dart';
import 'support/fake_player.dart';
import 'support/layout_harness.dart';

const _bass = BassEffect(gain: 4);
const _comp = AcompressorEffect(ratio: 4);

/// Regressions found by the adversarial review of the 0.5 pages.
void main() {
  setUpAll(loadStudioFonts);

  Future<void> undoKey(WidgetTester tester) async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
  }

  group('rack history', () {
    testWidgets('a removal is undone once, by Ctrl+Z or by the toast', (
      tester,
    ) async {
      final engine = FakeEngine([_bass, _comp]);
      await pumpRack(tester, engine);
      await tester.tap(find.byTooltip('More for ${stageTitle(_comp)}'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Remove').last);
      await tester.pumpAndSettle();
      expect(engine.current, [_bass]);
      await undoKey(tester);
      expect(engine.current, [_bass, _comp]);
      final toastUndo = find.text('Undo');
      if (toastUndo.evaluate().isNotEmpty) {
        await tester.tap(toastUndo.last);
        await tester.pumpAndSettle();
      }
      expect(engine.current, [_bass, _comp], reason: 'never twice');
    });

    testWidgets('undoing an edit keeps its stage open', (tester) async {
      final engine = FakeEngine([_bass]);
      final rack = await pumpRack(tester, engine);
      final id = rack.chain.stages.first.id;
      rack.open(id);
      rack.edit(id, const BassEffect(gain: 6));
      await tester.pump(const Duration(seconds: 1));
      await undoKey(tester);
      expect((engine.current.single as BassEffect).gain, 4);
      expect(rack.focused, isNotNull);
      expect(rack.isExpanded(rack.chain.stages.first.id), isTrue);
    });

    testWidgets('a chain mpv refused is no entry of its own', (tester) async {
      final engine = FakeEngine([_bass])..refuse = (l) => l.length > 1;
      final rack = await pumpRack(tester, engine);
      rack.add(_comp);
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 1));
      expect(rack.chain.effects, [_bass], reason: 'rolled back');
      await undoKey(tester);
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(rack.chain.effects, [_bass], reason: 'no refused chain again');
    });
  });

  group('queue selection', () {
    Future<FakePlayer> longQueue(WidgetTester tester) async {
      final (player, details) = await threeEntries(() => tester.pump());
      for (var i = 0; i < 60; i++) {
        await player.add(Media('/music/track$i.flac'));
      }
      await tester.pump();
      await pumpQueue(tester, player, details, size: const Size(1440, 700));
      return player;
    }

    ScrollPosition position(WidgetTester tester) => tester
        .state<ScrollableState>(
          find
              .descendant(
                of: find.byType(QueueList),
                matching: find.byType(Scrollable),
              )
              .first,
        )
        .position;

    Future<void> pickTwo(WidgetTester tester) async {
      await tester.tap(find.textContaining('track55').first);
      await tester.pumpAndSettle(const Duration(seconds: 1));
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.tap(find.textContaining('track57').first);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
    }

    testWidgets('picking keeps the scroll', (tester) async {
      await longQueue(tester);
      position(tester).jumpTo(position(tester).maxScrollExtent);
      await tester.pumpAndSettle();
      final before = position(tester).pixels;
      await pickTwo(tester);
      expect(find.text('2 selected'), findsOneWidget);
      expect(position(tester).pixels, before);
    });

    testWidgets('the next track playing keeps the picked entries', (
      tester,
    ) async {
      final player = await longQueue(tester);
      position(tester).jumpTo(position(tester).maxScrollExtent);
      await tester.pumpAndSettle();
      await pickTwo(tester);
      player.emit(
        (s) =>
            s.copyWith(playlist: Playlist(s.playback.playlist.items, index: 2)),
      );
      await tester.pumpAndSettle();
      expect(find.text('2 selected'), findsOneWidget);
    });
  });

  group('pages on the root navigator', () {
    Future<void> escapeCloses(WidgetTester tester, Widget page) async {
      final key = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: key,
          home: const Scaffold(body: Text('home')),
        ),
      );
      key.currentState!.push(MaterialPageRoute<void>(builder: (_) => page));
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text('home'), findsOneWidget);
      expect(find.byWidget(page), findsNothing);
    }

    testWidgets('Escape closes a queue entry page', (tester) async {
      await escapeCloses(tester, const QueueEntryPage(child: Text('entry')));
    });

    testWidgets('Escape closes the track info page', (tester) async {
      await escapeCloses(tester, TrackInfoPage(player: playingTrack()));
    });
  });

  testWidgets('an old link to the Lab tab of Stream opens the Lab', (
    tester,
  ) async {
    final shell = await pumpShell(tester, size: const Size(1440, 900));
    shell.router.go('${Section.stream.path}?tab=lab');
    await tester.pumpAndSettle();
    expect(
      shell.router.routerDelegate.currentConfiguration.uri.path,
      Section.lab.path,
    );
  });
}
