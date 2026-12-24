import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import 'engine_session.dart';
import 'engine_snapshot.dart';
import 'signal_path.dart';

/// What the board draws, taken at one moment (or held by Freeze).
/// Nothing in it changes after: Freeze shows one for as long as it holds.
class EngineFrame {
  EngineFrame(
    this.state,
    this.session,
    this.phase,
    this.scan,
    this.wave, {
    List<AudioEffect>? chain,
    this.bypassed = false,
  }) : chain = chain == null ? null : List.of(chain),
       samples = List.of(session.samples),
       marks = session.prefetchMarks,
       changes = List.of(session.changes),
       now = session.now,
       prefetchCached = session.prefetchCached,
       stalls = session.stalls,
       underruns = session.underruns,
       stalledFor = session.stalledFor,
       readErrors = session.readErrors,
       tracksPlayed = session.tracksPlayed,
       uptime = session.uptime,
       cpu = session.cpu;

  /// The signal path at that moment.
  SignalPath get path => SignalPath.of(state, chain: chain, bypassed: bypassed);

  final PlayerState state;

  /// The user's chain as it was, held with the rest by Freeze.
  final List<AudioEffect>? chain;

  /// Whether the rack bypassed [chain] then.
  final bool bypassed;
  final EngineSession session;
  final MpvPlaybackState phase;
  final LoudnessScan? scan;
  final WaveformData? wave;
  final List<SessionSample> samples;
  final List<PrefetchMark> marks;
  final List<double> changes;
  final double now;
  final Duration prefetchCached;
  final int stalls, underruns, readErrors, tracksPlayed;
  final double stalledFor;
  final Duration uptime;
  final double? cpu;
}
