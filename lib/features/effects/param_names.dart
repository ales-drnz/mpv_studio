import '../../generated/filter_catalog.dart';

// People's names for FFmpeg's: the options of the enumerated parameters,
// and the speakers of the surround upmix.

const Map<String, String> _names = {
  // Structures and number formats.
  'di': 'Direct I', 'dii': 'Direct II', 'tdi': 'Transposed I',
  'tdii': 'Transposed II', 'latt': 'Lattice', 'svf': 'State variable',
  'zdf': 'Zero delay',
  's16': '16-bit', 's32': '32-bit', 'f32': '32-bit float',
  'f64': '64-bit float', 'dbl': '64-bit float', 'flt': '32-bit float',
  'i32': '32-bit', 'i16': '16-bit', 'float': '32-bit float',
  'double': '64-bit float',
  // Scales and detectors.
  'lin': 'Linear', 'log': 'Logarithmic', 'rms': 'RMS', 'avg': 'Average',
  'ptp': 'Peak to peak', 'dev': 'Deviation',
  'linlin': 'Linear', 'linlog': 'Hz, dB', 'loglin': 'Octaves, linear',
  'loglog': 'Octaves, dB',
  // Dynamic equalizer.
  'cutbelow': 'Cut below', 'cutabove': 'Cut above',
  'boostbelow': 'Boost below', 'boostabove': 'Boost above',
  'lowshelf': 'Low shelf', 'highshelf': 'High shelf',
  'bandpass': 'Band-pass', 'lowpass': 'Low-pass', 'highpass': 'High-pass',
  // Emphasis.
  'col': 'Columbia', 'emi': 'EMI', 'bsi': 'BSI 78 rpm', 'riaa': 'RIAA',
  'cd': 'CD', '50fm': 'FM 50 µs', '75fm': 'FM 75 µs',
  '50kf': 'FM 50 µs, soft', '75kf': 'FM 75 µs, soft',
  // Windows.
  'rect': 'Rectangular', 'hann': 'Hann', 'flattop': 'Flat top',
  'bharris': 'Blackman-Harris', 'bnuttall': 'Blackman-Nuttall',
  'bhann': 'Bartlett-Hann', 'gauss': 'Gaussian', 'nuttall3': 'Nuttall, 3 terms',
  'mnuttall3': 'Nuttall, 3 terms, minimal',
  // Repair, oscillators, clipping curves.
  'add': 'Overlap-add', 'save': 'Overlap-save',
  'sawup': 'Saw up', 'sawdown': 'Saw down',
  'bpm': 'BPM', 'ms': 'ms', 'hz': 'Hz', 'dc': 'DC', 'ac': 'AC',
  'tanh': 'Tanh', 'atan': 'Arctangent', 'exp': 'Exponential',
  'alg': 'Algebraic', 'sin': 'Sine', 'erf': 'Error function',
  // Loudness.
  'shortterm': 'Short-term', 'LUFS': 'LUFS', 'LU': 'LU',
};

