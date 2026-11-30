import 'dart:math' as math;

import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../audio/biquad.dart';
import '../../../audio/pcm_analysis.dart';
import '../../../generated/filter_catalog.dart';
import '../../../ui/glyphs.dart';
import '../rack_catalog.dart';
import '../runtime_params.dart';
import 'fx_parts.dart';
import 'stage_levels.dart';

// What the board says about a stage: its glyph, its live line, its
// parameters with their units, and its share of the chain's response.

/// The glyph a stage shows on the board.
Glyph stageGlyph(AudioEffect e) {
  if (isMeterStage(e)) return Glyphs.diamond;
  return switch (e.filter) {
    AudioFilter.bass => Glyphs.bass,
    AudioFilter.treble => Glyphs.treble,
    AudioFilter.acompressor => Glyphs.compressor,
    AudioFilter.crossfeed => Glyphs.headphones,
    AudioFilter.asubboost => Glyphs.sub,
    AudioFilter.extrastereo => Glyphs.stereoWidth,
    AudioFilter.crystalizer => Glyphs.sparkle,
    AudioFilter.loudnorm => Glyphs.loud,
    AudioFilter.superequalizer || AudioFilter.anequalizer => Glyphs.eq,
    null => Glyphs.prompt,
    _ => Glyphs.tune,
  };
}

/// Hertz as the board writes them: 120 Hz, 8 kHz, 1.5 kHz.
String hz(double f) {
  if (f >= 1000) {
    final k = f / 1000;
    return '${k == k.roundToDouble() ? k.round() : k.toStringAsFixed(1)} kHz';
  }
  return '${f.round()} Hz';
}

/// The gain the compressor takes off now, in dB (negative), from its
/// levels before and after; null without both.
double? gainReduction(StageLevels? l) {
  if (l == null) return null;
  final pre = l.pre.level, post = l.post.level;
  if (pre <= SideLevels.floor || post <= SideLevels.floor) return null;
  return math.min(0, post - pre);
}

/// A stage's line under its title: its values, live where they move
/// (the compressor's gain reduction).
String stageLine(AudioEffect e, {StageLevels? levels}) {
  final off = e.enabled ? '' : 'Off · ';
  switch (e) {
    case BassEffect b:
      return '$off${signed(b.gain, 1)} dB · ${hz(b.frequency)}';
    case TrebleEffect t:
      return '$off${signed(t.gain, 1)} dB · ${hz(t.frequency)}';
    case AcompressorEffect c:
      final ratio = '${_trim(c.ratio)}:1';
      final gr = e.enabled ? gainReduction(levels) : null;
      if (gr != null) return '${signed(gr, 1, plus: false)} GR · $ratio';
      return '$off$ratio · ${signed(amplitudeToDb(c.threshold), 1)} dB';
    case CrossfeedEffect x:
      return '$off${x.strength.toStringAsFixed(2)}';
    case RawAudioEffect r:
      return r.entry.isEmpty ? 'Empty entry' : r.entry;
    default:
      final d = descriptorOf(e.filter);
      final shown = [
        for (final p in d?.params ?? const <ParamSpec>[])
          if (p is DoubleParam || p is IntParam) paramValue(p, e),
      ].take(2).toList();
      if (shown.isEmpty) return '$off${stageSubtitle(e)}';
      return '$off${shown.join(' · ')}';
  }
}

String _trim(double v) =>
    v == v.roundToDouble() ? '${v.round()}' : v.toStringAsFixed(1);

/// A parameter's name as a label: "width_type" as "Width type".
String paramLabel(String name) {
  final s = name.replaceAll('_', ' ');
  return s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);
}

/// The unit of [p] on [e], when it has one.
String? paramUnit(ParamSpec p, AudioEffect e) => switch (p.name) {
  'gain' => 'dB',
  'frequency' => 'Hz',
  'mix' => '%',
  'width' => _widthUnit(e),
  _ => null,
};

String? _widthUnit(AudioEffect e) {
  final d = descriptorOf(e.filter);
  final wt = d?.params.whereType<EnumParam>().where(
    (p) => p.name == 'width_type',
  );
  if (wt == null || wt.isEmpty) return null;
  final v = wt.first.get(e);
  final label = wt.first.options
      .where((o) => o.value == v)
      .map((o) => o.label)
      .firstOrNull;
  return switch (label) {
    'q' => 'Q',
    'h' => 'Hz',
    'o' => 'oct',
    's' => 's',
    'k' => 'kHz',
    _ => null,
  };
}

