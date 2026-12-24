// The scale and the bar every level meter of the app shares, so that a
// level sits at the same height and looks the same wherever it is shown.

import 'dart:math' as math;

import 'package:flutter/rendering.dart';

import 'palette.dart';

/// The meters' scale: where a level sits down the bar, as a share from the
/// top, on the board's bent scale (0, -3, -6, -10, -20, -30, -40, -60).
double ppmShareFromTop(double db) {
  const pts = [
    (0.0, 0.0),
    (-3.0, 0.08),
    (-6.0, 0.16),
    (-10.0, 0.27),
    (-20.0, 0.47),
    (-30.0, 0.63),
    (-40.0, 0.77),
    (-60.0, 1.0),
  ];
  if (db >= 0) return 0;
  for (var i = 0; i < pts.length - 1; i++) {
    final (d0, p0) = pts[i];
    final (d1, p1) = pts[i + 1];
    if (d1 <= db && db <= d0) return p0 + (p1 - p0) * (d0 - db) / (d0 - d1);
  }
  return 1;
}

/// From here up a meter turns amber, in dBFS.
const double kMeterHot = -6;

/// The lowest level a meter shows, in dBFS.
const double kMeterFloor = -60;

/// The levels a meter's scale has figures for.
const List<int> kMeterMarks = [0, -3, -6, -10, -20, -30, -40, -60];

/// How strong the sample peak is on a bar that has the RMS over it.
const double peakTone = 0.38;

/// The marks that a scale [height] high can label with [labelHeight] high
/// text without two labels touching: all of [kMeterMarks] on a tall meter;
/// on a short one, from the top, each mark clear of the last kept, and −60
/// at the foot always.
List<int> ppmScaleMarks(double height, double labelHeight) {
  const gap = 2.0;
  final kept = <int>[];
  double y(int d) => ppmShareFromTop(d.toDouble()) * height;
  for (final d in kMeterMarks) {
    if (kept.isEmpty || y(d) - y(kept.last) >= labelHeight + gap) {
      kept.add(d);
    } else if (d == kMeterMarks.last) {
      // The foot of the scale wins over the mark above it.
      kept
        ..removeLast()
        ..add(d);
    }
  }
  return kept;
}

/// The levels between [ppmScaleMarks] that get a short tick: each dB down
/// to −10 and every 5 below, where a scale [height] high sets them at
/// least 3 apart.
List<int> ppmScaleTicks(double height) {
  double y(int d) => ppmShareFromTop(d.toDouble()) * height;
  return [
    if (y(-1) - y(0) >= 3)
      for (var d = -1; d > -10; d--) d,
    if (y(-25) - y(-20) >= 3)
      for (var d = -15; d > -60; d -= 5) d,
  ];
}

/// A level bar in [box]: its track, the peak up to [peakDb], in a lighter
/// tone where the RMS up to [rmsDb] stands over it in full, amber from
/// [kMeterHot] up, and [holdDb] as a line with its top edge on the level.
void paintLevelBar(
  Canvas canvas,
  Rect box,
  Palette palette, {
  required double peakDb,
  double? rmsDb,
  double holdDb = kMeterFloor,
}) {
  final rr = RRect.fromRectAndRadius(box, const Radius.circular(2));
  canvas
    ..drawRRect(rr, Paint()..color = palette.surface3)
    ..save()
    ..clipRRect(rr);
  double y(double db) => box.top + ppmShareFromTop(db) * box.height;
  final hot = y(kMeterHot);
  void rise(double db, Color low, Color high) {
    if (db <= kMeterFloor) return;
    final top = y(db);
    canvas.drawRect(
      Rect.fromLTRB(box.left, math.max(top, hot), box.right, box.bottom),
      Paint()..color = low,
    );
    if (top < hot) {
      canvas.drawRect(
        Rect.fromLTRB(box.left, top, box.right, hot),
        Paint()..color = high,
      );
    }
  }

  if (rmsDb == null) {
    rise(peakDb, palette.fg, palette.amber);
  } else {
    rise(
      peakDb,
      palette.fg.withValues(alpha: peakTone),
      palette.amber.withValues(alpha: 0.55),
    );
    rise(rmsDb, palette.fg, palette.amber);
  }
  if (holdDb > kMeterFloor) {
    final at = math.min(y(holdDb), box.bottom - 1.5);
    // A gap under it, where the bar in full would swallow it.
    if (rmsDb == null) {
      canvas.drawRect(
        Rect.fromLTWH(box.left, at + 1.5, box.width, 1),
        Paint()..color = palette.surface3,
      );
    }
    canvas.drawRect(
      Rect.fromLTWH(box.left, at, box.width, 1.5),
      Paint()..color = holdDb > kMeterHot ? palette.amber : palette.fg,
    );
  }
  canvas.restore();
}
