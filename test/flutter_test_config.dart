import 'dart:async';

import 'package:mpv_studio/features/now_playing/widgets/spectrum_levels.dart';

/// The fakes hand over a spectrum ready to draw; the analysis itself has
/// its own tests, which clear this.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  SpectrumLevels.debugSource = (player) =>
      player.stream.fft.map((frame) => frame.bands);
  await testMain();
}