const Map<String, Map<String, String>> _own = {
  'afade.curve': {
    'nofade': 'None',
    'tri': 'Linear',
    'qsin': 'Quarter sine',
    'esin': 'Exponential sine',
    'hsin': 'Half sine',
    'ipar': 'Inverted parabola',
    'qua': 'Quadratic',
    'cub': 'Cubic',
    'squ': 'Square root',
    'cbr': 'Cubic root',
    'par': 'Parabola',
    'iqsin': 'Inverted quarter sine',
    'ihsin': 'Inverted half sine',
    'dese': 'Double exponential seat',
    'desi': 'Double exponential sigmoid',
    'losi': 'Logistic sigmoid',
    'sinc': 'Sine cardinal',
    'isinc': 'Inverted sine cardinal',
    'quat': 'Quartic',
    'quatr': 'Quartic root',
    'qsin2': 'Quarter sine squared',
    'hsin2': 'Half sine squared',
  },
  'afade.type': {'in': 'Fade in', 'out': 'Fade out'},
  'deesser.s': {'i': 'Input', 'o': 'Output', 'e': 'What it takes off'},
  'anlmdn.output': {'i': 'Input', 'o': 'Output', 'n': 'Noise'},
  'afftdn.output_mode': {'noise': 'Noise'},
  'aiir.process': {'d': 'Direct', 's': 'Serial', 'p': 'Parallel'},
  'aiir.format': {
    'll': 'Lattice-ladder',
    'sf': 'Analog transfer function',
    'tf': 'Digital transfer function',
    'zp': 'Zeros and poles',
    'pr': 'Zeros and polar poles, rad',
    'pd': 'Zeros and polar poles, deg',
    'sp': 'Analog zeros and poles',
  },
  'surround.lfe_mode': {'add': 'Added', 'sub': 'Taken from the fronts'},
  'hdcd.analyze_mode': {
    'off': 'Off',
    'lle': 'Low-level extension',
    'pe': 'Peak extension',
    'cdt': 'Code detect timer',
    'tgm': 'Unmatched target gain',
  },
  'afwtdn.wavet': {
    'sym2': 'Symlet 2',
    'sym4': 'Symlet 4',
    'sym10': 'Symlet 10',
    'rbior68': 'Biorthogonal 6.8',
    'deb10': 'Daubechies 10',
    'coif5': 'Coiflet 5',
    'bl3': 'Battle-Lemarié 3',
  },
  'stereotools.mode': {
    'lr>lr': 'L R to L R',
    'lr>ms': 'L R to M S',
    'ms>lr': 'M S to L R',
    'lr>ll': 'L to both',
    'lr>rr': 'R to both',
    'lr>l+r': 'Mono, L + R',
    'lr>rl': 'Swap L and R',
    'ms>ll': 'M S to L L',
    'ms>rr': 'M S to R R',
    'ms>rl': 'M S to R L',
    'lr>l-r': 'Difference, L − R',
  },
};

/// The name of the option [label] of [param] of [filter].
String optionName(String? filter, String param, String label) {
  final l = _own['$filter.$param']?[label] ?? _names[label];
  if (l != null || label.isEmpty) return l ?? label;
  return label[0].toUpperCase() + label.substring(1);
}

/// The options FFmpeg has twice, under another name.
const _again = {'begin', 'end', 'hanning'};

/// The options of [p] to choose among: one for each thing it can do. FFmpeg
/// lists many twice, whole and as a letter; the one picked always stays.
List<({String label, Object value})> choicesOf(EnumParam p, Object? picked) {
  bool twice(String label) =>
      (_again.contains(label) &&
          p.options.any((o) => o.label == 'start' || o.label == 'hann')) ||
      (label.length == 1 &&
          p.options.any((o) => o.label.length > 1 && o.label[0] == label));
  return [
    for (final o in p.options)
      if (o.value == picked || !twice(o.label)) o,
  ];
}

const _speakers = {
  'fc': 'Centre',
  'fl': 'Front left',
  'fr': 'Front right',
  'sl': 'Side left',
  'sr': 'Side right',
  'bl': 'Back left',
  'br': 'Back right',
  'bc': 'Back centre',
  'ch': 'All',
  'all': 'All',
  'lfe': 'LFE',
};

/// The name of an option of surround that is one speaker's.
String? speakerLabel(String name) {
  final level = RegExp(r'^([a-z]+)_(in|out)$').firstMatch(name);
  if (level != null) {
    final s = _speakers[level[1]];
    return s == null ? null : '$s ${level[2]}';
  }
  final spread = RegExp(r'^([a-z]+)([xy])$').firstMatch(name);
  final s = spread == null ? null : _speakers[spread[1]];
  return s == null ? null : '$s ${spread![2] == 'x' ? 'width' : 'depth'}';
}