/// An option of an enumerated parameter as the board writes it.
String optionLabel(ParamSpec p, String label) {
  if (p.name == 'width_type') {
    return switch (label) {
      'q' => 'Q',
      'h' => 'Hz',
      'o' => 'oct',
      's' => 's',
      'k' => 'kHz',
      _ => label,
    };
  }
  return label;
}

/// [p]'s value on [e] as the board shows it, without the unit.
String paramText(ParamSpec p, AudioEffect e) {
  switch (p) {
    case DoubleParam d:
      final v = d.get(e);
      if (p.name == 'mix') return '${(v * 100).round()}';
      if (p.name == 'gain') return signed(v, 1);
      if (p.name == 'frequency') return v.round().toString();
      final a = v.abs();
      if (a >= 1000) return v.toStringAsFixed(0);
      if (a >= 100) return v.toStringAsFixed(1);
      return v.toStringAsFixed(2).replaceAll('-', '−');
    case IntParam i:
      return i.get(e).toString();
    case BoolParam b:
      return b.get(e) ? 'on' : 'off';
    case EnumParam en:
      final v = en.get(e);
      final o = en.options.where((o) => o.value == v).firstOrNull;
      return o == null ? 'default' : optionLabel(p, o.label);
    case StringParam s:
      return s.get(e);
  }
}

/// "+4.5 dB", "120 Hz": the value with its unit.
String paramValue(ParamSpec p, AudioEffect e) {
  final u = paramUnit(p, e);
  return u == null ? paramText(p, e) : '${paramText(p, e)} $u';
}

/// Whether [p] on [e] is off its default.
bool paramChanged(ParamSpec p, AudioEffect e) {
  final d = descriptorOf(e.filter);
  if (d == null) return false;
  final base = d.create();
  return switch (p) {
    DoubleParam x => (x.get(e) - x.get(base)).abs() > 1e-9,
    IntParam x => x.get(e) != x.get(base),
    BoolParam x => x.get(e) != x.get(base),
    EnumParam x => x.get(e) != x.get(base),
    StringParam x => x.get(e) != x.get(base),
  };
}

/// [p]'s range on its track: log for frequencies.
(double, double, bool) paramRange(DoubleParam p) {
  final log = logScaled(p.name, p.min);
  final (lo, hi) = log ? logRange(p.name, p.min, p.max) : (p.min, p.max);
  return (lo, hi, log);
}

/// Where [v] sits on [p]'s track, 0 to 1.
double paramAt(DoubleParam p, double v) {
  final (lo, hi, log) = paramRange(p);
  final c = v.clamp(lo, hi);
  if (log) return math.log(c / lo) / math.log(hi / lo);
  return hi == lo ? 0 : (c - lo) / (hi - lo);
}

/// The value at [t] (0 to 1) along [p]'s track.
double paramFrom(DoubleParam p, double t) {
  final (lo, hi, log) = paramRange(p);
  if (log) return lo * math.pow(hi / lo, t).toDouble();
  return lo + (hi - lo) * t;
}

/// The magnitude a tone stage draws, in dB at a frequency; null for one
/// that is not a tone control.
double Function(double)? stageResponse(AudioEffect e) {
  if (!e.enabled) return null;
  return switch (e) {
    BassEffect b => BiquadResponse.lowShelf(b.frequency, b.gain),
    TrebleEffect t => BiquadResponse.highShelf(t.frequency, t.gain),
    _ => null,
  };
}

/// The whole chain's tone response: the tone stages summed.
double Function(double) chainResponse(List<AudioEffect> effects) {
  final parts = [for (final e in effects) ?stageResponse(e)];
  return (f) {
    var s = 0.0;
    for (final r in parts) {
      s += r(f);
    }
    return s;
  };
}

/// Where the chain moves the level most: (Hz, dB), over 20 Hz to 20 kHz.
(double, double) chainPeak(double Function(double) response) {
  var best = (20.0, 0.0);
  for (var i = 0; i <= 120; i++) {
    final f = 20 * math.pow(1000, i / 120).toDouble();
    final v = response(f);
    if (v.abs() > best.$2.abs() + 1e-6) best = (f, v);
  }
  return best;
}
