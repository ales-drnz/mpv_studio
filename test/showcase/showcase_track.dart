import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/audio/spectrum.dart';

/// A made-up song for the showcase scenes: its loudness over time, beat
/// by beat, from which the waveform, the spectrum and the level meter all
/// follow, so the three agree. Everything is a pure function of the
/// position in the song: the same position always looks the same.
class ShowcaseSong {
  const ShowcaseSong();

  static const String title = 'Harbour Lights';
  static const String artist = 'Juniper Avenue';
  static const String album = 'Night Ferry';

  static const Duration length = Duration(minutes: 4, seconds: 52);

  /// Beats per minute, and so the seconds of one beat.
  static const double bpm = 112;
  static const double beat = 60 / bpm;

  static const List<Chapter> chapters = [
    Chapter(time: Duration.zero, title: 'Intro'),
    Chapter(time: Duration(seconds: 44), title: 'Verse'),
    Chapter(time: Duration(minutes: 1, seconds: 36), title: 'Chorus'),
    Chapter(time: Duration(minutes: 2, seconds: 48), title: 'Bridge'),
    Chapter(time: Duration(minutes: 3, seconds: 18), title: 'Final chorus'),
    Chapter(time: Duration(minutes: 4, seconds: 20), title: 'Outro'),
  ];

  /// The song's energy (0 to 1) at [t] seconds: the sections, eased into
  /// each other over a couple of seconds.
  static double energy(double t) {
    const marks = <(double, double)>[
      (0, 0.10),
      (6, 0.32),
      (40, 0.45),
      (46, 0.60),
      (92, 0.66),
      (98, 0.86),
      (164, 0.90),
      (170, 0.46),
      (196, 0.55),
      (199, 0.95),
      (258, 0.92),
      (266, 0.50),
      (285, 0.18),
      (292, 0.02),
    ];
    if (t <= marks.first.$1) return marks.first.$2;
    for (var i = 1; i < marks.length; i++) {
      final (t1, e1) = marks[i];
      if (t <= t1) {
        final (t0, e0) = marks[i - 1];
        final x = (t - t0) / (t1 - t0);
        return e0 + (e1 - e0) * x * x * (3 - 2 * x);
      }
    }
    return marks.last.$2;
  }

  /// A hit's envelope [since] seconds after it: a quick rise and a decay
  /// of [decay] seconds.
  static double _hit(double since, double decay) {
    if (since < 0) return 0;
    const attack = 0.03;
    if (since < attack) return since / attack;
    return math.exp(-(since - attack) / decay);
  }

  /// The kick on every beat, the snare on two and four, the hats on the
  /// eighths: their envelopes at [t].
  static ({double kick, double snare, double hats}) drums(double t) {
    final b = t / beat;
    final inBeat = (b - b.floorToDouble()) * beat;
    final kick = _hit(inBeat, 0.11);
    final snare = b.floor().isOdd ? _hit(inBeat, 0.16) : 0.0;
    final half = beat / 2;
    final hats = _hit(inBeat % half, 0.05);
    // Quiet parts keep fewer drums.
    final e = energy(t);
    final drive = ((e - 0.25) / 0.5).clamp(0.0, 1.0);
    return (kick: kick * drive, snare: snare * drive, hats: hats * drive);
  }

