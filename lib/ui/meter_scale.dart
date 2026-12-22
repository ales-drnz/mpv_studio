// The scale every level meter of the app shares, so that a level sits at
// the same height wherever it is shown.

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
