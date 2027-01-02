import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/features/effects/board/effects_board.dart';
import 'package:mpv_studio/features/effects/board/stage_text.dart';
import 'package:mpv_studio/features/effects/chain_library.dart';
import 'package:mpv_studio/features/effects/effects_page.dart';
import 'package:mpv_studio/features/effects/rack_catalog.dart';
import 'package:mpv_studio/features/effects/rack_controller.dart';
import 'package:mpv_studio/features/effects/rack_environment.dart';
import 'package:mpv_studio/generated/filter_catalog.dart';
import 'package:mpv_studio/shell/status_notes.dart';
import 'package:mpv_studio/ui/layout/layout.dart';
import 'package:mpv_studio/ui/widgets/controls/knob.dart';

import '../support/fake_engine.dart';
import '../support/layout_harness.dart';

/// The numbers of a stage: every step shows, no part of a control is dead,
/// and one gesture on a knob is one step back.
void main() {
  setUpAll(loadStudioFonts);

  Iterable<(DoubleParam, AudioEffect, String)> numbers() sync* {
    for (final d in kFilterCatalog) {
      final e = d.create();
      for (final p in d.params.whereType<DoubleParam>()) {
        yield (p, e, '${d.name}.${p.name}');
      }
    }
  }

  test('every step, coarse or fine, changes what is shown', () {
    final dead = <String>[];
    for (final (p, start, name) in numbers()) {
      for (final at in [null, 0.1, 0.3, 0.5, 0.7, 0.9]) {
        final e = at == null ? start : p.set(start, paramFrom(p, start, at));
        final (lo, hi, _) = paramRange(p, e);
        final shown = paramView(p, e).show(p.get(e));
        for (final dir in [1, -1]) {
          if (dir > 0 ? shown >= hi : shown <= lo) continue;
          for (final fine in [false, true]) {
            final next = p.set(e, paramNudge(p, e, dir, fine: fine));
            if (paramText(p, next) == paramText(p, e)) {
              dead.add(
                '$name at ${paramText(p, e)} $dir${fine ? ' fine' : ''}',
              );
            }
          }
        }
      }
    }
    expect(dead, isEmpty);
  });

  test('the ends of a control are values the filter takes', () {
    final dead = <String>[];
    for (final (p, e, name) in numbers()) {
      final view = paramView(p, e);
      final (lo, hi, _) = paramRange(p, e);
      final a = view.show(p.min), b = view.show(p.max);
      final least = a < b ? a : b, most = a < b ? b : a;
      if (lo < least - 1e-9 || hi > most + 1e-9 || lo >= hi) dead.add(name);
    }
    expect(dead, isEmpty);
  });

  test('the ticks are at round values, the ends as short as they can be', () {
    final off = <String>[];
    for (final (p, e, name) in numbers()) {
      if (!turnsParam(p) || !stageTurns(e, [p])) continue;
      final (lo, hi, log) = paramRange(p, e);
      final at = paramScale(p, e);
      if (at.length > 32 || at.any((t) => t < -1e-6 || t > 1 + 1e-6)) {
        off.add(name);
      }
      for (final t in at) {
        final v = log ? lo * math.pow(hi / lo, t) : lo + (hi - lo) * t;
        if (v.abs() < 1e-9) continue;
        // One figure and zeros.
        final d = math
            .pow(10, (math.log(v.abs()) / math.ln10 + 1e-9).floor() - 1)
            .toDouble();
        final n = v / d;
        if ((n - n.round()).abs() > 1e-4) off.add('$name $v');
      }
      final (low, high) = paramEnds(p, e);
      if (low.length > 6 || high.length > 6) off.add('$name $low $high');
    }
    expect(off, isEmpty);
    const c = AcompressorEffect();
    DoubleParam of(String name) =>
        descriptorOf(c.filter)!.params.firstWhere((p) => p.name == name)
            as DoubleParam;
    expect(paramEnds(of('threshold'), c), ('−60', '0'));
    expect(paramScale(of('threshold'), c).length, 13);
    expect(paramEnds(of('ratio'), c), ('1', '20'));
  });

  const comp = AcompressorEffect(ratio: 4);
  const board = Size(1440, 900);
  double ratio(FakeEngine e) => (e.current.single as AcompressorEffect).ratio;
  Finder knob(String label) =>
      find.byWidgetPredicate((w) => w is StudioKnob && w.label == label);
  final undo = find.byTooltip('Undo: Edit a stage');

  Future<FakeEngine> open(
    WidgetTester tester, {
    AudioEffect stage = comp,
    InputMode input = InputMode.pointer,
    double textScale = 1,
  }) async {
    final engine = FakeEngine([stage]);
    final rack = RackController(engine);
    final notes = StatusNotes();
    addTearDown(rack.dispose);
    addTearDown(notes.dispose);
    await pumpStudio(
      tester,
      Scaffold(
        body: StatusNotesScope(
          notes: notes,
          child: TransportPresence(
            barShown: true,
            child: RackEnvironment(
              taps: (_, _, _) => const Stream.empty(),
              pcm: const Stream.empty(),
              spectrum: const SpectrumSettings(),
              loudness: const Stream.empty(),
              child: SignalChainView(
                key: UniqueKey(),
                rack: rack,
                chains: MemoryChainLibrary(),
                signal: const BoardSignal(),
              ),
            ),
          ),
        ),
      ),
      size: board,
      input: input,
      textScale: textScale,
    );
    await tester.pump();
    return engine;
  }

  testWidgets('a compressor has six, its mix a track', (tester) async {
    await open(tester);
    expect(find.byType(StudioKnob), findsNWidgets(6));
    expect(knob('Mix'), findsNothing);
  });

  testWidgets('options stand as far from the foot as from the side', (
    tester,
  ) async {
    await open(tester);
    final option = tester.getRect(
      find
          .ancestor(of: find.text('Average'), matching: find.byType(Material))
          .first,
    );
    final cell = tester.getRect(
      find
          .ancestor(
            of: find.text('Link'),
            matching: find.byWidgetPredicate(
              (w) => w is Container && w.decoration is ShapeDecoration,
            ),
          )
          .first,
    );
    expect(option.left - cell.left, 12);
    expect(cell.bottom - option.bottom, 12);
  });

  testWidgets('touch and large text keep the tracks', (tester) async {
    await open(tester, input: InputMode.touch);
    expect(find.byType(StudioKnob), findsNothing);
    await open(tester, textScale: 1.5);
    expect(find.byType(StudioKnob), findsNothing);
  });

  testWidgets('a drag that rests on the way is one undo', (tester) async {
    final engine = await open(tester);
    final g = await tester.startGesture(
      tester.getCenter(knob('Ratio')),
      kind: PointerDeviceKind.mouse,
    );
    await g.moveBy(const Offset(0, -20));
    await tester.pump(const Duration(seconds: 2));
    await g.moveBy(const Offset(0, -20));
    await tester.pump(const Duration(milliseconds: 100));
    await g.up();
    await tester.pumpAndSettle();
    expect(ratio(engine), greaterThan(5));
    await tester.tap(undo);
    await tester.pumpAndSettle();
    expect(ratio(engine), 4);
  });

  testWidgets('two knobs one after the other are two undos', (tester) async {
    final engine = await open(tester);
    for (final name in ['Ratio', 'Attack']) {
      final g = await tester.startGesture(
        tester.getCenter(knob(name)),
        kind: PointerDeviceKind.mouse,
      );
      await g.moveBy(const Offset(0, -20));
      await g.up();
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pumpAndSettle();
    final turned = ratio(engine);
    expect(turned, greaterThan(4));
    await tester.tap(undo);
    await tester.pumpAndSettle();
    expect(ratio(engine), turned);
    expect(
      (engine.current.single as AcompressorEffect).attack,
      const AcompressorEffect().attack,
    );
  });

  testWidgets('Escape leaves the value and the history as they were', (
    tester,
  ) async {
    final engine = await open(tester);
    final g = await tester.startGesture(
      tester.getCenter(knob('Ratio')),
      kind: PointerDeviceKind.mouse,
    );
    await g.moveBy(const Offset(0, -40));
    await tester.pump(const Duration(milliseconds: 100));
    expect(ratio(engine), greaterThan(4));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await g.up();
    await tester.pumpAndSettle();
    expect(ratio(engine), 4);
    expect(undo, findsNothing);
  });

  testWidgets('Enter on a knob types its value', (tester) async {
    final engine = await open(tester);
    final g = await tester.startGesture(
      tester.getCenter(knob('Ratio')),
      kind: PointerDeviceKind.mouse,
    );
    await g.up();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, '8');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(ratio(engine), 8);
  });
}
