import 'package:flutter/foundation.dart';

import 'spectrum.dart';

/// The pictures of the sound that Now Playing has one card for.
enum SoundView {
  spectrum('Spectrum'),
  spectrogram('Spectrogram'),
  stereo('Stereo'),
  loudness('Loudness');

  const SoundView(this.label);
  final String label;
}

/// Which picture the card shows, and how each is drawn.
@immutable
class OutputView {
  const OutputView({
    this.shown = SoundView.spectrum,
    this.tilt = SpectrumTilt.fourHalf,
    this.hold = true,
    this.linear = false,
  });

  final SoundView shown;

  /// How much the spectrum is tilted around 1 kHz.
  final SpectrumTilt tilt;

  /// Whether the spectrum keeps its highest levels.
  final bool hold;

  /// Whether the spectrogram's frequencies are evenly spaced.
  final bool linear;

  OutputView copyWith({
    SoundView? shown,
    SpectrumTilt? tilt,
    bool? hold,
    bool? linear,
  }) => OutputView(
    shown: shown ?? this.shown,
    tilt: tilt ?? this.tilt,
    hold: hold ?? this.hold,
    linear: linear ?? this.linear,
  );

  @override
  bool operator ==(Object other) =>
      other is OutputView &&
      other.shown == shown &&
      other.tilt == tilt &&
      other.hold == hold &&
      other.linear == linear;

  @override
  int get hashCode => Object.hash(shown, tilt, hold, linear);
}
