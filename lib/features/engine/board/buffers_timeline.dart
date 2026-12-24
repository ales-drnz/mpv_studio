import 'dart:math' as math;

import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../engine_session.dart';
import '../engine_snapshot.dart';

/// The times the playback waited for the cache, in session seconds: a
/// wait ends with the first sample that plays, or is still on at [now].
List<({double from, double to})> cacheWaits(
  List<SessionSample> samples,
  double now,
) {
  final out = <({double from, double to})>[];
  double? start;
  for (final s in samples) {
    if (s.paused) {
      start ??= s.t;
    } else if (start != null) {
      out.add((from: start, to: s.t));
      start = null;
    }
  }
  if (start != null) out.add((from: start, to: now));
  return out;
}

/// The prefetch's states between [from] and [now], each named by its
/// state, or "used" for a ready that a track change took.
List<({double from, double to, String label})> prefetchRuns(
  List<PrefetchMark> marks,
  List<double> changes, {
  required double from,
  required double now,
}) {
  final out = <({double from, double to, String label})>[];
  for (final (i, m) in marks.indexed) {
    final a = math.max(m.t, from);
    final b = i + 1 < marks.length ? marks[i + 1].t : now;
    if (b <= from || b <= a) continue;
    final used =
        m.state == PrefetchState.ready && changes.any((c) => (c - b).abs() < 2);
    out.add((from: a, to: b, label: used ? 'used' : m.state.name));
  }
  return out;
}
