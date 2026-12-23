import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/features/queue/queue_details.dart';
import 'package:mpv_studio/studio/playback_issues.dart';

const _a = Media('https://music.test/a.flac', extras: {'title': 'Alpha'});
const _waiting = NetworkWait(
  phase: NetworkWaitPhase.waiting,
  attempt: 1,
  cause: NetworkCause.network,
);

/// A track the network holds has not failed: the player tries it again.
void main() {
  late StreamController<PlayerError> errors;
  late StreamController<MpvFileEndedEvent> endFile;
  late StreamController<Playlist> playlist;
  late NetworkWait wait;

  setUp(() {
    errors = StreamController.broadcast();
    endFile = StreamController.broadcast();
    playlist = StreamController.broadcast();
    wait = NetworkWait.none;
  });

  Future<void> failedAttempt() async {
    playlist.add(const Playlist([_a], index: 0));
    await pumpEventQueue();
    endFile.add(
      const MpvFileEndedEvent(reason: MpvEndFileReason.error, error: -13),
    );
    await pumpEventQueue();
  }

  group('PlaybackIssues', () {
    late PlaybackIssues issues;
    late List<PlaybackNotice> got;
    late int retries;

    setUp(() {
      got = [];
      retries = 0;
      issues = PlaybackIssues(
        errors: errors.stream,
        endFile: endFile.stream,
        playlist: playlist.stream,
        loaded: const Stream.empty(),
        networkWait: () => wait,
        retryNetwork: () async => retries++,
      );
      addTearDown(issues.dispose);
      issues.notices.listen(got.add);
    });

    test('an attempt that fails marks nothing and says nothing', () async {
      wait = _waiting;
      await failedAttempt();
      errors.add(
        const NetworkError(cause: NetworkCause.network, attempt: 1, media: _a),
      );
      await pumpEventQueue();
      expect(issues.failed.value, isEmpty);
      expect(got, isEmpty);
    });

    test('a track that failed for another reason is still marked', () async {
      await failedAttempt();
      expect(issues.failed.value, {_a});
    });

    test('giving up is said once, with a way to try again', () async {
      errors.add(
        const NetworkError(
          cause: NetworkCause.server,
          attempt: 9,
          givenUp: true,
          media: _a,
        ),
      );
      await pumpEventQueue();
      expect(got.single.message, '"Alpha" stopped. The server has a problem.');
      got.single.onAction!();
      await pumpEventQueue();
      expect(retries, 1);
    });
  });

  test('the queue does not show a held track as failed', () async {
    final details = QueueDetails(
      playlist: playlist.stream,
      loaded: const Stream.empty(),
      changes: const [],
      snapshot: () => (
        metadata: const {},
        mediaTitle: '',
        duration: Duration.zero,
        audio: null,
        bitrate: null,
      ),
      endFile: endFile.stream,
      errors: errors.stream,
      waitsForNetwork: () => wait.phase != NetworkWaitPhase.none,
    );
    addTearDown(details.dispose);
    wait = _waiting;
    await failedAttempt();
    expect(details.outcomes.value, isEmpty);
    wait = NetworkWait.none;
    await failedAttempt();
    expect(details.outcomes.value[_a]?.end, EntryEnd.failed);
  });
}
