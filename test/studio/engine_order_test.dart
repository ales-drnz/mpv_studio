import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
// ignore: implementation_imports
import 'package:mpv_audio_kit/src/reactive/reactive_property.dart';
import 'package:mpv_studio/features/effects/effects_codec.dart';
import 'package:mpv_studio/features/effects/rack_controller.dart';
import 'package:mpv_studio/studio/app_settings.dart';
import 'package:mpv_studio/studio/playback_issues.dart';
import 'package:mpv_studio/studio/playback_snapshot.dart';
import 'package:mpv_studio/studio/saved_queue.dart';

import '../queue/queue_fake.dart';
import '../settings/studio_fakes.dart';
import '../support/fake_engine.dart';

const _a = Media('/music/a.flac', extras: {'title': 'Alpha'});
const _b = Media('/music/b.flac', extras: {'title': 'Beta'});

void main() {
  test('the kit gives a new listener the empty playlist at once', () async {
    final cell = ReactiveProperty<Playlist>(Playlist.empty);
    final got = <Playlist>[];
    cell.stream.listen(got.add);
    await pumpEventQueue();
    expect(got, [Playlist.empty]);
  });

  test('the launch order keeps the saved queue: watch, then restore', () async {
    final settings = await loadSettings({
      'queue': encodeQueue(const Playlist([_a, _b], index: 1)),
    });
    final player = QueueFakePlayer();
    // startAudioEngine attaches; the media servers connect; then restore.
    settings.watchQueue(player);
    await pumpEventQueue();
    await settings.restoreQueue(player);
    expect(player.state.playback.playlist.items, [_a, _b]);
  });

  test('a chain refused at launch stays saved', () async {
    const chain = [BassEffect(gain: 4), TrebleEffect(gain: 2)];
    final settings = await loadSettings({
      'effects': EffectsCodec.encode(chain),
    });
    expect(settings.effects, chain);
    // The player refused it (startAudioEngine collects the failure): its
    // state is back on the empty list, as _EffectsChain._refuse leaves it.
    settings.attach(StudioFakePlayer());
    await pumpEventQueue();
    expect(settings.effects, chain);
  });

  test(
    'a bad stage added under bypass does not switch the chain off',
    () async {
      const good = BassEffect(gain: 4);
      const bad = RawAudioEffect('nonsense=1');
      // mpv never sees a stage that is off (audioEffectsChain).
      final engine = FakeEngine([good])
        ..refuse = (fx) => fx.any((e) => e is RawAudioEffect && e.enabled);
      var saved = <AudioEffect>[good];
      final rack = RackController(engine, onRecord: (fx) => saved = fx);
      addTearDown(rack.dispose);
      rack.setBypass(true);
      await pumpEventQueue();
      rack.add(bad);
      await pumpEventQueue();
      rack.setBypass(false);
      await pumpEventQueue();
      // Nothing of what was edited is lost, and the bypass says why.
      expect(rack.bypass, isTrue);
      expect(rack.error, contains('stays bypassed'));
      expect(engine.current.any((e) => e.enabled), isFalse);
      printOnFailure(
        'error=${rack.error} bypass=${rack.bypass} '
        'chain=${rack.chain.effects} saved=$saved engine=${engine.current}',
      );
      expect(rack.chain.effects.first.enabled, isTrue);
      expect(saved.first.enabled, isTrue);
    },
  );

  group('issues', () {
    late StreamController<MpvFileEndedEvent> endFile;
    late StreamController<PlayerError> errors;
    late StreamController<Playlist> playlist;
    late StreamController<Duration> duration;
    late StreamController<bool> completed;
    late List<String> got;
    late PlaybackIssues issues;
    setUp(() {
      endFile = StreamController.broadcast(sync: true);
      errors = StreamController.broadcast(sync: true);
      playlist = StreamController.broadcast(sync: true);
      duration = StreamController.broadcast(sync: true);
      completed = StreamController.broadcast(sync: true);
      got = [];
      issues = PlaybackIssues(
        errors: errors.stream,
        endFile: endFile.stream,
        playlist: playlist.stream,
        loaded: const Stream.empty(),
        duration: duration.stream,
        completed: completed.stream,
      );
      addTearDown(issues.dispose);
      issues.notices.listen((n) => got.add(n.message));
    });

    test('the entry that failed is the one named and marked', () async {
      playlist.add(const Playlist([_a, _b], index: 0));
      // B fails before mpv told the playlist moved to it.
      endFile.add(
        const MpvFileEndedEvent(
          reason: MpvEndFileReason.error,
          error: -13,
          media: _b,
        ),
      );
      errors.add(
        const EndFileError(
          reason: MpvEndFileReason.error,
          code: -13,
          message: 'loading failed',
        ),
      );
      await pumpEventQueue();
      expect(got.single, contains('Beta'));
      expect(issues.failed.value, {_b});
    });
  });

  test('a restored place is not put on another queue', () async {
    const at = PlaybackSnapshot(
      queue: [Media('https://far.test/a.flac')],
      index: 0,
      position: Duration(seconds: 42),
      playing: false,
    );
    final player = StudioFakePlayer();
    final done = at.restore(player);
    await pumpEventQueue();
    // The far one waits for the network; the user opens a file of theirs.
    player.emit(
      (s) =>
          s.copyWith(playlist: const Playlist([_a], index: 0), seekable: true),
    );
    player.opened.add(null);
    await done;
    expect(player.calls.where((c) => c.startsWith('seek')), isEmpty);
  });
}
