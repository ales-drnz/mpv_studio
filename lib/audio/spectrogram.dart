import 'dart:math' as math;

import 'package:flutter/foundation.dart';

/// The levels of the sound heard, a column every [step] and a row for
/// each frequency, high at the top: what a spectrogram draws, unsmoothed.
///
/// A level is a byte, half a dB a step from −127 dBFS; [none] where
/// nothing was measured.
class Spectrogram extends ChangeNotifier {
  Spectrogram({this.columns = 800, this.rows = 512})
    : log = Uint8List(columns * rows)..fillRange(0, columns * rows, none),
      linear = Uint8List(columns * rows)..fillRange(0, columns * rows, none);

  static const Duration step = Duration(milliseconds: 40);
  static const int none = 255;

  /// How wide a break is, in columns.
  static const int gapColumns = 5;

  final int columns, rows;

  /// The two frequency scales, column after column in a ring.
  final Uint8List log, linear;

  /// How many columns there were since the start: column c is at
  /// c % [columns] of the ring.
  int get end => _end;
  int _end = 0;

  /// The oldest column still held.
  int get start => math.max(_first, _end - columns);
  int _first = 0;

  static int byteOf(double db) =>
      !(db > -127) ? 0 : math.min(254, ((db + 127) * 2).round());
  static double dbOf(int byte) => byte / 2 - 127;

  late final _log = Float64List(rows), _linear = Float64List(rows);
  bool _fresh = false;
  double _waiting = 0;

  /// The first column of each break still held.
  final gaps = <int>[];

  /// How many seconds of sound column [c] is before the end.
  double ago(int c) {
    var empty = 0;
    for (final g in gaps) {
      if (g + gapColumns > c) empty += g + gapColumns - math.max(g, c);
    }
    return (_end - c - empty) * step.inMicroseconds / 1e6;
  }

  /// Takes a reading over [seconds] of sound: the levels in dBFS from the
  /// lowest frequency up, log-spaced and evenly spaced. [missed] seconds
  /// went by unread before it: they keep their room on the time axis, empty
  /// from a column's width up.
  void add(
    Float64List logDb,
    Float64List linearDb,
    double seconds, {
    double missed = 0,
  }) {
    final width = step.inMicroseconds / 1e6;
    if (missed >= width) {
      _fresh = false;
      _waiting += missed;
      for (; _waiting >= width; _waiting -= width) {
        _empty();
      }
    } else {
      seconds += missed;
    }
    if (!_fresh) {
      _log.fillRange(0, rows, double.negativeInfinity);
      _linear.fillRange(0, rows, double.negativeInfinity);
      _fresh = true;
    }
    _keep(logDb, _log);
    _keep(linearDb, _linear);
    _waiting += seconds;
    if (_waiting < width) return;
    // A reading that covers more than a column fills them all.
    for (; _waiting >= width; _waiting -= width) {
      final at = (_end % columns) * rows;
      for (var r = 0; r < rows; r++) {
        log[at + r] = byteOf(_log[r]);
        linear[at + r] = byteOf(_linear[r]);
      }
      _end++;
    }
    _fresh = false;
    notifyListeners();
  }

  void _keep(Float64List db, Float64List into) {
    final n = db.length;
    for (var i = 0; i < n; i++) {
      final r = rows - 1 - i * rows ~/ n;
      if (db[i] > into[r]) into[r] = db[i];
    }
  }

  /// What comes next does not follow what came before.
  void breakOff() {
    _fresh = false;
    _waiting = 0;
    if (_end == _first) return;
    final last = ((_end - 1) % columns) * rows;
    if (log[last] == none) return;
    gaps
      ..removeWhere((g) => g + gapColumns <= start)
      ..add(_end);
    for (var i = 0; i < gapColumns; i++) {
      _empty();
    }
    notifyListeners();
  }

  void _empty() {
    final at = (_end % columns) * rows;
    log.fillRange(at, at + rows, none);
    linear.fillRange(at, at + rows, none);
    _end++;
  }

  void clear() {
    // The count goes on, so a painter knows its old columns are gone.
    _first = _end;
    gaps.clear();
    _fresh = false;
    _waiting = 0;
    notifyListeners();
  }
}

/// 256 greys even in lightness, quiet to loud: from near the ground of a
/// dark plot up to white, or of a light one down to black.
Uint8List evenGreys({required bool dark}) {
  final (from, to) = dark ? (9.5, 97.0) : (96.5, 8.0);
  return Uint8List.fromList([
    for (var i = 0; i < 256; i++)
      () {
        final l = from + (to - from) * i / 255;
        final y = l > 8 ? math.pow((l + 16) / 116, 3) : l / 903.3;
        final s = y <= 0.0031308
            ? 12.92 * y
            : 1.055 * math.pow(y, 1 / 2.4) - 0.055;
        return (255 * s).round().clamp(0, 255);
      }(),
  ]);
}
