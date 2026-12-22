import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../generated/filter_catalog.dart';
import 'rack_catalog.dart';

/// The options mpv_audio_kit moves on the running filter graph
/// (`af-command`), by filter: a change to any other option, or to a filter
/// missing here, rebuilds the filter. Read off the library's typed
/// effects; test/effects/runtime_params_test.dart checks it against them.
const Map<String, Set<String>> kRuntimeParams = {
  'acompressor': {
    'attack',
    'detection',
    'knee',
    'level_in',
    'level_sc',
    'link',
    'makeup',
    'mix',
    'mode',
    'ratio',
    'release',
    'threshold',
  },
  'acrusher': {
    'aa',
    'bits',
    'dc',
    'level_in',
    'level_out',
    'lfo',
    'lforange',
    'lforate',
    'mix',
    'mode',
    'samples',
  },
  'adelay': {'delays'},
  'adenorm': {'level', 'type'},
  'adrc': {'attack', 'channels', 'release', 'transfer'},
  'adynamicequalizer': {
    'attack',
    'auto',
    'dfrequency',
    'dftype',
    'dqfactor',
    'makeup',
    'mode',
    'range',
    'ratio',
    'release',
    'tfrequency',
    'tftype',
    'threshold',
    'tqfactor',
  },
  'adynamicsmooth': {'basefreq', 'sensitivity'},
  'aemphasis': {'level_in', 'level_out', 'mode', 'type'},
  'aexciter': {
    'amount',
    'blend',
    'ceil',
    'drive',
    'freq',
    'level_in',
    'level_out',
    'listen',
  },
  'afade': {
    'curve',
    'duration',
    'nb_samples',
    'silence',
    'start_sample',
    'start_time',
    'type',
    'unity',
  },
  'afftdn': {
    'adaptivity',
    'floor_offset',
    'gain_smooth',
    'noise_floor',
    'noise_link',
    'noise_reduction',
    'output_mode',
    'residual_floor',
    'sample_noise',
    'track_noise',
    'track_residual',
  },
  'afreqshift': {'level', 'shift'},
  'afwtdn': {'adaptive', 'percent', 'profile', 'sigma', 'softness'},
  'agate': {'level_in', 'level_sc', 'link', 'makeup', 'mode', 'range', 'ratio'},
  'alimiter': {
    'asc',
    'asc_level',
    'level',
    'level_in',
    'level_out',
    'limit',
    'release',
  },
  'allpass': {
    'channels',
    'frequency',
    'mix',
    'normalize',
    'order',
    'width',
    'width_type',
  },
  'anlmdn': {'output', 'patch', 'research', 'smooth', 'strength'},
  'aphaseshift': {'level', 'shift'},
  'apsyclip': {
    'adaptive',
    'clip',
    'diff',
    'iterations',
    'level',
    'level_in',
    'level_out',
  },
  'arnndn': {'mix', 'model'},
  'asoftclip': {'output', 'oversample', 'param', 'threshold', 'type'},
  'asubboost': {
    'boost',
    'channels',
    'cutoff',
    'decay',
    'delay',
    'dry',
    'feedback',
    'slope',
    'wet',
  },
  'asubcut': {'cutoff', 'level', 'order'},
  'asupercut': {'cutoff', 'level', 'order'},
  'asuperpass': {'centerf', 'level', 'order', 'qfactor'},
  'asuperstop': {'centerf', 'level', 'order', 'qfactor'},
  'atempo': {'tempo'},
  'atilt': {'freq', 'level', 'order', 'slope', 'width'},
  'bandpass': {
    'channels',
    'csg',
    'frequency',
    'mix',
    'normalize',
    'width',
    'width_type',
  },
  'bandreject': {
    'channels',
    'frequency',
    'mix',
    'normalize',
    'width',
    'width_type',
  },
  'bass': {
    'channels',
    'frequency',
    'gain',
    'mix',
    'normalize',
    'width',
    'width_type',
  },
  'biquad': {
    'a0',
    'a1',
    'a2',
    'b0',
    'b1',
    'b2',
    'channels',
    'mix',
    'normalize',
  },
  'compensationdelay': {'cm', 'dry', 'm', 'mm', 'temp', 'wet'},
  'crossfeed': {'level_in', 'level_out', 'range', 'slope', 'strength'},
  'crystalizer': {'c', 'i'},
  'dialoguenhance': {'enhance', 'original', 'voice'},
  'dynaudnorm': {
    'altboundary',
    'channels',
    'compress',
    'correctdc',
    'coupling',
    'curve',
    'framelen',
    'gausssize',
    'maxgain',
    'overlap',
    'peak',
    'targetrms',
    'threshold',
  },
  'equalizer': {
    'channels',
    'frequency',
    'gain',
    'mix',
    'normalize',
    'width',
    'width_type',
  },
  'extrastereo': {'c', 'm'},
  'firequalizer': {'gain', 'gain_entry'},
  'highpass': {
    'channels',
    'frequency',
    'mix',
    'normalize',
    'width',
    'width_type',
  },
  'highshelf': {
    'channels',
    'frequency',
    'gain',
    'mix',
    'normalize',
    'width',
    'width_type',
  },
  'lowpass': {
    'channels',
    'frequency',
    'mix',
    'normalize',
    'width',
    'width_type',
  },
  'lowshelf': {
    'channels',
    'frequency',
    'gain',
    'mix',
    'normalize',
    'width',
    'width_type',
  },
  'silenceremove': {
    'start_mode',
    'start_threshold',
    'stop_mode',
    'stop_threshold',
  },
  'speechnorm': {
    'channels',
    'compression',
    'expansion',
    'fall',
    'invert',
    'link',
    'peak',
    'raise',
    'rms',
    'threshold',
  },
  'stereotools': {
    'balance_in',
    'balance_out',
    'base',
    'bmode_in',
    'bmode_out',
    'delay',
    'level_in',
    'level_out',
    'mlev',
    'mode',
    'mpan',
    'mutel',
    'muter',
    'phase',
    'phasel',
    'phaser',
    'sbal',
    'sclevel',
    'slev',
    'softclip',
  },
  'stereowiden': {'crossfeed', 'drymix', 'feedback'},
  'surround': {
    'allx',
    'ally',
    'angle',
    'bc_in',
    'bc_out',
    'bcx',
    'bcy',
    'bl_in',
    'bl_out',
    'blx',
    'bly',
    'br_in',
    'br_out',
    'brx',
    'bry',
    'fc_in',
    'fc_out',
    'fcx',
    'fcy',
    'fl_in',
    'fl_out',
    'flx',
    'fly',
    'focus',
    'fr_in',
    'fr_out',
    'frx',
    'fry',
    'level_in',
    'level_out',
    'lfe',
    'lfe_in',
    'lfe_mode',
    'lfe_out',
    'overlap',
    'sl_in',
    'sl_out',
    'slx',
    'sly',
    'smooth',
    'sr_in',
    'sr_out',
    'srx',
    'sry',
  },
  'tiltshelf': {
    'channels',
    'frequency',
    'gain',
    'mix',
    'normalize',
    'width',
    'width_type',
  },
  'treble': {
    'channels',
    'frequency',
    'gain',
    'mix',
    'normalize',
    'width',
    'width_type',
  },
  'virtualbass': {'strength'},
};

