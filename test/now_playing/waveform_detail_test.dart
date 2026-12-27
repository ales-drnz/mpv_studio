import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/features/now_playing/widgets/waveform/board_wave_painter.dart';
import 'package:mpv_studio/features/now_playing/widgets/waveform/waveform_detail.dart';
import 'package:mpv_studio/features/now_playing/widgets/waveform/waveform_envelope.dart';
import 'package:mpv_studio/features/now_playing/widgets/waveform/waveform_samples.dart';
import 'package:mpv_studio/features/now_playing/widgets/waveform/waveform_viewport.dart';
import 'package:mpv_studio/ui/palette.dart';

import 'signal_samples.dart';

const _rate = 44100;
const _size = Size(400, 100);
const _dpr = 2.0;
final _w = (_size.width * _dpr).round(), _h = (_size.height * _dpr).round();

/// [secs] of beats over a low tone, with some noise.
Float32List _music(int secs) {
  final noise = math.Random(4);
  return Float32List.fromList([
    for (var n = 0; n < secs * _rate; n++)
      0.35 * math.sin(n / 60) +
          0.4 * math.exp(-(n % 22050) / 3000) * math.sin(n / 9) +
          0.04 * (noise.nextDouble() - 0.5),
  ]);
}

WaveformViewport _view(
  SignalSamples samples,
  double window, {
  double at = 10,
  WaveformData? wave,
  double? headAt,
}) {
  final secs = samples.signal.length / _rate;
  return WaveformViewport(
    duration: Duration(microseconds: (secs * 1e6).round()),
    wave: wave,
    windowSeconds: window,
    viewStart: at,
    narrowest: 0.0001,
    headAt: headAt,
  );
}

Future<Uint8List> _draw(
  WidgetTester tester,
  WaveformViewport view,
  WaveformSamples? samples, {
  WaveEnvelopeCache? cache,
}) async {
  final kept = cache ?? WaveEnvelopeCache();
  final bytes = await tester.runAsync(() async {
    final recorder = ui.PictureRecorder();
    BoardWavePainter(
      view: view,
      position: Duration.zero,
      palette: Palette.dark,
      dpr: _dpr,
      samples: samples,
      cache: kept,
    ).paint(Canvas(recorder)..scale(_dpr), _size);
    final picture = recorder.endRecording();
    final image = await picture.toImage(_w, _h);
    final data = await image.toByteData();
    image.dispose();
    picture.dispose();
    return data!.buffer.asUint8List();
  });
  if (cache == null) kept.dispose();
  return bytes!;
}

/// A track known to its end, whose first sample is not at its start.
class _Short extends SignalSamples {
  _Short(super.signal) : super(originSecs: 10 / _rate);

  @override
  int get length => signal.length;
}

/// Notes the rectangles drawn.
class _Rects implements Canvas {
  final rects = <Rect>[];

