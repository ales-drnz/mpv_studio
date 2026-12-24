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
  Duration get length => _length(
    duration: playback.duration,
    estimated: playback.durationEstimated,
    network: network.demuxerViaNetwork,
    seekable: playback.seekable,
    size: file.fileSize,
    format: file.fileFormat,
  );
}

/// How much of [length] is played at [position], 0 to 1: nothing of a
/// live stream, which has no length.
double playedShare(Duration position, Duration length) {
  final total = length.inMilliseconds;
  return total <= 0 ? 0 : (position.inMilliseconds / total).clamp(0.0, 1.0);
}

final _streams = Expando<Stream<Duration>>();

/// A length FFmpeg guessed from the bitrate, for a network source that has
/// no size, or for an HLS playlist that cannot seek (its size is that of
/// the playlist): a radio. A server's track sent without a length comes
/// with the one the server knows, which is not an estimate.
Duration _length({
  required Duration duration,
  required bool estimated,
  required bool network,
  required bool seekable,
  required int size,
  required String format,
}) {
  final live =
      estimated &&
      network &&
      (size <= 0 || (!seekable && format.contains('hls')));
  return live ? Duration.zero : duration;
}

Stream<Duration> _changes(PlayerStream s) => Stream<Duration>.multi((out) {
  // The values come from the events: the state may still hold the ones
  // before when a stream speaks.
  Duration? duration;
  bool? estimated, network, seekable;
  int? size;
  String? format;
  Duration? last;
  void tell() {
    if (duration == null ||
        estimated == null ||
        network == null ||
        seekable == null ||
        size == null ||
        format == null) {
      return;
    }
    final next = _length(
      duration: duration!,
      estimated: estimated!,
      network: network!,
      seekable: seekable!,
      size: size!,
      format: format!,
    );
    if (next == last) return;
    last = next;
    out.add(next);
  }

  StreamSubscription<T> on<T>(Stream<T> from, void Function(T v) set) =>
      from.listen((v) {
        set(v);
        tell();
      }, onError: out.addError);

  final subs = [
    on(s.durationEstimated, (v) => estimated = v),
    on(s.demuxerViaNetwork, (v) => network = v),
    on(s.seekable, (v) => seekable = v),
    on(s.fileSize, (v) => size = v),
    on(s.fileFormat, (v) => format = v),
    on(s.duration, (v) => duration = v),
  ];
  out.onCancel = () async {
    for (final sub in subs) {
      await sub.cancel();
    }
  };
}, isBroadcast: true);
