import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/features/now_playing/widgets/waveform/board_wave_painter.dart';
import 'package:mpv_studio/features/now_playing/widgets/waveform/waveform_envelope.dart';
import 'package:mpv_studio/features/now_playing/widgets/waveform/waveform_shape.dart';
import 'package:mpv_studio/features/now_playing/widgets/waveform/waveform_viewport.dart';
import 'package:mpv_studio/ui/palette.dart';

/// A [bins] bin envelope over [secs] seconds, every bin set by [at].
WaveformData wave(
  int bins,
  double secs,
  (double, double, double?) Function(int i) at, {
  bool Function(int i)? filled,
  bool withRms = true,
}) {
  final min = Float32List(bins), max = Float32List(bins);
  final rms = Float32List(bins);
  final f = Uint8List(bins);
  for (var i = 0; i < bins; i++) {
    final (lo, hi, r) = at(i);
    min[i] = lo;
    max[i] = hi;
    rms[i] = r ?? double.nan;
    f[i] = (filled?.call(i) ?? true) ? 1 : 0;
  }
  return WaveformData(
    duration: Duration(microseconds: (secs * 1e6).round()),
    min: min,
    max: max,
    rms: withRms ? rms : null,
    filled: f,
  );
}

/// The outline of a shape drawn as a path.
Path outline(WaveShape shape) => (shape as WavePath).path;

