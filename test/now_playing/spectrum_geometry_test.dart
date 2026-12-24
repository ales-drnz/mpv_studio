import 'dart:typed_data';

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/features/now_playing/widgets/meter_figures.dart';
import 'package:mpv_studio/features/now_playing/widgets/spectrum_geometry.dart';

void main() {
  final spec = SpectrumSettings.defaults.copyWith(
    bandLowHz: 20,
    bandHighHz: 20000,
    minDb: -90,
    maxDb: 0,
  );
  SpectrumGeometry geometry([double height = 204]) =>
      SpectrumGeometry(Size(334, height), spec);

  test('the frequencies run on a log axis, there and back', () {
    final g = geometry();
    expect(g.fx(20), closeTo(34, 1e-9));
    expect(g.fx(20000), closeTo(334, 1e-9));
    expect(g.fx(200), closeTo(134, 1e-9));
    expect(g.freqAt(134), closeTo(200, 1e-9));
    // Outside the plot it reads the edges.
    expect(g.freqAt(0), closeTo(20, 1e-9));
    expect(g.freqAt(900), closeTo(20000, 1e-6));
  });

  test('the levels run from the ceiling down to the floor', () {
    final g = geometry();
    expect(g.fy(0), 6);
    expect(g.fy(-90), g.bottom);
    expect(g.yOf(1), 6);
    expect(g.yOf(0), g.bottom);
  });

  test('a lower plot marks fewer levels', () {
    expect(geometry(400).marks.take(3), [0, -6, -12]);
    expect(geometry(204).marks.take(3), [0, -12, -24]);
    expect(geometry(70).marks, [0, -48]);
  });

  test('it reads the loudest band, or the point under the pointer', () {
    final g = geometry();
    final bands = Float32List.fromList([0, 0.5, 1, 0.5]);
    expect(g.reading(null, null), isNull);
    final (f, db) = g.reading(bands, null)!;
    // The middle of the third of four bands over three decades.
    expect(f, closeTo(1500, 50));
    expect(db, 0);
    // The analysis knows the tone finer than the bands.
    expect(g.reading(bands, null, 1234)!.$1, 1234);
    // Half way between the second and the third.
    final at = (g.xOf(1, 4) + g.xOf(2, 4)) / 2;
    expect(g.reading(bands, Offset(at, 0))!.$2, closeTo(-22.5, 1e-6));
  });

  test('levels in figures and in words', () {
    expect(levelFigure(null), '−∞');
    expect(levelFigure(-20), '−20.0');
    expect(levelFigure(-0.04), '0.0');
    expect(levelFigure(1.58), '+1.6');
    expect(levelInWords(-60), 'silent');
    expect(levelInWords(-19), '-18 dB');
    expect(signed(-14.04), '−14.0');
  });
}
