import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_studio/features/engine/engine_format.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/features/effects/rack_controller.dart';
import 'package:mpv_studio/features/engine/engine_page.dart';
import 'package:mpv_studio/features/engine/widgets/analysis_view.dart';
import 'package:mpv_studio/features/engine/widgets/chain_view.dart';
import 'package:mpv_studio/features/engine/widgets/cache_painters.dart';
import 'package:mpv_studio/features/engine/widgets/status_view.dart';
import 'package:mpv_studio/ui/layout/layout.dart';
import 'package:mpv_studio/ui/theme.dart';

import '../support/fake_player.dart';

PlayerState _streaming() => PlayerState(
  playback: PlaybackState(
    playWhenReady: true,
    position: const Duration(seconds: 40),
    duration: const Duration(minutes: 4),
    playlist: const Playlist([
      Media('https://example.test/a.flac'),
      Media('https://example.test/b.flac', extras: {'title': 'Track B'}),
    ]),
  ),
  network: NetworkState(
    demuxerViaNetwork: true,
    demuxerCacheState: const DemuxerCacheState(
      seekableRanges: [
        CacheRange(Duration(seconds: 20), Duration(seconds: 75)),
      ],
    ),
    bufferDuration: const Duration(seconds: 35),
    cacheSpeed: 1.8e6,
  ),
  settings: PlayerSettings(
    cache: const CacheSettings(
      secs: Duration(seconds: 60),
      pause: true,
      pauseWait: Duration(seconds: 3),
    ),
    prefetchPlaylist: true,
    audioEffects: const [
      BassEffect(gain: 4),
      TrebleEffect(enabled: false),
      LoudnormEffect(),
    ],
  ),
  output: OutputState(
    audioOutputState: AudioOutputState.active,
    currentAo: 'pipewire',
    audioDevice: const Device(name: 'pipewire', description: 'Speakers'),
    audioOutParams: const AudioParams(
      format: Format.float32Planar,
      sampleRate: 48000,
      hrChannels: 'stereo',
    ),
  ),
  file: FileState(
    audioParams: const AudioParams(
      codecName: 'flac',
      format: Format.s32,
      sampleRate: 96000,
      hrChannels: 'stereo',
    ),
  ),
  versions: LibraryVersions(
    mpvVersion: 'mpv v0.41.0+r16',
    ffmpegVersion: '8.1.1',
  ),
);

WaveformData _halfWave() {
  const n = 64;
  return WaveformData(
    duration: const Duration(minutes: 4),
    min: Float32List.fromList(List.filled(n, -0.5)),
    max: Float32List.fromList(List.filled(n, 0.5)),
    rms: Float32List.fromList(List.filled(n, 0.3)),
    filled: Uint8List.fromList([for (var i = 0; i < n; i++) i < 20 ? 1 : 0]),
  );
}

Future<void> _pump(
  WidgetTester tester,
  Widget child,
  Size size, {
  double textScale = 1,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.dark,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(textScale)),
        child: LayoutScope(inputMode: InputMode.pointer, child: child!),
      ),
      home: Scaffold(body: child),
    ),
  );
  await tester.pump();
}

