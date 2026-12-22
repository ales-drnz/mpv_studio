import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_studio/audio/filter_response.dart';

/// Holds the drawn curves against what FFmpeg does, measured by
/// tool/filters/measure_responses.py.
void main() {
  final truth =
      jsonDecode(File('test/audio/filter_truth.json').readAsStringSync())
          as Map<String, dynamic>;
  for (final c in (truth['cases'] as List).cast<Map<String, dynamic>>()) {
    final p = c['p'] as Map<String, dynamic>;
    final fs = (c['fs'] as num).toDouble();
    double n(String k, [double or = 0]) => (p[k] as num?)?.toDouble() ?? or;
    double Function(double)? curve, cross;
    double Function(double) db(Response r) =>
        (hz) => cxDb(r(hz));
    switch (c['engine']) {
      case 'biquad':
        final kind = BiquadKind.values.byName(c['kind'] as String);
        final gains = kind.index <= BiquadKind.highshelf.index;
        curve = db(
          biquadResponse(
            kind,
            fs: fs,
            frequency: n('f'),
            gain: n('g'),
            width: n(
              'w',
              gains
                  ? 0.5
                  : kind == BiquadKind.lowpass || kind == BiquadKind.highpass
                  ? 0.707
                  : 0.5,
            ),
            widthType: p['t'] as String? ?? 'q',
            poles: n('p', 2).toInt(),
            mix: n('m', 1),
            normalize: n('n') == 1,
            csg: n('csg') == 1,
            zeroPhase: n('b') > 0,
            zdf: p['a'] == 'zdf',
          )!,
        );
      case 'emphasis':
        curve = db(
          emphasisResponse(
            type: p['type'] as String,
            production: p['production'] as bool,
            fs: fs,
          )!,
        );
      case 'raw':
        List<double> list(String k) => [
          for (final v in p[k] as List) (v as num).toDouble(),
        ];
        curve = db(
          rawBiquadResponse(fs: fs, b: list('b'), a: list('a'), mix: n('mix'))!,
        );
      case 'fir':
        final entries = [
          for (final v in p['entries'] as List)
            (((v as List)[0] as num).toDouble(), (v[1] as num).toDouble()),
        ];
        curve = (hz) => firEntriesDb(entries, hz);
      case 'dynamic':
        curve = db(
          dynamicEqResponse(
            shape: p['shape'] as String,
            fs: fs,
            frequency: n('frequency'),
            q: n('q'),
            amount: n('amount'),
          )!,
        );
      case 'cut':
        curve = db(
          cutResponse(
            high: p['high'] as bool,
            fs: fs,
            cutoff: n('cutoff'),
            order: n('order').toInt(),
          )!,
        );
      case 'band':
        curve = db(
          superBandResponse(
            stop: p['stop'] as bool,
            fs: fs,
            center: n('center'),
            q: n('q'),
            order: n('order').toInt(),
          )!,
        );
      case 'crossfeed':
        final r = crossfeedResponse(
          fs: fs,
          strength: n('strength'),
          range: n('range'),
          slope: 0.5,
          levelIn: 0.9,
          levelOut: 1,
        );
        curve = db(r.direct);
        cross = db(r.cross);
      case 'crystalizer':
        curve = db(crystalizerResponse(fs: fs, i: n('i')));
      case 'superequalizer':
        curve = db(
          superequalizerResponse(
            fs: fs,
            gains: [for (final g in p['gains'] as List) (g as num).toDouble()],
          ),
        );
      case 'anequalizer':
        curve = aneqBandDb(
          fs: fs,
          frequency: n('f'),
          width: n('w'),
          gain: n('g'),
          shape: AneqShape.values[n('t').toInt()],
        );
      case 'tilt':
        curve = db(
          tiltResponse(
            fs: fs,
            freq: n('freq'),
            slope: n('slope'),
            width: n('width'),
            order: n('order').toInt(),
          )!,
        );
      case 'subboost':
        curve = db(
          subboostResponse(
            fs: fs,
            cutoff: n('cutoff'),
            slope: n('slope'),
            boost: n('boost'),
            dry: n('dry'),
            wet: n('wet'),
            feedback: n('feedback'),
            decay: n('decay'),
            delayMs: n('delay'),
          )!,
        );
    }
    test('${c['af']} at ${fs.round()} Hz', () {
      final freqs = (c['f'] as List).cast<num>();
      void hold(double Function(double) drawn, List<dynamic> real, String of) {
        final off = <String>[];
        for (final (i, f) in freqs.indexed) {
          final want = (real[i] as num).toDouble();
          final got = drawn(f.toDouble());
          // Under -70 dB both are silence.
          final far = (math.max(got, -70) - math.max(want, -70)).abs();
          // asubboost nears its full boost, and is drawn at it.
          if (far > (c['engine'] == 'subboost' ? 0.35 : 0.15)) {
            off.add('$f Hz: ${got.toStringAsFixed(2)} for $want');
          }
        }
        expect(off, isEmpty, reason: of);
      }

      hold(curve!, c['db'] as List, 'curve');
      if (cross != null) hold(cross, c['cross'] as List, 'cross');
    });
  }
}
