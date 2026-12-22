import 'dart:math' as math;

import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../audio/pcm_analysis.dart';
import '../../../generated/filter_catalog.dart';
import '../../../ui/glyphs.dart';
import '../../../ui/widgets/meta_line.dart' show metaSeparator;
import '../impulse_stages.dart';
import '../param_meta.dart';
import '../param_names.dart';
import '../rack_catalog.dart';
import 'fx_parts.dart';
import 'stage_levels.dart';

export '../param_meta.dart';
export '../stage_curve.dart';

// What the board says about a stage: its glyph, its live line, its
// parameters with their units, and its share of the chain's response.

/// The glyph a stage shows on the board.
Glyph stageGlyph(AudioEffect e) {
  if (isMeterStage(e)) return Glyphs.diamond;
  if (e is ConvolutionEffect) return Glyphs.wave;
  if (e is HeadphoneEffect) return Glyphs.headphones;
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
    _ => switch (descriptorOf(e.filter)?.category) {
      'dynamics' => Glyphs.compressor,
      'eq' => Glyphs.eq,
      'cut_pass' => Glyphs.filter,
      'pitch_time' => Glyphs.clock,
      'stereo' => Glyphs.stereoWidth,
      'modulation' => Glyphs.wave,
      'denoise' => Glyphs.sparkle,
      _ => Glyphs.tune,
    },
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

/// A stage's line under its title: its values, live where they move
/// (the compressor's gain reduction), parts joined with [metaSeparator].
String stageLine(AudioEffect e, {StageLevels? levels}) {
  const s = metaSeparator;
  final off = e.enabled ? '' : 'Off$s';
  switch (e) {
    case BassEffect b:
      return '$off${signed(b.gain, 1)} dB$s${hz(b.frequency)}';
    case TrebleEffect t:
      return '$off${signed(t.gain, 1)} dB$s${hz(t.frequency)}';
    case AcompressorEffect c:
      final ratio = '${_trim(c.ratio)}:1';
      final gr = e.enabled ? levels?.reduction : null;
      if (gr != null) return '${signed(gr, 1, plus: false)} GR$s$ratio';
      return '$off$ratio$s${signed(amplitudeToDb(c.threshold), 1)} dB';
    case CrossfeedEffect x:
      return '$off${x.strength.toStringAsFixed(2)}';
    case RawAudioEffect r:
      return r.entry.isEmpty ? 'Empty entry' : r.entry;
    case ConvolutionEffect c:
      return '$off${irName(c.ir)}$s${(c.mix * 100).round()}% wet';
    case HeadphoneEffect h:
      return '$off${headphoneSummary(h)}';
    default:
      final d = descriptorOf(e.filter);
      final shown = [
        if (d != null)
          for (final p in boardParams(d, e: e).$1)
            if (p is DoubleParam || p is IntParam) _named(p, e),
      ].take(2).toList();
      if (shown.isEmpty) return '$off${stageSubtitle(e)}';
      return '$off${shown.join(s)}';
  }
}

/// [p]'s value as a stage's line has it: with its name, unless the unit
/// says what it is.
String _named(ParamSpec p, AudioEffect e) {
  final value = paramValue(p, e);
  final unit = paramUnit(p, e);
  if (const {'Hz', ':1', 'Q', 'LUFS', 'LU', 'bpm'}.contains(unit)) return value;
  return '${paramLabel(p.name, e.filter)} $value';
}

String _trim(double v) =>
    v == v.roundToDouble() ? '${v.round()}' : v.toStringAsFixed(1);

/// Whether [p]'s options read as figures (mono): the width's units.
bool monoOptions(ParamSpec p) => p.name == 'width_type';

/// An option of an enumerated parameter as the board writes it: the
/// width's units by their signs, the others by the names people know.
String optionLabel(ParamSpec p, String label, [AudioFilter? filter]) {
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
  return optionName(filter?.name, p.name, label);
}

/// [p]'s value on [e] as the board shows it, without the unit.
String paramText(ParamSpec p, AudioEffect e) {
  switch (p) {
    case DoubleParam d:
      return paramView(d, e).text(d.get(e));
    case IntParam i:
      return i.get(e).toString();
    case BoolParam b:
      return b.get(e) ? 'on' : 'off';
    case EnumParam en:
      final v = en.get(e);
      final o = en.options.where((o) => o.value == v).firstOrNull;
      return o == null ? 'default' : optionLabel(p, o.label, e.filter);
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

/// [p]'s track in its shown unit: low end, high end, and whether log.
(double, double, bool) paramRange(DoubleParam p, AudioEffect e) {
  final view = paramView(p, e);
  final a = view.lo ?? view.show(p.min), b = view.hi ?? view.show(p.max);
  final lo = math.min(a, b), hi = math.max(a, b);
  return (lo, hi, view.log && lo > 0);
}

/// Where stored value [v] sits on [p]'s track, 0 to 1.
double paramAt(DoubleParam p, AudioEffect e, double v) {
  final (lo, hi, log) = paramRange(p, e);
  final c = paramView(p, e).show(v).clamp(lo, hi);
  if (log) return math.log(c / lo) / math.log(hi / lo);
  return hi == lo ? 0 : (c - lo) / (hi - lo);
}

/// The stored value at [t] (0 to 1) along [p]'s track, rounded to what
/// the cell shows.
double paramFrom(DoubleParam p, AudioEffect e, double t) {
  final (lo, hi, log) = paramRange(p, e);
  final view = paramView(p, e);
  // The foot of a level's track is no level at all, where the filter
  // takes that.
  if (t <= 0 && view.show(p.min) == double.negativeInfinity) return p.min;
  final shown = log ? lo * math.pow(hi / lo, t).toDouble() : lo + (hi - lo) * t;
  final k = math.pow(10, view.digitsAt(shown)).toDouble();
  final rounded = (shown * k).round() / k;
  return view.store(rounded).clamp(p.min, p.max);
}

/// The stored value of [text] typed in [p]'s shown unit; null when it is
/// not a number.
double? paramParse(DoubleParam p, AudioEffect e, String text) {
  final v = double.tryParse(text.replaceAll('−', '-').replaceAll('+', ''));
  if (v == null) return null;
  return paramView(p, e).store(v).clamp(p.min, p.max);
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
