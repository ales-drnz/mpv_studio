import '../../../ui/meter_scale.dart';

// How the meters write what they read, for the eye and for a screen
// reader.

/// A value to a tenth, with a true minus sign.
String signed(double v) => '${v < 0 ? '−' : ''}${v.abs().toStringAsFixed(1)}';

/// A level in figures, to a tenth, with its sign over full scale.
String levelFigure(double? db) => db == null
    ? '−∞'
    : db >= 0.05
    ? '+${db.toStringAsFixed(1)}'
    : db > -0.05
    ? '0.0'
    : signed(db);

/// A level for screen readers, in 6 dB steps so the value does not change
/// on every frame.
String levelInWords(double db) =>
    db <= kMeterFloor ? 'silent' : '${(db / 6).round() * 6} dB';