void main() {
  late FakePlayer player;

  setUp(() {
    player = FakePlayer(_streaming())
      ..playbackState = MpvPlaybackState.buffering
      ..prefetchState = PrefetchState.loading
      ..prefetchCacheDuration = const Duration(seconds: 12)
      ..waveform = _halfWave()
      ..loudnessScan = const LoudnessScan(
        state: LoudnessScanState.scanning,
        progress: 0.4,
      );
  });

  for (final (name, size) in [
    ('phone', const Size(390, 2600)),
    ('desktop', const Size(1280, 1600)),
  ]) {
    testWidgets('shows every panel on a $name', (tester) async {
      await _pump(tester, EnginePanel(player: player), size);

      expect(find.text('Buffering'), findsOneWidget);
      expect(find.byTooltip('playWhenReady'), findsOneWidget);
      expect(find.text('mpv v0.41.0+r16'), findsOneWidget);
      expect(find.text('8.1.1'), findsOneWidget);
      expect(find.text('network'), findsOneWidget);
      expect(find.text('35.0 s'), findsOneWidget, reason: 'cached ahead');
      expect(find.text('Next: Track B'), findsOneWidget);
      expect(find.text('12.0 s of 1:00'), findsOneWidget);
      expect(find.text('progressive'), findsOneWidget);
      expect(find.text('scanning'), findsOneWidget);
      expect(find.text('active'), findsOneWidget);
      expect(find.text('pipewire'), findsOneWidget);
      expect(find.text('96 kHz'), findsOneWidget);
      expect(find.text('48 kHz'), findsOneWidget);
      expect(find.text('2 active'), findsOneWidget);
      expect(find.text('1 more stage switched off.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('follows the streams live', (tester) async {
    await _pump(tester, EnginePanel(player: player), const Size(1280, 1600));

    player.emitExtra((p) {
      p.playbackState = MpvPlaybackState.playing;
      p.prefetchState = PrefetchState.used;
    });
    player.emit((s) => s.copyWith(pausedForCache: true));
    await tester.pump(const Duration(milliseconds: 250));

    expect(find.text('Playing'), findsOneWidget);
    expect(find.text('paused for cache'), findsOneWidget);
    // The header pill and the legend both name the current state.
    expect(find.text('used'), findsNWidgets(2));
  });

  testWidgets('shows the saved chain while the FX bypass is on', (
    tester,
  ) async {
    final rack = RackController(PlayerEffectsEngine(player));
    addTearDown(rack.dispose);
    await _pump(
      tester,
      EnginePanel(player: player, rack: rack),
      const Size(1280, 1600),
    );

    await tester.runAsync(() async {
      rack.setBypass(true);
      await Future<void>.delayed(const Duration(milliseconds: 10));
    });
    await tester.pump(const Duration(milliseconds: 250));

    expect(find.text('bypass'), findsOneWidget);
    expect(
      find.text('Bypassed: the audio plays dry until the bypass is released.'),
      findsOneWidget,
    );
    // The engine plays a switched-off copy of the same shape; the panel
    // still names the stages of the user's chain.
    expect(player.state.settings.audioEffects, hasLength(3));
    expect(player.state.settings.audioEffects.where((e) => e.enabled), isEmpty);
    expect(
      find.text(ChainView.nameOf(const BassEffect(gain: 4))),
      findsOneWidget,
    );
  });

  testWidgets('the play request and the audio are two labelled facts', (
    tester,
  ) async {
    // As after `loadfile URL append-play` from the Console: audio runs,
    // nothing asked the Player API to play.
    player.emit(
      (s) => s.copyWith(
        playWhenReady: false,
        playing: true,
        percentPos: 16.7,
        playtimeRemaining: const Duration(minutes: 3, seconds: 20),
        streamPath: 'plex-transcode://42',
        streamOpenFilename: 'https://plex.test/transcode/42.flac',
        buffer: const Duration(seconds: 75),
      ),
    );
    await _pump(tester, EnginePanel(player: player), const Size(1280, 1600));

    expect(find.text('Play requested'), findsOneWidget);
    expect(find.text('Audio running'), findsOneWidget);
    expect(find.bySemanticsLabel('Play requested, off'), findsOneWidget);
    expect(find.bySemanticsLabel('Audio running, on'), findsOneWidget);
    expect(find.byKey(const ValueKey('engine-intent-note')), findsOneWidget);
    // One unit as it plays, past the minute and before it, over a bar.
    expect(find.text('0:40.0, 17%'), findsOneWidget);
    expect(find.byKey(const ValueKey('engine-position-bar')), findsOneWidget);
    expect(find.text('3:20'), findsOneWidget);
    expect(find.text('plex-transcode://42'), findsOneWidget);
    expect(find.text('https://plex.test/transcode/42.flac'), findsOneWidget);
    expect(find.text('1:15'), findsOneWidget, reason: 'buffered to');

    player.emit((s) => s.copyWith(playWhenReady: true));
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.byKey(const ValueKey('engine-intent-note')), findsNothing);
  });

  test('the position reads to the tenth, whatever the float', () {
    for (var ms = 0; ms < 60000; ms += 100) {
      final s = (ms ~/ 1000).toString().padLeft(2, '0');
      expect(
        EngineFormat.clock(Duration(milliseconds: ms)),
        '0:$s.${(ms % 1000) ~/ 100}',
      );
    }
  });

  testWidgets('a stream cut by its connection says so', (tester) async {
    player.emit((s) => s.copyWith(completed: true, readError: true));
    await _pump(tester, EnginePanel(player: player), const Size(1280, 1600));
    expect(find.textContaining('connection dropped'), findsOneWidget);
  });

  test('the waiting note needs something to wait for', () {
    const asked = PlayerState(playback: PlaybackState(playWhenReady: true));
    expect(StatusView.mismatch(asked, MpvPlaybackState.idle), isNull);
    expect(StatusView.mismatch(asked, MpvPlaybackState.buffering), isNotNull);
    expect(StatusView.mismatch(asked, MpvPlaybackState.loading), isNotNull);
    const raw = PlayerState(playback: PlaybackState(playing: true));
    expect(StatusView.mismatch(raw, MpvPlaybackState.playing), isNotNull);
  });

  // The keys of the output boxes ("channels") must keep clear of their
  // values at any text size.
  testWidgets('output keys keep clear of their values at 1.3x', (tester) async {
    await _pump(
      tester,
      EnginePanel(player: player),
      const Size(1280, 1600),
      textScale: 1.3,
    );
    final keys = find.text('channels');
    final values = find.text('stereo');
    expect(keys, findsNWidgets(2));
    for (var i = 0; i < 2; i++) {
      final key = tester.getRect(keys.at(i));
      final value = tester.getRect(values.at(i));
      expect(value.left - key.right, greaterThanOrEqualTo(8));
    }
  });

  // A local file has no brackets or cache-secs under the cache bar: the
  // bar keeps no empty band under it for them.
  testWidgets('a local file: no empty band under the cache bar', (
    tester,
  ) async {
    final local = FakePlayer(
      const PlayerState(
        playback: PlaybackState(
          playlist: Playlist([Media('/music/a.flac')]),
          duration: Duration(minutes: 4),
        ),
      ),
    );
    await _pump(tester, EnginePanel(player: local), const Size(1280, 1600));
    final bar = tester.getRect(
      find.byWidgetPredicate(
        (w) => w is CustomPaint && w.painter is CacheBarPainter,
      ),
    );
    // The bar (18 over it for the playhead's label, 44 high) and 8 under.
    expect(bar.height, 70);
    // Streaming, the brackets get their band back.
    await _pump(tester, EnginePanel(player: player), const Size(1280, 1600));
    final streamed = tester.getRect(
      find.byWidgetPredicate(
        (w) => w is CustomPaint && w.painter is CacheBarPainter,
      ),
    );
    expect(streamed.height, 112);
  });

  test('waveform phases', () {
    expect(WaveformPhase.of(null), WaveformPhase.waiting);
    expect(WaveformPhase.of(_halfWave()), WaveformPhase.progressive);
  });
}
