import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/studio/restored_place.dart';

import '../settings/studio_fakes.dart';

/// Goes past what it cannot open, as the engine does, until [stop].
class _Walking extends StudioFakePlayer {
  _Walking(int count, int index)
    : super(
        initial: PlayerState(
          playback: PlaybackState(
            playlist: Playlist([
              for (var i = 0; i < count; i++) Media('/nas/$i.flac'),
            ], index: index),
          ),
        ),
      );

  Playlist get queue => state.playback.playlist;
  void _to(int i) =>
      emit((s) => s.copyWith(playlist: Playlist(queue.items, index: i)));

  void fail() {
    final media = queue.items[queue.index];
    _to((queue.index + 1) % queue.items.length);
    ended.add(
      MpvFileEndedEvent(
        reason: MpvEndFileReason.error,
        error: -13,
        media: media,
      ),
    );
  }

  /// What still fails before the engine stops.
  int late = 0;

  @override
  Future<void> stop({bool keepPlaylist = false}) async {
    await null;
    for (; late > 0; late--) {
      fail();
    }
    calls.add('stop');
  }

  @override
  Future<bool> previous({bool force = false}) async {
    // With no current entry (past the last), back is the last.
    if (!calls.contains('stop')) return true;
    _to(queue.index - 1);
    return true;
  }

  @override
  Future<bool> next({bool force = false}) async {
    _to(queue.index + 1);
    return true;
  }
}

/// Past the time given to the engine for the next entry.
Future<void> _settle() =>
    Future<void>.delayed(const Duration(milliseconds: 700));

void main() {
  test('files that cannot be reached leave the queue on its entry', () async {
    final player = _Walking(60, 3)..late = 2;
    final place = RestoredPlace(player, queue: player.queue.items);
    addTearDown(place.dispose);
    player.fail();
    expect(place.goingBack, isTrue);
    await _settle();
    expect(place.goingBack, isFalse);
    expect(player.queue.index, 3);
    // Play, or another entry, that fails too: it stays there.
    player.fail();
    await _settle();
    expect(player.queue.index, 3);
  });

  test('from the last entry the walk began at the first', () async {
    final player = _Walking(5, 4);
    final place = RestoredPlace(player, queue: player.queue.items);
    addTearDown(place.dispose);
    player.fail();
    await _settle();
    expect(player.queue.index, 4);
  });

  test('once an entry opened, one that fails is skipped as ever', () async {
    final player = _Walking(5, 1);
    RestoredPlace(player, queue: player.queue.items);
    player.opened.add(null);
    player.fail();
    await _settle();
    expect(player.queue.index, 2);
    expect(player.calls, isNot(contains('stop')));
  });

  test('the entry after a failed one waits for the stop', () async {
    final player = _Walking(5, 1);
    final place = RestoredPlace(player, queue: player.queue.items);
    addTearDown(place.dispose);
    Future<void> ask(int i, void Function() then) {
      final media = player.queue.items[i];
      return place
          .holdBack(
            SourceResolveRequest(media: media, uri: media.uri, isRetry: false),
          )
          .then((_) => then());
    }

    var opened = 0;
    await ask(1, () => opened++);
    expect(opened, 1);
    // The engine asks for the next before it is heard that this failed.
    unawaited(ask(2, () => expect(player.calls, contains('stop'))));
    await _settle();
    player.fail();
    await _settle();
    expect(player.queue.index, 1);
  });

  test('another queue is not held', () async {
    final player = _Walking(5, 1);
    final place = RestoredPlace(player, queue: const [Media('/old.flac')]);
    addTearDown(place.dispose);
    player.fail();
    await _settle();
    expect(player.calls, isNot(contains('stop')));
    expect(player.queue.index, 2);
  });
}
