@Tags(['showcase'])
library;

import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/features/effects/rack_controller.dart';
import 'package:mpv_studio/features/engine/engine_board.dart';
import 'package:mpv_studio/features/engine/engine_session.dart';
import 'package:mpv_studio/shell/sections.dart';
import 'package:mpv_studio/shell/status_notes.dart';

import '../../tool/showcase/showcase.dart';
import '../support/layout_harness.dart';
import 'showcase_app.dart';
import 'showcase_covers.dart';
import 'showcase_library.dart';
import 'showcase_player.dart';

/// The scene's length, and the period of everything the charts draw: an
/// A-B loop as long replays the same stretch of the track, and the cache
/// drains and refills once a loop, so one loop later every chart, figure
/// and meter is where it was.
const Duration _loop = Duration(seconds: 12);
final double _period = _loop.inMicroseconds / 1e6;

/// The chain the engine runs.
const List<AudioEffect> _chain = [
  BassEffect(gain: 4.5, frequency: 120, width: 0.71),
  AcompressorEffect(ratio: 4, threshold: 0.125, attack: 12, release: 180),
  TrebleEffect(gain: -1.5, frequency: 8000),
];

/// How long the session has run when the scene opens.
const Duration _age = Duration(hours: 2, minutes: 14, seconds: 6);

/// How long of each period the cache drains before the refill's burst.
final double _drain = _period - 3;

/// The cache ahead at session time [t]: playback drains it a second a
/// second from 20 s down, then the demuxer refills it in a burst.
double _ahead(double t) {
  final p = t % _period;
  final low = 20 - _drain;
  return p < _drain ? 20 - p : low + (p - _drain) / (_period - _drain) * _drain;
}

/// The network's speed at [t], in bytes a second: the refill's burst,
/// a trickle between.
double _speed(double t) {
  final p = t % _period;
  if (p < _drain) return 0.06e6 + 0.04e6 * math.sin(p * 2.1);
  return 3.1e6 + 0.5e6 * math.sin((p - _drain) * 2.3);
}

/// The app's share of the processor at [t], in percent.
double _cpu(double t) {
  final w = 2 * math.pi / _period;
  return 3.1 + 1.1 * math.sin(w * t) + 0.4 * math.sin(3 * w * t);
}

/// The processor time used by [t] for [_cpu] on [cores], its integral.
Duration _cpuUsed(double t, int cores) {
  final w = 2 * math.pi / _period;
  final pctSecs =
      3.1 * t +
      1.1 / w * (1 - math.cos(w * t)) +
      0.4 / (3 * w) * (1 - math.cos(3 * w * t));
  return Duration(microseconds: (pctSecs / 100 * cores * 1e6).round());
}