/// Whether turning [from] into [to] moves only options the running graph
/// takes live, so a slider drag can be heard as it moves. A change that
/// would rebuild the filter is better sent once, when the drag ends.
bool changesLive(AudioEffect from, AudioEffect to) {
  if (from.runtimeType != to.runtimeType || from.enabled != to.enabled) {
    return false;
  }
  // A convolution moves its gain and mix on the running graph.
  if (from is ConvolutionEffect && to is ConvolutionEffect) {
    return from.ir == to.ir;
  }
  final d = descriptorOf(to.filter);
  if (d == null) return from == to;
  final live = kRuntimeParams[d.name] ?? const <String>{};
  for (final ParamSpec p in d.params) {
    if (_value(p, from) != _value(p, to) && !live.contains(p.name)) {
      return false;
    }
  }
  return true;
}

Object? _value(ParamSpec p, AudioEffect e) => switch (p) {
  DoubleParam d => d.get(e),
  IntParam i => i.get(e),
  BoolParam b => b.get(e),
  EnumParam en => en.get(e),
  StringParam s => s.get(e),
};

/// Whether [option] of [effect] moves on the running filter (true) or
/// rebuilds it (false).
bool isLiveOption(AudioEffect effect, String option) =>
    kRuntimeParams[descriptorOf(effect.filter)?.name]?.contains(option) ??
    false;

/// The slider tag of [option] of [effect], and its explanation.
(String, String) liveTagOf(AudioEffect effect, String option) =>
    isLiveOption(effect, option)
    ? ('live', 'Moves on the running filter, without a gap')
    : ('rebuild', 'Rebuilds the filter: a short gap in the sound');

/// Whether an option named [name] reads better on a log track:
/// frequencies, rates, times, ratios, Q factors and tempi, whose useful
/// values sit in the bottom tenth of a linear one. A frequency from 0 Hz
/// goes on a log track from [hzFloor] (see [logRange]); anything else
/// needs a range above zero.
bool logScaled(String name, double min) {
  if (isHzParam(name)) return true;
  if (min <= 0) return false;
  final n = name.toLowerCase();
  return n == 'attack' ||
      n == 'release' ||
      n == 'ratio' ||
      n.contains('delay') ||
      n.contains('qfactor') ||
      n == 'tempo' ||
      n == 'lforate';
}

/// Whether the parameter called [name] is a frequency.
bool isHzParam(String name) {
  final n = name.toLowerCase();
  return n == 'f' ||
      n == 'hz' ||
      n.contains('freq') ||
      n == 'centerf' ||
      n == 'cutoff';
}

/// The lowest frequency a log track for a frequency from 0 Hz starts at.
const double hzFloor = 10;

/// The highest frequency worth a track: past hearing, a catalog maximum
/// of 999999 Hz would put the audible band in the first half.
const double hzCeiling = 24000;

/// The range a slider for [name] spans, for a catalog range of [min] to
/// [max]: a frequency is held between [hzFloor] and [hzCeiling] (the
/// engine still takes the other values typed or reset to).
(double, double) logRange(String name, double min, double max) {
  if (!isHzParam(name)) return (min, max);
  final lo = min <= 0 ? hzFloor : min;
  final hi = max > hzCeiling ? hzCeiling : max;
  return hi > lo ? (lo, hi) : (min, max);
}
