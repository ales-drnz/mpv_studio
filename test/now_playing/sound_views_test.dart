import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/audio/loudness_history.dart';
import 'package:mpv_studio/audio/output_view.dart';
import 'package:mpv_studio/audio/spectrum.dart';
import 'package:mpv_studio/features/now_playing/phone/phone_meters.dart';
import 'package:mpv_studio/features/now_playing/playback_scope.dart';
import 'package:mpv_studio/features/now_playing/widgets/board_meters.dart';
import 'package:mpv_studio/features/now_playing/widgets/loudness_history_view.dart';
import 'package:mpv_studio/features/now_playing/widgets/meter_card.dart';
import 'package:mpv_studio/features/now_playing/widgets/sound_tabs.dart';
import 'package:mpv_studio/features/now_playing/widgets/spectrum_levels.dart';
import 'package:mpv_studio/features/now_playing/widgets/stereo_view.dart';
import 'package:mpv_studio/ui/app_theme.dart';
import 'package:mpv_studio/ui/layout/layout.dart';
import 'package:mpv_studio/ui/palette.dart';

import '../support/layout_harness.dart';
import 'playback_fake.dart';

const _rate = 48000, _size = 4096, _hop = 1600;

typedef _Sound = (double, double) Function(int sample);

/// A tone at 1 kHz, a twentieth of full scale under −6 dBFS, on both sides.
(double, double) _tone(int i) {
  final v = 0.5 * math.sin(2 * math.pi * 1000 * i / _rate);
  return (v, v);
}

/// Something like music: a chord that moves, panned apart, with a beat.
final _Sound _music = () {
  final noise = math.Random(3);
  final hiss = [
    for (var i = 0; i < _rate; i++) (noise.nextDouble() - 0.5, 0.0),
  ];
  const chords = [
    [110.0, 220.0, 277.2, 329.6],
    [98.0, 196.0, 246.9, 293.7],
    [82.4, 164.8, 207.7, 246.9],
    [73.4, 146.8, 185.0, 220.0],
  ];
  // Made once for all the tests: twenty-six seconds.
  (double, double) at(int i) {
    final t = i / _rate;
    final chord = chords[t ~/ 2 % 4];
    var l = 0.0, r = 0.0;
    for (final (k, f) in chord.indexed) {
      for (var h = 1; h < 14; h++) {
        final v =
            0.09 / h * math.sin(2 * math.pi * f * h * t + k) * math.exp(-t % 1);
        final pan = 0.5 + 0.42 * math.sin(k * 2.1 + h);
        l += v * (1 - pan);
        r += v * pan;
      }
    }
    final beat = math.exp(-14 * (t % 0.5));
    final n = hiss[i % _rate].$1 * 0.35 * beat;
    final m = hiss[(i + 777) % _rate].$1 * 0.35 * beat;
    return (l + n, r + 0.6 * n + 0.4 * m);
  }

  final made = [for (var i = 0; i < 26 * _rate; i++) at(i)];
  return (int i) => made[i % made.length];
}();

class _Bench {
  _Bench(this.player, this.view);

  final PlaybackFake player;
  final ValueNotifier<OutputView> view;
  final pcm = StreamController<PcmFrame>.broadcast();
  final loudness = StreamController<Loudness>.broadcast(sync: true);
  int at = 0;

  Future<void> play(WidgetTester tester, double seconds, _Sound sound) async {
    final frames = (seconds * _rate / _hop).round();
    for (var k = 0; k < frames; k++) {
      final s = Float32List(_size * 2);
      for (var i = 0; i < _size; i++) {
        final (l, r) = sound(math.max(0, at - _size + i));
        s[2 * i] = l;
        s[2 * i + 1] = r;
      }
      pcm.add(
        PcmFrame(
          samples: s,
          timestamp: Duration(microseconds: at * 1000000 ~/ _rate),
          sampleRate: _rate,
          channels: 2,
        ),
      );
      at += _hop;
      await tester.pump();
    }
  }

  void meter(double from, double to, double level) {
    for (var t = from; t <= to; t += 0.1) {
      player.emit(
        (s) => s.copyWith(position: Duration(microseconds: (t * 1e6).round())),
      );
      final fade = 1 - math.exp(-(t - from) / 3);
      loudness.add(
        Loudness(
          momentary: level + 2.2 * math.sin(t * 5) * math.sin(t * 1.3),
          shortTerm: level - 3 * (1 - fade) + 0.8 * math.sin(t),
          integrated: level - 2 - 3 * (1 - fade),
        ),
      );
    }
  }
}

