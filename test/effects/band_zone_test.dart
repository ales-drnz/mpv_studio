import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/features/effects/band_zone.dart';
import 'package:mpv_studio/features/effects/stage_curve.dart';

void main() {
  /// The level the filter of [z] lets [hz] through at, in dB.
  double through(BandZone z, double hz, double fs) =>
      stageResponse(z.filter, fs: fs)!(hz);

  test('the edges are where the filter played is 3 dB down', () {
    final down = 10 * math.log(0.5) / math.ln10;
    for (final fs in [44100.0, 48000.0, 96000.0]) {
      for (final e in const <AudioEffect>[
        EqualizerEffect(frequency: 3200, width: 1.1, gain: 4),
        EqualizerEffect(
          frequency: 90,
          width: 2,
          widthType: EqualizerWidthType.o,
          gain: -3,
        ),
        EqualizerEffect(
          frequency: 12000,
          width: 3000,
          widthType: EqualizerWidthType.h,
          gain: 6,
        ),
        AdynamicequalizerEffect(tfrequency: 700, tqfactor: 0.8),
      ]) {
        final z = bandZone(e, fs: fs)!;
        expect(through(z, z.low!, fs), closeTo(down, 0.01), reason: '$e');
        expect(through(z, z.high!, fs), closeTo(down, 0.01), reason: '$e');
        expect(
          through(z, (z.filter as BandpassEffect).frequency, fs),
          closeTo(0, 0.01),
        );
      }
    }
  });

  test('a shelf is heard on the side it works on', () {
    final low = bandZone(const BassEffect(frequency: 120, gain: 4))!;
    expect(low.label, 'below 120 Hz');
    expect(through(low, 120, 48000), closeTo(-3.01, 0.05));
    expect(through(low, 30, 48000), closeTo(0, 0.05));
    final high = bandZone(const TrebleEffect(frequency: 8000, gain: 2))!;
    expect(high.label, 'above 8.00 kHz');
    expect(through(high, 8000, 48000), closeTo(-3.01, 0.05));
    expect(through(high, 100, 48000), lessThan(-60));
  });

  test('the band in hand of an equalizer that has several', () {
    final e = const AnequalizerEffect().withBands(const [
      AnequalizerBand(frequency: 100, bandwidth: 100, gain: 3),
      AnequalizerBand(frequency: 2000, bandwidth: 500, gain: -3),
    ], channels: 2);
    final z = bandZone(e, item: 1, fs: 48000)!;
    expect((z.filter as BandpassEffect).frequency, 2000);
    expect(z.high! - z.low!, closeTo(500, 10));
    expect(bandZone(e, item: 2), isNull);
  });

  test('a point works as far as its neighbours', () {
    final e = const FirequalizerEffect().withGainEntries(const [
      FirequalizerEntry(frequencyHz: 100, gainDb: 0),
      FirequalizerEntry(frequencyHz: 1000, gainDb: 4),
      FirequalizerEntry(frequencyHz: 4000, gainDb: 0),
    ]);
    final z = bandZone(e, item: 1)!;
    expect(z.low, closeTo(100, 0.5));
    expect(z.high, closeTo(4000, 0.5));
    expect(bandZone(e, item: 0)!.label, 'below 1.00 kHz');
    expect(bandZone(e, item: 2)!.label, 'above 1.00 kHz');
  });

  test('a stage with no bands has no zone', () {
    for (final e in const <AudioEffect>[
      AcompressorEffect(),
      TiltshelfEffect(gain: 3),
      LowpassEffect(),
      SuperequalizerEffect(),
      RawAudioEffect('volume=1'),
    ]) {
      expect(bandZone(e), isNull);
    }
  });
}
