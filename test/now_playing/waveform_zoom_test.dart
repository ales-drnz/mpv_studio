import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_studio/features/now_playing/widgets/waveform/waveform_zoom.dart';

void main() {
  test('the factor is short at every zoom', () {
    final said = {
      1.0: '×1.0',
      99.9: '×99.9',
      99.96: '×100',
      240.4: '×240',
      999.7: '×1.0k',
      4200.0: '×4.2k',
      9960.0: '×10k',
      240000.0: '×240k',
      999800.0: '×1.0M',
      21000000.0: '×21M',
    };
    said.forEach((f, text) => expect(formatZoom(f), text));
    expect(formatZoom(double.infinity), '×1.0');
  });

  test('a time has the decimals that tell it from the next pixel', () {
    const at = Duration(minutes: 1, seconds: 23, microseconds: 456789);
    expect(formatPoint(at, 1), '1:23');
    expect(formatPoint(at, 0.01), '1:23.46');
    expect(formatPoint(at, 1e-3), '1:23.457');
    expect(formatPoint(at, 1e-4), '1:23.4568');
    expect(formatPoint(at, 1e-7), '1:23.456789');
    expect(formatPoint(at, 1, least: 3), '1:23.457');
    expect(
      formatPoint(const Duration(seconds: 59, milliseconds: 999), 0.1),
      '1:00.0',
    );
  });

  test('a zoom goes by the same share in the same time, and ends exactly', () {
    final zoom = ZoomGlide(from: 100, to: 60, shareFrom: 0.2, shareTo: 0.5);
    expect(zoom.window, 100);
    expect(zoom.seconds, 0.2);
    var last = 100.0;
    for (var i = 0; i < 13; i++) {
      zoom.pass(1 / 60);
      expect(zoom.window, lessThanOrEqualTo(last));
      last = zoom.window;
    }
    expect(zoom.done, isTrue);
    expect(zoom.window, 60);
    expect(zoom.share, 0.5);
    // From a whole track to its samples it takes longer.
    final long = ZoomGlide(from: 300, to: 7e-4, shareFrom: 0, shareTo: 0.5);
    expect(long.seconds, inInclusiveRange(0.7, 0.9));
  });
}
