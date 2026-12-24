import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_studio/ui/widgets/controls/slider_track.dart';

/// The arithmetic of the sliders: where a value sits, what it snaps to
/// and how far a step goes.
void main() {
  const speed = SliderTrack(min: 0.25, max: 4, scale: SliderScale.log);

  test('a log track puts even ratios at even distances', () {
    expect(speed.at(1), closeTo(0.5, 1e-9));
    expect(speed.at(2), closeTo(0.75, 1e-9));
    expect(speed.valueAt(0.25), closeTo(0.5, 1e-9));
  });

  test('outside the track is its nearest end', () {
    expect(speed.at(9), 1);
    expect(speed.at(0), 0);
    expect(speed.valueAt(1.2), closeTo(4, 1e-9));
    expect(const SliderTrack(min: 3, max: 3).at(3), 0);
  });

  test('a log scale from zero falls back to a linear one', () {
    const t = SliderTrack(min: 0, max: 10, scale: SliderScale.log);
    expect(t.at(5), 0.5);
    expect(t.valueAt(0.5), 5);
  });

  test('divisions snap along the track, evenly on either scale', () {
    const linear = SliderTrack(min: 0, max: 10, divisions: 4);
    expect(linear.snap(3.1), 2.5);
    const log = SliderTrack(
      min: 1,
      max: 16,
      scale: SliderScale.log,
      divisions: 4,
    );
    expect(log.snap(5), closeTo(4, 1e-9));
  });

  test('a step is a division, the step given, or a round hundredth', () {
    expect(const SliderTrack(min: 0, max: 10, divisions: 5).stepped(4, 1), 6);
    expect(const SliderTrack(min: 0, max: 10, step: 0.5).stepped(4, -1), 3.5);
    // A hundredth of 130 is 1.3: 2 is the round one above it.
    expect(const SliderTrack(min: 0, max: 130).stepped(50, 1), 52);
    expect(
      const SliderTrack(min: 0, max: 1, step: 0.1).stepped(0.2, 1, fine: true),
      0.21,
    );
    expect(const SliderTrack(min: 0, max: 10, step: 4).stepped(9, 1), 10);
  });

  group('a settings row', () {
    test('keeps to even steps of value from the minimum', () {
      const t = SliderTrack(min: -96, max: 12, step: 0.5);
      expect(t.rowValueAt(0.5), -42);
      expect(t.rowValueAt(0.501), -42);
      expect(t.rowStepped(-1, 1), -0.5);
      expect(t.rowStepped(-1, 1, fine: true), closeTo(-0.95, 1e-9));
      expect(t.rowStepped(12, 1), 12);
    });

    test('steps a hundredth of a range with no step of its own', () {
      expect(const SliderTrack(min: 0, max: 50).rowStepped(10, 1), 10.5);
    });

    test('never steps past the ends of a log track', () {
      expect(speed.rowStepped(4, 1), closeTo(4, 1e-9));
      expect(speed.rowStepped(0.25, -1), closeTo(0.25, 1e-9));
      expect(speed.rowStepped(1, 1), closeTo(1.057, 0.001));
    });
  });
}
