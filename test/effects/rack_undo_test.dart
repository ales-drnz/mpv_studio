import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/features/effects/board/phone_stage_browser.dart';

import '../support/fake_engine.dart';
import 'rack_harness.dart';

const _bass = BassEffect(gain: 4);
const _comp = AcompressorEffect(ratio: 4);

/// The 0.5 rack: a real undo history, and the catalog in place.
void main() {
  Future<void> undoKey(WidgetTester tester, {bool redo = false}) async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    if (redo) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
    if (redo) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
  }

  testWidgets('every change to the chain undoes and redoes', (tester) async {
    final engine = FakeEngine([_bass]);
    final rack = await pumpRack(tester, engine);
    rack.add(_comp);
    await tester.pumpAndSettle();
    rack.move(1, 0);
    await tester.pumpAndSettle();
    expect(engine.current, [_comp, _bass]);

    await tester.tap(find.byKey(const ValueKey('rack-undo')));
    await tester.pumpAndSettle();
    expect(engine.current, [_bass, _comp]);
    await undoKey(tester);
    expect(engine.current, [_bass]);
    await undoKey(tester, redo: true);
    expect(engine.current, [_bass, _comp]);
    await tester.tap(find.byKey(const ValueKey('rack-redo')));
    await tester.pumpAndSettle();
    expect(engine.current, [_comp, _bass]);
  });

  testWidgets('a run of parameter edits undoes as one', (tester) async {
    final engine = FakeEngine([_bass]);
    final rack = await pumpRack(tester, engine);
    final id = rack.chain.stages.first.id;
    for (final gain in [5.0, 6.0, 7.0]) {
      rack.edit(id, const BassEffect(gain: 0).copyWith(gain: gain));
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.pump(const Duration(seconds: 1));
    expect((engine.current.single as BassEffect).gain, 7);
    await tester.tap(find.byKey(const ValueKey('rack-undo')));
    await tester.pumpAndSettle();
    expect((engine.current.single as BassEffect).gain, 4);
  });

  testWidgets('Escape closes the catalog, back where it was', (tester) async {
    await pumpRack(tester, FakeEngine([_bass]));
    await tester.tap(find.bySemanticsLabel('Add stage'));
    await tester.pumpAndSettle();
    expect(find.byType(PhoneStageBrowser), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(PhoneStageBrowser), findsNothing);
  });
}
