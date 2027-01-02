import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/features/effects/board/effects_board.dart';
import 'package:mpv_studio/features/effects/board/fx_toolbar.dart';
import 'package:mpv_studio/features/effects/board/listen_button.dart';
import 'package:mpv_studio/features/effects/level_match.dart';
import 'package:mpv_studio/features/effects/rack_catalog.dart';
import 'package:mpv_studio/features/effects/rack_controller.dart';
import 'package:mpv_studio/ui/layout/layout.dart';
import 'package:mpv_studio/ui/tokens.dart';

import '../support/fake_engine.dart';
import '../support/finders.dart';
import '../support/layout_harness.dart';
import '../support/tone_taps.dart';
import 'rack_harness.dart';

const _chain = <AudioEffect>[
  EqualizerEffect(frequency: 320, gain: -3.5, width: 1.2),
  EqualizerEffect(frequency: 3200, gain: 4, width: 1.1),
  AcompressorEffect(ratio: 3),
  kMeterStage,
];

/// "Match level" and "Hold to listen" on the Effects page, on a desktop
/// and on a phone.
void main() {
  setUpAll(loadStudioFonts);

  late FakeEngine engine;
  late ToneTaps taps;

  Future<RackController> pump(
    WidgetTester tester, {
    Size size = const Size(1200, 820),
    InputMode input = InputMode.pointer,
    Palette palette = Palette.dark,
    double textScale = 1,
  }) async {
    engine = FakeEngine(_chain);
    taps = ToneTaps()..gain = 2.1;
    final rack = await pumpRack(
      tester,
      engine,
      size: size,
      input: input,
      palette: palette,
      textScale: textScale,
      match: (rack) => LevelMatch(rack, taps.call),
      signal: const BoardSignal(
        ports: RackPorts(
          input: 'FLAC 44.1k/16',
          inputDetail: '2 ch',
          output: '→ volume → PipeWire 48k',
          outputRate: '48k',
          rate: 44100,
        ),
      ),
    );
    await tester.pump();
    return rack;
  }

  Future<void> measure(WidgetTester tester) async {
    taps.play(4);
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 40));
    }
  }

  final toggle = find.byKey(const ValueKey('rack-match'));

  testWidgets('Match level says what it lowers', (tester) async {
    final semantics = tester.ensureSemantics();
    await pump(tester);
    await tester.tap(toggle);
    await tester.pump();
    expect(engine.current.last, const BiquadEffect(b0: 1));
    expect(
      tester.getSemantics(toggle),
      isSemantics(label: 'Match level', value: 'measuring', isToggled: true),
    );
    await measure(tester);
    expect(find.text('−2.1 dB'), findsOneWidget);
    expect(
      find.bySemanticsLabel('Output: match −2.1 dB → volume → 48k'),
      findsOneWidget,
    );
    expect(
      tester.getSemantics(toggle),
      isSemantics(value: '−2.1 dB, chain plays lower'),
    );
    await tester.tap(find.byKey(const ValueKey('rack-bypass')));
    await tester.pump();
    expect(find.text('0.0 dB'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('A and B say how much each is lowered', (tester) async {
    final rack = await pump(tester);
    rack.open(rack.chain.stages[1].id, only: true);
    await tester.tap(toggle);
    await measure(tester);
    expect(findMeta(['A −2.1 dB', 'B −2.1 dB']), findsNothing);
    await tester.tap(find.bySemanticsLabel('Compare: setting B'));
    await tester.pump();
    rack.edit(
      rack.chain.stages[1].id,
      const EqualizerEffect(frequency: 3200, width: 1.1),
    );
    await tester.pump();
    expect(findMeta(['A −2.1 dB', 'B ${Tokens.noValue}']), findsOneWidget);
    taps.gain = 0.4;
    await measure(tester);
    expect(findMeta(['A −2.1 dB', 'B −0.4 dB']), findsOneWidget);
  });

  testWidgets('a band plays while its button is held', (tester) async {
    final rack = await pump(tester);
    rack.open(rack.chain.stages[1].id, only: true);
    await tester.pump();
    final held = await tester.startGesture(
      tester.getCenter(find.byType(ListenButton)),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    expect(rack.band, const BandpassEffect(frequency: 3200, width: 1.1));
    expect(engine.current.last, rack.band);
    expect(rack.chain.effects, _chain);
    expect(find.text('Listening'), findsOneWidget);
    expect(
      find.text('You hear the zone this band works on, after the chain'),
      findsOneWidget,
    );
    // Dragged off the button, it is still held.
    await held.moveBy(const Offset(200, 200));
    await tester.pump();
    expect(rack.band, isNotNull);
    await held.up();
    await tester.pump();
    expect(rack.band, isNull);
    expect(engine.current, _chain);
    expect(find.text('Hold to listen'), findsOneWidget);
    // Nothing to undo.
    expect(
      find.bySemanticsLabel('Undo'),
      findsOneWidget,
      reason: 'no step in the history',
    );
  });

  testWidgets('Space holds it too; leaving it lets go', (tester) async {
    final rack = await pump(tester);
    final node = Focus.of(
      tester.element(find.text('Hold to listen')),
      scopeOk: true,
    );
    node.requestFocus();
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.space);
    await tester.pump();
    expect(rack.band, isNotNull);
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.space);
    expect(rack.band, isNotNull);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.space);
    await tester.pump();
    expect(rack.band, isNull);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(rack.band, isNotNull);
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump();
    await tester.pump();
    expect(rack.band, isNull);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
  });

  testWidgets('a screen reader turns it on and off', (tester) async {
    final semantics = tester.ensureSemantics();
    final rack = await pump(tester);
    final node = find.semantics.byLabel('Listen to this band');
    tester.semantics.tap(node);
    await tester.pump();
    expect(rack.band, isNotNull);
    tester.semantics.tap(node);
    await tester.pump();
    expect(rack.band, isNull);
    semantics.dispose();
  });

  testWidgets('another stage, or the page gone, ends it', (tester) async {
    final rack = await pump(tester);
    Future<TestGesture> hold() async {
      final g = await tester.startGesture(
        tester.getCenter(find.byType(ListenButton)),
      );
      await tester.pump();
      expect(rack.band, isNotNull);
      return g;
    }

    final a = await hold();
    rack.open(rack.chain.stages[1].id, only: true);
    await tester.pump();
    await tester.pump();
    expect(rack.band, isNull);
    await a.up();
    await tester.pump();
    final b = await hold();
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    expect(rack.band, isNull);
    await b.up();
  });

  testWidgets('a compressor has no band to listen to', (tester) async {
    final rack = await pump(tester);
    rack.open(rack.chain.stages[2].id, only: true);
    await tester.pump();
    expect(find.byType(ListenButton), findsNothing);
  });

  Future<void> openOnPhone(WidgetTester tester, RackController rack) async {
    await tester.tap(find.text('Peaking EQ').at(1));
    await tester.pumpAndSettle(const Duration(milliseconds: 50));
  }

  for (final (name, size, scale) in [
    ('narrow window', const Size(940, 640), 1.0),
    ('narrow window, larger text', const Size(1240, 760), 1.3),
  ]) {
    testWidgets('the toolbar fits a $name', (tester) async {
      await pump(tester, size: size, textScale: scale);
      await tester.tap(toggle);
      await measure(tester);
      // The bar itself: the meters under it are not what is looked at.
      final bar = tester.getRect(find.byType(EffectsToolbar));
      final bypass = tester.getRect(find.byKey(const ValueKey('rack-bypass')));
      expect(bypass.right, lessThanOrEqualTo(bar.right));
      expect('${tester.takeException()}', isNot(contains('on the right')));
      expect(find.text('−2.1 dB'), findsOneWidget);
    });
  }

  for (final (size, scale) in [
    (const Size(412, 915), 1.0),
    (const Size(360, 780), 1.0),
    (const Size(360, 780), 1.3),
    (const Size(780, 360), 1.0),
  ]) {
    testWidgets('the phone has both at ${size.width} wide, text $scale', (
      tester,
    ) async {
      final rack = await pump(
        tester,
        size: size,
        input: InputMode.touch,
        textScale: scale,
      );
      await tester.tap(toggle);
      await measure(tester);
      expect(tester.takeException(), isNull);
      expect(find.text('−2.1 dB'), findsOneWidget);
      expect(
        tester.getSemantics(toggle),
        isSemantics(value: '−2.1 dB, chain plays lower'),
      );
      await openOnPhone(tester, rack);
      final held = await tester.startGesture(
        tester.getCenter(find.byType(ListenButton)),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(rack.band, isNotNull);
      expect(find.text('You hear the zone this band works on'), findsOneWidget);
      await held.up();
      await tester.pump();
      expect(rack.band, isNull);
    });
  }

  for (final palette in [Palette.dark, Palette.light]) {
    final tone = palette.isDark ? 'dark' : 'light';
    for (final (form, size, input) in [
      ('desktop', const Size(1200, 820), InputMode.pointer),
      ('phone', const Size(412, 915), InputMode.touch),
    ]) {
      testWidgets('drawn: $form $tone', (tester) async {
        final rack = await pump(
          tester,
          size: size,
          input: input,
          palette: palette,
        );
        await tester.tap(toggle);
        await measure(tester);
        Future<void> shot(String name) => expectLater(
          find.byType(EffectsBoard),
          matchesGoldenFile('goldens/${name}_${form}_$tone.png'),
        );
        if (form == 'phone') {
          await shot('match');
          await openOnPhone(tester, rack);
        }
        rack.open(rack.chain.stages[1].id, only: true);
        await tester.pump();
        await tester.tap(find.bySemanticsLabel('Compare: setting B'));
        rack.edit(
          rack.chain.stages[1].id,
          const EqualizerEffect(frequency: 3200, width: 1.1),
        );
        taps.gain = 0.4;
        await measure(tester);
        await tester.tap(find.bySemanticsLabel('Compare: setting A'));
        await tester.pump(const Duration(seconds: 1));
        await shot(form == 'phone' ? 'match_stage' : 'match');
        final held = await tester.startGesture(
          tester.getCenter(find.byType(ListenButton)),
        );
        await tester.pump(const Duration(seconds: 1));
        await shot('listen');
        await held.up();
        await tester.pump(const Duration(seconds: 1));
      });
    }
  }
}
