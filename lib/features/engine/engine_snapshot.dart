import 'package:mpv_audio_kit/mpv_audio_kit.dart';

/// One prefetch transition, for the prefetch timeline.
typedef PrefetchMark = ({double t, PrefetchState state});

/// Seconds of a [Duration], as a double.
double secondsOf(Duration d) => d.inMicroseconds / 1e6;