  /// The waveform the engine would hand over: [bins] min, max and RMS
  /// points over the song, or over a track of [duration] that follows
  /// the same shape, stretched. Each bin is the true minimum and maximum
  /// of the signal sampled inside it, as the engine reads them, so the
  /// kicks and snares stand out as spikes over the bed of the chords,
  /// the sections swell and fall, and a crash opens each one.
  static WaveformData waveform({int bins = 8760, Duration? duration}) {
    final min = Float32List(bins);
    final max = Float32List(bins);
    final rms = Float32List(bins);
    final secs = length.inMicroseconds / 1e6;
    const inside = 10;
    for (var i = 0; i < bins; i++) {
      var hi = 0.0, lo = 0.0, sq = 0.0;
      for (var k = 0; k < inside; k++) {
        final t = (i + (k + 0.5) / inside) * secs / bins;
        final a = amplitude(t);
        // The signal's swing at this sample: up and down unevenly, as a
        // real mix is.
        final up = a * (0.72 + 0.28 * sceneNoise(t * 37.0, 41));
        final down = a * (0.68 + 0.3 * sceneNoise(t * 41.0 + 7, 43));
        if (up > hi) hi = up;
        if (down > lo) lo = down;
        sq += a * a;
      }
      max[i] = hi.clamp(0.006, 0.985).toDouble();
      min[i] = -lo.clamp(0.006, 0.985).toDouble();
      rms[i] = (math.sqrt(sq / inside) * 0.5).clamp(0.003, 0.7).toDouble();
    }
    return WaveformData(
      duration: duration ?? length,
      min: min,
      max: max,
      rms: rms,
      filled: Uint8List.fromList(List.filled(bins, 1)),
    );
  }

  /// The mix's peak level at [t] seconds (0 to 1): the bed of the chords,
  /// changing every two bars, with the drums over it, a slow swell over
  /// each four-bar phrase and a crash at the start of every section.
  static double amplitude(double t) {
    final e = energy(t);
    final d = drums(t);
    final bar = beat * 4;
    // A chord every two bars: a soft attack, a long sustain.
    final inChord = t % (bar * 2);
    final chord = 0.82 + 0.18 * math.exp(-inChord / 1.6);
    final phrase = 1 + 0.07 * math.sin(2 * math.pi * t / (bar * 4));
    final bed = e * 0.4 * chord * phrase * (0.9 + 0.2 * sceneNoise(t * 3, 5));
    final hits = e * (0.36 * d.kick + 0.24 * d.snare + 0.06 * d.hats);
    var crash = 0.0;
    for (final c in chapters.skip(1)) {
      final since = t - c.time.inMicroseconds / 1e6;
      if (since >= 0 && since < 6) crash += 0.18 * e * math.exp(-since / 1.4);
    }
    return (bed + hits + crash).clamp(0.0, 0.985).toDouble();
  }

  /// The spectrum at [t] seconds as the app reads it: its own analysis
  /// of the last stretch of [block], so the curve is the one the samples
  /// have.
  static FftFrame spectrum(double t, SpectrumSettings settings) {
    const rate = 48000, chunk = 2048, before = 16 * chunk;
    final analyzer = SpectrumAnalyzer(settings);
    final from = math.max(0.0, t - before / rate);
    var bands = Float32List(1024);
    for (var at = 0; at < before; at += chunk) {
      final secs = from + at / rate;
      bands =
          analyzer.push(
            PcmFrame(
              samples: block(secs, chunk, rate: rate),
              timestamp: Duration(microseconds: (secs * 1e6).round()),
              sampleRate: rate,
              channels: 2,
            ),
          ) ??
          bands;
    }
    return FftFrame(
      bins: Float32List(0),
      bands: bands,
      timestamp: Duration(microseconds: (t * 1e6).round()),
      sampleRate: rate,
      bandLowHz: settings.bandLowHz,
      bandHighHz: settings.bandHighHz,
    );
  }

  /// The output peaks at [t] (left and right, 0 to 1) as one tiny PCM
  /// frame, enough for the level meter's peak follower.
  static PcmFrame levels(double t) {
    final e = energy(t);
    final d = drums(t);
    final db = -29 + 18 * e + 3 * d.kick + 1.5 * d.snare;
    final left = math.pow(10, db / 20).toDouble();
    final right = left * (0.9 + 0.08 * sceneNoise(t * 2.2, 29));
    return PcmFrame(
      samples: Float32List.fromList([left, right]),
      timestamp: Duration(microseconds: (t * 1e6).round()),
      sampleRate: 48000,
      channels: 2,
    );
  }

