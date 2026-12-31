import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/studio/playback_issues.dart';

class _Harness {
  final errors = StreamController<PlayerError>.broadcast();
  final endFile = StreamController<MpvFileEndedEvent>.broadcast();
  final playlist = StreamController<Playlist>.broadcast();
  final loaded = StreamController<void>.broadcast();
  late final issues = PlaybackIssues(
    errors: errors.stream,
    endFile: endFile.stream,
    playlist: playlist.stream,
    loaded: loaded.stream,
  );
  final notices = <PlaybackNotice>[];

  _Harness() {
    issues.notices.listen(notices.add);
  }

  /// mpv's order for a failed load: the end of the file, then its error.
  Future<void> fail(int code) async {
    endFile.add(MpvFileEndedEvent(reason: MpvEndFileReason.error, error: code));
    errors.add(
      EndFileError(
        reason: MpvEndFileReason.error,
        code: code,
        message: 'loading failed',
      ),
    );
    await pumpEventQueue();
  }

  Future<void> logError() async {
    errors.add(
      const LogError(
        prefix: 'ffmpeg',
        level: LogLevel.error,
        text: 'Invalid data found when processing input',
      ),
    );
    await pumpEventQueue();
  }

  void dispose() => issues.dispose();
}

const _a = Media('/music/a.flac', extras: {'title': 'Alpha'});
const _b = Media('/music/b.flac', extras: {'title': 'Beta'});

