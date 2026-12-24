import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/features/effects/rack_controller.dart';
import 'package:mpv_studio/features/effects/rack_history.dart';

import '../support/fake_engine.dart';

const _bass = BassEffect(gain: 4);
const _comp = AcompressorEffect(ratio: 4);

/// What is one step of the rack's history, and what an undo keeps.
void main() {
  late RackController rack;
  late RackHistory history;

  void run(List<AudioEffect> stages, void Function(FakeAsync) body) =>
      fakeAsync((async) {
        rack = RackController(FakeEngine(stages));
        history = RackHistory(rack);
        body(async);
        history.dispose();
        rack.dispose();
        async.flushTimers();
      });

  void gain(double v) =>
      rack.edit(rack.chain.stages.first.id, _bass.copyWith(gain: v));

  int undoAll() {
    var n = 0;
    while (history.stack.undo() != null) {
      n++;
    }
    return n;
  }

  test('edits close together are one step, after a rest another', () {
    run([_bass], (async) {
      gain(5);
      async.elapse(const Duration(milliseconds: 500));
      gain(6);
      async.elapse(RackHistory.editRun);
      gain(7);
      expect(history.stack.latest!.label, 'Edit a stage');
      history.stack.undo();
      expect((rack.chain.effects.single as BassEffect).gain, 6);
      history.stack.undo();
      expect(rack.chain.effects, [_bass]);
      expect(history.stack.canUndo, isFalse);
    });
  });

  test('a hold is one step however long it rests', () {
    run([_bass], (async) {
      rack.grip();
      gain(5);
      async.elapse(const Duration(seconds: 5));
      gain(6);
      rack.flush();
      gain(7);
      expect(undoAll(), 2);
      expect(rack.chain.effects, [_bass]);
    });
  });

  test('a hold that comes back to where it was is none', () {
    run([_bass], (_) {
      rack.grip();
      gain(9);
      gain(4);
      rack.flush();
      expect(history.stack.canUndo, isFalse);
    });
  });

  test('a move of two stages alike is a step of its own', () {
    run([_bass, _comp, _bass], (_) {
      gain(5);
      rack.move(0, 1);
      expect(history.stack.latest!.label, 'Change the chain');
      expect(undoAll(), 2);
    });
  });

  test('an undo keeps the stage in hand, by its place', () {
    run([_bass, _comp], (_) {
      final id = rack.chain.stages[1].id;
      rack.open(id, only: true);
      rack.edit(id, _comp.copyWith(ratio: 8));
      history.stack.undo();
      expect(rack.focused, rack.chain.stages[1].id);
      expect(rack.isExpanded(rack.chain.stages[0].id), isFalse);
      history.stack.redo();
      expect((rack.chain.effects[1] as AcompressorEffect).ratio, 8);
      expect(history.stack.canUndo, isTrue);
    });
  });

  test('another rack starts with nothing to undo', () {
    run([_bass], (_) {
      gain(5);
      final other = RackController(FakeEngine([_comp]));
      history.rack = other;
      expect(history.stack.canUndo, isFalse);
      gain(6);
      expect(history.stack.canUndo, isFalse);
      other.setMeter(true);
      expect(history.stack.canUndo, isTrue);
      history.rack = rack;
      other.dispose();
    });
  });

  test('an undo that waits for a file leaves the redo', () async {
    // A chain with a response that is gone comes back a moment later.
    const gone = ConvolutionEffect(
      ImpulseResponse(
        path: '/gone/hall.wav',
        format: ImpulseResponseFormat.wav,
        sampleRate: 48000,
        channels: 2,
        frames: 48000,
      ),
    );
    final rack = RackController(FakeEngine([gone]));
    final history = RackHistory(rack);
    addTearDown(rack.dispose);
    addTearDown(history.dispose);

    rack.add(_bass);
    expect(rack.chain.effects, hasLength(2));
    history.stack.undo();
    await pumpEventQueue();
    expect(rack.chain.effects, hasLength(1));
    expect(history.stack.canRedo, isTrue);
    expect(history.stack.canUndo, isFalse);

    rack.add(_comp);
    expect(history.stack.canUndo, isTrue, reason: 'edits count again');
  });
}
