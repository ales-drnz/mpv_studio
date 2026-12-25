import 'package:flutter/foundation.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

/// The levels of the output spectrum, renewed with the sound. Painters
/// repaint on it, so a new reading builds no widget.
class SpectrumLevels extends ChangeNotifier {
  Float32List? _bands;

  /// The levels, 0 to 1, log-spaced; null before a sound.
  Float32List? get bands => _bands;

  /// The frequency of the loudest tone, finer than the levels.
  double? get loudestHz => _loudest;
  double? _loudest;

  /// The same with no tilt: what the readings say. As [bands] at tilt 0.
  Float32List? get real => _real;
  Float32List? _real;

  /// The highest levels held, drawn as [bands] and as [real] are; null
  /// while none are.
  Float32List? get held => _held;
  Float32List? get heldReal => _heldReal;
  Float32List? _held, _heldReal;

  void set(
    Float32List bands, {
    Float32List? real,
    double? loudest,
    Float32List? held,
    Float32List? heldReal,
  }) {
    _bands = bands;
    _real = real ?? bands;
    _loudest = loudest;
    _held = held;
    _heldReal = heldReal;
    notifyListeners();
  }

  /// Hands tests the levels to draw, in place of the analysis.
  static Stream<Float32List> Function(PlayerApi player)? debugSource;
}

/// A frequency as a label says it: 20 Hz, 20 kHz, 1.5 kHz.
String spectrumHz(double f) => f >= 1000
    ? '${(f / 1000).toStringAsFixed(1).replaceFirst('.0', '')} kHz'
    : '${f.round()} Hz';