void main() {
  test('no sound, or no exclusive mode, is told to the user', () async {
    final h = _Harness();
    for (final text in [
      'Audio output failed to initialize: playback is silent',
      'No audio device could be opened: playback goes on silently on the '
          'null output',
      'No exclusive mode: another app or player has the audio device. '
          'Playback goes on in shared mode',
    ]) {
      h.errors.add(
        LogError(prefix: 'mpv_audio_kit', level: LogLevel.error, text: text),
      );
    }
    await h.logError();
    expect(
      [for (final n in h.notices) (n.message, n.isError)],
      [
        ('The audio output could not be opened. Playback is silent.', true),
        (
          'No audio device could be opened. Playback goes on without sound.',
          true,
        ),
        (
          'No exclusive mode: another app or player has the audio device. '
              'Playback goes on in shared mode.',
          true,
        ),
      ],
    );
    h.dispose();
  });

  test('what the engine only goes past is no news', () async {
    final h = _Harness();
    addTearDown(h.dispose);
    var past = false;
    h.issues.goingPast = () => past;
    h.playlist.add(const Playlist([_a, _b]));
    await pumpEventQueue();
    await h.fail(-13);
    past = true;
    await h.fail(-13);
    await h.fail(-13);
    past = false;
    expect(h.notices, hasLength(1));
    expect(h.issues.failed.value, {_a});
    await h.fail(-13);
    expect(h.notices, hasLength(2));
  });

  group('a live stream that stops', () {
    const radio = Media('https://radio.test/live', extras: {'title': 'Night'});
    late StreamController<MpvFileEndedEvent> endFile;
    late StreamController<Playlist> playlist;
    late StreamController<bool> completed;
    late List<Media> retried;
    late List<PlaybackNotice> got;

    setUp(() {
      endFile = StreamController.broadcast();
      playlist = StreamController.broadcast();
      completed = StreamController.broadcast();
      retried = [];
      got = [];
      final issues = PlaybackIssues(
        errors: const Stream.empty(),
        endFile: endFile.stream,
        playlist: playlist.stream,
        loaded: const Stream.empty(),
        completed: completed.stream,
        retry: (m) async => retried.add(m),
      );
      addTearDown(issues.dispose);
      issues.notices.listen(got.add);
    });

    test('mid-queue: its connection dropped, Play again plays it', () async {
      endFile.add(
        const MpvFileEndedEvent(
          reason: MpvEndFileReason.eof,
          error: 0,
          media: radio,
          readError: true,
        ),
      );
      await pumpEventQueue();
      expect(got.single.message, 'The live stream "Night" stopped.');
      expect(got.single.actionLabel, 'Play again');
      got.single.onAction!();
      expect(retried, [radio]);
    });

    test('last in the queue: it completes with no length', () async {
      playlist.add(const Playlist([radio], index: 0));
      completed.add(true);
      await pumpEventQueue();
      expect(got.single.message, 'The live stream "Night" stopped.');
    });

    test('a file that reached its end says nothing', () async {
      endFile.add(
        const MpvFileEndedEvent(
          reason: MpvEndFileReason.eof,
          error: 0,
          media: Media('https://podcast.test/ep1.mp3'),
          readError: false,
        ),
      );
      endFile.add(
        const MpvFileEndedEvent(
          reason: MpvEndFileReason.eof,
          error: 0,
          media: Media('https://jf.test/a.flac'),
          duration: Duration(minutes: 3),
          readError: true,
        ),
      );
      await pumpEventQueue();
      expect(got, isEmpty);
    });
  });

  late _Harness h;
  setUp(() => h = _Harness());
  tearDown(() => h.dispose());

  test('a failed load becomes one readable notice naming the track', () async {
    h.playlist.add(const Playlist([_a, _b], index: 1));
    await pumpEventQueue();
    await h.fail(MpvError.mpvErrorLoadingFailed);
    expect(h.notices.map((n) => n.message), [
      'Could not open "Beta". Check the file or the connection.',
    ]);
  });

  test('log errors raise the badge instead of a toast', () async {
    await h.logError();
    await h.logError();
    expect(h.notices, isEmpty);
    expect(h.issues.unseenLogErrors.value, 2);

    h.issues.consoleVisible = true;
    expect(h.issues.unseenLogErrors.value, 0);
    await h.logError();
    expect(h.issues.unseenLogErrors.value, 0);

    h.issues.consoleVisible = false;
    await h.logError();
    expect(h.issues.unseenLogErrors.value, 1);
  });

  test(
    'the failed entry is marked until it loads or leaves the queue',
    () async {
      h.playlist.add(const Playlist([_a, _b], index: 0));
      await pumpEventQueue();
      await h.fail(MpvError.mpvErrorLoadingFailed);
      expect(h.issues.failed.value, {_a});

      // mpv moves on; the next entry loads fine, the mark stays on _a.
      h.playlist.add(const Playlist([_a, _b], index: 1));
      h.loaded.add(null);
      await pumpEventQueue();
      expect(h.issues.failed.value, {_a});

      // Back on _a, and this time it loads.
      h.playlist.add(const Playlist([_a, _b], index: 0));
      h.loaded.add(null);
      await pumpEventQueue();
      expect(h.issues.failed.value, isEmpty);

      await h.fail(MpvError.mpvErrorLoadingFailed);
      expect(h.issues.failed.value, {_a});
      h.playlist.add(const Playlist([_b], index: 0));
      await pumpEventQueue();
      expect(h.issues.failed.value, isEmpty);
    },
  );

  test('a notice carried over a restart goes to the next studio', () async {
    PlaybackIssues.carryOver('Player restarted');
    final next = PlaybackIssues(
      errors: const Stream.empty(),
      endFile: const Stream.empty(),
      playlist: const Stream.empty(),
      loaded: const Stream.empty(),
    );
    addTearDown(next.dispose);
    final got = <String>[];
    next.notices.listen((n) => got.add(n.message));
    await pumpEventQueue();
    expect(got, ['Player restarted']);
    // Once only.
    final after = PlaybackIssues(
      errors: const Stream.empty(),
      endFile: const Stream.empty(),
      playlist: const Stream.empty(),
      loaded: const Stream.empty(),
    );
    addTearDown(after.dispose);
    final none = <String>[];
    after.notices.listen((n) => none.add(n.message));
    await pumpEventQueue();
    expect(none, isEmpty);
  });

  test('notices raised before anyone listens wait for the first', () async {
    final quiet = PlaybackIssues(
      errors: const Stream.empty(),
      endFile: const Stream.empty(),
      playlist: const Stream.empty(),
      loaded: const Stream.empty(),
    );
    addTearDown(quiet.dispose);
    quiet.notify('End of queue');
    quiet.notify('Settings refused', isError: true);
    final got = <PlaybackNotice>[];
    quiet.notices.listen(got.add);
    await pumpEventQueue();
    expect(got.map((n) => (n.message, n.isError)), [
      ('End of queue', false),
      ('Settings refused', true),
    ]);
  });

  test('guard turns thrown player errors into notices', () async {
    final r1 = await h.issues.guard<Object?>(
      () => throw const MpvCommandException(
        name: 'seek',
        code: -12,
        message: 'property unavailable',
      ),
    );
    final r2 = await h.issues.guard<Object?>(
      () => throw RangeError.index(5, const [1], 'index'),
    );
    final r3 = await h.issues.guard<Object?>(
      () => throw const PlayerDisposedException(),
    );
    final ok = await h.issues.guard(() async => 42);
    await pumpEventQueue();
    expect(r1, isNull);
    expect(r2, isNull);
    expect(r3, isNull);
    expect(ok, 42);
    expect(h.notices.map((n) => n.message), [
      'The player refused "seek": property unavailable. The Console log '
          'has the details.',
      'That queue entry is no longer there.',
    ]);
  });

  test('guard lets programming errors through', () async {
    expect(
      h.issues.guard<Object?>(() => throw ArgumentError('bad')),
      throwsArgumentError,
    );
  });

  group('describeEndFileError', () {
    EndFileError err(int code) => EndFileError(
      reason: MpvEndFileReason.error,
      code: code,
      message: 'mpv says no',
    );

    test('names the kind of failure', () {
      expect(
        describeEndFileError(
          err(MpvError.mpvErrorUnknownFormat),
          title: 'Song',
        ),
        'Could not play "Song": no playable audio found.',
      );
      expect(
        describeEndFileError(err(MpvError.mpvErrorAoInitFailed)),
        'The audio device could not be opened. Pick another output in '
        'Settings, Output.',
      );
      expect(
        describeEndFileError(err(MpvError.mpvErrorLoadingFailed)),
        'Could not open the track. Check the file or the connection.',
      );
      expect(
        describeEndFileError(err(-999), title: 'Song'),
        'Playback of "Song" stopped: mpv says no. The Console log has the '
        'details.',
      );
    });
  });

  test('a source error never shows the full URI', () {
    final text = describeCallError(
      const SourceException(
        'smb2://user:secret@nas/share/My%20Song.flac',
        'unreadable',
      ),
    );
    expect(text, 'Could not open "My Song.flac": unreadable.');
    expect(text, isNot(contains('secret')));
  });
}
