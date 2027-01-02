import 'dart:async';
import 'dart:io' show Platform;
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/widgets.dart' as w show debugOnRebuildDirtyWidget;
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/features/console/console_page.dart';
import 'package:mpv_studio/features/effects/effects_page.dart';
import 'package:mpv_studio/features/effects/rack_controller.dart';
import 'package:mpv_studio/features/effects/rack_environment.dart';
import 'package:mpv_studio/features/now_playing/now_playing_page.dart';
import 'package:mpv_studio/shell/sections.dart';
import 'package:mpv_studio/ui/layout/layout.dart';

import '../console/console_fixture.dart';
import '../now_playing/playback_fake.dart';
import '../support/demo_page.dart';
import '../support/fake_engine.dart';
import '../support/layout_harness.dart';

/// How many widgets build again while a page follows what plays: the
/// position ticking, the meters, the loudness, the log. Each budget sits
/// above what the page builds now and well under what it built before its
/// fix, so a page that goes back to building everything fails here.
///
/// PERF_DUMP=1 prints what builds, per tick, the most first.
void main() {
  setUpAll(loadStudioFonts);

  testWidgets('position ticks on Now Playing', (tester) async {
    final player = playingTrack()..distinct = true;
    await pumpShell(
      tester,
      size: const Size(1440, 900),
      section: Section.nowPlaying,
      input: InputMode.pointer,
      player: player,
      dock: true,
      page: (s) => s == Section.nowPlaying
          ? NowPlayingPage(
              player: player,
              onOpenFiles: () {},
              onOpenStream: () {},
            )
          : DemoPage(section: s),
    );
    await tester.pump(const Duration(seconds: 1));
    final counts = <String, int>{};
    w.debugOnRebuildDirtyWidget = (e, _) {
      final n = e.widget.runtimeType.toString();
      counts[n] = (counts[n] ?? 0) + 1;
    };
    const ticks = 20;
    for (var i = 1; i <= ticks; i++) {
      player.emit(
        (s) => s.copyWith(
          playback: s.playback.copyWith(
            position: s.playback.position + const Duration(milliseconds: 100),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    w.debugOnRebuildDirtyWidget = null;
    expectBudget(counts, per: ticks, atMost: 40);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('meters with sound on Now Playing', (tester) async {
    final player = playingTrack()..distinct = true;
    final pcm = StreamController<PcmFrame>.broadcast();
    final fft = StreamController<FftFrame>.broadcast();
    addTearDown(() => unawaited(pcm.close()));
    addTearDown(() => unawaited(fft.close()));
    player.pcmSource = () => pcm.stream;
    player.fftSource = () => fft.stream;
    await pumpShell(
      tester,
      size: const Size(1440, 900),
      section: Section.nowPlaying,
      input: InputMode.pointer,
      player: player,
      dock: true,
      page: (s) => s == Section.nowPlaying
          ? NowPlayingPage(
              player: player,
              onOpenFiles: () {},
              onOpenStream: () {},
            )
          : DemoPage(section: s),
    );
    await tester.pump(const Duration(seconds: 1));
    player.emit(
      (s) => s.copyWith(playback: s.playback.copyWith(playing: true)),
    );
    await tester.pump(const Duration(milliseconds: 500));
    final counts = <String, int>{};
    w.debugOnRebuildDirtyWidget = (e, _) {
      final n = e.widget.runtimeType.toString();
      counts[n] = (counts[n] ?? 0) + 1;
    };
    const frames = 60;
    final spectrum = demoSpectrum();
    for (var i = 0; i < frames; i++) {
      final samples = Float32List(1920);
      for (var k = 0; k < samples.length; k++) {
        samples[k] = 0.5 * math.sin((i * 960 + k ~/ 2) * 0.05);
      }
      pcm.add(
        PcmFrame(
          samples: samples,
          timestamp: Duration(milliseconds: 16 * i),
          sampleRate: 48000,
          channels: 2,
        ),
      );
      fft.add(spectrum);
      await tester.pump(const Duration(milliseconds: 16));
    }
    w.debugOnRebuildDirtyWidget = null;
    expectBudget(counts, per: frames, atMost: 25);
    unawaited(pcm.close());
    unawaited(fft.close());
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('meters on the Effects board', (tester) async {
    final pcm = StreamController<PcmFrame>.broadcast();
    addTearDown(() => unawaited(pcm.close()));
    final rack = RackController(
      FakeEngine([
        const BassEffect(gain: 3),
        const AcompressorEffect(ratio: 4),
        const EqualizerEffect(frequency: 1000, gain: 3),
      ]),
    );
    addTearDown(rack.dispose);
    await pumpShell(
      tester,
      size: const Size(1440, 900),
      section: Section.effects,
      input: InputMode.pointer,
      page: (s) => s == Section.effects
          ? Scaffold(
              body: RackEnvironment(
                taps: (_, _, _) => const Stream.empty(),
                pcm: pcm.stream,
                spectrum: const SpectrumSettings(),
                loudness: const Stream.empty(),
                child: SignalChainView(rack: rack),
              ),
            )
          : DemoPage(section: s),
    );
    await tester.pump(const Duration(seconds: 1));
    final counts = <String, int>{};
    w.debugOnRebuildDirtyWidget = (e, _) {
      final n = e.widget.runtimeType.toString();
      counts[n] = (counts[n] ?? 0) + 1;
    };
    const frames = 60;
    for (var i = 0; i < frames; i++) {
      final samples = Float32List(1920);
      for (var k = 0; k < samples.length; k++) {
        samples[k] = 0.5 * math.sin((i * 960 + k ~/ 2) * 0.05);
      }
      pcm.add(
        PcmFrame(
          samples: samples,
          timestamp: Duration(milliseconds: 16 * i),
          sampleRate: 48000,
          channels: 2,
        ),
      );
      await tester.pump(const Duration(milliseconds: 16));
    }
    w.debugOnRebuildDirtyWidget = null;
    expectBudget(counts, per: frames, atMost: 20);
    unawaited(pcm.close());
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('loudness on the Effects board', (tester) async {
    final pcm = StreamController<PcmFrame>.broadcast();
    addTearDown(() => unawaited(pcm.close()));
    final loud = StreamController<Loudness>.broadcast();
    addTearDown(() => unawaited(loud.close()));
    final rack = RackController(
      FakeEngine([
        const BassEffect(gain: 3),
        const AcompressorEffect(ratio: 4),
        const EqualizerEffect(frequency: 1000, gain: 3),
      ]),
    );
    rack.setMeter(true);
    addTearDown(rack.dispose);
    await pumpShell(
      tester,
      size: const Size(1440, 900),
      section: Section.effects,
      input: InputMode.pointer,
      page: (s) => s == Section.effects
          ? Scaffold(
              body: RackEnvironment(
                taps: (_, _, _) => const Stream.empty(),
                pcm: pcm.stream,
                spectrum: const SpectrumSettings(),
                loudness: loud.stream,
                child: SignalChainView(rack: rack),
              ),
            )
          : DemoPage(section: s),
    );
    await tester.pump(const Duration(seconds: 1));
    final counts = <String, int>{};
    w.debugOnRebuildDirtyWidget = (e, _) {
      final n = e.widget.runtimeType.toString();
      counts[n] = (counts[n] ?? 0) + 1;
    };
    const frames = 20;
    for (var i = 0; i < frames; i++) {
      loud.add(Loudness(momentary: -20.0 + i % 3, shortTerm: -18.0 - i % 2));
      await tester.pump(const Duration(milliseconds: 100));
    }
    w.debugOnRebuildDirtyWidget = null;
    expectBudget(counts, per: frames, atMost: 200);
    unawaited(pcm.close());
    unawaited(loud.close());
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('a burst of log lines in the Console', (tester) async {
    final player = consolePlayer();
    final log = consoleLog(player);
    await pumpShell(
      tester,
      size: const Size(1440, 900),
      section: Section.console,
      input: InputMode.pointer,
      page: (s) => s == Section.console
          ? Scaffold(
              body: ConsoleView(player: player, log: log),
            )
          : DemoPage(section: s),
    );
    await tester.pump(const Duration(seconds: 1));
    final counts = <String, int>{};
    w.debugOnRebuildDirtyWidget = (e, _) {
      final n = e.widget.runtimeType.toString();
      counts[n] = (counts[n] ?? 0) + 1;
    };
    const frames = 30;
    for (var i = 0; i < frames; i++) {
      for (var k = 0; k < 10; k++) {
        player.log.add(
          MpvLogEntry(
            prefix: 'demux',
            level: LogLevel.info,
            text: 'line $i.$k',
          ),
        );
      }
      await tester.pump(const Duration(milliseconds: 33));
    }
    w.debugOnRebuildDirtyWidget = null;
    expectBudget(counts, per: frames, atMost: 800);
    await tester.pump(const Duration(seconds: 5));
  });
}

/// Fails when more than [atMost] widgets build per tick of [per] ticks.
void expectBudget(
  Map<String, int> counts, {
  required int per,
  required int atMost,
}) {
  final total = counts.values.fold(0, (a, b) => a + b) / per;
  if (Platform.environment['PERF_DUMP'] == '1') {
    final top = counts.entries.toList()..sort((a, b) => b.value - a.value);
    debugPrint('PERF total ${total.toStringAsFixed(1)}');
    for (final e in top.take(40)) {
      debugPrint(
        'PERF ${(e.value / per).toStringAsFixed(1).padLeft(6)}  ${e.key}',
      );
    }
  }
  expect(total, lessThanOrEqualTo(atMost), reason: 'widgets built per tick');
}
