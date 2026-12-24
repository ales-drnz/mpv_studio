import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/features/effects/chain_library.dart';
import 'package:mpv_studio/features/effects/chain_name.dart';
import 'package:mpv_studio/features/effects/rack_controller.dart';

import '../support/fake_engine.dart';

const _bass = BassEffect(gain: 4);
const _comp = AcompressorEffect(ratio: 4);
const _treble = TrebleEffect(gain: 2);

/// Which name the chain has after each thing that can happen to it.
void main() {
  late RackController rack;
  late MemoryChainLibrary library;
  late ChainName name;

  void start(List<AudioEffect> stages) {
    rack = RackController(FakeEngine(stages));
    addTearDown(rack.dispose);
    library = MemoryChainLibrary(
      initial: {
        'Night': [_bass],
        'Loud': [_comp],
      },
    );
    name = ChainName(rack, library);
    rack.addListener(name.follow);
    library.addListener(name.followLibrary);
  }

  test('a chain saved has its name; another is untitled and modified', () {
    start([_bass]);
    expect((name.value, name.modified), ('Night', false));
    start([_treble]);
    expect((name.value, name.modified), (null, true));
    start([]);
    expect((name.value, name.modified), (null, false));
  });

  test('an edit keeps the name, modified until it is back', () {
    start([_bass]);
    final id = rack.chain.stages.single.id;
    rack.edit(id, _bass.copyWith(gain: 9));
    expect((name.value, name.modified), ('Night', true));
    rack.edit(id, _bass);
    expect((name.value, name.modified), ('Night', false));
    rack.add(_comp);
    expect((name.value, name.modified), ('Night', true));
  });

  test('a chain replaced takes its saved name, else none', () {
    start([_bass]);
    rack.replaceAll([_comp]);
    expect(name.value, 'Loud');
    rack.replaceAll([_treble]);
    expect(name.value, isNull);
  });

  test('a chain replaced by itself with other values keeps the name', () {
    start([_bass]);
    rack.replaceAll([_bass.copyWith(gain: 9)]);
    expect((name.value, name.modified), ('Night', true));
  });

  test('a chain that comes back brings the name it had', () {
    start([_bass]);
    rack.add(_treble);
    final edited = rack.chain.effects;
    name.load('Loud');
    expect(name.value, 'Loud');
    rack.replaceAll(edited);
    expect(name.value, 'Night');
  });

  test('a name deleted meanwhile does not come back', () {
    start([_bass]);
    rack.add(_treble);
    final edited = rack.chain.effects;
    name.load('Loud');
    library.delete('Night');
    rack.replaceAll(edited);
    expect(name.value, isNull);
  });

  test('stages into an empty rack take the name of the chain they make', () {
    start([]);
    rack.add(_bass);
    expect(name.value, 'Night');
    rack.remove(rack.chain.stages.single.id);
    rack.add(_treble);
    expect(name.value, 'Night', reason: 'no saved chain to be: as it was');
  });

  test('the steps go round, from the first when untitled', () {
    start([_treble]);
    name.step(1);
    expect(name.value, 'Night');
    name.step(-1);
    expect(name.value, 'Loud');
    expect(rack.chain.effects, [_comp]);
    name.step(1);
    expect(name.value, 'Night');
  });

  test('saving takes the name, trimmed; a blank one is none', () {
    start([_treble]);
    expect(name.saveAs('  '), isNull);
    expect(name.value, isNull);
    expect(name.saveAs(' Air '), 'Air');
    expect((name.value, name.modified), ('Air', false));
    expect(library.chains['Air'], [_treble]);
  });

  test('a rename keeps what was saved, and the edits unsaved', () {
    start([_bass]);
    rack.add(_treble);
    expect(name.rename('Night'), isNull);
    expect(name.rename(' '), isNull);
    expect(name.rename('Dusk'), (from: 'Night', to: 'Dusk'));
    expect((name.value, name.modified), ('Dusk', true));
    expect(library.chains['Dusk'], [_bass]);
    expect(library.chains.containsKey('Night'), isFalse);
  });

  test('a rename follows the chains seen before', () {
    start([_bass]);
    rack.add(_treble);
    final edited = rack.chain.effects;
    rack.add(_treble);
    name.rename('Dusk');
    name.load('Loud');
    rack.replaceAll(edited);
    expect(name.value, 'Dusk');
  });

  test('the name goes with its chain, unless another holds the same', () {
    start([_bass]);
    library.save('Twin', [_bass]);
    library.delete('Night');
    expect(name.value, 'Twin');
    library.delete('Twin');
    expect(name.value, isNull);
  });

  test('another rack is named afresh', () {
    start([_bass]);
    final other = RackController(FakeEngine([_comp]));
    addTearDown(other.dispose);
    name.rack = other;
    expect(name.value, 'Loud');
  });
}
