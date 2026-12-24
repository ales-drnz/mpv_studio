import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/features/effects/rack_catalog.dart';
import 'package:mpv_studio/features/effects/rack_chain.dart';
import 'package:mpv_studio/features/effects/rack_controller.dart';
import 'package:mpv_studio/features/effects/rack_edits.dart';

import '../support/fake_engine.dart';

const _bass = BassEffect(gain: 4);
const _comp = AcompressorEffect(ratio: 4);
const _treble = TrebleEffect(gain: 2);

/// What each change says of itself, and when its Undo still acts.
void main() {
  late RackController rack;

  void start(List<AudioEffect> stages) {
    rack = RackController(FakeEngine(stages));
    addTearDown(rack.dispose);
  }

  int id(int at) => rack.chain.stages[at].id;

  test('a move says the place, the meters not counted', () {
    start([kMeterStage, _bass, _comp]);
    final edit = moveStage(rack, 1, 2);
    expect(edit.message, 'Moved Bass to 02');
    edit.undo();
    expect(rack.chain.effects, [kMeterStage, _bass, _comp]);
    expect(moveStage(rack, 0, 2).message, 'Moved the meter tap');
  });

  test("a move's undo leaves a later change alone", () {
    start([_bass, _comp]);
    final edit = moveStage(rack, 0, 1);
    rack.add(_treble);
    edit.undo();
    expect(rack.chain.effects, [_comp, _bass, _treble]);
  });

  test('a reset keeps the stage off, and comes back unless edited', () {
    start([_bass.copyWith(enabled: false)]);
    final edit = resetStage(rack, id(0))!;
    expect(edit.message, 'Bass reset');
    expect(rack.chain.effects.single.enabled, isFalse);
    expect((rack.chain.effects.single as BassEffect).gain, isNot(4));
    edit.undo();
    expect(rack.chain.effects.single, _bass.copyWith(enabled: false));

    final again = resetStage(rack, id(0))!;
    rack.edit(id(0), _bass.copyWith(gain: 7));
    again.undo();
    expect((rack.chain.effects.single as BassEffect).gain, 7);
  });

  test('a raw stage has nothing to reset', () {
    start([const RawAudioEffect('anull')]);
    expect(resetStage(rack, id(0)), isNull);
  });

  test("a paste's undo acts while the paste still plays", () {
    start([_bass]);
    var edit = pasteChain(rack, [_comp, _treble]);
    expect(edit.message, 'Pasted a chain of 2');
    edit.undo();
    expect(rack.chain.effects, [_bass]);
    edit = pasteChain(rack, [_comp]);
    rack.add(_treble);
    edit.undo();
    expect(rack.chain.effects, [_comp, _treble]);
  });

  test('a stage removed comes back open, whatever changed since', () {
    start([_bass, _comp]);
    rack.open(id(0), only: true);
    final gone = removeStage(rack, id(0))!;
    expect((gone.index, gone.title), (0, 'Bass'));
    rack.add(_treble);
    gone.undo();
    expect(rack.chain.effects, [_bass, _comp, _treble]);
    expect(rack.isExpanded(id(0)), isTrue);
    expect(removeStage(rack, -1), isNull);
  });

  test('a stage already back does not come twice', () {
    start([_bass, _comp]);
    final gone = removeStage(rack, id(0))!;
    rack.replaceAll([_bass, _comp]);
    gone.undo();
    expect(rack.chain.effects, [_bass, _comp]);
  });

  test('the meter says after which stage it measures', () {
    expect(meterPlace(RackChain.of([_bass])), '');
    expect(meterPlace(RackChain.of([kMeterStage, _bass])), 'at input');
    expect(meterPlace(RackChain.of([_bass, _comp, kMeterStage])), 'after 02');
  });

  test('the slots of a chain: its end, and what comes before', () {
    final chain = RackChain.of([_bass, kMeterStage, _comp, kMeterStage]);
    expect(chain.end, 3);
    expect(RackChain.of([_bass]).end, 1);
    expect(RackChain.of([]).end, 0);
    expect([for (final s in chain.shown) s.effect], [_bass, _comp]);
    expect(chain.shownBefore(3), 2);
    expect(chain.stageBefore(2)!.effect, _bass);
    expect(chain.stageBefore(0), isNull);
  });
}