Future<_Bench> _pump(
  WidgetTester tester, {
  OutputView view = const OutputView(),
  Palette palette = Palette.dark,
  bool phone = false,
  Size? size,
  double textScale = 1,
}) async {
  final player = playingTrack();
  final b = _Bench(player, ValueNotifier(view));
  player
    ..pcmSource = (() => b.pcm.stream)
    ..loudnessSource = (() => b.loudness.stream);
  player.emit(
    (s) => s.copyWith(
      settings: s.settings.copyWith(
        spectrum: s.settings.spectrum.copyWith(
          minDb: kSpectrumFloorDb,
          maxDb: kSpectrumCeilingDb,
        ),
      ),
    ),
  );
  addTearDown(() {
    unawaited(b.pcm.close());
    unawaited(b.loudness.close());
  });
  final box = size ?? (phone ? const Size(380, 560) : const Size(1168, 238));
  setStudioView(tester, box);
  usePalette(palette);
  await tester.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.of(
        palette,
        input: phone ? InputMode.touch : InputMode.pointer,
      ),
      home: MediaQuery(
        data: MediaQueryData(
          size: box,
          textScaler: TextScaler.linear(textScale),
        ),
        child: LayoutScope(
          inputMode: phone ? InputMode.touch : InputMode.pointer,
          child: Material(
            color: palette.bg,
            child: PlaybackScope(
              player: player,
              outputView: b.view,
              spectrumView: ValueNotifier(const SpectrumView()),
              child: phone
                  ? const SingleChildScrollView(child: PhoneMeters())
                  : const MeterCard(),
            ),
          ),
        ),
      ),
    ),
  );
  return b;
}

String? _reading(WidgetTester tester) => tester
    .widgetList<MeterReadout>(find.byType(MeterReadout))
    .firstOrNull
    ?.text;

