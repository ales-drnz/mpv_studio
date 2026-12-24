import 'package:flutter/animation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_studio/shell/player_rise.dart';

/// Which way the phone's Now Playing goes when the finger leaves it.
void main() {
  late AnimationController progress;
  late PlayerRise rise;
  late List<String> calls;
  var closes = true;

  setUp(() {
    calls = [];
    closes = true;
    progress = AnimationController(vsync: const TestVSync());
    rise = PlayerRise(
      progress,
      open: () => calls.add('open'),
      close: () => closes ? () => calls.add('close') : null,
      settle: (v) => calls.add('settle ${(v + 0.0).toStringAsFixed(1)}'),
      changed: () => calls.add('changed'),
    )..travel = 500;
  });
  tearDown(() => progress.dispose());

  test('a finger opens it once and moves it by its share of the way', () {
    rise.dragBy(-100);
    rise.dragBy(-50);
    expect(progress.value, closeTo(0.3, 1e-9));
    expect(rise.held, isTrue);
    expect(calls, ['open', 'changed']);
  });

  test('a slow drag goes on the way it moved', () {
    rise.dragBy(-20);
    rise.release(0);
    expect(calls.last, 'settle 0.0');
    expect(rise.held, isFalse);

    progress.value = 1;
    rise.dragBy(20);
    rise.release(0);
    expect(calls.last, 'close');
  });

  test('a flick goes its own way, against the drag too', () {
    rise.dragBy(-300);
    rise.release(400);
    expect(calls.last, 'close');
    // The way down takes the velocity of the finger, once.
    expect(rise.takeVelocity(), closeTo(-0.8, 1e-9));
    expect(rise.takeVelocity(), 0);
  });

  test("a tap's jitter puts it back where it was", () {
    rise.dragBy(-3);
    rise.release(0);
    expect(calls.last, 'close');

    progress.value = 1;
    rise.dragBy(3);
    rise.release(0);
    expect(calls.last, 'settle 0.0');
  });

  test('with nothing to close it, it settles', () {
    closes = false;
    progress.value = 1;
    rise.dragBy(200);
    rise.release(0);
    expect(calls.last, 'settle 0.0');
  });

  test('a release with no drag does nothing', () {
    rise.release(900);
    expect(calls, isEmpty);
  });
}
