import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../audio/spectrum.dart';

/// [stored] with ranges the spectrum's settings can show: one of a
/// hand-edited blob falls back whole.
///
/// The level runs from -120 at least to 0 at most, 10 dB apart or more.
/// The old default, -100 to -30, cut off all above -30 dB: it goes too,
/// unless [chosen] says it was picked since the scale runs to 0 dBFS.
SpectrumSettings withUsableRanges(
  SpectrumSettings stored, {
  required bool chosen,
}) {
  final SpectrumSettings(:minDb, :maxDb, :bandLowHz, :bandHighHz) = stored;
  final old = minDb == -100 && maxDb == -30 && !chosen;
  final levels = !old && minDb >= -120 && maxDb <= 0 && maxDb - minDb >= 10;
  final bands =
      bandLowHz >= 10 && bandHighHz <= 24000 && bandHighHz >= bandLowHz * 2;
  return stored.copyWith(
    bandLowHz: bands ? bandLowHz : 20,
    bandHighHz: bands ? bandHighHz : 20000,
    minDb: levels ? minDb : kSpectrumFloorDb,
    maxDb: levels ? maxDb : kSpectrumCeilingDb,
  );
}
