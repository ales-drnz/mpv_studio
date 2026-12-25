import 'package:flutter/foundation.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

/// Why the meter started over.
enum LoudnessBreak {
  jump('jump'),
  track('new track'),
  chain('chain changed'),

  /// Nothing was read for a while: the meter was off or out of sight.
  away('not measured');

  const LoudnessBreak(this.label);
  final String label;
}

/// One reading of the loudness meter.
@immutable
class LoudnessPoint {
  const LoudnessPoint(this.at, this.momentary, this.shortTerm, this.integrated);

  /// The position in the track, in seconds.
  final double at;
  final double? momentary, shortTerm, integrated;
}

/// What the meter read without starting over.
class LoudnessRun {
  LoudnessRun({this.why, this.from});

  /// What ended the run before, null for the first; and the position it
  /// ended at.
  final LoudnessBreak? why;
  final double? from;

  final points = <LoudnessPoint>[];

  double get start => points.first.at;
  double get end => points.last.at;
  double get seconds => points.isEmpty ? 0 : end - start;

  /// The break in words, with the positions either side where they tell
  /// something: "0:50 to 1:06".
  String? get detail {
    final from = this.from;
    if (points.isEmpty || from == null) return null;
    return switch (why) {
      LoudnessBreak.jump => '${clock(from)} to ${clock(start)}',
      LoudnessBreak.chain => clock(start),
      _ => null,
    };
  }

  static String clock(double seconds) {
    final s = seconds.round();
    final m = s ~/ 60;
    final ss = '${s % 60}'.padLeft(2, '0');
    if (m < 60) return '$m:$ss';
    return '${m ~/ 60}:${'${m % 60}'.padLeft(2, '0')}:$ss';
  }
}

/// The loudness heard so far, in runs: the meter starts over at each
/// jump, track and change of the chain, and no line may join what it read
/// before to what it reads after.
class LoudnessHistory extends ChangeNotifier {
  LoudnessHistory({this.keep = 180});

  /// How many seconds of sound it keeps.
  final double keep;

  /// A step in the position longer than this is a jump, whoever made it.
  static const double _jump = 1.5;

  /// A run this short tells nothing: the next break takes its place.
  static const double _least = 0.5;

  final runs = <LoudnessRun>[];
  LoudnessBreak? _why;

  double get seconds => runs.fold(0, (sum, r) => sum + r.seconds);

  /// The meter starts over with the next reading.
  void breakOff(LoudnessBreak why) {
    // A new track is also a jump to its start: the track says more.
    if (_why == LoudnessBreak.track) return;
    _why = why;
  }

  void add(Loudness l, Duration position) {
    final at = position.inMicroseconds / 1e6;
    final last = runs.lastOrNull;
    if (last != null && last.points.isNotEmpty) {
      final step = at - last.end;
      if (_why == null) {
        if (step < -0.05 || step > _jump) _why = LoudnessBreak.jump;
        // The position rests between two of its own steps.
        if (_why == null && step <= 0) return;
      }
    }
    if (last == null) {
      runs.add(LoudnessRun());
    } else if (_why case var why?) {
      var from = last.points.isEmpty ? last.from : last.end;
      if (last.seconds < _least) {
        runs.removeLast();
        from = last.from ?? from;
        // The seek that starts a track may come after its first reading.
        if (last.why == LoudnessBreak.track) why = LoudnessBreak.track;
      }
      runs.add(
        runs.isEmpty ? LoudnessRun() : LoudnessRun(why: why, from: from),
      );
    }
    _why = null;
    // The meter starts at a floor, which is no reading.
    double? real(double? v) => v == null || !v.isFinite || v <= -70 ? null : v;
    runs.last.points.add(
      LoudnessPoint(
        at,
        real(l.momentary),
        real(l.shortTerm),
        real(l.integrated),
      ),
    );
    var over = seconds - keep;
    while (over > 0) {
      final first = runs.first;
      if (runs.length > 1 && first.seconds <= over) {
        over -= first.seconds;
        runs.removeAt(0);
        continue;
      }
      final cut = first.start + over;
      final n = first.points.indexWhere((p) => p.at >= cut);
      if (n > 0) first.points.removeRange(0, n);
      break;
    }
    notifyListeners();
  }

  void clear() {
    runs.clear();
    _why = null;
    notifyListeners();
  }
}