void main() {
  // A quiet passage is one pixel tall, and rounding made its limits cross.
  test('a passage thinner than a pixel draws at any height', () {
    for (final level in [0.0, 1e-4, 0.0021, 0.0043]) {
      final w = wave(400, 10, (_) => (-level, level * 0.7, level / 3));
      for (var h = 40.0; h < 200; h += 0.37) {
        for (final dpr in [1.0, 1.25, 1.5, 3.0]) {
          final env = buildWaveEnvelope(
            w,
            viewStart: 0,
            visibleSecs: 10,
            width: 60,
            top: 7.3,
            height: h,
            dpr: dpr,
          );
          expect(outline(env.body!).getBounds().isFinite, isTrue);
        }
      }
    }
  });

  group('waveColumns', () {
    test('a column keeps its own min and max: no mirror, no abs', () {
      // 100 bins over 10 s, 100 px: one bin a column. Bins 40 to 59 swing
      // far up and only a little down.
      final w = wave(
        100,
        10,
        (i) => i >= 40 && i < 60 ? (-0.2, 0.8, 0.3) : (-0.05, 0.05, 0.02),
      );
      final c = waveColumns(w, viewStart: 0, visibleSecs: 10, width: 100);
      expect(c.length, 100);
      expect(c.has[50], 2);
      expect(c.hi[50], closeTo(0.8, 1e-6));
      expect(c.lo[50], closeTo(-0.2, 1e-6));
    });

    test('a column over several bins takes their extremes', () {
      // 1000 bins over 10 s in 100 px: ten bins a column. In column 3 the
      // highest peak and the lowest trough come from different bins.
      final w = wave(1000, 10, (i) {
        if (i == 33) return (-0.1, 0.9, 0.5);
        if (i == 37) return (-0.6, 0.1, 0.3);
        return (-0.01, 0.01, 0.005);
      });
      final c = waveColumns(w, viewStart: 0, visibleSecs: 10, width: 100);
      expect(c.hi[3], closeTo(0.9, 1e-6));
      expect(c.lo[3], closeTo(-0.6, 1e-6));
      expect(c.hi[2], closeTo(0.01, 1e-6));
      expect(c.lo[4], closeTo(-0.01, 1e-6));
    });

    test('the RMS of a column is the power mean of its bins', () {
      final w = wave(200, 10, (i) => (-0.5, 0.5, i.isEven ? 0.3 : 0.4));
      final c = waveColumns(w, viewStart: 0, visibleSecs: 10, width: 100);
      expect(c.rms[10], closeTo(math.sqrt((0.09 + 0.16) / 2), 1e-6));
    });

    test('one column a physical pixel', () {
      final w = wave(4000, 10, (i) => (-0.5, 0.5, 0.2));
      final c = waveColumns(
        w,
        viewStart: 0,
        visibleSecs: 10,
        width: 100,
        dpr: 2,
      );
      expect(c.length, 200);
      expect(c.columnWidth, 0.5);
    });

    test('bins not decoded yet are a baseline; outside the axis, nothing', () {
      final w = wave(100, 10, (i) => (-0.5, 0.5, 0.2), filled: (i) => i < 50);
      final c = waveColumns(w, viewStart: 0, visibleSecs: 20, width: 200);
      expect(c.has[20], 2);
      expect(c.has[70], 1);
      expect(c.has[150], 0);
    });
  });

  group('buildWaveEnvelope', () {
    // A 100 px lane, centre 50, full scale 48 px away (a 2 px margin).
    double yOf(double v) => 50 - v * 48;

    test('zoomed out the peaks follow min and max as they are', () {
      final w = wave(400, 10, (i) => (-0.2, 0.8, null), withRms: false);
      final env = buildWaveEnvelope(
        w,
        viewStart: 0,
        visibleSecs: 10,
        width: 100,
        top: 0,
        height: 100,
      );
      expect(env.perBin, isFalse);
      expect(env.body, isNull);
      expect(outline(env.peaks).contains(Offset(50, yOf(0.75))), isTrue);
      expect(outline(env.peaks).contains(Offset(50, yOf(-0.15))), isTrue);
      // A mirrored drawing would fill down to -0.8.
      expect(outline(env.peaks).contains(Offset(50, yOf(-0.5))), isFalse);
      expect(outline(env.peaks).contains(Offset(50, yOf(0.85))), isFalse);
    });

    test('full scale reaches the lane, inside its margin', () {
      final w = wave(400, 10, (i) => (-1, 1, null), withRms: false);
      final env = buildWaveEnvelope(
        w,
        viewStart: 0,
        visibleSecs: 10,
        width: 100,
        top: 0,
        height: 100,
      );
      final b = outline(env.peaks).getBounds();
      expect(b.top, closeTo(2, 1e-6));
      expect(b.bottom, closeTo(98, 1e-6));
    });

    test('the RMS body sits inside the peaks', () {
      final w = wave(400, 10, (i) => (-0.1, 0.9, 0.4));
      final env = buildWaveEnvelope(
        w,
        viewStart: 0,
        visibleSecs: 10,
        width: 100,
        top: 0,
        height: 100,
      );
      final b = outline(env.body!).getBounds();
      // Up to +0.4, but down only to the -0.1 trough.
      expect(b.top, closeTo(yOf(0.4), 1e-4));
      expect(b.bottom, closeTo(yOf(-0.1), 1e-4));
    });

    test('zoomed in, bins join in straight segments, not steps', () {
      // 10 bins over 10 s in 1000 px: 100 px a bin. Bin 4 peaks at 0.2,
      // bin 5 at 0.8; their centres are at x 450 and 550.
      final w = wave(
        10,
        10,
        (i) => (-0.1, i == 4 ? 0.2 : (i == 5 ? 0.8 : 0.1), null),
        withRms: false,
      );
      final env = buildWaveEnvelope(
        w,
        viewStart: 0,
        visibleSecs: 10,
        width: 1000,
        top: 0,
        height: 100,
      );
      expect(env.perBin, isTrue);
      // Halfway between the centres the edge is halfway, 0.5: a step
      // would be at 0.2 or 0.8 there.
      expect(outline(env.peaks).contains(Offset(500, yOf(0.45))), isTrue);
      expect(outline(env.peaks).contains(Offset(500, yOf(0.55))), isFalse);
      // At a centre, the bin's own values.
      expect(outline(env.peaks).contains(Offset(550, yOf(0.78))), isTrue);
      expect(outline(env.peaks).contains(Offset(550, yOf(-0.12))), isFalse);
    });

    test('zoomed in, bins not decoded yet break the shape', () {
      final w = wave(
        10,
        10,
        (i) => (-0.5, 0.5, null),
        filled: (i) => i != 5,
        withRms: false,
      );
      final env = buildWaveEnvelope(
        w,
        viewStart: 0,
        visibleSecs: 10,
        width: 1000,
        top: 0,
        height: 100,
      );
      expect(outline(env.peaks).contains(Offset(550, yOf(0.3))), isFalse);
      expect(outline(env.peaks).contains(Offset(450, yOf(0.3))), isTrue);
      expect(env.unknown.getBounds().left, closeTo(500, 1e-6));
      expect(env.unknown.getBounds().right, closeTo(600, 1e-6));
    });
  });

  test('the cache builds the paths once a view, not once a frame', () {
    final w = wave(400, 10, (i) => (-0.5, 0.5, 0.2));
    final cache = WaveEnvelopeCache();
    WaveEnvelope at(double start) => cache.resolve(
      w,
      viewStart: start,
      visibleSecs: 5,
      width: 100,
      top: 0,
      height: 100,
    );
    final a = at(0);
    expect(identical(at(0), a), isTrue);
    expect(cache.builds, 1);
    at(1);
    expect(cache.builds, 2);
  });

  test('a level edge of the mesh covers exactly its part of a pixel', () {
    final w = wave(400, 10, (_) => (-0.313, 0.771, null), withRms: false);
    final env = buildWaveEnvelope(
      w,
      viewStart: 0,
      visibleSecs: 10,
      width: 100,
      top: 0,
      height: 100,
      mesh: true,
    );
    final peaks = env.peaks as WaveMesh;
    // Up to 50 - 0.771 * 48 = 12.992, down to 50 + 0.313 * 48 = 65.024.
    expect(peaks.coverAt(9, 11.5), 0);
    expect(peaks.coverAt(9, 12.5), closeTo(0.008, 1e-5));
    expect(peaks.coverAt(9, 13.5), closeTo(1, 1e-5));
    expect(peaks.coverAt(9, 65.5), closeTo(0.024, 1e-5));
    expect(peaks.coverAt(9, 66.5), 0);
  });

  group('the mesh of the web looks like the path', () {
    final noise = math.Random(7);
    // Loud and ragged, with quiet stretches: bins far from their neighbours.
    final ragged = wave(2000, 60, (i) {
      final loud = i % 400 < 300 ? 1.0 : 0.03;
      final hi = loud * (0.2 + 0.8 * noise.nextDouble());
      final lo = -loud * (0.2 + 0.8 * noise.nextDouble());
      return (lo, hi, 0.4 * math.min(hi, -lo));
    }, filled: (i) => i < 900 || i > 1000);

    for (final (name, dpr, visible, from) in [
      ('zoomed out', 1.0, 60.0, 0.0),
      ('on a phone', 3.0, 60.0, 0.0),
      ('at 4K, a bin wider than a pixel', 4.5, 60.0, 0.0),
      ('zoomed in', 1.5, 4.0, 25.03),
      ('zoomed in far', 2.0, 0.4, 10.007),
    ]) {
      testWidgets(name, (tester) async {
        const size = Size(600, 120);
        // The lane starts off the pixel grid, as it can in the app.
        const top = 4.3;
        final w = (size.width * dpr).toInt(), h = (size.height * dpr).toInt();
        const ink = Color(0x73D08040);
        Future<Uint8List> draw(void Function(Canvas) paint) async {
          final rec = ui.PictureRecorder();
          final canvas = Canvas(rec)..scale(dpr);
          paint(canvas);
          final img = await rec.endRecording().toImage(w, h);
          return (await img.toByteData())!.buffer.asUint8List();
        }

        final now = buildWaveEnvelope(
          ragged,
          viewStart: from,
          visibleSecs: visible,
          width: size.width,
          top: top,
          height: size.height - top,
          dpr: dpr,
          mesh: true,
        );
        final then = buildWaveEnvelope(
          ragged,
          viewStart: from,
          visibleSecs: visible,
          width: size.width,
          top: top,
          height: size.height - top,
          dpr: dpr,
        );
        for (final (shape, path) in [
          (now.peaks, then.peaks),
          (now.body!, then.body!),
        ]) {
          final a = (await tester.runAsync(
            () => draw((c) => shape.paint(c, ink)),
          ))!;
          final b = (await tester.runAsync(
            () => draw((c) => path.paint(c, ink)),
          ))!;
          var worst = 0, sum = 0;
          for (var i = 0; i < a.length; i++) {
            final d = (a[i] - b[i]).abs();
            worst = math.max(worst, d);
            sum += d;
          }
          // The outline's own cover is rounded to an eighth or so.
          expect(worst, lessThanOrEqualTo(20));
          expect(sum / a.length, lessThan(0.15));
        }
      });
    }
  });

  for (final drawn in [true, false]) {
    testWidgets(
      'a view that stands still draws the same from its picture, ${drawn ? 'drawn' : 'worked out'}',
      (tester) async {
        WaveEnvelope.drawsStills = drawn;
        addTearDown(() => WaveEnvelope.drawsStills = kIsWasm);
        final noise = math.Random(3);
        final w = wave(2000, 60, (_) {
          final hi = noise.nextDouble();
          return (-hi / 2, hi, hi / 4);
        });
        for (final (dpr, size) in [
          (1.0, const Size(700, 90)),
          (1.5, const Size(2301, 101)),
        ]) {
          final env = buildWaveEnvelope(
            w,
            viewStart: 0,
            visibleSecs: 60,
            width: size.width,
            top: 4,
            height: size.height - 4,
            dpr: dpr,
            mesh: true,
          );
          Future<Uint8List> frame(double playedX) async {
            final rec = ui.PictureRecorder();
            paintWaveEnvelope(
              Canvas(rec)..scale(dpr),
              env,
              bounds: Rect.fromLTRB(0, 4, size.width, size.height),
              playedX: playedX,
              dpr: dpr,
              played: (
                body: const Color(0xFFFFFFFF),
                peaks: const Color(0x73FFFFFF),
              ),
              rest: (
                body: const Color(0x809098A0),
                peaks: const Color(0x389098A0),
              ),
              unknown: Paint(),
            );
            final img = await rec.endRecording().toImage(
              (size.width * dpr).ceil(),
              (size.height * dpr).ceil(),
            );
            return (await img.toByteData())!.buffer.asUint8List();
          }

          final first = (await tester.runAsync(() => frame(333.3)))!;
          for (var i = 0; i < 4; i++) {
            await tester.runAsync(() => frame(100.0 + i));
          }
          // Made between the frames.
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 600)),
          );
          expect(env.isStill, isTrue);
          final still = (await tester.runAsync(() => frame(333.3)))!;
          var worst = 0;
          for (var i = 0; i < first.length; i++) {
            worst = math.max(worst, (first[i] - still[i]).abs());
          }
          expect(worst, lessThanOrEqualTo(2), reason: 'at $dpr');
          env.dispose();
        }
      },
    );
  }

  group('painters', () {
    // A loud, asymmetric track: up to +0.9, down only to -0.1.
    final w = wave(2000, 60, (i) => (-0.1, 0.9, null), withRms: false);
    final view = const WaveformViewport(
      duration: Duration(seconds: 60),
    ).withSource(wave: w);

    Future<ByteData> render(CustomPainter p, Size size) async {
      final rec = ui.PictureRecorder();
      p.paint(Canvas(rec), size);
      final img = await rec.endRecording().toImage(
        size.width.toInt(),
        size.height.toInt(),
      );
      return (await img.toByteData())!;
    }

    int alphaAt(ByteData px, Size size, int x, int y) =>
        px.getUint8((y * size.width.toInt() + x) * 4 + 3);

    testWidgets('the board draws the high side tall and the low side short', (
      tester,
    ) async {
      const size = Size(300, 104);
      final px = (await tester.runAsync(
        () => render(
          BoardWavePainter(
            view: view,
            position: Duration.zero,
            palette: Palette.dark,
          ),
          size,
        ),
      ))!;
      // Lane from 4 to 104, centre 54, full scale 48 px.
      expect(alphaAt(px, size, 200, (54 - 0.8 * 48).round()), greaterThan(0));
      expect(alphaAt(px, size, 200, (54 + 0.5 * 48).round()), 0);
    });
  });
}
