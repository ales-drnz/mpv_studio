import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/audio/spectrum.dart';
import 'package:mpv_studio/features/now_playing/playback_scope.dart';
import 'package:mpv_studio/features/now_playing/widgets/board_meters.dart';
import 'package:mpv_studio/features/now_playing/widgets/spectrum_levels.dart';

import '../support/layout_harness.dart';
import 'playback_fake.dart';

void main() {
  setUpAll(loadStudioFonts);

  final source = SpectrumLevels.debugSource;
  setUp(() => SpectrumLevels.debugSource = null);
  tearDown(() => SpectrumLevels.debugSource = source);

  PcmFrame frame(int i, {double right = 1}) {
    final s = Float32List(8192);
    for (var k = 0; k < 4096; k++) {
      final v = math.sin(2 * math.pi * 1000 * (i * 1600 + k) / 48000);
      s[2 * k] = 0.5 * v;
      s[2 * k + 1] = 0.5 * right * v;
    }
    return PcmFrame(
      samples: s,
      timestamp: Duration(microseconds: i * 1600000 ~/ 48),
      sampleRate: 48000,
      channels: 2,
    );
  }

  testWidgets('a minimised app analyzes no sound', (tester) async {
    final pcm = StreamController<PcmFrame>.broadcast();
    addTearDown(() => unawaited(pcm.close()));
    final player = playingTrack()..pcmSource = () => pcm.stream;
    await tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: PlaybackScope(
            player: player,
            child: const SizedBox(width: 700, height: 300, child: BoardSound()),
          ),
        ),
      ),
    );
    expect(pcm.hasListener, isTrue);
    final binding = tester.binding;
    addTearDown(
      () => binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed),
    );
    // In front of nothing, but on screen: it goes on.
    binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    expect(pcm.hasListener, isTrue);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    expect(pcm.hasListener, isFalse);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    expect(pcm.hasListener, isTrue);
  });

  testWidgets('the spectrum reads the samples, and stops while hidden', (
    tester,
  ) async {
    final pcm = StreamController<PcmFrame>.broadcast();
    final player = playingTrack()..pcmSource = () => pcm.stream;
    player.emit(
      (s) => s.copyWith(
        settings: s.settings.copyWith(
          spectrum: const SpectrumSettings(minDb: -90, maxDb: 0),
        ),
      ),
    );
    final view = ValueNotifier(const SpectrumView());
    var shown = true;
    late StateSetter set;
    await tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: StatefulBuilder(
            builder: (context, setState) {
              set = setState;
              return TickerMode(
                enabled: shown,
                child: PlaybackScope(
                  player: player,
                  spectrumView: view,
                  child: const SizedBox(
                    width: 700,
                    height: 300,
                    child: BoardSound(),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
    Future<void> play(double right) async {
      for (var i = 0; i < 60; i++) {
        pcm.add(frame(i, right: right));
        await tester.pump(const Duration(milliseconds: 33));
      }
    }

    String reading() =>
        tester.widget<MeterReadout>(find.byType(MeterReadout)).text;

    // In antiphase, where a mono mix has nothing left.
    await play(-1);
    expect(reading(), '1.00 kHz · −6.0 dB · hold −6.0');

    view.value = const SpectrumView(channels: SpectrumChannels.side);
    await tester.pump();
    await play(-1);
    expect(reading(), '1.00 kHz · −6.0 dB · hold −6.0');
    expect(find.textContaining('Side', findRichText: true), findsOneWidget);

    expect(pcm.hasListener, isTrue);
    set(() => shown = false);
    await tester.pump();
    expect(pcm.hasListener, isFalse);
    set(() => shown = true);
    await tester.pump();
    expect(pcm.hasListener, isTrue);
    unawaited(pcm.close());
  });

  // A large text, and a card with little room: the heading gives way.
  for (final width in [250.0, 318.0, 470.0, 600.0]) {
    testWidgets('the spectrum heading fits $width with large text', (
      tester,
    ) async {
      final pcm = StreamController<PcmFrame>.broadcast();
      final player = playingTrack()..pcmSource = () => pcm.stream;
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(1.5)),
            child: Material(
              child: Align(
                child: PlaybackScope(
                  player: player,
                  child: SizedBox(
                    width: width,
                    height: 200,
                    child: const BoardSound(),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      for (var i = 0; i < 5; i++) {
        pcm.add(frame(i));
        await tester.pump(const Duration(milliseconds: 33));
      }
      expect(find.byType(MeterReadout), findsOneWidget);
      expect(tester.takeException(), isNull);
      unawaited(pcm.close());
    });
  }

  testWidgets('the level meters stop asking for frames after the sound', (
    tester,
  ) async {
    final pcm = StreamController<PcmFrame>.broadcast();
    final player = playingTrack()..pcmSource = () => pcm.stream;
    await tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: PlaybackScope(
            player: player,
            child: const Row(
              children: [
                SizedBox(width: 90, height: 300, child: BoardPpm()),
                SizedBox(width: 10, height: 28, child: MiniPpm()),
              ],
            ),
          ),
        ),
      ),
    );
    pcm.add(frame(0));
    await tester.pump();
    // The sound stops: the bars come down on their own.
    await tester.pump(const Duration(milliseconds: 130));
    await tester.pump(const Duration(milliseconds: 16));
    expect(SchedulerBinding.instance.transientCallbackCount, greaterThan(0));
    for (var i = 0; i < 80; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(SchedulerBinding.instance.transientCallbackCount, 0);
    unawaited(pcm.close());
  });

  test('the tap is read before its samples pass, up to 384 kHz', () {
    for (final rate in [44100, 96000, 176400, 192000, 352800, 384000]) {
      final held = 4096 / rate;
      expect(tapInterval(rate).inMicroseconds / 1e6, lessThan(held));
      expect(tapInterval(rate).inMilliseconds, greaterThanOrEqualTo(8));
    }
  });

  test('two readings share samples up to 96 kHz, whatever block it takes', () {
    // The output takes its sound in blocks of 21.3 ms: the tap can be that
    // much further on than the time between two readings.
    for (final rate in [44100, 48000, 88200, 96000]) {
      final apart = tapInterval(rate).inMicroseconds / 1e6 + 1024 / 48000;
      expect(apart, lessThan(4096 / rate), reason: '$rate Hz');
    }
  });
}
