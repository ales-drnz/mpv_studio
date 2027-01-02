import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/features/effects/board/effects_board.dart';
import 'package:mpv_studio/features/effects/widgets/submit_text_row.dart';
import 'package:mpv_studio/ui/layout/layout.dart';

import '../support/fake_engine.dart';
import '../support/layout_harness.dart';
import 'rack_harness.dart';

/// The Effects page around its board: which form a window has, and what
/// it says when the player refuses a chain.
void main() {
  setUpAll(loadStudioFonts);

  const bass = BassEffect(gain: 4);
  const comp = AcompressorEffect(ratio: 4);

  bool phone(WidgetTester tester) =>
      tester.widget<EffectsBoard>(find.byType(EffectsBoard)).phone;

  testWidgets('a desktop window has the three columns, a narrower or lower '
      'one the page in one', (tester) async {
    for (final (size, one) in const [
      (Size(1440, 900), false),
      (Size(1024, 700), false),
      (Size(900, 700), true),
      (Size(1440, 480), true),
      (Size(700, 900), true),
    ]) {
      await pumpRack(tester, FakeEngine([bass, comp]), size: size);
      expect(phone(tester), one, reason: '$size');
      expect(tester.takeException(), isNull, reason: '$size');
    }
  });

  testWidgets('right-click opens the stage menu as a popup', (tester) async {
    final engine = FakeEngine([bass, comp]);
    await pumpRack(tester, engine, size: const Size(700, 900));
    await tester.tap(find.text('Bass').first, buttons: kSecondaryButton);
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsNothing);
    await tester.tap(find.text('Move down'));
    await tester.pumpAndSettle();
    expect(engine.current, [comp, bass]);
  });

  for (final (name, size, input) in const [
    ('a desktop window', Size(1440, 900), InputMode.pointer),
    ('a phone', Size(412, 915), InputMode.touch),
  ]) {
    testWidgets('$name writes the entry of a raw stage', (tester) async {
      final engine = FakeEngine([const RawAudioEffect('', enabled: false)]);
      await pumpRack(tester, engine, size: size, input: input);
      if (input == InputMode.touch) {
        await tester.tap(find.text('Raw lavfi').first);
        await tester.pumpAndSettle();
      }
      expect(find.text('lavfi entry'), findsOneWidget);
      final field = find.descendant(
        of: find.byType(SubmitTextRow),
        matching: find.byType(TextField),
      );
      await tester.enterText(field, 'lavfi-aecho=0.8:0.9:500:0.3');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(engine.current, [
        const RawAudioEffect('lavfi-aecho=0.8:0.9:500:0.3'),
      ], reason: 'the first entry switches the stage on');
    });
  }

  for (final (name, size, input) in const [
    ('a desktop window', Size(1440, 900), InputMode.pointer),
    ('a tablet', Size(800, 1280), InputMode.touch),
    ('a phone', Size(412, 915), InputMode.touch),
  ]) {
    testWidgets('$name says when the player refuses a chain, and keeps the '
        'one that plays', (tester) async {
      final engine = FakeEngine([bass])
        ..refuse = (fx) => fx.any((e) => e is RawAudioEffect && e.enabled);
      final rack = await pumpRack(tester, engine, size: size, input: input);
      expect(find.byKey(const ValueKey('rack-error')), findsNothing);
      rack.add(const RawAudioEffect('lavfi-nonsense=1'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('rack-error')), findsOneWidget);
      expect(find.textContaining('invalid parameter'), findsOneWidget);
      expect(engine.current, [bass]);
      await tester.tap(find.byTooltip('Dismiss'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('rack-error')), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
}
