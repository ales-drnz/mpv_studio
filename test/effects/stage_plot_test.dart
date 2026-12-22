import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/features/effects/board/stage_plot.dart';

/// Holds the drawn oscillators, echoes and shapes against what FFmpeg
/// does, measured by tool/filters/measure_shapes.py.
void main() {
  // The stages measured, in the order of the tool's list.
  const stages = <AudioEffect>[
    TremoloEffect(f: 5, d: 0.5),
    TremoloEffect(f: 2, d: 0.9),
    ApulsatorEffect(),
    ApulsatorEffect(mode: ApulsatorMode.triangle, amount: 0.6, offsetR: 0.25),
    ApulsatorEffect(
      mode: ApulsatorMode.square,
      timing: ApulsatorTiming.ms,
      ms: 400,
    ),
    ApulsatorEffect(
      mode: ApulsatorMode.sawup,
      timing: ApulsatorTiming.bpm,
      bpm: 120,
      width: 1.5,
    ),
    ApulsatorEffect(mode: ApulsatorMode.sawdown, hz: 1, width: 0.5),
    VibratoEffect(f: 5, d: 0.5),
    FlangerEffect(delay: 2, depth: 4, width: 100, speed: 1, phase: 25),
    FlangerEffect(
      depth: 6,
      width: 100,
      speed: 2,
      phase: 0,
      shape: FlangerType.triangular,
    ),
    AechoEffect(inGain: 0.8, outGain: 0.5, delays: '60|250', decays: '0.5|0.3'),
    AcontrastEffect(contrast: 33),
    AcontrastEffect(contrast: 90),
  ];
  final truth =
      (jsonDecode(File('test/audio/shapes_truth.json').readAsStringSync())
              as List)
          .cast<Map<String, dynamic>>();
  List<double> of(Map<String, dynamic> c, String k) => [
    for (final v in c[k] as List) (v as num).toDouble(),
  ];
  for (final (i, c) in truth.indexed) {
    test('${c['af']}', () {
      final plot = stagePlot(stages[i])!;
      final at = of(c, 'at');
      if (c['kind'] == 'taps') {
        final level = of(c, 'level');
        expect(plot.taps.length, at.length);
        for (final (k, t) in plot.taps.indexed) {
          expect(t.at, closeTo(at[k], 0.03));
          expect(t.level, closeTo(level[k], 0.002));
        }
        return;
      }
      final near = switch (c['kind']) {
        'gain' => 1.0,
        // FFmpeg's delay lines work in whole samples.
        'delay' => 0.05,
        _ => 0.002,
      };
      void hold(double Function(double) f, List<double> real, String side) {
        final off = [
          for (final (k, x) in at.indexed)
            if ((f(x) - real[k]).abs() > near)
              '$x: ${f(x).toStringAsFixed(3)} for ${real[k]}',
        ];
        expect(off, isEmpty, reason: side);
      }

      hold(plot.lines.first, of(c, 'left'), 'left');
      if (c.containsKey('right')) {
        hold(plot.lines.last, of(c, 'right'), 'right');
      }
    });
  }
}
