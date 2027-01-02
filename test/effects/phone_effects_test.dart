import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/features/effects/board/ab_switch.dart';
import 'package:mpv_studio/features/effects/board/board_eq_graph.dart';
import 'package:mpv_studio/features/effects/board/effects_board.dart';
import 'package:mpv_studio/features/effects/board/fx_parts.dart';
import 'package:mpv_studio/features/effects/board/fx_toolbar.dart';
import 'package:mpv_studio/features/effects/board/meter_bridge.dart';
import 'package:mpv_studio/features/effects/board/phone_stage_browser.dart';
import 'package:mpv_studio/features/effects/board/rack_column.dart';
import 'package:mpv_studio/features/effects/board/stage_inspector.dart';
import 'package:mpv_studio/features/effects/rack_catalog.dart';
import 'package:mpv_studio/features/effects/rack_controller.dart';
import 'package:mpv_studio/features/effects/widgets/impulse_editors.dart';
import 'package:mpv_studio/ui/layout/layout.dart';
import 'package:mpv_studio/ui/undo.dart';
import 'package:mpv_studio/ui/widgets/meta_line.dart';

import '../support/fake_engine.dart';
import '../support/finders.dart';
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

  for (final size in const [Size(800, 1280), Size(1180, 820), Size(780, 360)]) {
    testWidgets('a touch window of ${size.width.round()} by '
        '${size.height.round()} has the same page', (tester) async {
      await pump(tester, size: size);
      expect(
        tester.widget<EffectsBoard>(find.byType(EffectsBoard)).phone,
        isTrue,
      );
      expect(tester.takeException(), isNull);
      await openStage(tester, 'Bass');
      expect(inspector(tester).effect, isA<BassEffect>());
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Redo puts back what Undo took', (tester) async {
    final rack = await pump(tester);
    rack.move(1, 0);
    await tester.pumpAndSettle();
    final moved = engine.current;
    await tester.tap(find.byKey(const ValueKey('rack-undo')));
    await tester.pumpAndSettle();
    expect(engine.current, isNot(moved));
    await tester.tap(find.byKey(const ValueKey('rack-redo')));
    await tester.pumpAndSettle();
    expect(engine.current, moved);
  });

  testWidgets('Raw lavfi adds a stage, off until its entry is written', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(find.bySemanticsLabel('Add stage'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Raw lavfi…'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Raw lavfi…'));
    await tester.pumpAndSettle();
    expect(engine.current, contains(const RawAudioEffect('', enabled: false)));
  });

  testWidgets('a low window has the controls beside the graphic', (
    tester,
  ) async {
    const size = Size(780, 360);
    await pump(tester, size: size);
    await openStage(tester, 'Bass');
    final gain = tester.getRect(find.text('Gain').hitTestable());
    expect(gain.left, greaterThan(size.width / 2));
    expect(gain.bottom, lessThan(size.height));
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
    expect(findMeta(['02 / 03', 'lavfi-acompressor']), findsOneWidget);
    await tester.tap(find.byTooltip('Back to the chain'));
    await tester.pumpAndSettle();
    expect(find.byType(StageInspector), findsNothing);
    expect(find.byType(PhoneEffectsToolbar), findsOneWidget);
  });

  testWidgets("a finger drags the node, not the page or the stages", (
    tester,
  ) async {
    final rack = await pump(tester);
    await openStage(tester, 'Bass');
    final graph = find.byType(BoardEqGraph).hitTestable();
    final box = tester.getRect(graph);
    // From the middle down and to the right: the page's scroll and the
    // stages' swipe would each take that drag.
    final gesture = await tester.startGesture(box.center);
    await gesture.moveBy(const Offset(20, 20));
    await tester.pump();
    await gesture.moveBy(const Offset(20, 20));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
    expect(shownStage(tester), 'BassEffect');
    final bass = rack.chain.effects.first as BassEffect;
    expect(bass.gain, lessThan(0));
    expect(bass.frequency, isNot(120));
  });

  testWidgets('a choice row shows every choice in its cell', (tester) async {
    await pump(tester);
    await openStage(tester, 'Bass');
    final cell = tester.getRect(
      find
          .ancestor(
            of: find.text('Width type'),
            matching: find.byType(Container),
          )
          .first,
    );
    for (final unit in ['Hz', 'Q', 'oct', 's', 'kHz']) {
      final r = tester.getRect(find.text(unit).hitTestable().last);
      // Inside the cell's padding, not cut at its edge.
      expect(r.right, lessThanOrEqualTo(cell.right - 12), reason: unit);
    }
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
    // Held to half the page, scrolling the rest.
    final view = find.ancestor(
      of: find.byType(MeterBridge),
      matching: find.byType(SingleChildScrollView),
    );
    expect(tester.getSize(view.first).height, lessThanOrEqualTo(568 / 2));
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

  Future<void> stageMenu(WidgetTester tester, String title, String item) async {
    await tester.tap(find.byTooltip('More for $title'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(item).last);
    await tester.pumpAndSettle();
  }

  String header(WidgetTester tester) => tester
      .widgetList<MetaLine>(find.byType(MetaLine))
      .map((m) => m.parts.join(', '))
      .firstWhere((t) => t.contains(', lavfi-'));

  testWidgets('Move up keeps the page on its stage', (tester) async {
    await pump(tester);
    await openStage(tester, 'Compressor');
    await stageMenu(tester, 'Compressor', 'Move up');
    expect(shownStage(tester), 'AcompressorEffect');
    expect(header(tester), startsWith('01 / 03'));
    expect(header(tester), endsWith('lavfi-acompressor'));
  });

  testWidgets('Add a stage before, from the page, opens the browser', (
    tester,
  ) async {
    await pump(tester);
    await openStage(tester, 'Treble');
    await stageMenu(tester, 'Treble', 'Add a stage before');
    expect(find.byType(StageInspector), findsNothing);
    expect(find.byType(PhoneStageBrowser), findsOneWidget);
  });

  testWidgets('an undo keeps A/B, the preset and the page', (tester) async {
    final rack = await pump(tester);
    await openStage(tester, 'Compressor');
    await tester.tap(find.text('Custom'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Gentle glue').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('B'));
    await tester.pumpAndSettle();
    final id = rack.chain.stages[1].id;
    // Tweaked from the preset, then once more: the undo lands on the
    // tweak, which no preset matches by value.
    final tweaked = (rack.chain.stage(id)!.effect as AcompressorEffect)
        .copyWith(ratio: 8);
    rack.edit(id, tweaked);
    await tester.pump(const Duration(seconds: 2));
    rack.edit(id, tweaked.copyWith(ratio: 9));
    await tester.pump(const Duration(seconds: 2));
    Actions.invoke(
      tester.element(find.byType(StageInspector).first),
      const UndoIntent(),
    );
    await tester.pumpAndSettle();
    expect(rack.chain.stages[1].id, isNot(id), reason: 'replaced whole');
    expect(find.byType(StageInspector), findsWidgets);
    expect(shownStage(tester), 'AcompressorEffect');
    expect((engine.current[1] as AcompressorEffect).ratio, 8);
    expect(tester.widget<AbSwitch>(find.byType(AbSwitch)).slot, 1);
    expect(find.text('Gentle glue'), findsOneWidget);
  });

  testWidgets('the removal undo puts it back after another change', (
    tester,
  ) async {
    final rack = await pump(tester);
    await openStage(tester, 'Bass');
    await stageMenu(tester, 'Bass', 'Remove');
    expect(engine.current.first, isA<AcompressorEffect>());
    rack.edit(rack.chain.stages.first.id, const AcompressorEffect(ratio: 6));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('Undo: put it back'));
    await tester.pumpAndSettle();
    expect(engine.current.first, isA<BassEffect>());
    expect((engine.current[1] as AcompressorEffect).ratio, 6);
  });

  testWidgets('the preset row fits a small phone, a long chain', (
    tester,
  ) async {
    engine = FakeEngine([
      for (var i = 0; i < 8; i++) const AcompressorEffect(ratio: 4),
    ]);
    await pumpRack(
      tester,
      engine,
      size: const Size(320, 568),
      input: InputMode.touch,
      textScale: 1.3,
      padding: phoneInsets(const Size(320, 568)),
    );
    await tester.tap(find.text('Compressor').first);
    await tester.pumpAndSettle();
    expectNoOverflow(tester);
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

  testWidgets('one stage: no lone page dot; no settings, a note', (
    tester,
  ) async {
    engine = FakeEngine([const EarwaxEffect()]);
    await pumpRack(
      tester,
      engine,
      size: const Size(412, 915),
      input: InputMode.touch,
      padding: phoneInsets(const Size(412, 915)),
    );
    await tester.tap(find.text('Earwax'));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Stage 1 of 1'), findsNothing);
    final note = tester.getRect(find.textContaining('has no settings'));
    expect(note.center.dx, moreOrLessEquals(206, epsilon: 1));
  });

  testWidgets('a convolution stage opens its editor as a page', (tester) async {
    const ir = ImpulseResponse(
      path: '/irs/plate.wav',
      format: ImpulseResponseFormat.wav,
      sampleRate: 48000,
      channels: 2,
      frames: 28800,
    );
    const size = Size(412, 915);
    await pumpRack(
      tester,
      FakeEngine([const BassEffect(), const ConvolutionEffect(ir)]),
      size: size,
      input: InputMode.touch,
      padding: phoneInsets(size),
    );
    await openStage(tester, 'Convolution');
    expect(inspector(tester).effect, isA<ConvolutionEffect>());
    expect(find.byType(ConvolutionEditor), findsOneWidget);
    expect(find.text('Gain'), findsOneWidget);
  });
}
