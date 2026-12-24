import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/features/queue/queue_controller.dart';
import 'package:mpv_studio/features/queue/queue_details.dart';
import 'package:mpv_studio/features/queue/queue_edits.dart';
import 'package:mpv_studio/features/queue/queue_groups.dart';
import 'package:mpv_studio/studio/playback_issues.dart';

import 'queue_fake.dart';

const _a = Media('/a.flac', extras: {'title': 'A'});
const _b = Media('/b.flac', extras: {'title': 'B'});
const _c = Media('/c.flac', extras: {'title': 'C'});
const _d = Media('/d.flac', extras: {'title': 'D'});

void main() {
  late QueueFakePlayer player;
  late QueueController queue;
  late QueueDetails details;
  late QueueEdits edits;
  late List<({String text, VoidCallback? undo, VoidCallback? gone})> said;

  setUp(() {
    player = QueueFakePlayer(
      const PlayerState(
        playback: PlaybackState(playlist: Playlist([_a, _b, _c, _d], index: 1)),
      ),
    );
    details = player.details();
    queue = QueueController(
      player: player,
      guard: unguarded,
      savePlaylist: (_, _) async => true,
    );
    said = [];
    edits = QueueEdits(
      queue: queue,
      details: details,
      say: (text, {onUndo, onGone}) =>
          said.add((text: text, undo: onUndo, gone: onGone)),
      namesQueue: () => false,
    );
  });
  tearDown(() {
    queue.dispose();
    details.dispose();
  });

  test('removals in a row are one undo', () async {
    // Asked together, each reads the queue the one before left.
    await Future.wait([edits.removeAt(3), edits.removeAt(2)]);
    expect(player.items, [_a, _b]);
    expect(said.map((s) => s.text), ['Removed "D"', 'Removed 2 tracks']);
    // The first message leaves as the second takes its place.
    said.first.gone!();
    said.last.undo!();
    await pumpEventQueue();
    expect(player.items, [_a, _b, _c, _d]);
  });

  test('once the last message is gone a removal counts from one', () async {
    await edits.removeAt(3);
    said.last.gone!();
    await edits.removeAt(2);
    expect(said.last.text, 'Removed "C"');
  });

  test('the selection follows its entry, and goes on when it goes', () async {
    var told = 0;
    edits
      ..addListener(() => told++)
      ..select(player.items, 2);
    expect(told, 1);
    await queue.move(2, 0);
    expect(edits.selectedIn(player.items), 0);
    await edits.removeAt(0);
    // The entry after it, else the one before.
    expect(player.items[edits.selectedIn(player.items)!], _a);
    edits.select(player.items, 2);
    await edits.removeAt(2);
    expect(player.items[edits.selectedIn(player.items)!], _b);
    // Another entry's removal leaves it.
    await edits.removeAt(0);
    expect(player.items[edits.selectedIn(player.items)!], _b);
  });

  test('a bulk move says where the entries went and takes them back', () async {
    await edits.bulk(QueueBulk.toTop, [2, 3]);
    expect(player.items, [_c, _d, _a, _b]);
    expect(said.single.text, 'Moved 2 tracks to the top');
    said.single.undo!();
    await pumpEventQueue();
    expect(player.items, [_a, _b, _c, _d]);
    // Nothing moved, nothing said.
    await edits.bulk(QueueBulk.toTop, [0]);
    expect(said, hasLength(1));
  });

  test('a group is saved or removed as one', () async {
    const g = QueueGroup(
      start: 2,
      end: 4,
      source: QueueSource.files,
      title: 'Files',
    );
    await edits.saveGroup(g);
    expect(said.last.text, contains('2 tracks as a playlist'));
    await edits.removeGroup(g);
    expect(player.items, [_a, _b]);
    expect(said.last.text, 'Removed 2 tracks');
  });

  test('clearing lets the selection go; no duplicates says so', () async {
    await edits.removeDuplicates();
    expect(said.single.text, 'No duplicates');
    expect(said.single.undo, isNull);
    edits.select(player.items, 1);
    await edits.clear();
    expect(edits.selectedIn(const [_a, _b]), isNull);
    expect(said.last.text, 'Queue cleared');
  });

  test('a page that closed meanwhile says nothing', () async {
    final removing = edits.removeAt(0);
    edits.dispose();
    expect(await removing, isTrue);
    expect(said, isEmpty);
  });
}
