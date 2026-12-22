import 'package:flutter/foundation.dart';

/// How far the keys, the buttons and the gestures go at a time, as set in
/// Settings.
@immutable
class ControlSteps {
  const ControlSteps({
    this.seek = const Duration(seconds: 5),
    this.skip = const Duration(seconds: 10),
    this.volume = 5,
    this.rate = 0.1,
  });

  /// Left and Right, and the seek commands of the palette.
  final Duration seek;

  /// The skip buttons, and a double tap on the cover or the waveform.
  final Duration skip;

  /// Up and Down, in percent.
  final double volume;

  /// [ and ].
  final double rate;

  /// The steps in use: seeded from the settings at launch, and set by
  /// their rows.
  static final now = ValueNotifier<ControlSteps>(const ControlSteps());

  @override
  bool operator ==(Object other) =>
      other is ControlSteps &&
      other.seek == seek &&
      other.skip == skip &&
      other.volume == volume &&
      other.rate == rate;

  @override
  int get hashCode => Object.hash(seek, skip, volume, rate);
}
