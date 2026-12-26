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
import '../runtime_params.dart' show isLiveOption;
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
  // A new stage may not have the item [p] is of, a second band say: it is
  // then held to the value [p] starts from, where it has one.
  T? was<T>(T Function(AudioEffect) get, [T? start]) {
    try {
      return get(base);
    } on RangeError {
      return start;
    }
  }

  bool other(Object? now, Object? before) => before != null && now != before;
  return switch (p) {
    DoubleParam x => (x.get(e) - was(x.get, x.def)!).abs() > 1e-9,
    IntParam x => x.get(e) != was(x.get, x.def),
    BoolParam x => other(x.get(e), was(x.get)),
    EnumParam x => x.get(e) != was(x.get, x.options.firstOrNull?.value),
    StringParam x => other(x.get(e), was(x.get)),
  };
}

/// [p]'s track in its shown unit: low end, high end, and whether log.
(double, double, bool) paramRange(DoubleParam p, AudioEffect e) {
  final view = paramView(p, e);
  final a = view.show(p.min), b = view.show(p.max);
  final least = math.min(a, b), most = math.max(a, b);
  // Never past what the filter takes: that part of a track does nothing.
  final lo = math.max(view.lo ?? least, least);
  final hi = math.min(view.hi ?? most, most);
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

/// Where the round values of [p]'s track are, 0 to 1, for its ticks: 1, 2
/// and 5 of each decade on a log track, every digit on a short one, an
/// even step on a linear one.
List<double> paramScale(DoubleParam p, AudioEffect e) {
  final (lo, hi, log) = paramRange(p, e);
  if (!(hi > lo) || !lo.isFinite || !hi.isFinite) return const [];
  const slack = 1e-9;
  final out = <double>[];
  if (log) {
    final span = hi / lo;
    final digits = span <= 100
        ? const [1, 2, 3, 4, 5, 6, 7, 8, 9]
        : const [1, 2, 5];
    final from = (math.log(lo) / math.ln10 - slack).floor();
    final to = (math.log(hi) / math.ln10 + slack).ceil();
    for (var d = from; d <= to; d++) {
      for (final m in digits) {
        final v = m * math.pow(10, d).toDouble();
        if (v < lo * (1 - slack) || v > hi * (1 + slack)) continue;
        out.add(math.log(v / lo) / math.log(span));
      }
    }
    return out;
  }
  final span = hi - lo;
  final rough = span / 12;
  final unit = math.pow(10, (math.log(rough) / math.ln10).floor()).toDouble();
  final step =
      unit * [1, 2, 5, 10].firstWhere((m) => m * unit >= rough - slack);
  for (var n = (lo / step - slack).ceil(); n * step <= hi + step * slack; n++) {
    out.add((n * step - lo) / span);
  }
  return out;
}

/// What the two ends of [p]'s track read, short: "−60" and "0", "20" and
/// "20k".
(String, String) paramEnds(DoubleParam p, AudioEffect e) {
  final (lo, hi, _) = paramRange(p, e);
  String short(double v) {
    final a = v.abs(), k = a >= 1000;
    var s = (k ? a / 1000 : a).toStringAsFixed(a >= 100 && !k ? 0 : 2);
    if (s.contains('.')) s = s.replaceFirst(RegExp(r'\.?0+$'), '');
    return '${v < 0 && s != '0' ? '−' : ''}$s${k ? 'k' : ''}';
  }

  return (short(lo), short(hi));
}

/// [p] one step up (+1) or down (−1) from its value on [e]: a hundredth of
/// its track, a tenth of that when [fine], [times] of them at once, and
/// never less than one unit of what the cell shows.
double paramNudge(
  DoubleParam p,
  AudioEffect e,
  int direction, {
  bool fine = false,
  int times = 1,
}) {
  final view = paramView(p, e);
  final now = p.get(e);
  final step = direction * times * (fine ? 0.001 : 0.01);
  final next = paramFrom(p, e, (paramAt(p, e, now) + step).clamp(0.0, 1.0));
  final shown = view.show(now);
  if ((view.show(next) - shown) * direction > 0 &&
      view.text(next) != view.text(now)) {
    return next;
  }
  final (lo, hi, _) = paramRange(p, e);
  if (direction > 0 ? shown >= hi : shown <= lo) return now;
  // The decimals on the side it goes to.
  final k = math.pow(10, view.digitsAt(shown + direction * 1e-9)).toDouble();
  final unit = ((shown * k).round() + direction) / k;
  return view.store(unit.clamp(lo, hi)).clamp(p.min, p.max);
}

/// The neutral point of [p] on [e], stored, when its values go both ways
/// from one: its control fills from there.
double? paramCenter(DoubleParam p, AudioEffect e) {
  final name = '${e.filterName}.${p.name}';
  if (name == 'extrastereo.m') return 1;
  final view = paramView(p, e);
  final (lo, hi, _) = paramRange(p, e);
  if (lo >= 0 || hi <= 0) return null;
  return view.plus || _bothWays.contains(name) ? view.store(0) : null;
}

const _bothWays = {
  'aexciter.blend',
  'atilt.slope',
  'crystalizer.i',
  'stereotools.balance_in',
  'stereotools.balance_out',
  'stereotools.base',
};

/// Shares of the untouched sound: compared with one another, not turned.
const _shares = {'mix', 'dry', 'wet', 'drymix', 'original'};

/// Stages whose numbers are typed, or many alike set side by side.
const _notTurned = {
  'biquad',
  'surround',
  'adenorm',
  'arnndn',
  'aiir',
  'compensationdelay',
};

/// Whether [p] is a knob in a stage that has them.
bool turnsParam(ParamSpec p) => p is DoubleParam && !_shares.contains(p.name);

/// Whether the main [params] of [e] are knobs: set by ear, so most of
/// them must move on the running filter.
bool stageTurns(AudioEffect e, List<ParamSpec> params) {
  if (_notTurned.contains(e.filterName)) return false;
  final turned = params.where(turnsParam);
  final live = turned.where((p) => isLiveOption(e, p.name)).length;
  return live * 2 > turned.length;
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
