import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/features/queue/queue_controller.dart';
import 'package:mpv_studio/studio/playback_issues.dart';

import 'queue_fake.dart';

Media m(String s) => Media('/$s.flac');

/// As the engine: commands act on mpv's list, and the state follows later,
/// when the playlist is reported.
class LatePlayer extends QueueFakePlayer {
  LatePlayer(List<Media> items, int index)
    : core = [...items],
      super(
        PlayerState(
          playback: PlaybackState(playlist: Playlist(items, index: index)),
        ),
      );
  final List<Media> core;
  void report() =>
      emit((s) => s.copyWith(playlist: Playlist([...core], index: 0)));
  @override
  Future<void> add(Media media) async => core.add(media);
  @override
  Future<void> remove(int index) async {
    core.removeAt(index);
    Timer(const Duration(milliseconds: 20), report);
  }

  @override
  Future<void> move(int from, int to) async {
    final e = core.removeAt(from);
    core.insert(to > from ? to - 1 : to, e);
  }

  @override
  Future<void> insert(int index, Media media) async =>
      core.insert(index, media);
}

String names(Iterable<Media> l) =>
    l.map((e) => e.uri.replaceAll(RegExp(r'[/.]|flac'), '')).join(' ');

void main() {
  QueueController of(PlayerApi p) =>
      QueueController(player: p, guard: unguarded);
  final five = [for (final s in 'a b c d e'.split(' ')) m(s)];

  test('the same row removed twice before the report', () async {
    final p = LatePlayer(five, 0);
    final q = of(p);
    await q.removeForUndo(1);
    await q.removeForUndo(1);
    p.report();
    await q.undoRemovals();
    expect(names(p.core), 'a b c d e');
  });

  test('undo of a move after one track went and another came', () async {
    final p = QueueFakePlayer(
      PlayerState(playback: PlaybackState(playlist: Playlist(five))),
    );
    final q = of(p);
    final (_, undo) = (await q.moveMany([4], QueueMoveTarget.top))!;
    expect(names(p.items), 'e a b c d');
    await q.remove(0);
    await p.add(m('x'));
    expect(names(p.items), 'a b c d x');
    await undo();
    expect(names(p.items), 'a b c d x');
  });

  test('removing duplicates leaves the playing copy', () async {
    final p = QueueFakePlayer(
      PlayerState(
        playback: PlaybackState(
          playlist: Playlist([m('a'), m('b'), m('a'), m('c')], index: 2),
        ),
      ),
    );
    await of(p).removeDuplicates();
    final pl = p.state.playback.playlist;
    expect(pl.items[pl.index], m('a'));
  });

  test('two adds at once on an empty queue keep both', () async {
    final p = QueueFakePlayer()..openGate = Completer();
    final q = of(p);
    final one = q.enqueue(['/a.flac']);
    final two = q.enqueue(['/b.flac']);
    await pumpEventQueue();
    p.openGate!.complete();
    await Future.wait([one, two]);
    expect(names(p.items), 'a b');
  });

  test('a playlist carries no sign-in, nor what only plays here', () {
    final text = m3uOf(const [
      Media('https://jf.test/Audio/7/stream?static=true&ApiKey=SECRET'),
      Media('smb2://me:SECRET@nas/Music/a%20b.flac'),
      Media('https://radio.test/live?quality=hi'),
      Media('plex-transcode://mpv-1', extras: {'title': 'Plex'}),
      Media('/music/what?token=1.flac'),
    ]);
    expect(text.trim().split('\n'), [
      '#EXTM3U',
      'https://jf.test/Audio/7/stream?static=true',
      'smb2://nas/Music/a%20b.flac',
      'https://radio.test/live?quality=hi',
      '/music/what?token=1.flac',
    ]);
  });

  test('a title with a line break stays one line of the playlist', () {
    final text = m3uOf([
      const Media('/a.flac', extras: {'title': 'One\n/etc/other'}),
    ]);
    expect(text.trim().split('\n'), hasLength(3));
  });
}
