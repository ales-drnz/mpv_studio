import 'dart:math' as math;

import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../audio/biquad.dart';
import '../../../audio/pcm_analysis.dart';
import '../../../generated/filter_catalog.dart';
import '../../../ui/glyphs.dart';
import '../../../ui/widgets/meta_line.dart' show metaSeparator;
import '../impulse_stages.dart';
import '../rack_catalog.dart';
import '../runtime_params.dart';
import 'fx_parts.dart';
import 'stage_levels.dart';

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

/// The gain the compressor takes off now, in dB (negative), from its
/// levels before and after; null without both.
double? gainReduction(StageLevels? l, {double makeupDb = 0}) {
  if (l == null) return null;
  final pre = l.pre.level, post = l.post.level;
  if (pre <= SideLevels.floor || post <= SideLevels.floor) return null;
  return math.min(0, post - makeupDb - pre);
}

/// The compressor's makeup, in dB.
double makeupDb(AcompressorEffect c) => _toDb(c.makeup);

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
      final gr = e.enabled
          ? gainReduction(levels, makeupDb: makeupDb(c))
          : null;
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
        for (final p in d?.params ?? const <ParamSpec>[])
          if (p is DoubleParam || p is IntParam) paramValue(p, e),
      ].take(2).toList();
      if (shown.isEmpty) return '$off${stageSubtitle(e)}';
      return '$off${shown.join(s)}';
  }
}

String _trim(double v) =>
    v == v.roundToDouble() ? '${v.round()}' : v.toStringAsFixed(1);

/// The parameters the board shows as cells before "Advanced", in
/// order, for the filters whose catalog order is not the board's.
const Map<AudioFilter, List<String>> kBoardMain = {
  AudioFilter.acompressor: [
    'threshold',
    'ratio',
    'knee',
    'attack',
    'release',
    'makeup',
    'detection',
    'link',
    'mix',
  ],
};

/// The phone board's cells, two to a row: the times paired, the knee
/// after the makeup.
const Map<AudioFilter, List<String>> kBoardPhoneMain = {
  AudioFilter.acompressor: [
    'threshold',
    'ratio',
    'attack',
    'release',
    'makeup',
    'knee',
    'detection',
    'link',
  ],
};

/// The parameters of [d] split as the board shows them: the cells, then
/// the rest under "Advanced". The [phone]'s cells are its own.
(List<ParamSpec>, List<ParamSpec>) boardParams(
  FilterDescriptor d, {
  bool phone = false,
}) {
  final params = [
    for (final p in d.params)
      if (p is! StringParam || !d.fileBacked) p,
  ];
  final order = (phone ? kBoardPhoneMain : kBoardMain)[d.filter];
  if (order == null) {
    return (params.take(6).toList(), params.skip(6).toList());
  }
  final byName = {for (final p in params) p.name: p};
  final main = [for (final n in order) ?byName[n]];
  final rest = [
    for (final p in params)
      if (!order.contains(p.name)) p,
  ];
  // Choices before levels, as the board lists them.
  return (
    main,
    [...rest.whereType<EnumParam>(), ...rest.where((p) => p is! EnumParam)],
  );
}

const _labels = {'level_sc': 'Sidechain level', 'level_in': 'Level in'};

/// A parameter's name as a label: "width_type" as "Width type".
String paramLabel(String name) {
  if (_labels[name] case final l?) return l;
  final s = name.replaceAll('_', ' ');
  return s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);
}

/// How a number parameter shows on the board: in its musical unit
/// (decibels for the compressor's linear levels, milliseconds, percent),
/// with its track over that unit.
class ParamView {
  const ParamView({
    this.unit,
    this.show = _same,
    this.store = _same,
    this.digits = 2,
    this.log = false,
    this.plus = false,
  });

  final String? unit;

  /// The stored value as shown, and back.
  final double Function(double) show, store;
  final int digits;

  /// A log track.
  final bool log;

  /// "+" before a positive value.
  final bool plus;

  static double _same(double v) => v;

  String text(double stored) {
    final v = show(stored);
    if (digits == 0) return signed(v, 0, plus: plus);
    return signed(v, digits, plus: plus);
  }
}

double _toDb(double v) => 20 * math.log(v) / math.ln10;
double _fromDb(double v) => math.pow(10, v / 20).toDouble();
double _toPct(double v) => v * 100;
double _fromPct(double v) => v / 100;

/// The view of [p] on [e].
ParamView paramView(DoubleParam p, AudioEffect e) {
  final compressor = e.filter == AudioFilter.acompressor;
  switch (p.name) {
    case 'gain':
      return const ParamView(unit: 'dB', digits: 1, plus: true);
    case 'frequency':
      return const ParamView(unit: 'Hz', digits: 0, log: true);
    case 'width':
      return ParamView(unit: _widthUnit(e), digits: 2);
    case 'mix':
      return const ParamView(
        unit: '%',
        show: _toPct,
        store: _fromPct,
        digits: 0,
      );
    case 'threshold' || 'knee' || 'level_in' || 'level_sc' when compressor:
      return const ParamView(
        unit: 'dB',
        show: _toDb,
        store: _fromDb,
        digits: 1,
      );
    case 'makeup' when compressor:
      return const ParamView(
        unit: 'dB',
        show: _toDb,
        store: _fromDb,
        digits: 1,
        plus: true,
      );
    case 'ratio':
      return const ParamView(unit: ':1', digits: 1);
    case 'attack' || 'release':
      return const ParamView(unit: 'ms', digits: 0, log: true);
    default:
      final log = logScaled(p.name, p.min);
      final a = math.max(p.min.abs(), p.max.abs());
      return ParamView(digits: a >= 1000 ? 0 : (a >= 100 ? 1 : 2), log: log);
  }
}

/// The unit of [p] on [e], when it has one.
String? paramUnit(ParamSpec p, AudioEffect e) =>
    p is DoubleParam ? paramView(p, e).unit : null;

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

/// Whether [p]'s options read as figures (mono): the width's units.
bool monoOptions(ParamSpec p) => p.name == 'width_type';

/// An option of an enumerated parameter as the board writes it: the
/// width's units by their signs, short words in capitals (RMS), others
/// capitalised.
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
  if (label.isEmpty) return label;
  if (label.length <= 3) return label.toUpperCase();
  return label[0].toUpperCase() + label.substring(1);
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

/// [p]'s track in its shown unit: low end, high end, and whether log.
(double, double, bool) paramRange(DoubleParam p, AudioEffect e) {
  final view = paramView(p, e);
  var (lo, hi) = (p.min, p.max);
  if (view.log && p.name == 'frequency' || logScaled(p.name, p.min)) {
    (lo, hi) = logRange(p.name, p.min, p.max);
  }
  final a = view.show(lo), b = view.show(hi);
  return (math.min(a, b), math.max(a, b), view.log && a > 0);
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
  final shown = log ? lo * math.pow(hi / lo, t).toDouble() : lo + (hi - lo) * t;
  final k = math.pow(10, view.digits).toDouble();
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