void main() {
  test('the short-term line stays whole along an even sound', () async {
    // The readings within half a dB, as a steady track reads.
    final history = LoudnessHistory();
    for (var i = 0; i < 400; i++) {
      history.add(
        const Loudness(momentary: -20, shortTerm: -20.4, integrated: -20),
        Duration(milliseconds: i * 100),
      );
    }
    final recorder = ui.PictureRecorder();
    LoudnessHistoryPainter(
      history,
      target: () => -14,
      phone: false,
      palette: Palette.dark,
      scaler: TextScaler.noScaling,
    ).paint(Canvas(recorder), const Size(600, 150));
    final image = await recorder.endRecording().toImage(600, 150);
    final data = (await image.toByteData())!;
    var whole = 0;
    for (var x = 500; x < 590; x++) {
      var most = 0;
      for (var y = 0; y < 150; y++) {
        most = math.max(most, data.getUint8((y * 600 + x) * 4));
      }
      if (most > 215) whole++;
    }
    expect(whole, 90);
  });

  setUpAll(loadStudioFonts);

  final source = SpectrumLevels.debugSource;
  setUp(() => SpectrumLevels.debugSource = null);
  tearDown(() => SpectrumLevels.debugSource = source);

  group('looks', () {
    for (final palette in [Palette.dark, Palette.light]) {
      for (final phone in [false, true]) {
        for (final shown in SoundView.values) {
          final name =
              'sound_${shown.name}_${phone ? 'phone' : 'desktop'}_'
              '${palette.isDark ? 'dark' : 'light'}';
          testWidgets(name, (tester) async {
            final b = await _pump(
              tester,
              view: OutputView(shown: shown),
              palette: palette,
              phone: phone,
            );
            if (shown == SoundView.loudness) {
              b.meter(20, 50, -14);
              b.meter(66, 110, -11);
              b.meter(24, 60, -17);
            } else {
              await b.play(
                tester,
                shown == SoundView.spectrogram ? 25 : 4,
                _music,
              );
              // The columns become images off the test's clock.
              for (var i = 0; i < 30; i++) {
                await tester.runAsync(
                  () => Future<void>.delayed(const Duration(milliseconds: 4)),
                );
                await tester.pump();
              }
            }
            await tester.pump();
            await tester.pump(const Duration(seconds: 1));
            expect(tester.takeException(), isNull);
            await expectLater(
              find.byType(MaterialApp),
              matchesGoldenFile('goldens/$name.png'),
            );
            await tester.pump(const Duration(seconds: 10));
          }, skip: skipGoldens);
        }
      }
    }
  });

  testWidgets('a tab changes the view, and Right goes to the next', (
    tester,
  ) async {
    final b = await _pump(tester);
    await tester.tap(find.text('Stereo'));
    await tester.pump();
    expect(b.view.value.shown, SoundView.stereo);
    expect(find.byType(StereoView), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(b.view.value.shown, isNot(SoundView.stereo));
  });

  testWidgets('the tabs say which is picked', (tester) async {
    final semantics = tester.ensureSemantics();
    await _pump(tester);
    expect(
      tester.getSemantics(find.bySemanticsLabel('Spectrum')),
      isSemantics(isButton: true, isSelected: true, hasTapAction: true),
    );
    expect(
      tester.getSemantics(find.bySemanticsLabel('Stereo')),
      isSemantics(isButton: true, isSelected: false, hasTapAction: true),
    );
    semantics.dispose();
  });

  testWidgets('the reading is the true level at any tilt', (tester) async {
    final b = await _pump(
      tester,
      view: const OutputView(tilt: SpectrumTilt.fourHalf, hold: false),
    );
    double sine(int i) => 0.5 * math.sin(2 * math.pi * 8000 * i / _rate);
    await b.play(tester, 2, (i) => (sine(i), sine(i)));
    expect(_reading(tester), '8.00 kHz · −6.0 dB');
    b.view.value = b.view.value.copyWith(tilt: SpectrumTilt.none);
    await tester.pump();
    // With no new sound it is drawn again, and reads the same.
    expect(_reading(tester), '8.00 kHz · −6.0 dB');
  });

  testWidgets('held peaks outlast the sound, until they are let go', (
    tester,
  ) async {
    final b = await _pump(tester);
    await b.play(tester, 1.5, _tone);
    await b.play(tester, 2, (i) {
      final (l, r) = _tone(i);
      return (l / 10, r / 10);
    });
    final [hz, db, held] = _reading(tester)!.split(' · ');
    expect(hz, '1.00 kHz');
    expect(
      double.parse(db.replaceAll(' dB', '').replaceAll('−', '-')),
      lessThan(-20),
    );
    expect(held, 'hold −6.0');
    b.view.value = b.view.value.copyWith(hold: false);
    await tester.pump();
    expect(_reading(tester), isNot(contains('hold')));
    b.view.value = b.view.value.copyWith(hold: true);
    await b.play(tester, 0.2, _tone);
    expect(_reading(tester), contains('hold'));
  });

  testWidgets('the correlation: +1, −1, and a dash in silence', (tester) async {
    final b = await _pump(
      tester,
      view: const OutputView(shown: SoundView.stereo),
    );
    expect(find.text('—'), findsWidgets);
    await b.play(tester, 1, _tone);
    expect(find.text('+1.00'), findsOneWidget);
    await b.play(tester, 1, (i) => (_tone(i).$1, -_tone(i).$2));
    expect(find.text('−1.00'), findsOneWidget);
    await b.play(tester, 1, (_) => (0, 0));
    expect(find.text('+1.00'), findsNothing);
    expect(find.text('−1.00'), findsNothing);
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('only what shows is analyzed', (tester) async {
    final b = await _pump(
      tester,
      view: const OutputView(shown: SoundView.loudness),
      size: const Size(700, 238),
    );
    // The level meter of the card listens too.
    final others = b.pcm.hasListener;
    expect(others, isTrue);
    b.view.value = const OutputView(shown: SoundView.spectrogram);
    await tester.pump();
    await b.play(tester, 1, _tone);
    b.view.value = const OutputView();
    await tester.pump();
    // The spectrum and the spectrogram are one analysis: it went on.
    expect(_reading(tester), startsWith('1.00 kHz'));
  });

  testWidgets('a change of the chain breaks the loudness; a live one not', (
    tester,
  ) async {
    final b = await _pump(
      tester,
      view: const OutputView(shown: SoundView.loudness),
    );
    LoudnessHistory history() => tester
        .widget<LoudnessHistoryView>(find.byType(LoudnessHistoryView))
        .history;
    Future<void> chain(List<AudioEffect> effects) async {
      b.player.emit(
        (s) => s.copyWith(settings: s.settings.copyWith(audioEffects: effects)),
      );
      await tester.pump();
    }

    const meter = Ebur128Effect(metadata: true);
    await chain(const [EqualizerEffect(gain: 1), meter]);
    b.meter(10, 20, -14);
    expect(history().runs, hasLength(1));
    await chain(const [EqualizerEffect(gain: 2), meter]);
    b.meter(20.1, 30, -14);
    expect(history().runs, hasLength(1));
    await chain(const [CrossfeedEffect(), EqualizerEffect(gain: 2), meter]);
    b.meter(30.1, 40, -14);
    expect(history().runs, hasLength(2));
    expect(history().runs.last.why, LoudnessBreak.chain);
    await tester.pump();
  });

  // A large text, a narrow card, a low one.
  for (final (size, scale) in [
    (const Size(1168, 238), 2.0),
    (const Size(700, 238), 1.0),
    (const Size(620, 150), 1.0),
    (const Size(560, 300), 1.6),
  ]) {
    testWidgets('every view fits ${size.width} by ${size.height} at $scale', (
      tester,
    ) async {
      final b = await _pump(tester, size: size, textScale: scale);
      await b.play(tester, 0.5, _music);
      for (final v in SoundView.values) {
        b.view.value = b.view.value.copyWith(shown: v);
        await tester.pump();
        await b.play(tester, 0.3, _music);
        expect(tester.takeException(), isNull, reason: v.label);
        expect(find.byType(SoundTabs), findsOneWidget);
      }
      await tester.pump(const Duration(seconds: 10));
    });
  }

  for (final (width, scale) in [(320.0, 1.0), (380.0, 2.0)]) {
    testWidgets('every view fits a phone $width wide at $scale', (
      tester,
    ) async {
      final b = await _pump(
        tester,
        phone: true,
        size: Size(width, 700),
        textScale: scale,
      );
      for (final v in SoundView.values) {
        b.view.value = b.view.value.copyWith(shown: v);
        await tester.pump();
        await b.play(tester, 0.3, _music);
        expect(tester.takeException(), isNull, reason: v.label);
      }
      await tester.pump(const Duration(seconds: 10));
    });
  }
}
