import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/audio/spectrum.dart';
import 'package:mpv_studio/studio/engine_options_text.dart';
import 'package:mpv_studio/studio/spectrum_ranges.dart';

/// What a stored, or hand-edited, settings file is read as.
void main() {
  test('engine options leave out what is no pair', () {
    expect(readEngineOptions(null), isEmpty);
    expect(
      readEngineOptions([
        ['a', '1'],
        ['b'],
        'c',
        ['d', 2],
      ]),
      [('a', '1')],
    );
  });

  test('the editor shows the text applied while it sets the options', () {
    const options = [('a', '1'), ('b', 'x=y')];
    const text = '# mine\n\na = 1\nb=x=y';
    expect(engineOptionsText(text, options), text);
    expect(engineOptionsText(text, const [('a', '2')]), 'a=2');
    expect(engineOptionsText(null, options), 'a=1\nb=x=y');
  });

  group('the spectrum', () {
    SpectrumSettings read(
      double min,
      double max, {
      double low = 20,
      double high = 20000,
      bool chosen = true,
    }) => withUsableRanges(
      SpectrumSettings(
        minDb: min,
        maxDb: max,
        bandLowHz: low,
        bandHighHz: high,
      ),
      chosen: chosen,
    );

    test('keeps levels it can show, and drops the others whole', () {
      expect(read(-90, -20).minDb, -90);
      expect(read(-90, -20).maxDb, -20);
      expect(read(-130, -20).maxDb, kSpectrumCeilingDb);
      expect(read(-25, -20).minDb, kSpectrumFloorDb);
    });

    test('drops the old default unless it was picked', () {
      expect(read(-100, -30).maxDb, -30);
      expect(read(-100, -30, chosen: false).maxDb, kSpectrumCeilingDb);
    });

    test('keeps bands an octave apart or more', () {
      expect(read(-90, 0, low: 100, high: 200).bandLowHz, 100);
      expect(read(-90, 0, low: 100, high: 150).bandLowHz, 20);
      expect(read(-90, 0, low: 100, high: 30000).bandHighHz, 20000);
    });
  });
}
