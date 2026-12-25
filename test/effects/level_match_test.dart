import 'dart:async';
import 'dart:math' as math;

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/features/effects/level_match.dart';
import 'package:mpv_studio/features/effects/rack_catalog.dart';
import 'package:mpv_studio/features/effects/rack_controller.dart';

import '../support/fake_engine.dart';
import '../support/tone_taps.dart';

const _bass = BassEffect(gain: 4);
const _comp = AcompressorEffect(ratio: 4);

/// The gain at the end of the chain the engine has, in dB; null for none.
double? _gain(FakeEngine e) => switch (e.current.lastOrNull) {
  final BiquadEffect b => 20 * math.log(b.b0) / math.ln10,
  _ => null,
};

void main() {
  late FakeEngine engine;
  late RackController rack;
  late ToneTaps taps;
  late LevelMatch match;
  late List<List<AudioEffect>> saved;
  late List<bool> holds;
  late StreamController<void> tracks;

  void run(
    void Function(FakeAsync async) body, {
    List<AudioEffect> chain = const [_bass, _comp, kMeterStage],
  }) => fakeAsync((async) {
    engine = FakeEngine(chain);
    saved = [];
    holds = [];
    rack = RackController(engine, onRecord: saved.add, onHold: holds.add);
    taps = ToneTaps();
    tracks = StreamController(sync: true);
    match = LevelMatch(rack, taps.call, tracks: tracks.stream);
    body(async);
    match.dispose();
    rack.dispose();
  });

  void hear(FakeAsync async, [double seconds = 4]) {
    taps.play(seconds);
    async.elapse(const Duration(seconds: 3));
  }

  test('off, it adds nothing and listens to nothing', () {
    run((async) {
      expect(match.on, isFalse);
      expect(engine.applied, isEmpty);
      expect(taps.open, isEmpty);
    });
  });

  test('a louder chain plays lower, its bypass as it is', () {
    run((async) {
      taps.gain = 2.1;
      match.set(true);
      async.flushMicrotasks();
      expect(match.lowering, isNull, reason: 'a dash until measured');
      expect(_gain(engine), 0, reason: 'nothing lowered yet');
      expect(taps.open.keys, {
        (AudioFilter.bass, 0, TapSide.pre),
        (AudioFilter.acompressor, 0, TapSide.post),
      });
      hear(async, 2);
      expect(match.lowering, isNull);
      hear(async);
      expect(match.lowering, closeTo(-2.1, 0.05));
      expect(_gain(engine), closeTo(-2.1, 0.05));
      expect(taps.open, isEmpty, reason: 'measured: the taps are free again');

      final writes = engine.applied.length;
      rack.setBypass(true);
      async.flushMicrotasks();
      expect(engine.applied.length, writes + 1, reason: 'one write');
      expect(match.lowering, 0);
      expect(_gain(engine), 0);
      rack.setBypass(false);
      async.flushMicrotasks();
      expect(_gain(engine), closeTo(-2.1, 0.05));
    });
  });

  test('a quieter chain plays as it is, its bypass lower', () {
    run((async) {
      taps.gain = -5;
      match.set(true);
      hear(async);
      expect(match.lowering, closeTo(0, 0.001));
      expect(_gain(engine), closeTo(0, 0.001));
      rack.setBypass(true);
      async.flushMicrotasks();
      expect(match.lowering, closeTo(-5, 0.05));
      expect(_gain(engine), closeTo(-5, 0.05));
    });
  });

  test('it glides to the gain in small steps', () {
    run((async) {
      taps.gain = 6;
      match.set(true);
      hear(async);
      final steps = [
        for (final chain in engine.applied)
          if (chain.last case final BiquadEffect b)
            20 * math.log(b.b0) / math.ln10,
      ];
      expect(steps.length, greaterThan(10));
      for (var i = 1; i < steps.length; i++) {
        expect((steps[i] - steps[i - 1]).abs(), lessThan(0.3));
      }
      expect(steps, everyElement(lessThanOrEqualTo(0)));
    });
  });

  test('what is saved is always the chain itself', () {
    run((async) {
      taps.gain = 3;
      match.set(true);
      hear(async);
      rack.setBypass(true);
      rack.edit(rack.chain.stages.first.id, const BassEffect(gain: 6));
      rack.setBypass(false);
      async.flushMicrotasks();
      expect(holds, [true]);
      for (final chain in saved) {
        expect(chain, hasLength(3));
        expect(chain.whereType<BiquadEffect>(), isEmpty);
      }
      expect(saved.last.first, const BassEffect(gain: 6));
      expect(rack.chain.length, 3);
      match.set(false);
      async.flushMicrotasks();
      expect(holds, [true, false]);
      expect(engine.current, rack.chain.effects);
    });
  });

  test('an edit keeps the gain until it is measured again', () {
    run((async) {
      taps.gain = 4;
      match.set(true);
      hear(async);
      rack.edit(rack.chain.stages.first.id, const BassEffect(gain: 8));
      async.flushMicrotasks();
      expect(match.lowering, isNull);
      expect(_gain(engine), closeTo(-4, 0.05));
      taps.gain = 7;
      hear(async);
      expect(match.lowering, closeTo(-7, 0.05));
      expect(_gain(engine), closeTo(-7, 0.05));
    });
  });

  test('A and B each at the level of the quietest', () {
    run((async) {
      final id = rack.chain.stages.first.id;
      const b = BassEffect(gain: 1);
      var waiting = b;
      match.alternates = () => [rack.chain.replace(id, waiting).effects];
      taps.gain = 5;
      match.set(true);
      hear(async);
      final a = rack.chain.effects;
      expect(match.loweringOf(a), closeTo(-5, 0.05));
      expect(match.loweringOf(rack.chain.replace(id, b).effects), isNull);
      waiting = _bass;
      rack.edit(id, b);
      taps.gain = -2;
      hear(async);
      // B is the quietest side now: A and the bypass come down to it.
      expect(match.loweringOf(rack.chain.effects), closeTo(0, 0.001));
      expect(match.loweringOf(a), closeTo(-7, 0.05));
      waiting = b;
      rack.edit(id, _bass);
      async.flushMicrotasks();
      expect(_gain(engine), closeTo(-7, 0.05), reason: 'known: at once');
      rack.setBypass(true);
      async.flushMicrotasks();
      expect(_gain(engine), closeTo(-2, 0.05));
    });
  });

  test('a new track is measured again, at the same gain meanwhile', () {
    run((async) {
      taps.gain = 3;
      match.set(true);
      hear(async);
      tracks.add(null);
      expect(match.lowering, isNull);
      expect(_gain(engine), closeTo(-3, 0.05));
      taps
        ..gain = 1
        ..at = 0;
      hear(async);
      expect(_gain(engine), closeTo(-1, 0.05));
    });
  });

  test('a chain with no tap at its end has no figure', () {
    run((async) {
      match.set(true);
      hear(async);
      expect(match.lowering, isNull);
      expect(match.unmeasurable, isTrue);
      expect(_gain(engine), 0);
    }, chain: const [_bass, RawAudioEffect('lavfi-aecho=0.8:0.9:500:0.3')]);
  });

  test('a change from elsewhere keeps the gain at the end', () {
    run((async) {
      taps.gain = 3;
      match.set(true);
      hear(async);
      engine.external(const [_bass]);
      async.flushMicrotasks();
      expect(rack.chain.effects, const [_bass]);
      expect(engine.current, hasLength(2));
      expect(_gain(engine), closeTo(-3, 0.05));
    });
  });

  test('a band is listened to after the chain, and never kept', () {
    run((async) {
      const zone = BandpassEffect(frequency: 3200, width: 1.1);
      rack.listenTo(zone);
      async.flushMicrotasks();
      expect(engine.current, const [_bass, _comp, kMeterStage, zone]);
      expect(rack.chain.effects, const [_bass, _comp, kMeterStage]);
      rack.setBypass(true);
      async.flushMicrotasks();
      expect(engine.current.last, zone);
      rack.setBypass(false);
      rack.listenTo(null);
      async.flushMicrotasks();
      expect(engine.current, const [_bass, _comp, kMeterStage]);
      expect(holds, [true, false]);
      expect(saved, everyElement(const [_bass, _comp, kMeterStage]));
    });
  });

  test('a refused chain goes back, and does not try for ever', () {
    run((async) {
      match.set(true);
      async.flushMicrotasks();
      engine.refuse = (_) => true;
      rack.add(const TrebleEffect(gain: 2));
      async.elapse(const Duration(seconds: 2));
      expect(rack.error, isNotNull);
      expect(rack.chain.effects, const [_bass, _comp, kMeterStage]);
      expect(engine.applied.length, lessThan(5));
    });
  });
}
