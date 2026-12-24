import 'dart:async';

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
