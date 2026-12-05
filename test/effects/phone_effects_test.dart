import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/features/effects/board/effects_board.dart';
import 'package:mpv_studio/features/effects/board/fx_parts.dart';
import 'package:mpv_studio/features/effects/board/fx_toolbar.dart';
import 'package:mpv_studio/features/effects/board/inspector.dart';
import 'package:mpv_studio/features/effects/board/meter_bridge.dart';
import 'package:mpv_studio/features/effects/board/rack_column.dart';
import 'package:mpv_studio/features/effects/board/stage_browser.dart';
import 'package:mpv_studio/features/effects/rack_catalog.dart';
import 'package:mpv_studio/features/effects/rack_controller.dart';
import 'package:mpv_studio/ui/layout/layout.dart';

import '../support/fake_engine.dart';
import '../support/layout_harness.dart';
import 'rack_harness.dart';

/// Effects on a phone, as the design board draws it: the page's bar with
/// the loudness chip and undo, the chain row, the rack on its wire with
/// "Add stage" opening a browser in place, and a stage opening as a page
/// of its own that a swipe turns to its neighbours.
void main() {
  setUpAll(loadStudioFonts);

  late FakeEngine engine;

  Future<RackController> pump(
    WidgetTester tester, {
    Size size = const Size(412, 915),
  }) {
    engine = FakeEngine([
      const BassEffect(gain: 4.5, frequency: 120),
      const AcompressorEffect(ratio: 4),
      kMeterStage,
      const TrebleEffect(gain: -1.5, frequency: 8000),
    ]);
    return pumpRack(
      tester,
      engine,
      size: size,
      input: InputMode.touch,
      padding: phoneInsets(size),
    );
  }

  Future<void> openStage(WidgetTester tester, String name) async {
    await tester.tap(find.text(name));
    await tester.pumpAndSettle();
  }

  StageInspector inspector(WidgetTester tester) => tester.widget(
    find.byWidgetPredicate(
      (w) => w is StageInspector && w.phone,
      skipOffstage: true,
    ),
  );

  String shownStage(WidgetTester tester) => tester
      .widget<StageInspector>(find.byType(StageInspector).hitTestable())
      .effect
      .runtimeType
      .toString();

  testWidgets('a phone has the board page, not the column', (tester) async {
    await pump(tester);
    expect(find.byType(PhoneEffectsToolbar), findsOneWidget);
    expect(
      find.byWidgetPredicate((w) => w is RackColumn && w.phone),
      findsOneWidget,
    );
    expect(
      tester.widget<EffectsBoard>(find.byType(EffectsBoard)).phone,
      isTrue,
    );
    expect(find.text('Effects'), findsOneWidget);
  });

  testWidgets('a touch tablet keeps the column', (tester) async {
    engine = FakeEngine([const BassEffect(gain: 3)]);
    await pumpRack(
      tester,
      engine,
      size: const Size(800, 1280),
      input: InputMode.touch,
    );
    expect(find.byType(EffectsBoard), findsNothing);
  });

  testWidgets('Add stage opens the browser in place; a result goes in', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(find.bySemanticsLabel('Add stage'));
    await tester.pumpAndSettle();
    expect(find.byType(PhoneStageBrowser), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, 'sub');
    await tester.pumpAndSettle();
    // Every category stays on a chip as the search narrows.
    expect(find.text('Dynamics'), findsOneWidget);
    await tester.tap(find.text('asubcut', findRichText: true));
    await tester.pumpAndSettle();
    expect(find.byType(PhoneStageBrowser), findsNothing);
    expect(engine.current, hasLength(5));
    expect(engine.current.last, isA<AsubcutEffect>());
  });

  testWidgets('a tile opens its stage as a page; Back closes it', (
    tester,
  ) async {
    await pump(tester);
    await openStage(tester, 'Compressor');
    expect(inspector(tester).phone, isTrue);
    expect(find.byType(PhoneEffectsToolbar), findsNothing);
    expect(find.text('02 / 03 · lavfi-acompressor'), findsOneWidget);
    await tester.tap(find.byTooltip('Back to the chain'));
    await tester.pumpAndSettle();
    expect(find.byType(StageInspector), findsNothing);
    expect(find.byType(PhoneEffectsToolbar), findsOneWidget);
  });

  testWidgets('the system Back closes the stage, not the page', (tester) async {
    await pump(tester);
    await openStage(tester, 'Bass');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(StageInspector), findsNothing);
    expect(find.byType(PhoneEffectsToolbar), findsOneWidget);
  });

  testWidgets('the neighbours and a swipe turn to the next stage', (
    tester,
  ) async {
    final rack = await pump(tester);
    await openStage(tester, 'Bass');
    expect(shownStage(tester), 'BassEffect');
    await tester.tap(find.bySemanticsLabel('Next stage: 02 Compressor'));
    await tester.pumpAndSettle();
    expect(shownStage(tester), 'AcompressorEffect');
    expect(rack.focused, rack.chain.stages[1].id);
    // The meter is no page: Treble follows the Compressor.
    await tester.fling(find.byType(PageView), const Offset(-300, 0), 1000);
    await tester.pumpAndSettle();
    expect(shownStage(tester), 'TrebleEffect');
    await tester.fling(find.byType(PageView), const Offset(300, 0), 1000);
    await tester.pumpAndSettle();
    expect(shownStage(tester), 'AcompressorEffect');
    await tester.tap(find.bySemanticsLabel('Previous stage: 01 Bass'));
    await tester.pumpAndSettle();
    expect(shownStage(tester), 'BassEffect');
  });

  testWidgets("the compressor's cells pair the times, as the board does", (
    tester,
  ) async {
    await pump(tester);
    await openStage(tester, 'Compressor');
    Rect cell(String name) => tester.getRect(find.text(name).hitTestable());
    expect(cell('Attack').top, cell('Release').top);
    expect(cell('Attack').left, lessThan(cell('Release').left));
    expect(cell('Makeup').top, cell('Knee').top);
    expect(cell('Attack').top, lessThan(cell('Makeup').top));
    expect(cell('Threshold').top, lessThan(cell('Attack').top));
  });

  testWidgets('a tap on a value types it, no keys hint', (tester) async {
    await pump(tester);
    await openStage(tester, 'Compressor');
    final makeup = find.byWidgetPredicate(
      (w) => w is EditableValue && w.label == 'Makeup',
    );
    await tester.tap(makeup);
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: makeup, matching: find.byType(TextField)),
      findsOneWidget,
    );
    expect(find.textContaining('Esc cancel'), findsNothing);
    await tester.enterText(find.byType(TextField).last, '4.5');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(
      (engine.current[1] as AcompressorEffect).makeup,
      closeTo(1.679, 0.001), // 4.5 dB as a gain
    );
  });

  testWidgets('the loudness chip opens the meters under the bar', (
    tester,
  ) async {
    await pump(tester);
    expect(find.byType(MeterBridge), findsNothing);
    await tester.tap(find.bySemanticsLabel(RegExp('^Loudness meters')));
    await tester.pumpAndSettle();
    expect(find.byType(MeterBridge), findsOneWidget);
    await tester.tap(find.bySemanticsLabel(RegExp('^Loudness meters')));
    await tester.pumpAndSettle();
    expect(find.byType(MeterBridge), findsNothing);
  });

  testWidgets('the meters fit a small phone, scrolling', (tester) async {
    await pump(tester, size: const Size(320, 568));
    await tester.tap(find.bySemanticsLabel(RegExp('^Loudness meters')));
    await tester.pumpAndSettle();
    expectNoOverflow(tester);
    expect(
      tester.getSize(find.byType(MeterBridge)).height,
      greaterThan(568 / 2),
    );
    expect(find.text('Input'), findsOneWidget);
  });

  testWidgets('Bypass is in the chain row', (tester) async {
    final rack = await pump(tester);
    await tester.tap(find.bySemanticsLabel(RegExp('^Bypass')));
    await tester.pumpAndSettle();
    expect(rack.bypass, isTrue);
  });

  testWidgets('the meter tap gives the figure alone', (tester) async {
    await pump(tester);
    expect(find.text('Meter tap'), findsOneWidget);
    // The unit is the bar's chip's, not repeated on the wire.
    expect(
      find.descendant(
        of: find.byType(RackColumn),
        matching: find.textContaining('LUFS', findRichText: true),
      ),
      findsNothing,
    );
    // The unit stays in what it says.
    expect(
      find.bySemanticsLabel(RegExp('^Meter tap: .* LUFS')),
      findsOneWidget,
    );
  });

  testWidgets('a long chain keeps its page dots to seven', (tester) async {
    engine = FakeEngine([
      for (var i = 0; i < 16; i++) BassEffect(gain: i.toDouble()),
    ]);
    await pumpRack(
      tester,
      engine,
      size: const Size(360, 640),
      input: InputMode.touch,
      padding: phoneInsets(const Size(360, 640)),
    );
    await tester.tap(find.text('Bass').first);
    await tester.pumpAndSettle();
    expectNoOverflow(tester);
    final dots = find.descendant(
      of: find.byWidgetPredicate(
        (w) => w is Semantics && w.properties.label == 'Stage 1 of 16',
      ),
      matching: find.byType(AnimatedContainer),
    );
    expect(dots, findsNWidgets(7));
  });

  for (final size in const [Size(320, 568), Size(360, 640), Size(412, 915)]) {
    testWidgets('no overflow at $size, rack and stage', (tester) async {
      await pump(tester, size: size);
      expectNoOverflow(tester, reason: '$size rack');
      await tester.tap(find.bySemanticsLabel('Add stage'));
      await tester.pumpAndSettle();
      expectNoOverflow(tester, reason: '$size browser');
      await tester.tap(find.bySemanticsLabel(RegExp('Close')).first);
      await tester.pumpAndSettle();
      for (final name in ['Bass', 'Compressor', 'Treble']) {
        await openStage(tester, name);
        expectNoOverflow(tester, reason: '$size $name');
        await tester.tap(find.byTooltip('Back to the chain'));
        await tester.pumpAndSettle();
      }
    });
  }
}
