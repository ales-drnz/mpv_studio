import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_studio/audio/dynamics.dart';

/// Holds the drawn transfer curves against the levels FFmpeg puts out,
/// measured by tool/filters/measure_levels.py.
void main() {
  final truth =
      jsonDecode(File('test/audio/dynamics_truth.json').readAsStringSync())
          as Map<String, dynamic>;
  final levels = (truth['in'] as List).cast<num>();
  for (final c in (truth['cases'] as List).cast<Map<String, dynamic>>()) {
    final p = c['p'] as Map<String, dynamic>;
    double n(String k, [double or = 0]) => (p[k] as num?)?.toDouble() ?? or;
    final double Function(double) curve;
    switch (c['engine']) {
      case 'comp':
        curve = (x) => compressorDb(
          x,
          threshold: n('threshold'),
          ratio: n('ratio'),
          knee: n('knee'),
          makeup: n('makeup'),
          levelIn: n('levelIn'),
          mix: n('mix', 1),
          upward: p['upward'] == true,
        );
      case 'gate':
        curve = (x) => gateDb(
          x,
          threshold: n('threshold'),
          ratio: n('ratio'),
          knee: n('knee'),
          range: n('range'),
          makeup: n('makeup'),
          rms: p['rms'] == true,
        );
      case 'limit':
        curve = (x) => limiterDb(
          x,
          limit: n('limit'),
          level: p['level'] == true,
          levelIn: n('levelIn'),
          levelOut: n('levelOut'),
        );
      case 'compand':
        curve = CompandCurve(
          [
            for (final q in (p['points'] as List).cast<List<dynamic>>())
              ((q[0] as num).toDouble(), (q[1] as num).toDouble()),
          ],
          softKnee: n('softKnee', 0.01),
          gain: n('gain'),
        ).out;
      default:
        curve = (x) =>
            20 *
            math.log(
              softClip(
                math.pow(10, x / 20).toDouble(),
                type: p['type'] as String,
                threshold: n('threshold'),
                output: n('output'),
                param: n('param'),
              ),
            ) /
            math.ln10;
    }
    test('${c['engine']}: ${c['af']}', () {
      final off = <String>[];
      for (final (i, x) in levels.indexed) {
        final want = ((c['out'] as List)[i] as num).toDouble();
        final got = curve(x.toDouble());
        if ((got - want).abs() > 0.12) {
          off.add('$x dB: ${got.toStringAsFixed(2)} for $want');
        }
      }
      expect(off, isEmpty);
    });
  }
}
