import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_studio/features/console/completion_engine.dart';
import 'package:mpv_studio/features/console/console_reference.dart';

import 'console_fixture.dart';

/// What the Reference follows as a line is typed.
void main() {
  test('the command under the caret, or the property it takes', () {
    expect(referenceSubject('seek 30', 6).command?.name, 'seek');
    expect(referenceSubject('set volume 70', 11).property, 'volume');
    expect(referenceSubject('no-osd set volume 70', 14).property, 'volume');
    // On the command's own word.
    expect(referenceSubject('set volume 70', 1).command?.name, 'set');
    expect(referenceSubject('get volume', -1).property, 'volume');
    expect(referenceSubject('', 0).command, isNull);
    expect(referenceSubject('nonsense', 3).command, isNull);
  });

  test('a suggestion picked comes first', () {
    const s = Suggestion(
      label: 'volume-max',
      insertText: 'volume-max',
      kind: SuggestionKind.property,
      detail: 'option',
    );
    final subject = referenceSubject('set vol', 7, s);
    expect((subject.property, subject.kind), ('volume-max', 'option'));
  });

  test('a property is described once until it expires', () async {
    final player = consolePlayer();
    player.rawProperties.addAll({
      'volume': '70.000000',
      'option-info/volume/type': 'Double',
      'option-info/volume/min': '0.000000',
      'option-info/volume/max': '1000.000000',
    });
    final reference = ConsoleReference(player);
    addTearDown(reference.dispose);
    var told = 0;
    reference.addListener(() => told++);
    final subject = referenceSubject('get volume', 10);
    reference
      ..follow(subject, () => commandNamed('get'))
      ..follow(subject, () => null);
    await pumpEventQueue();
    expect(told, 1);
    expect(reference.info!.facts.first, ('Type', 'Double'));
    expect(reference.info!.facts.last.$2, startsWith('70'));
    expect(reference.info!.setting, isNotNull);

    player.rawProperties['volume'] = '80.000000';
    reference
      ..expire()
      ..follow(subject, () => null);
    await pumpEventQueue();
    expect(reference.info!.facts.last.$2, startsWith('80'));
  });
}
