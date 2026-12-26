import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/features/effects/board/board_levels.dart';
import 'package:mpv_studio/features/effects/rack_controller.dart';
import 'package:mpv_studio/features/effects/rack_environment.dart';

import '../support/fake_engine.dart';
import 'rack_harness.dart';

const _bass = BassEffect(gain: 4);
const _comp = AcompressorEffect(ratio: 4);

/// Which taps the board opens for the rack as it stands.
void main() {
  late RackController rack;
  late RecordingTaps taps;
  late StreamController<Loudness> loudness;
  late RackEnvironment env;
  late BoardLevels levels;

  void start(List<AudioEffect> stages) {
    rack = RackController(FakeEngine(stages));
    addTearDown(rack.dispose);
    taps = RecordingTaps();
    loudness = StreamController.broadcast(sync: true);
    addTearDown(loudness.close);
    env = RackEnvironment(
      taps: taps.call,
      pcm: const Stream.empty(),
      spectrum: const SpectrumSettings(),
      loudness: loudness.stream,
      child: const SizedBox(),
    );
    levels = BoardLevels(rack);
    addTearDown(levels.dispose);
  }

  int id(int at) => rack.chain.stages[at].id;

  test('both sides of the stage picked and of a compressor, one of others', () {
    start([_bass, _comp, _bass]);
    levels.sync(env, id(0));
    expect(levels.of(id(0))!.sides, {TapSide.pre, TapSide.post});
    expect(levels.of(id(0))!.spectrum, isNotNull);
    expect(levels.of(id(1))!.sides, {TapSide.pre, TapSide.post});
    expect(levels.of(id(1))!.spectrum, isNull);
    expect(levels.of(id(2))!.sides, {TapSide.post});
    expect(levels.of(id(2))!.instance, 1);
  });

  test('an edit opens no tap again; its detector takes the new values', () {
    start([_bass, _comp]);
    levels.sync(env, id(1));
    final opened = taps.opened.length;
    final before = levels.of(id(1));
    final next = _comp.copyWith(ratio: 8);
    rack.edit(id(1), next);
    levels.sync(env, id(1));
    expect(taps.opened, hasLength(opened));
    expect(levels.of(id(1)), same(before));
    expect(before!.effect, next);
  });

  test('an off stage has no levels, and bypassed none has', () {
    start([_bass, _comp.copyWith(enabled: false)]);
    levels.sync(env, id(0));
    expect(levels.stages.keys, [id(0)]);
    rack.setBypass(true);
    levels.sync(env, id(0));
    expect(levels.stages, isEmpty);
    expect(levels.input, same(levels.output));
  });

  test('IN and OUT are both read before the volume', () {
    final off = _comp.copyWith(enabled: false);
    start([_bass, _bass, off]);
    levels.sync(env, null);
    expect(taps.opened, contains((AudioFilter.bass, 0, TapSide.pre)));
    expect(taps.opened, contains((AudioFilter.bass, 1, TapSide.post)));
    expect(levels.place, 'before the volume');
    expect(levels.output, isNot(same(levels.input)));
    // The meter stays on in the bypass: both ends are read at it.
    rack.setMeter(true);
    rack.setBypass(true);
    levels.sync(env, null);
    expect(taps.opened.last, (AudioFilter.ebur128, 0, TapSide.post));
    expect(levels.place, 'before the volume');
    // With nothing to tap both are the output of the player.
    rack.setMeter(false);
    levels.sync(env, null);
    expect(levels.place, 'after the volume');
  });

  test('a last stage without a tap leaves OUT after the volume', () {
    start([_bass, const RawAudioEffect('lavfi-aecho=0.8:0.9:500:0.3')]);
    levels.sync(env, null);
    expect(levels.place, 'OUT after the volume');
  });

  test('Reset lets go of the held peaks', () {
    start([_bass]);
    final frames = StreamController<PcmFrame>.broadcast(sync: true);
    addTearDown(frames.close);
    env = RackEnvironment(
      taps: (_, _, _) => frames.stream,
      pcm: const Stream.empty(),
      spectrum: const SpectrumSettings(),
      loudness: loudness.stream,
      child: const SizedBox(),
    );
    levels.sync(env, null);
    void play(double level, int ms) => frames.add(
      PcmFrame(
        samples: Float32List.fromList([level, level]),
        channels: 2,
        sampleRate: 48000,
        timestamp: Duration(milliseconds: ms),
      ),
    );
    play(1, 0);
    for (var t = 100; t < 5000; t += 100) {
      play(0.01, t);
    }
    expect(levels.output!.hold, 0);
    levels.resetHolds();
    expect(levels.output!.hold, closeTo(-40, 0.1));
    expect(levels.input!.hold, closeTo(-40, 0.1));
  });

  test('the reading shows while the meter is on', () {
    start([_bass]);
    rack.addListener(levels.followMeter);
    levels.sync(env, id(0));
    var told = 0;
    levels.reading.addListener(() => told++);
    loudness.add(const Loudness(shortTerm: -14));
    expect(levels.shortTerm.value, isNull);
    told = 0;
    rack.setMeter(true);
    expect(told, 1);
    expect(levels.shortTerm.value, -14);
    levels.sync(null, null);
    expect(loudness.hasListener, isFalse);
    expect(levels.output, isNull);
  });
}
