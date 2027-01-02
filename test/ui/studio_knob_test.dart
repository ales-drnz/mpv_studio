import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_studio/ui/widgets/controls/knob.dart';
import 'package:mpv_studio/ui/widgets/focus_ring.dart';

import '../support/layout_harness.dart';

/// The rotary control: relative, exact, and one gesture at a time.
void main() {
  late double value;
  late List<String> log;

  Future<Offset> pump(
    WidgetTester tester, {
    double start = 0.5,
    bool enabled = true,
    bool scrolls = false,
  }) async {
    value = start;
    log = [];
    final knob = StatefulBuilder(
      builder: (context, set) => StudioKnob(
        value: value,
        label: 'Threshold',
        spoken: 'now',
        stepped: (d) => d > 0 ? 'more' : 'less',
        onStart: () => log.add('start'),
        onChanged: enabled ? (v) => set(() => value = v) : null,
        onStep: (d, {fine = false, times = 1}) => log.add(
          'step $d${fine ? ' fine' : ''}${times > 1 ? ' $times' : ''}',
        ),
        onEnd: () => log.add('end'),
        onCancel: () => log.add('cancel'),
        onReset: () => log.add('reset'),
        onType: () => log.add('type'),
      ),
    );
    await pumpStudio(
      tester,
      Scaffold(
        body: scrolls
            ? ListView(
                children: [
                  const SizedBox(height: 300),
                  Center(child: knob),
                  const SizedBox(height: 3000),
                ],
              )
            : Center(child: knob),
      ),
      size: const Size(800, 800),
    );
    return tester.getCenter(find.byType(StudioKnob));
  }

  Future<TestGesture> press(
    WidgetTester tester,
    Offset at, [
    PointerDeviceKind kind = PointerDeviceKind.mouse,
  ]) => tester.startGesture(at, kind: kind);

  testWidgets('200 px run it from end to end, in one move or many', (
    tester,
  ) async {
    final at = await pump(tester, start: 0);
    var g = await press(tester, at);
    await g.moveBy(const Offset(0, -200));
    expect(value, 1);
    await g.up();
    await tester.pump(const Duration(seconds: 1));
    g = await press(tester, at);
    for (var i = 0; i < 100; i++) {
      await g.moveBy(const Offset(0, 1));
    }
    expect(value, closeTo(0.5, 1e-9));
    await g.up();
    expect(log, ['start', 'end', 'start', 'end']);
  });

  testWidgets('Shift is ten times finer, with no jump on the way', (
    tester,
  ) async {
    final at = await pump(tester);
    final g = await press(tester, at);
    await g.moveBy(const Offset(0, -20));
    expect(value, closeTo(0.6, 1e-9));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    expect(value, closeTo(0.6, 1e-9));
    await g.moveBy(const Offset(0, -20));
    expect(value, closeTo(0.61, 1e-9));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await g.moveBy(const Offset(0, -20));
    expect(value, closeTo(0.71, 1e-9));
    await g.up();
  });

  testWidgets('past an end it turns back at once', (tester) async {
    final at = await pump(tester, start: 0.9);
    final g = await press(tester, at);
    await g.moveBy(const Offset(0, -100));
    await g.moveBy(const Offset(0, 20));
    expect(value, closeTo(0.9, 1e-9));
    await g.up();
  });

  testWidgets('a press, or a move sideways, changes nothing', (tester) async {
    final at = await pump(tester);
    final g = await press(tester, at);
    await g.moveBy(const Offset(80, 0));
    await g.up();
    expect(value, 0.5);
    expect(log, isEmpty);
  });

  testWidgets('a double click and a Ctrl click reset it once', (tester) async {
    final at = await pump(tester);
    await (await press(tester, at)).up();
    await (await press(tester, at)).up();
    expect(log, ['reset']);
    await tester.pump(const Duration(seconds: 1));
    log.clear();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await (await press(tester, at)).up();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    expect(log, ['reset']);
    log.clear();
    // A drag, then a click: not a double click.
    final g = await press(tester, at);
    await g.moveBy(const Offset(0, -10));
    await g.up();
    await (await press(tester, at)).up();
    expect(log, ['start', 'end']);
  });

  testWidgets('Escape gives a drag up, and the rest of it is ignored', (
    tester,
  ) async {
    final at = await pump(tester);
    final g = await press(tester, at);
    await g.moveBy(const Offset(0, -20));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    final held = value;
    await g.moveBy(const Offset(0, -20));
    await g.up();
    expect(value, held);
    expect(log, ['start', 'cancel', 'end']);
  });

  testWidgets('the wheel steps it, once the mouse has moved over it', (
    tester,
  ) async {
    final at = await pump(tester);
    final mouse = TestPointer(9, PointerDeviceKind.mouse);
    Future<void> turn(Offset by) => tester.sendEventToBinding(mouse.scroll(by));
    await tester.sendEventToBinding(mouse.addPointer(location: at));
    await turn(const Offset(0, -100));
    expect(log, isEmpty);
    await tester.sendEventToBinding(mouse.hover(at + const Offset(1, 0)));
    for (final dy in [-53.0, -100.0, 120.0]) {
      await turn(Offset(0, dy));
    }
    expect(log, ['step 1', 'step 1', 'step -1']);
    log.clear();
    for (var i = 0; i < 4; i++) {
      await turn(const Offset(0, -5));
    }
    expect(log, ['step 1']);
    log.clear();
    // Shift turns some wheels sideways.
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await turn(const Offset(-100, 0));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    expect(log, ['step 1 fine']);
  });

  testWidgets('the keys', (tester) async {
    final at = await pump(tester);
    await (await press(tester, at)).up();
    for (final k in [
      LogicalKeyboardKey.arrowUp,
      LogicalKeyboardKey.arrowLeft,
      LogicalKeyboardKey.pageUp,
      LogicalKeyboardKey.delete,
      LogicalKeyboardKey.enter,
      LogicalKeyboardKey.f2,
    ]) {
      await tester.sendKeyEvent(k);
    }
    expect(log, ['step 1', 'step -1', 'step 1 10', 'reset', 'type', 'type']);
    await tester.sendKeyEvent(LogicalKeyboardKey.end);
    expect(value, 1);
    await tester.sendKeyEvent(LogicalKeyboardKey.home);
    expect(value, 0);
  });

  testWidgets('a finger turns it over 300 px and the page stays', (
    tester,
  ) async {
    final at = await pump(tester, start: 0, scrolls: true);
    final g = await press(tester, at, PointerDeviceKind.touch);
    await g.moveBy(const Offset(0, -10));
    await g.moveBy(const Offset(0, -150));
    await tester.pump();
    expect(value, closeTo(0.5, 1e-9));
    expect(tester.getCenter(find.byType(StudioKnob)), at);
    await g.up();
  });

  testWidgets('a screen reader gets a slider with its value', (tester) async {
    final handle = tester.ensureSemantics();
    await pump(tester);
    expect(
      tester.getSemantics(find.bySemanticsLabel('Threshold')),
      isSemantics(
        isSlider: true,
        isEnabled: true,
        value: 'now',
        increasedValue: 'more',
        decreasedValue: 'less',
        hasIncreaseAction: true,
        hasDecreaseAction: true,
      ),
    );
    await pump(tester, enabled: false);
    expect(
      tester.getSemantics(find.bySemanticsLabel('Threshold')),
      isSemantics(hasIncreaseAction: false, isEnabled: false),
    );
    handle.dispose();
  });

  testWidgets('the focus ring is for the keys, not for the mouse', (
    tester,
  ) async {
    final at = await pump(tester);
    Finder ring() => find.byWidgetPredicate(
      (w) => w is CustomPaint && w.foregroundPainter is FocusRingPainter,
    );
    final g = await press(tester, at);
    await g.up();
    await tester.pump();
    expect(ring(), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump();
    expect(ring(), findsOneWidget);
  });

  test('the ring fills from the neutral point', () {
    KnobPainter p(double v, {double? center, double? def}) => KnobPainter(
      value: v,
      center: center,
      defaultAt: def,
      size: KnobSize.medium,
      body: Colors.grey,
      track: Colors.grey,
      mark: Colors.grey,
      fill: Colors.white,
    );
    expect(p(0.25).arc, (0.0, 0.25));
    expect(p(0.25, center: 0.5).arc, (0.25, 0.25));
    expect(p(0.75, center: 0.5).arc, (0.5, 0.25));
    expect(p(0.5, center: 0.5).arc.$2, 0);
    expect(p(0, center: 0.5, def: 0.5).marksDefault, isFalse);
    expect(p(0, def: 0.5).marksDefault, isTrue);
    // From half past seven, over the top, to half past four.
    expect(StudioKnob.angle(0.5), closeTo(StudioKnob.angle(0) + 2.35619, 1e-4));
  });

  testWidgets('the level is drawn as it is now, amber past the value', (
    tester,
  ) async {
    final moves = ChangeNotifier();
    addTearDown(moves.dispose);
    double? now;
    const amber = Color(0xFFFFAA00), grey = Color(0xFF123456);
    await tester.pumpWidget(
      Center(
        child: CustomPaint(
          size: Size.square(KnobSize.medium.box),
          painter: KnobPainter(
            value: 0.5,
            size: KnobSize.medium,
            body: Colors.black,
            track: Colors.black,
            mark: grey,
            fill: Colors.white,
            levels: moves,
            level: () => now,
            warn: amber,
          ),
        ),
      ),
    );
    PaintPattern arc(Color color, double turns) => paints
      ..something(
        (method, args) =>
            method == #drawArc &&
            (args[4] as Paint).color.toARGB32() == color.toARGB32() &&
            ((args[2] as double) - math.pi * 1.5 * turns).abs() < 1e-6,
      );
    final knob = find.byType(CustomPaint);
    expect(knob, isNot(arc(grey, 0.25)));
    now = 0.25;
    moves.notifyListeners();
    await tester.pump();
    expect(knob, arc(grey, 0.25));
    expect(knob, isNot(arc(amber, 0.25)));
    now = 0.75;
    moves.notifyListeners();
    await tester.pump();
    expect(knob, arc(grey, 0.5));
    expect(knob, arc(amber, 0.25));
  });
}