  @override
  void drawRect(Rect rect, Paint paint) => rects.add(rect);

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

int _alpha(Uint8List px, int x, int y) => px[(y * _w + x) * 4 + 3];

/// The lane from 4 down to 100 logical pixels: its middle and full scale.
const double _mid = 52, _half = 46;

void main() {
  final samples = SignalSamples(_music(30));
  final wave = samples.overview();

  testWidgets('without use of the samples the overview draws as ever', (
    tester,
  ) async {
    final fine = samples.overview(bins: 60000);
    final waiting = SignalSamples(samples.signal)..state = SamplesState.waiting;
    final none = SignalSamples(samples.signal)
      ..state = SamplesState.unavailable;
    for (final (name, view, given) in [
      ('bins finer than a pixel', _view(samples, 30, wave: fine), samples),
      ('the track opens', _view(samples, 5, wave: wave), waiting),
      ('no samples to be had', _view(samples, 5, wave: wave), none),
    ]) {
      expect(
        await _draw(tester, view, given),
        await _draw(tester, view, null),
        reason: name,
      );
    }
  });

  testWidgets('nothing appears at once between the whole track and a sample', (
    tester,
  ) async {
    final cache = WaveEnvelopeCache();
    addTearDown(cache.dispose);
    Uint8List? last;
    final steps = <double>[];
    for (var window = 29.0; window > 32 / _rate; window /= 1.01) {
      final view = _view(
        samples,
        window,
        at: 12.3456 - window * 0.4,
        wave: wave,
        headAt: 0.4,
      );
      final now = await _draw(tester, view, samples, cache: cache);
      if (last != null) {
        var sum = 0;
        for (var i = 3; i < now.length; i += 4) {
          sum += (now[i] - last[i]).abs();
        }
        steps.add(sum / (_w * _h));
      }
      last = now;
    }
    // Each step of the zoom changes the picture as much as those around it.
    for (var i = 4; i < steps.length - 4; i++) {
      final around = steps.sublist(i - 4, i + 5)..sort();
      expect(steps[i], lessThan(1.8 * around[4] + 0.3), reason: 'step $i');
    }
  });

  testWidgets('a view that runs draws as one that was just opened', (
    tester,
  ) async {
    final cache = WaveEnvelopeCache();
    addTearDown(cache.dispose);
    for (final at in [10.0, 10.016, 10.033, 10.021, 12.7, 12.7]) {
      final view = _view(samples, 2, at: at, wave: wave);
      expect(
        await _draw(tester, view, samples, cache: cache),
        await _draw(tester, view, samples),
        reason: 'at $at',
      );
    }
  });

  testWidgets('the columns keep their samples while the view runs', (
    tester,
  ) async {
    // 40 samples a pixel, on by 3 pixels and a bit.
    const window = 40 * 800 / _rate, pixel = window / 800;
    final a = await _draw(tester, _view(samples, window), samples);
    final b = await _draw(
      tester,
      _view(samples, window, at: 10 + 3.2 * pixel),
      samples,
    );
    for (var x = 100; x < 700; x += 7) {
      // The grid is on a grid of its own.
      if (_alpha(b, x, 9) > 0 || _alpha(a, x + 3, 9) > 0) continue;
      for (var y = 10; y < _h - 10; y += 3) {
        expect(_alpha(b, x, y), _alpha(a, x + 3, y));
      }
    }
  });

  testWidgets('dots stand on the curve, each where its sample is', (
    tester,
  ) async {
    const window = 32 / _rate;
    final view = _view(samples, window);
    final cache = WaveEnvelopeCache();
    addTearDown(cache.dispose);
    final px = await _draw(tester, view, samples, cache: cache);
    final detail = cache.detailOf(samples);
    for (var i = 1; i < 32; i++) {
      final number = 10 * _rate + i;
      final x = i * _size.width / 32;
      // Anywhere nearer to it than to its neighbours.
      for (final off in [-6.0, 0.0, 6.0]) {
        final found = detail.sampleAt(x + off)!;
        expect(found.number, number);
        expect(found.value, samples.signal[number]);
        expect(found.at.dx, closeTo(x, 1e-3));
        expect(
          found.at.dy,
          closeTo(_mid - samples.signal[number] * _half, 1e-3),
        );
      }
      final at = detail.sampleAt(x)!.at * _dpr;
      expect(_alpha(px, at.dx.floor(), at.dy.floor()), greaterThan(200));
    }
  });

  testWidgets('the peak between two samples shows', (tester) async {
    // A quarter of the rate, its samples all at 0.707 of its peaks.
    final tone = SignalSamples(
      Float32List.fromList([
        for (var n = 0; n < _rate; n++)
          0.9 * math.sin(math.pi / 2 * n + math.pi / 4),
      ]),
    );
    final px = await _draw(tester, _view(tone, 40 / _rate, at: 0.5), tone);
    var top = _h;
    for (var x = 100; x < _w - 100; x++) {
      for (var y = 10; y < top; y++) {
        if (_alpha(px, x, y) > 128) top = y;
      }
    }
    final peak = (_mid - 0.9 * _half - WaveDetail.line / 2) * _dpr;
    expect(top, closeTo(peak, 1.5));
  });

  testWidgets('what is played and what is not part at the playhead', (
    tester,
  ) async {
    const window = 32 / _rate;
    final view = _view(samples, window, headAt: 0.5);
    final cache = WaveEnvelopeCache();
    addTearDown(cache.dispose);
    final px = await _draw(tester, view, samples, cache: cache);
    final detail = cache.detailOf(samples);
    final faint = Palette.dark.fgFaint, accent = Palette.dark.accent;
    for (var i = 2; i < 31; i++) {
      if (i == 16) continue;
      final at = detail.sampleAt(i * _size.width / 32)!.at * _dpr;
      final p = (at.dy.floor() * _w + at.dx.floor()) * 4;
      final want = i < 16 ? accent : faint;
      expect(px[p], closeTo(want.r * 255, 4), reason: 'sample $i');
    }
  });

  testWidgets('samples not read yet: the overview, or a bare line', (
    tester,
  ) async {
    final part = SignalSamples(samples.signal);
    const middle = 12 * _rate;
    part.missing = (n) => n >= middle;
    // Bins of 16 pixels stand in for them, and look as they always do.
    final near = _view(samples, 0.75, at: 12.1, wave: wave);
    final stand = await _draw(tester, near, part);
    final before = await _draw(tester, near, null);
    var off = 0;
    for (var i = 3; i < stand.length; i += 4) {
      off += (stand[i] - before[i]).abs();
    }
    expect(off / (_w * _h), lessThan(1));

    // Bins of 200 say nothing: a line at zero after the samples.
    final close = _view(samples, 0.06, at: 11.97, wave: wave);
    final px = await _draw(tester, close, part);
    for (var x = _w ~/ 2 + 60; x < _w; x += 9) {
      for (var y = 10; y < _h; y++) {
        // The grid runs over the whole height.
        if (_alpha(px, x, 9) > 0) continue;
        final onLine = (y + 0.5 - _mid * _dpr).abs() < 1;
        expect(_alpha(px, x, y) > 0, onLine, reason: '$x, $y');
      }
    }
  });

  testWidgets('a file with samples that are no numbers draws', (tester) async {
    final broken = SignalSamples(
      Float32List.fromList(samples.signal.sublist(0, _rate * 2)),
    );
    for (final n in [22050, 22052, 22060]) {
      broken.signal[n] = [double.nan, double.infinity, -1e30][n % 3];
    }
    for (final window in [40 / _rate, 300 / _rate, 0.01, 0.03]) {
      final view = _view(broken, window, at: 0.5 - window / 3);
      final px = await _draw(tester, view, broken);
      expect(px.any((v) => v != 0), isTrue);
    }
  });

  testWidgets('the curve is defined up to both ends of the track', (
    tester,
  ) async {
    final short = SignalSamples(Float32List(100)..fillRange(0, 100, 0.5));
    final cache = WaveEnvelopeCache();
    addTearDown(cache.dispose);
    final view = _view(short, 100 / _rate, at: 0);
    await _draw(tester, view, short, cache: cache);
    final detail = cache.detailOf(short);
    expect(detail.sampleAt(0)!.value, 0.5);
    expect(detail.sampleAt(_size.width)!.value, 0);
  });

  testWidgets('there is no sample to point at outside the track', (
    tester,
  ) async {
    final late = _Short(Float32List(20)..fillRange(0, 20, 0.5));
    final cache = WaveEnvelopeCache();
    addTearDown(cache.dispose);
    // The first one comes 10 samples into the track.
    final view = WaveformViewport(
      duration: const Duration(seconds: 1),
      windowSeconds: 40 / _rate,
      narrowest: 0.0001,
    );
    await _draw(tester, view, late, cache: cache);
    final detail = cache.detailOf(late);
    double x(int n) => (n + 10.0) * 10;
    expect(detail.sampleAt(x(-2)), isNull);
    expect(detail.sampleAt(x(0))!.value, 0.5);
    expect(detail.sampleAt(x(19))!.value, 0.5);
    expect(detail.sampleAt(x(22)), isNull);
  });

  test('a loop far wider than the view is drawn within it', () {
    const window = 32 / _rate;
    final painter = BoardWavePainter(
      view: _view(samples, window),
      position: const Duration(seconds: 10),
      palette: Palette.dark,
      abA: Duration.zero,
      abB: const Duration(seconds: 30),
    );
    final canvas = _Rects();
    painter.paint(canvas, _size);
    for (final r in canvas.rects) {
      expect(r.left, greaterThanOrEqualTo(-1), reason: '$r');
      expect(r.right, lessThanOrEqualTo(_size.width + 1), reason: '$r');
    }
  });

  testWidgets('a still view makes its shapes once', (tester) async {
    final cache = WaveEnvelopeCache();
    addTearDown(cache.dispose);
    final changing = SignalSamples(samples.signal);
    final detail = cache.detailOf(changing);
    for (var i = 0; i < 3; i++) {
      final view = _view(changing, 1, headAt: 0.3 + i / 10);
      await _draw(tester, view, changing, cache: cache);
    }
    expect(detail.builds, 1);
    changing.changed();
    await _draw(tester, _view(changing, 1), changing, cache: cache);
    expect(detail.builds, 2);
  });

  test('times get the decimals that tell them apart', () {
    const at = Duration(minutes: 1, seconds: 23, microseconds: 456789);
    expect(formatDurationMs(at), '1:23.456');
    expect(formatDurationMs(at, decimals: 6), '1:23.456789');
    // 5 s, 100 ms and 32 samples over 1200 pixels.
    expect(decimalsAt(1200 / 5), 3);
    expect(decimalsAt(1200 / 0.1), 5);
    expect(decimalsAt(1200 * 44100 / 32), 6);
  });
}