  /// [n] stereo samples of the song from [t] seconds, interleaved, at
  /// [rate] Hz: a kick and a bass line, a pad chord, a lead, the snare and the
  /// hats on noise, all scaled by the energy. Plain synthesis, but with
  /// a spectrum and a stereo image that look like music on the meters.
  /// [brightness] tilts it (below 1 darker, above brighter) and [gain]
  /// scales it, for the "after" side of a stage.
  static Float32List block(
    double t,
    int n, {
    int rate = 48000,
    double gain = 1,
    double brightness = 1,
  }) {
    // A master with some headroom: it never lights the clip lamps.
    final level = gain * 0.63;
    final out = Float32List(n * 2);
    const notes = [55.0, 65.41, 73.42, 49.0];
    const lead = [1318.5, 1108.7, 1480.0, 1661.2];
    var lastNoise = 0.0;
    for (var i = 0; i < n; i++) {
      final ts = t + i / rate;
      final e = energy(ts);
      final b = ts / beat;
      final inBeat = (b - b.floorToDouble()) * beat;
      final bar = (b / 4).floor();
      final drive = ((e - 0.25) / 0.5).clamp(0.0, 1.0);
      final kickEnv = _hit(inBeat, 0.18);
      final kick =
          math.sin(
            2 * math.pi * (48 + 60 * math.exp(-inBeat / 0.03)) * inBeat,
          ) *
          kickEnv *
          0.55 *
          drive;
      final bassF = notes[bar % notes.length];
      final bass = math.sin(2 * math.pi * bassF * ts) * 0.22 * e;
      final sample = (ts * rate).floor();
      final noise = sceneHash(sample, 71) * 2 - 1;
      final snare = b.floor().isOdd ? noise * _hit(inBeat, 0.11) * 0.28 : 0.0;
      final hiss = noise - lastNoise; // a crude high-pass for the hats
      lastNoise = noise;
      final half = beat / 2;
      final hats = hiss * _hit(inBeat % half, 0.035) * 0.1 * drive * brightness;
      double pad(double detune) =>
          (math.sin(2 * math.pi * 220 * detune * ts) +
              math.sin(2 * math.pi * 277.2 * detune * ts) * 0.8 +
              math.sin(2 * math.pi * 329.6 * detune * ts) * 0.7 +
              math.sin(2 * math.pi * 1318.5 * detune * ts) *
                  0.12 *
                  brightness) *
          0.07 *
          e;
      // The lead: a note every two beats, with its harmonics.
      final inNote = ts % (beat * 2);
      final leadF = lead[(b / 2).floor() % lead.length];
      double voice(int k) => math.sin(2 * math.pi * leadF * k * ts);
      final sung =
          (voice(1) + (voice(2) * 0.45 + voice(3) * 0.3) * brightness) *
          (0.55 + 0.45 * math.exp(-inNote / 0.5)) *
          (inNote / 0.01).clamp(0.0, 1.0) *
          0.23 *
          e;
      final mid = kick + bass + snare + sung;
      out[i * 2] = ((mid + pad(1.0) + hats) * level)
          .clamp(-1.0, 1.0)
          .toDouble();
      out[i * 2 + 1] = ((mid + pad(1.004) - hats * 0.6) * level)
          .clamp(-1.0, 1.0)
          .toDouble();
    }
    return out;
  }

  /// The loudness scan's result, as the info dialog shows it.
  static const LoudnessScan loudness = LoudnessScan(
    state: LoudnessScanState.ready,
    integrated: -9.8,
    range: 6.4,
    samplePeak: 0.933,
    truePeak: 0.966,
  );
}

/// Smooth 1D value noise in 0 to 1, from a [seed]ed integer hash.
double sceneNoise(double x, int seed) {
  final i = x.floor();
  final f = x - i;
  final u = f * f * (3 - 2 * f);
  return sceneHash(i, seed) * (1 - u) + sceneHash(i + 1, seed) * u;
}

/// A value in 0 to 1 from [i] and [seed], the same on every run.
double sceneHash(int i, int seed) {
  var h = (i * 374761393 + seed * 668265263) & 0xFFFFFFFF;
  h = ((h ^ (h >> 13)) * 1274126177) & 0xFFFFFFFF;
  h ^= h >> 16;
  return (h & 0xFFFFFF) / 0xFFFFFF;
}
