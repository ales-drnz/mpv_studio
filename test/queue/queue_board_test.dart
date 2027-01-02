import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/features/queue/queue_controller.dart';
import 'package:mpv_studio/features/queue/queue_details.dart';
import 'package:mpv_studio/features/queue/queue_groups.dart';
import 'package:mpv_studio/features/queue/queue_page.dart';
import 'package:mpv_studio/shell/dock_info.dart';
import 'package:mpv_studio/shell/status_notes.dart';
import 'package:mpv_studio/shell/studio_status_bar.dart';
import 'package:mpv_studio/studio/playback_issues.dart';
import 'package:mpv_studio/ui/layout/layout.dart';

import '../support/layout_harness.dart';
import 'queue_fake.dart';

/// The desktop Queue of the design board: its groups, the bulk moves and
/// removals with their undo in the status bar, the search, the side
/// panel following the selection.
void main() {
  setUpAll(loadStudioFonts);

  List<Media> songs(int n, {String dir = '/music/a'}) => [
    for (var i = 0; i < n; i++)
      Media('$dir/s$i.flac', extras: {'title': 'Song $i', 'album': 'Al'}),
  ];

  group('groups', () {
    test('runs of one source, the playlist file named', () {
      final items = [
        ...songs(3),
        const Media(
          'https://jf/Audio/1/stream.flac',
          extras: {'server': 'jellyfin', 'context': 'Recently added'},
        ),
        const Media(
          'https://jf/Audio/2/stream.flac',
          extras: {'server': 'jellyfin'},
        ),
        const Media('https://radio.test/live'),
      ];
      final g = groupsOf(
        items,
        playlistPath: '/home/u/Music/Playlists/road-trip.m3u',
        home: '/home/u',
      );
      expect(g.map((g) => (g.start, g.end, g.title)).toList(), [
        (0, 3, 'road-trip.m3u'),
        (3, 4, 'Jellyfin · Recently added'),
        (4, 5, 'Jellyfin'),
        (5, 6, 'Web streams'),
      ]);
      expect(g.first.place, '~/Music/Playlists');
      expect(groupsOf(songs(2)).single.title, 'Files');
    });
  });

  group('the controller', () {
    QueueController of(QueueFakePlayer p) =>
        QueueController(player: p, guard: unguarded);

    QueueFakePlayer queue(int n, {int index = 0}) => QueueFakePlayer(
      PlayerState(
        playback: PlaybackState(playlist: Playlist(songs(n), index: index)),
      ),
    );

    List<String> titles(QueueFakePlayer p) => [
      for (final m in p.state.playback.playlist.items)
        m.extras!['title'] as String,
    ];

    test('moves picked entries together, and back', () async {
      final p = queue(6, index: 2);
      final c = of(p);
      // The playing one is picked too: it stays, and is not counted.
      final (moved, undo) = (await c.moveMany([
        4,
        2,
        0,
      ], QueueMoveTarget.afterCurrent))!;
      expect(moved, 2);
      expect(titles(p), [
        'Song 1',
        'Song 2',
        'Song 0',
        'Song 4',
        'Song 3',
        'Song 5',
      ]);
      expect(p.state.playback.playlist.index, 1);
      await undo();
      expect(titles(p), [for (var i = 0; i < 6; i++) 'Song $i']);

      await c.moveMany([3, 5], QueueMoveTarget.top);
      expect(titles(p).take(2), ['Song 3', 'Song 5']);
      await c.moveMany([0], QueueMoveTarget.bottom);
      expect(titles(p).last, 'Song 3');
    });

    test('removes duplicates and failures, and puts them back', () async {
      final items = [...songs(3), songs(3)[1], songs(3)[0]];
      final p = QueueFakePlayer(
        PlayerState(playback: PlaybackState(playlist: Playlist(items))),
      );
      final c = of(p);
      final (n, undo) = await c.removeDuplicates();
      expect(n, 2);
      expect(titles(p), ['Song 0', 'Song 1', 'Song 2']);
      await undo();
      expect(titles(p), ['Song 0', 'Song 1', 'Song 2', 'Song 1', 'Song 0']);
    });

    test('shuffles what comes next once, and back', () async {
      final p = queue(8, index: 1);
      final undo = await of(p).shuffleOnce(_Fixed());
      expect(titles(p).take(2), ['Song 0', 'Song 1']);
      expect(titles(p), isNot([for (var i = 0; i < 8; i++) 'Song $i']));
      await undo!();
      expect(titles(p), [for (var i = 0; i < 8; i++) 'Song $i']);
    });

    test('adds an address; saves a playlist with its tags', () async {
      final p = queue(1);
      String? written;
      final c = QueueController(
        player: p,
        guard: unguarded,
        savePlaylist: (name, contents) async {
          written = contents;
          return true;
        },
      );
      await c.addUrl(' https://radio.test/live ');
      expect(
        p.state.playback.playlist.items.last.uri,
        'https://radio.test/live',
      );
      expect(await c.saveAsPlaylist(songs(1)), 1);
      expect(written, '#EXTM3U\n#EXTINF:-1,Song 0\n/music/a/s0.flac\n');
    });
  });

  group('the table', () {
    late QueueFakePlayer player;
    late QueueDetails details;
    late StatusNotes notes;
    late QueueSelection selection;

    Future<void> pump(WidgetTester tester, {int tracks = 12}) async {
      player = QueueFakePlayer(
        PlayerState(
          playback: tracks == 0
              ? const PlaybackState()
              : PlaybackState(playlist: Playlist(songs(tracks), index: 0)),
        ),
      );
      details = player.details();
      addTearDown(details.dispose);
      notes = StatusNotes();
      addTearDown(notes.dispose);
      selection = QueueSelection();
      addTearDown(selection.dispose);
      await pumpStudio(
        tester,
        Scaffold(
          body: StatusNoteShortcuts(
            notes: notes,
            child: StatusNotesScope(
              notes: notes,
              child: QueueSelectionScope(
                selection: selection,
                child: Column(
                  children: [
                    Expanded(
                      child: TransportPresence(
                        barShown: true,
                        child: QueueView(
                          player: player,
                          guard: unguarded,
                          details: details,
                        ),
                      ),
                    ),
                    StudioStatusBar(
                      player: player,
                      unseenErrors: ValueNotifier(0),
                    ),
                    SizedBox(
                      height: 300,
                      child: DockInfo(player: player, details: details.details),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        size: const Size(1440, 1400),
        input: InputMode.pointer,
      );
    }

    Finder row(String t) => find.descendant(
      of: find.byType(ReorderableListView),
      matching: find.text(t),
    );

    Future<void> pick(WidgetTester tester, List<String> titles) async {
      await tester.tap(row(titles.first));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      for (final t in titles.skip(1)) {
        await tester.tap(row(t));
        await tester.pump(const Duration(milliseconds: 400));
      }
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
    }

    testWidgets('picked rows: the panel follows; Remove, then Undo', (
      tester,
    ) async {
      await pump(tester);
      await pick(tester, ['Song 3', 'Song 5']);
      expect(find.text('2 selected'), findsOneWidget);
      expect(find.text('2 tracks selected'), findsOneWidget);
      expect(selection.value.length, 2);

      await tester.tap(find.text('Remove'));
      await tester.pumpAndSettle();
      expect(player.state.playback.playlist.items.length, 10);
      expect(find.text('Removed 2 tracks from the queue'), findsOneWidget);

      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(player.state.playback.playlist.items.length, 12);
      expect(find.text('Removed 2 tracks from the queue'), findsNothing);

      // The note's own Undo does the same.
      await pick(tester, ['Song 1', 'Song 2']);
      await tester.tap(find.text('Remove'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(player.state.playback.playlist.items.length, 12);
    });

    testWidgets('Play next moves the picked rows after the playing one', (
      tester,
    ) async {
      await pump(tester);
      await pick(tester, ['Song 7', 'Song 9']);
      await tester.tap(find.text('Play next'));
      await tester.pumpAndSettle();
      final items = player.state.playback.playlist.items;
      expect(items[1].extras!['title'], 'Song 7');
      expect(items[2].extras!['title'], 'Song 9');
      expect(find.textContaining('after the playing one'), findsOneWidget);
      // The note goes by itself.
      await tester.pump(const Duration(seconds: 9));
      expect(find.textContaining('after the playing one'), findsNothing);
    });

    testWidgets('Find in queue draws no ring inside its pill', (tester) async {
      await pump(tester);
      await tester.tap(find.text('Find in queue'));
      await tester.pump();
      final field = tester.widget<InputDecorator>(
        find.ancestor(
          of: find.text('Find in queue'),
          matching: find.byType(InputDecorator),
        ),
      );
      expect(field.isFocused, isTrue);
      expect(field.decoration.focusedBorder, InputBorder.none);
    });

    testWidgets('an empty queue offers no find, only the ways to add', (
      tester,
    ) async {
      await pump(tester, tracks: 0);
      expect(find.text('Find in queue'), findsNothing);
      expect(find.text('Add'), findsOneWidget);
    });

    testWidgets('Find in queue keeps the rows that match', (tester) async {
      await pump(tester);
      await tester.enterText(find.byType(TextField).first, 'song 1');
      await tester.pump();
      // Song 1, Song 10, Song 11.
      expect(
        find.descendant(
          of: find.byType(ReorderableListView),
          matching: find.textContaining('Song '),
        ),
        findsNWidgets(3),
      );
    });

    group('with Find on, the keys keep to the rows shown', () {
      List<Object?> picked() => [
        for (final m in selection.value) m.extras!['title'],
      ];

      Future<void> find1(WidgetTester tester) async {
        await pump(tester);
        await tester.enterText(find.byType(TextField).first, 'song 1');
        await tester.pump();
        // Shown: Song 1, Song 10, Song 11.
        await tester.tap(row('Song 1'));
        await tester.pump(const Duration(milliseconds: 400));
      }

      testWidgets('Ctrl+A and Delete take the rows shown only', (tester) async {
        await find1(tester);
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pump();
        expect(find.text('3 selected'), findsOneWidget);
        await tester.sendKeyEvent(LogicalKeyboardKey.delete);
        await tester.pumpAndSettle();
        final left = [
          for (final m in player.state.playback.playlist.items)
            m.extras!['title'],
        ];
        expect(left, hasLength(9));
        expect(left, isNot(contains('Song 10')));
        expect(left, contains('Song 2'));
        // The note with its undo goes by itself.
        await tester.pump(const Duration(seconds: 9));
      });

      testWidgets('a Shift range skips the rows hidden', (tester) async {
        await find1(tester);
        await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await tester.tap(row('Song 11'));
        await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        await tester.pump();
        expect(picked(), ['Song 1', 'Song 10', 'Song 11']);
      });

      testWidgets('the arrows, Home and End move among the rows shown', (
        tester,
      ) async {
        await find1(tester);
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pump();
        expect(picked(), ['Song 10']);
        await tester.sendKeyEvent(LogicalKeyboardKey.end);
        await tester.pump();
        expect(picked(), ['Song 11']);
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
        await tester.pump();
        expect(picked(), ['Song 10']);
        await tester.sendKeyEvent(LogicalKeyboardKey.home);
        await tester.pump();
        expect(picked(), ['Song 1']);
      });
    });
  });
}

class _Fixed implements Random {
  int _n = 0;

  @override
  int nextInt(int max) => (_n++ * 7 + 3) % max;

  @override
  bool nextBool() => false;

  @override
  double nextDouble() => 0.5;
}
