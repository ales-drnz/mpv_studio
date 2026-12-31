import 'dart:async';

import 'package:mpv_audio_kit/mpv_audio_kit.dart';

/// The length of what plays, or zero for a live stream.
///
/// mpv gives a radio a duration too: the end of what it has cached, which
/// grows as it downloads. An Ogg radio even starts at its server's clock,
/// hours in. Neither is a length, so nothing that shows one or draws a
/// track to scale reads `duration` itself.
extension TrackLength on PlayerApi {
  /// The length of what plays now, zero without one.
  Duration get length => state.length;

  /// [length] as it changes, the current one first. The same stream every
  /// time, so a widget that builds again does not listen again.
  Stream<Duration> get lengthChanges => _streams[this] ??= _changes(stream);
}

/// [TrackLength.length] of a state already at hand.
extension StateLength on PlayerState {
  Duration get length => playback.live ? Duration.zero : playback.duration;
}

/// How much of [length] is played at [position], 0 to 1: nothing of a
/// live stream, which has no length.
double playedShare(Duration position, Duration length) {
  final total = length.inMilliseconds;
  return total <= 0 ? 0 : (position.inMilliseconds / total).clamp(0.0, 1.0);
}

final _streams = Expando<Stream<Duration>>();

Stream<Duration> _changes(PlayerStream s) => Stream<Duration>.multi((out) {
  // The values come from the events: the state may still hold the ones
  // before when a stream speaks.
  Duration? duration;
  bool? live;
  Duration? last;
  void tell() {
    if (duration == null || live == null) return;
    final next = live! ? Duration.zero : duration!;
    if (next == last) return;
    last = next;
    out.add(next);
  }

  final subs = [
    s.live.listen((v) {
      live = v;
      tell();
    }, onError: out.addError),
    s.duration.listen((v) {
      duration = v;
      tell();
    }, onError: out.addError),
  ];
  out.onCancel = () async {
    for (final sub in subs) {
      await sub.cancel();
    }
  };
}, isBroadcast: true);
