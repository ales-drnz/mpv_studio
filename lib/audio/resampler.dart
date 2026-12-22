import 'package:flutter/foundation.dart';

/// The window a resampler's filter is cut with.
enum ResamplerWindow { blackmanNuttall, kaiser }

/// The filter libswresample converts the sample rate with, as the
/// `audio-swresample-o` option of the engine.
///
/// Measured on white noise from 44.1 to 48 kHz with the bundled engine:
/// [standard] is 6 dB down at 19 kHz and leaves images at -30 dB above
/// 22.6 kHz; [high] is flat to 21.5 kHz with images at -40 dB; [maximum]
/// is flat to 21.5 kHz with images at -83 dB.
@immutable
class ResamplerSettings {
  const ResamplerSettings({
    this.length = 16,
    this.cutoff,
    this.window = ResamplerWindow.blackmanNuttall,
    this.beta = 9,
  });

  /// The engine's own filter.
  static const standard = ResamplerSettings();
  static const high = ResamplerSettings(length: 128, cutoff: 0.97);
  static const maximum = ResamplerSettings(
    length: 256,
    cutoff: 0.99,
    window: ResamplerWindow.kaiser,
    beta: 12,
  );

  /// The lengths offered, in taps.
  static const lengths = [16, 32, 64, 128, 256];
  static const minCutoff = 0.8, maxCutoff = 0.99;
  static const minBeta = 2, maxBeta = 16;

  final int length;

  /// Where the treble ends, as a share of half the lower sample rate;
  /// null follows [length].
  final double? cutoff;
  final ResamplerWindow window;

  /// The Kaiser window's beta: higher rejects more, over a wider slope.
  final int beta;

  /// [cutoff], or what mpv picks for a filter of [length] taps
  /// (af_swresample's `1 - 6.5 / (length + 8)`, 0.8 at least).
  double get effectiveCutoff {
    final auto = 1 - 6.5 / (length + 8);
    return cutoff ?? (auto < minCutoff ? minCutoff : auto);
  }

  ResamplerSettings copyWith({
    int? length,
    double? Function()? cutoff,
    ResamplerWindow? window,
    int? beta,
  }) => ResamplerSettings(
    length: length ?? this.length,
    cutoff: cutoff == null ? this.cutoff : cutoff(),
    window: window ?? this.window,
    beta: beta ?? this.beta,
  );

  /// The option's value; empty for [standard].
  String encode() => this == standard
      ? ''
      : [
          'filter_size=$length',
          'cutoff=${effectiveCutoff.toStringAsFixed(4)}',
          if (window == ResamplerWindow.kaiser) ...[
            'filter_type=kaiser',
            'kaiser_beta=$beta',
          ],
        ].join(',');

  /// What [encode] wrote; [standard] for anything else.
  static ResamplerSettings parse(String text) {
    final values = {
      for (final part in text.split(','))
        if (part.split('=') case [final k, final v]) k: v,
    };
    final length = int.tryParse(values['filter_size'] ?? '');
    final cutoff = double.tryParse(values['cutoff'] ?? '');
    if (length == null || !lengths.contains(length)) return standard;
    if (cutoff == null || !(cutoff >= minCutoff && cutoff <= maxCutoff)) {
      return standard;
    }
    final out = ResamplerSettings(
      length: length,
      window: values['filter_type'] == 'kaiser'
          ? ResamplerWindow.kaiser
          : ResamplerWindow.blackmanNuttall,
      beta: (int.tryParse(values['kaiser_beta'] ?? '') ?? 9).clamp(
        minBeta,
        maxBeta,
      ),
    );
    return (out.effectiveCutoff - cutoff).abs() < 1e-4
        ? out
        : out.copyWith(cutoff: () => cutoff);
  }

  // The beta of another window has no effect, so it is not compared.
  int get _beta => window == ResamplerWindow.kaiser ? beta : 0;

  @override
  bool operator ==(Object other) =>
      other is ResamplerSettings &&
      other.length == length &&
      other.cutoff == cutoff &&
      other.window == window &&
      other._beta == _beta;

  @override
  int get hashCode => Object.hash(length, cutoff, window, _beta);

  @override
  String toString() => switch (this) {
    standard => 'Standard',
    high => 'High',
    maximum => 'Maximum',
    _ =>
      '$length taps, ${(effectiveCutoff * 100).toStringAsFixed(1)}%, '
          '${window == ResamplerWindow.kaiser ? 'Kaiser $beta' : 'Blackman-Nuttall'}',
  };
}
