import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/features/effects/chain_library.dart';

import '../support/fake_engine.dart';
import '../support/finders.dart';
import 'rack_harness.dart';

const _bass = BassEffect(gain: 4);
const _comp = AcompressorEffect(ratio: 4);

Future<void> _openChains(WidgetTester tester) async {
  await tester.tap(find.bySemanticsLabel(RegExp('^Chain: ')));
  await tester.pumpAndSettle();
}

void main() {
  test('a chain goes to text and back', () {
    final text = chainToText([_bass, _comp]);
    expect(chainFromText(text), [_bass, _comp]);
    expect(chainFromText('not a chain'), isNull);
    expect(chainFromText('{}'), isNull);
  });

  Future<void> closeChains(WidgetTester tester) async {
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
  }

  testWidgets('save the chain under a name and load it back with an undo', (
    tester,
  ) async {
    final engine = FakeEngine([_bass, _comp]);
    final library = MemoryChainLibrary();
    final rack = await pumpRack(tester, engine, chains: library);
    await _openChains(tester);
    // Named in place, in the panel: no dialog.
    expect(find.byType(Dialog), findsNothing);
    await tester.enterText(find.byType(TextField).last, 'Late night');
    await tester.tap(buttonWithText<FilledButton>('Save'));
    await tester.pumpAndSettle();
    expect(library.chains, {
      'Late night': [_bass, _comp],
    });
    expect(find.text('Saved "Late night"'), findsOneWidget);
    expect(find.text('Late night'), findsOneWidget, reason: 'listed at once');
    await closeChains(tester);

    rack.remove(rack.chain.stages.first.id);
    await tester.pumpAndSettle();
    await _openChains(tester);
    await tester.tap(find.text('Late night'));
    await tester.pumpAndSettle();
    expect(engine.current, [_bass, _comp]);
    expect(find.text('Loaded "Late night"'), findsOneWidget);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(engine.current, [_comp]);
  });

  testWidgets('a chain needs a name', (tester) async {
    final library = MemoryChainLibrary();
    await pumpRack(tester, FakeEngine([_bass]), chains: library);
    await _openChains(tester);
    await tester.tap(buttonWithText<FilledButton>('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Give the chain a name.'), findsOneWidget);
    expect(library.chains, isEmpty);
  });

  testWidgets('copy as text and paste it from the clipboard', (tester) async {
    String? clipboard;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          clipboard = (call.arguments as Map)['text'] as String;
        }
        if (call.method == 'Clipboard.getData') {
          return {'text': clipboard};
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    final engine = FakeEngine([_bass]);
    await pumpRack(tester, engine, chains: MemoryChainLibrary());
    await _openChains(tester);
    await tester.tap(find.text('Copy as text'));
    await tester.pumpAndSettle();
    expect(chainFromText(clipboard!), [_bass]);

    clipboard = chainToText([_comp]);
    await _openChains(tester);
    await tester.tap(find.text('Paste a chain'));
    await tester.pumpAndSettle();
    expect(engine.current, [_comp]);

    clipboard = 'hello';
    await _openChains(tester);
    await tester.tap(find.text('Paste a chain'));
    await tester.pumpAndSettle();
    expect(find.text('The clipboard holds no effects chain.'), findsOneWidget);
    expect(engine.current, [_comp]);
  });

  testWidgets('a saved chain can be deleted, with an undo', (tester) async {
    final library = MemoryChainLibrary()..save('Warm', [_bass]);
    await pumpRack(tester, FakeEngine(), chains: library);
    await _openChains(tester);
    await tester.tap(find.byTooltip('Delete "Warm"'));
    await tester.pumpAndSettle();
    expect(library.chains, isEmpty);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(library.chains.keys, ['Warm']);
  });
}