/// The Engine showcase (imgs/engine.gif), on the design board's page: the
/// signal path of a track says why the sound is not the file's. The
/// effects go off in the transport, the volume goes up to 100 %, and with
/// nothing left in the way the verdict turns to "Bit-perfect"; the buffers
/// close up on the last 30 s as the cache fills, back to two minutes; then
/// the volume and the effects are as they were.
///
/// Rendered by `tool/showcase/render.sh engine`; skipped otherwise.
void main() {
  setUpAll(loadStudioFonts);

  testWidgets('engine scene', (tester) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async => null,
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    late final Uint8List cover;
    await tester.runAsync(() async => cover = await paintCover(7));
    final scene = Scene(tester, outDir: showcaseOut);
    const server = 'https://music.example.test/stream';
    final tracks = [
      for (final (i, t) in showcaseAlbum('Fjord Sessions').files.indexed)
        t.streamedFrom('$server/fjord-sessions/${i + 1}.flac'),
    ];
    const a = Duration(minutes: 2, seconds: 10);
    final player = ShowcasePlayer.queue(
      tracks,
      covers: {7: cover},
      index: 1,
      at: a,
    );
    addTearDown(player.close);
    player
      ..emit(
        (s) => s.copyWith(
          abLoopA: a,
          abLoopB: a + _loop,
          audioEffects: _chain,
          streamOpenFilename: '${tracks[1].url}?token=…',
          demuxerViaNetwork: true,
          audioBuffer: const Duration(milliseconds: 42),
          cache: const CacheSettings(
            secs: Duration(seconds: 120),
            pause: true,
            pauseWait: Duration(seconds: 3),
          ),
          demuxer: const DemuxerSettings(
            maxBytes: 64 << 20,
            readahead: Duration(seconds: 20),
          ),
          prefetchPlaylist: true,
          audioExclusive: true,
          audioOutParams: const AudioParams(
            format: Format.float32,
            sampleRate: 44100,
            channelCount: 2,
            hrChannels: 'stereo',
          ),
          audioOutputState: AudioOutputState.active,
          exclusive: ExclusiveOutput.active,
          currentAo: 'pipewire',
          audioDevice: const Device(
            name:
                'pipewire/alsa_output.usb-Studio_Interface_2x2-00.analog-stereo',
            description: 'Studio Interface 2x2',
          ),
          mpvVersion: 'mpv v0.42.0',
          ffmpegVersion: '9.0.3',
        ),
      )
      ..emitExtra(
        (p) => p
          ..prefetchState = PrefetchState.ready
          ..prefetchCacheDuration = const Duration(seconds: 14),
      );
    final rack = RackController(PlayerEffectsEngine(player));
    addTearDown(rack.dispose);

    // Session time, from the test's clock: what the charts are drawn on.
    final start = tester.binding.clock.now();
    final age = _age.inMicroseconds / 1e6;
    double sessionTime() =>
        age + tester.binding.clock.now().difference(start).inMicroseconds / 1e6;
    const cores = 16;
    // A sample a second, not two: the charts step half as often, which
    // keeps the GIF small.
    final session = EngineSession(
      player,
      interval: const Duration(seconds: 1),
      clock: () => ClockStopwatch(() => tester.binding.clock.now()),
      cpu: () => (used: _cpuUsed(sessionTime(), cores), cores: cores),
    );
    // The history: the same bursts for the last few minutes; before, a
    // stall on a slow stretch of network, and the prefetch at work.
    session.debugSeed(
      age: _age,
      cores: cores,
      stalls: 1,
      stalledFor: 3.4,
      tracksPlayed: 23,
      changes: (now) => const [],
      marks: (now) => [
        (t: now - 590, state: PrefetchState.ready),
        (t: now - 455, state: PrefetchState.idle),
        (t: now - 300, state: PrefetchState.loading),
        (t: now - 284, state: PrefetchState.ready),
      ],
      samples: (now) => [
        for (var k = -600; k < 0; k++)
          () {
            final t = now + k.toDouble();
            final back = now - t;
            // The stall: the network slows, the cache runs dry, the
            // playback waits 3.4 s, then the cache fills again.
            final slow = back > 420 && back < 470;
            final dry = back > 400 && back <= 420;
            final paused = back > 416.6 && back <= 420;
            final ahead = slow
                ? math.max(0.2, 20 - (470 - back) * 0.4)
                : dry
                ? (paused ? 0.2 : math.min(20.0, (420 - back) * 1.2))
                : _ahead(t);
            return (
              t: t,
              ahead: ahead,
              paused: paused,
              speed: slow
                  ? 0.12e6
                  : dry && !paused
                  ? 5.4e6
                  : _speed(t),
              cpu: _cpu(t),
            );
          }(),
      ],
    );

    // The cache the player reports, at the session's time.
    void cache() {
      final t = sessionTime();
      final ahead = Duration(microseconds: (_ahead(t) * 1e6).round());
      final pos = player.playhead;
      player.emit(
        (s) => s.copyWith(
          demuxerCacheState: DemuxerCacheState(
            seekableRanges: [
              CacheRange(pos - const Duration(seconds: 64), pos + ahead),
            ],
            rawInputRate: _speed(t),
          ),
          buffer: pos + ahead,
          bufferDuration: ahead,
          cacheSpeed: _speed(t),
          percentPos:
              pos.inMilliseconds / s.playback.duration.inMilliseconds * 100,
          playtimeRemaining: s.playback.duration - pos,
        ),
      );
    }

    cache();
    await pumpShowcaseApp(
      tester,
      player,
      scene: scene,
      size: desktopShowcaseSize,
      section: Section.engine,
      rack: rack,
      page: (s) => Builder(
        builder: (context) => EngineBoard(
          player: player,
          session: session,
          chain: () => rack.chain.effects,
          bypassed: () => rack.bypass,
          onSay: (m) => StatusNotesScope.read(context)?.show(m),
        ),
      ),
    );
    drivePlayer(scene, player);
    final drive = scene.onFrame!;
    scene.onFrame = (t, dt) {
      drive(t, dt);
      cache();
    };
    // On the transport's volume line, 88 px for the most the volume goes to.
    Offset volumeAt(double percent) {
      final r = scene.rectOf(find.bySemanticsLabel('Volume'));
      final most = player.state.settings.volumeMax;
      return Offset(r.left + 88 * percent / most, r.center.dy);
    }

    Finder verdict(String text) => find.textContaining(text);
    final rest = volumeAt(80) - const Offset(150, 60);
    await scene.showPointer(rest);

    // The warm-up stops where the loop starts over.
    await scene.wait(1000);
    while (player.playhead != a) {
      await scene.frame();
    }
    final frames = (_loop.inMicroseconds / scene.step.inMicroseconds).round();

    scene.record();
    expect(verdict('Not bit-perfect'), findsWidgets);
    await scene.wait(450);

    // The effects off: one cause less.
    await scene.moveOnto(find.byTooltip('Bypass the effects'));
    await scene.click();
    await scene.wait(900);

    // The volume at 100 %: nothing left in the way.
    await scene.moveTo(volumeAt(80));
    await scene.drag(volumeAt(100), ms: 700);
    expect(player.state.settings.volume, 100);
    await scene.wait(300);
    expect(verdict('Not bit-perfect'), findsNothing);
    expect(verdict('Bit-perfect'), findsWidgets);
    await scene.wait(1500);

    // The last 30 s of the buffers up close, then two minutes again.
    await scene.moveOnto(find.text('30 s'));
    await scene.click();
    await scene.wait(1300);
    await scene.moveOnto(find.text('120 s'));
    await scene.click();
    await scene.wait(300);

    // The volume and the effects as they were.
    await scene.moveTo(volumeAt(100));
    await scene.drag(volumeAt(80), ms: 450);
    await scene.moveOnto(find.byTooltip('Play the effects again'));
    await scene.click();
    await scene.wait(150);

    await scene.moveTo(rest);
    expect(scene.written, lessThan(frames));
    while (scene.written < frames) {
      await scene.frame();
    }
    expect(player.playhead, a, reason: 'the loop must close');

    session.dispose();
    await scene.finish();
    debugPrint('showcase engine: $frames frames at ${scene.fps} fps');
  });
}
