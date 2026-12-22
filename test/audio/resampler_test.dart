import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_studio/audio/resampler.dart';

void main() {
  test('the option of each quality', () {
    expect(ResamplerSettings.standard.encode(), '');
    expect(ResamplerSettings.high.encode(), 'filter_size=128,cutoff=0.9700');
    expect(
      ResamplerSettings.maximum.encode(),
      'filter_size=256,cutoff=0.9900,filter_type=kaiser,kaiser_beta=12',
    );
  });

  test('what is written reads back the same', () {
    for (final r in [
      ResamplerSettings.standard,
      ResamplerSettings.high,
      ResamplerSettings.maximum,
      const ResamplerSettings(length: 64),
      const ResamplerSettings(cutoff: 0.9),
      const ResamplerSettings(window: ResamplerWindow.kaiser, beta: 4),
    ]) {
      expect(ResamplerSettings.parse(r.encode()), r);
    }
  });

  test('anything else is the standard filter', () {
    for (final t in ['resampler=soxr', 'filter_size=7,cutoff=0.9', 'x', '=']) {
      expect(ResamplerSettings.parse(t), ResamplerSettings.standard);
    }
    expect(
      ResamplerSettings.parse('filter_size=128,cutoff=3'),
      ResamplerSettings.standard,
    );
  });

  test('the automatic cutoff follows the length, as in mpv', () {
    double at(int l) => ResamplerSettings(length: l).effectiveCutoff;
    expect(at(16), 0.8);
    expect(at(64), closeTo(0.9097, 1e-4));
    expect(at(256), closeTo(0.9754, 1e-4));
  });
}
