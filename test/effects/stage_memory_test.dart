import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/features/effects/rack_chain.dart';
import 'package:mpv_studio/features/effects/stage_memory.dart';

const _bass = BassEffect(gain: 4);
const _loud = BassEffect(gain: 9);
const _comp = AcompressorEffect(ratio: 4);

/// A and B, the preset, and how both follow a stage under a new id.
void main() {
  test('B starts as A is; each keeps its own setting', () {
    final memory = StageMemory(RackChain.of([_bass]));
    expect(memory.slotOf(1), 0);
    expect(memory.turnTo(1, 0, _bass), isNull);
    expect(memory.turnTo(1, 1, _bass), _bass);
    expect(memory.slotOf(1), 1);
    expect(memory.turnTo(1, 0, _loud), _bass);
    expect(memory.turnTo(1, 1, _bass), _loud);
  });

  test('a chain replaced whole keeps what its stages had', () {
    final before = RackChain.of([_bass, _comp, _bass]);
    final memory = StageMemory(before);
    final [first, comp, last] = [for (final s in before.stages) s.id];
    memory
      ..tookPreset(first, 'Deep')
      ..tookPreset(last, 'Warm lift')
      ..turnTo(comp, 1, _comp);
    final after = RackChain.of([_loud, _comp, _bass]);
    final [first2, comp2, last2] = [for (final s in after.stages) s.id];
    expect(memory.follow(after), {first: first2, comp: comp2, last: last2});
    expect(memory.presetOf(first2), 'Deep');
    expect(memory.presetOf(last2), 'Warm lift');
    expect(memory.slotOf(comp2), 1);
    expect(memory.presetOf(first), isNull);
  });

  test('a stage added or removed moves nothing', () {
    final before = RackChain.of([_bass, _comp]);
    final memory = StageMemory(before);
    final id = before.stages.first.id;
    memory.tookPreset(id, 'Deep');
    final (added, _) = before.insert(_bass, index: 0);
    expect(memory.follow(added), isEmpty);
    expect(memory.follow(added.remove(before.stages.last.id)), isEmpty);
    expect(memory.presetOf(id), 'Deep');
  });

  test('a stage swapped for another filter leaves nothing to it', () {
    final before = RackChain.of([_bass]);
    final memory = StageMemory(before);
    memory.tookPreset(before.stages.single.id, 'Deep');
    final after = RackChain.of([_comp]);
    expect(memory.follow(after), isEmpty);
    expect(memory.presetOf(after.stages.single.id), isNull);
  });
}
