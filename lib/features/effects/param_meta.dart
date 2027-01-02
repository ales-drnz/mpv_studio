import 'dart:math' as math;

import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../generated/filter_catalog.dart';
import 'board/fx_parts.dart' show signed;
import 'param_names.dart';
import 'runtime_params.dart';
import 'stage_items.dart' show kItemText;

// What the app calls every filter and parameter, the unit it shows each
// in, the scale of its track and which come first: one table for the
// inspector, the rack, the browser and the screen readers. FFmpeg's own
// names stay in sight as the stage's wire name.

/// The filters' names. Those missing have one of their own in the catalog.
const Map<String, String> kFilterTitles = {
  'acontrast': 'Contrast',
  'acrusher': 'Bit crusher',
  'adeclick': 'Declicker',
  'adeclip': 'Declipper',
  'adecorrelate': 'Decorrelator',
  'adelay': 'Channel delay',
  'adenorm': 'Denormal guard',
  'aderivative': 'Derivative',
  'adrc': 'Spectral dynamics',
  'adynamicequalizer': 'Dynamic EQ',
  'adynamicsmooth': 'Dynamic smoothing',
  'aecho': 'Echo',
  'aemphasis': 'Emphasis',
  'aexciter': 'Exciter',
  'afade': 'Fade',
  'afftdn': 'FFT noise reduction',
  'afftfilt': 'FFT expression',
  'aformat': 'Format',
  'afreqshift': 'Frequency shift',
  'afwtdn': 'Wavelet noise reduction',
  'agate': 'Gate',
  'aiir': 'IIR filter',
  'aintegral': 'Integral',
  'alimiter': 'Limiter',
  'allpass': 'All-pass',
  'anequalizer': 'Parametric EQ',
  'anlmdn': 'Non-local noise reduction',
  'apad': 'Padding',
  'aphaser': 'Phaser',
  'aphaseshift': 'Phase shift',
  'apsyclip': 'Psychoacoustic clipper',
  'apulsator': 'Pulsator',
  'aresample': 'Resampler',
  'asetrate': 'Set rate',
  'asoftclip': 'Soft clipper',
  'asubcut': 'Subsonic cut',
  'asupercut': 'Ultrasonic cut',
  'asuperpass': 'Steep band-pass',
  'asuperstop': 'Steep band-stop',
  'atempo': 'Tempo',
  'atilt': 'Spectral tilt',
  'bandpass': 'Band-pass',
  'bandreject': 'Notch',
  'biquad': 'Raw biquad',
  'compand': 'Compander',
  'compensationdelay': 'Distance delay',
  'dcshift': 'DC offset',
  'deesser': 'De-esser',
  'dialoguenhance': 'Dialogue enhancer',
  'drmeter': 'Dynamic range meter',
  'dynaudnorm': 'Dynamic normalizer',
  'earwax': 'Earwax',
  'ebur128': 'EBU R 128',
  'equalizer': 'Peaking EQ',
  'firequalizer': 'Linear-phase EQ',
  'flanger': 'Flanger',
  'haas': 'Haas widener',
  'hdcd': 'HDCD decoder',
  'highpass': 'High-pass',
  'highshelf': 'High shelf',
  'lowpass': 'Low-pass',
  'lowshelf': 'Low shelf',
  'mcompand': 'Multiband compander',
  'silenceremove': 'Silence remover',
  'speechnorm': 'Speech normalizer',
  'stereotools': 'Stereo tools',
  'stereowiden': 'Stereo widener',
  'surround': 'Surround upmix',
  'tiltshelf': 'Tilt shelf',
  'tremolo': 'Tremolo',
  'vibrato': 'Vibrato',
  'virtualbass': 'Virtual bass',
};

/// The parameters' labels where the option's own name does not say it, by
/// "filter.option" or, for every filter, by the option alone.
const Map<String, String> _labels = {
  'level_sc': 'Sidechain level',
  'level_in': 'Input',
  'level_out': 'Output',
  'in_gain': 'Input',
  'out_gain': 'Output',
  'blocksize': 'Zero-phase block',
  'csg': 'Constant skirt',
  'adelay.all': 'Last delay for the rest',
  'pan.args': 'Channel gains',
  'channelmap.map': 'Mapping',
  'aeval.exprs': 'Expressions',
  'dcshift.limitergain': 'Limiter knee',
  'adeclip.hsize': 'Histogram size',
  'adynamicequalizer.auto': 'Automatic threshold',
  'ebur128.dualmono': 'Dual mono',
  'ebur128.framelog': 'Log level',
  'ebur128.panlaw': 'Pan law',
  'aeval.channel_layout': 'Channel layout',
  'afftfilt.imag': 'Imaginary part',
  'afftfilt.real': 'Real part',
  'flanger.interp': 'Interpolation',
  'aformat.sample_fmts': 'Sample formats',
  'agate.sc': 'Sidechain',
  'hdcd.force_pe': 'Force peak extension',
  'hdcd.disable_autoconvert': 'Keep the sample format',
  'firequalizer.wfunc': 'Window',
  'firequalizer.fft2': 'Two channels at once',
  'firequalizer.multi': 'Each channel on its own',
  'firequalizer.min_phase': 'Minimum phase',
  'firequalizer.scale': 'Gain scale',
  'firequalizer.dumpscale': 'Dump scale',
  'firequalizer.dumpfile': 'Dump file',
  'firequalizer.fixed': 'Fixed frame size',
  'anequalizer.fscale': 'Frequency scale',
  'anequalizer.mgain': 'Drawn gain',
  'asoftclip.param': 'Curve shape',
  'asoftclip.oversample': 'Oversampling',
  'speechnorm.rms': 'Target RMS',
  'surround.lfe_low': 'LFE from',
  'surround.lfe_high': 'LFE to',
  'surround.lfe': 'LFE channel',
  'surround.lfe_mode': 'LFE mode',
  'afwtdn.wavet': 'Wavelet',
  'aphaser.type': 'Shape',
  'asetrate.sample_rate': 'Sample rate',
  'aresample.sample_rate': 'Sample rate',
  'transform': 'Structure',
  'cutoff': 'Cutoff',
  'centerf': 'Frequency',
  'qfactor': 'Q',
  'arorder': 'Model order',
  'asc': 'Auto release',
  'asc_level': 'Auto release amount',
  'channel_layout': 'Channel layout',
  'win_size': 'Window size',
  'win_func': 'Window',
  'lfo': 'LFO',
  'lforange': 'LFO range',
  'lforate': 'LFO rate',
  'offset_l': 'Phase left',
  'offset_r': 'Phase right',
  'acrusher.aa': 'Anti-aliasing',
  'acrusher.dc': 'DC bias',
  'acrusher.samples': 'Sample reduction',
  'adynamicequalizer.dfrequency': 'Detector frequency',
  'adynamicequalizer.dftype': 'Detector shape',
  'adynamicequalizer.dqfactor': 'Detector Q',
  'adynamicequalizer.tfrequency': 'Frequency',
  'adynamicequalizer.tftype': 'Shape',
  'adynamicequalizer.tqfactor': 'Q',
  'adynamicsmooth.basefreq': 'Base frequency',
  'aexciter.ceil': 'Ceiling',
  'aexciter.freq': 'From',
  'afade.nb_samples': 'Length in samples',
  'afade.silence': 'Quiet end',
  'afade.start_sample': 'Start sample',
  'afade.unity': 'Loud end',
  'alimiter.latency': 'Make up latency',
  'alimiter.level': 'Auto level',
  'alimiter.limit': 'Ceiling',
  'anequalizer.params': 'Bands as text',
  'apad.pad_dur': 'Pad by',
  'apad.pad_len': 'Pad by samples',
  'apad.packet_size': 'Packet size',
  'apad.whole_dur': 'Pad to',
  'apad.whole_len': 'Pad to samples',
  'apsyclip.diff': 'Difference only',
  'apsyclip.level': 'Auto level',
  'apulsator.ms': 'Period',
  'apulsator.hz': 'Rate',
  'apulsator.bpm': 'Tempo',
  'atilt.freq': 'Frequency',
  'mcompand.crossover': 'Up to',
  'mcompand.args': 'Bands as text',
  'aecho.delay': 'Delay',
  'aecho.decay': 'Level',
  'aecho.delays': 'Delays as text',
  'aecho.decays': 'Levels as text',
  'chorus.decay': 'Level',
  'chorus.delays': 'Delays as text',
  'chorus.decays': 'Levels as text',
  'chorus.depths': 'Depths as text',
  'chorus.speeds': 'Speeds as text',
  'compand.in': 'In',
  'compand.out': 'Out',
  'compand.points': 'Curve as text',
  'compand.volume': 'Starting level',
  'firequalizer.gain': 'Gain expression',
  'firequalizer.gain_entry': 'Points as text',
  'compensationdelay.cm': 'Centimetres',
  'compensationdelay.m': 'Metres',
  'compensationdelay.mm': 'Millimetres',
  'compensationdelay.temp': 'Air temperature',
  'crossfeed.range': 'Treble cut',
  'crystalizer.c': 'Prevent clipping',
  'crystalizer.i': 'Intensity',
  'deesser.f': 'Keep treble',
  'deesser.i': 'Intensity',
  'deesser.m': 'Amount',
  'deesser.s': 'Listen to',
  'dynaudnorm.altboundary': 'Hard edges',
  'dynaudnorm.correctdc': 'Remove DC',
  'dynaudnorm.framelen': 'Frame',
  'dynaudnorm.gausssize': 'Smoothing window',
  'dynaudnorm.maxgain': 'Maximum gain',
  'dynaudnorm.targetrms': 'Target RMS',
  'extrastereo.c': 'Prevent clipping',
  'extrastereo.m': 'Amount',
  'hdcd.cdt_ms': 'Code timer',
  'loudnorm.I': 'Target',
  'loudnorm.LRA': 'Range',
  'loudnorm.TP': 'True peak',
  'loudnorm.linear': 'Linear when measured',
  'loudnorm.dual_mono': 'Dual mono',
  'loudnorm.measured_I': 'Measured loudness',
  'loudnorm.measured_LRA': 'Measured range',
  'loudnorm.measured_TP': 'Measured true peak',
  'loudnorm.measured_thresh': 'Measured threshold',
  'silenceremove.start_duration': 'Sound needed to start',
  'silenceremove.start_silence': 'Silence kept at start',
  'silenceremove.start_periods': 'Start periods',
  'silenceremove.stop_duration': 'Silence needed to stop',
  'silenceremove.stop_silence': 'Silence kept at end',
  'silenceremove.window': 'Detection window',
  'speechnorm.raise': 'Rise speed',
  'speechnorm.fall': 'Fall speed',
  'stereotools.base': 'Width',
  'stereotools.bmode_in': 'Balance mode in',
  'stereotools.bmode_out': 'Balance mode out',
  'stereotools.mlev': 'Mid level',
  'stereotools.mpan': 'Mid pan',
  'stereotools.mutel': 'Mute left',
  'stereotools.muter': 'Mute right',
  'stereotools.phasel': 'Invert left',
  'stereotools.phaser': 'Invert right',
  'stereotools.sbal': 'Side balance',
  'stereotools.sclevel': 'S/C level',
  'stereotools.slev': 'Side level',
  'stereotools.softclip': 'Soft clip',
  'stereowiden.drymix': 'Dry',
  'tremolo.d': 'Depth',
  'tremolo.f': 'Rate',
  'vibrato.d': 'Depth',
  'vibrato.f': 'Rate',
};

/// A parameter's name as a label: "width_type" as "Width type".
String paramLabel(String name, [AudioFilter? filter]) {
  final l = _labels['${filter?.name}.$name'] ?? _labels[name];
  if (l != null) return l;
  if (filter == AudioFilter.surround) {
    if (speakerLabel(name) case final s?) return s;
  }
  final s = name.replaceAll('_', ' ');
  return s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);
}

double _toDb(double v) =>
    v <= 0 ? -double.infinity : 20 * math.log(v) / math.ln10;
double _fromDb(double v) =>
    v == -double.infinity ? 0 : math.pow(10, v / 20).toDouble();
double _toMs(double v) => v * 1000;
double _fromMs(double v) => v / 1000;
double _toPct(double v) => v * 100;
double _fromPct(double v) => v / 100;

/// How a number parameter shows: in its musical unit (decibels for a
/// linear level, milliseconds, percent), with its track over that unit.
class ParamView {
  const ParamView({
    this.unit,
    this.show = _same,
    this.store = _same,
    this.digits = 2,
    this.adaptive = false,
    this.log = false,
    this.plus = false,
    this.lo,
    this.hi,
  });

  /// A linear amplitude in decibels, its track from [lo] to [hi].
  const ParamView.level(this.lo, this.hi, {this.plus = false})
    : unit = 'dB',
      show = _toDb,
      store = _fromDb,
      digits = 1,
      adaptive = false,
      log = false;

  /// A 0 to 1 share in percent.
  const ParamView.share({this.digits = 0})
    : unit = '%',
      show = _toPct,
      store = _fromPct,
      adaptive = false,
      log = false,
      plus = false,
      lo = null,
      hi = null;

  /// Milliseconds on a log track, finer the shorter they are.
  const ParamView.time(this.lo, this.hi)
    : unit = 'ms',
      show = _same,
      store = _same,
      digits = 2,
      adaptive = true,
      log = true,
      plus = false;

  /// Hertz on a log track.
  const ParamView.hz(this.lo, this.hi, {this.digits = 0, this.adaptive = false})
    : unit = 'Hz',
      show = _same,
      store = _same,
      log = true,
      plus = false;

  final String? unit;

  /// The stored value as shown, and back.
  final double Function(double) show, store;
  final int digits;

  /// Two decimals under 1, one under 10, none above.
  final bool adaptive;

  /// A log track.
  final bool log;

  /// "+" before a positive value.
  final bool plus;

  /// The track's ends in the shown unit, where the filter's own limits
  /// are far beyond use. A typed value may still go past them.
  final double? lo, hi;

  static double _same(double v) => v;

  /// The decimals [shown] is written with.
  int digitsAt(double shown) => !adaptive
      ? digits
      : shown.abs() < 1
      ? 2
      : shown.abs() < 10
      ? 1
      : 0;

  String text(double stored) {
    final v = show(stored);
    if (v == -double.infinity) return '−∞';
    return signed(v, digitsAt(v), plus: plus);
  }
}

const _gain = ParamView(unit: 'dB', digits: 1, plus: true, lo: -24, hi: 24);
const _percent = ParamView(unit: '%', digits: 0);
const _seconds = ParamView(unit: 's', digits: 2);
const _lfo = ParamView.hz(0.1, 20, adaptive: true);
const _late = ParamView(
  unit: 'ms',
  digits: 1,
  adaptive: true,
  log: true,
  lo: 1,
  hi: 2000,
);
const _q = ParamView(digits: 2, log: true, lo: 0.1, hi: 20);
const _ratio = ParamView(unit: ':1', digits: 1, log: true, lo: 1, hi: 20);
const _times = ParamView(unit: '×', digits: 2);

/// The views of the parameters no rule gets right.
const Map<String, ParamView> _views = {
  'acompressor.threshold': ParamView.level(-60, 0),
  'acompressor.ratio': _ratio,
  'acompressor.knee': ParamView.level(0, 18),
  'acompressor.makeup': ParamView.level(0, 36, plus: true),
  'acontrast.contrast': _percent,
  'acrusher.bits': ParamView(unit: 'bit', digits: 1, lo: 1, hi: 24),
  'acrusher.lforate': _lfo,
  'acrusher.samples': ParamView(unit: '×', digits: 0),
  'adeclick.burst': _percent,
  'adeclick.overlap': _percent,
  'adeclick.window': ParamView(unit: 'ms', digits: 0),
  'adeclip.overlap': _percent,
  'adeclip.window': ParamView(unit: 'ms', digits: 0),
  'adenorm.level': ParamView(unit: 'dB', digits: 0),
  'adynamicequalizer.makeup': ParamView(unit: 'dB', digits: 1, lo: 0, hi: 36),
  'adynamicequalizer.range': ParamView(unit: 'dB', digits: 1, lo: 1, hi: 36),
  'adynamicequalizer.threshold': ParamView.level(-80, 0),
  'adynamicequalizer.dqfactor': _q,
  'adynamicequalizer.tqfactor': _q,
  'adynamicsmooth.sensitivity': ParamView(digits: 1, lo: 0, hi: 20),
  'aexciter.freq': ParamView.hz(2000, 12000),
  'aexciter.ceil': ParamView.hz(9999, 20000),
  'afade.silence': ParamView.share(),
  'afade.unity': ParamView.share(),
  'afade.duration': _seconds,
  'afade.start_time': _seconds,
  'afftdn.noise_floor': ParamView(unit: 'dB', digits: 0),
  'afftdn.noise_reduction': ParamView(unit: 'dB', digits: 1),
  'afftdn.residual_floor': ParamView(unit: 'dB', digits: 0),
  'afreqshift.shift': ParamView(
    unit: 'Hz',
    digits: 0,
    plus: true,
    lo: -1000,
    hi: 1000,
  ),
  'afwtdn.percent': _percent,
  'afwtdn.sigma': ParamView(digits: 3),
  'agate.threshold': ParamView.level(-70, 0),
  'agate.range': ParamView.level(-90, 0),
  'agate.knee': ParamView.level(0, 18),
  'agate.makeup': ParamView.level(0, 36, plus: true),
  'agate.ratio': _ratio,
  'agate.attack': ParamView.time(0.01, 500),
  'agate.release': ParamView.time(1, 2000),
  'alimiter.attack': ParamView.time(0.1, 80),
  'alimiter.limit': ParamView.level(-24, 0),
  'anequalizer.q': _q,
  'anlmdn.strength': ParamView(digits: 5, log: true, lo: 0.00001, hi: 100),
  'anlmdn.smooth': ParamView(digits: 0, log: true),
  'anlmdn.patch': ParamView(unit: 'ms', digits: 0),
  'anlmdn.research': ParamView(unit: 'ms', digits: 0),
  'apad.pad_dur': _seconds,
  'apad.whole_dur': _seconds,
  'aphaser.delay': ParamView(unit: 'ms', digits: 1),
  'aphaser.in_gain': ParamView.level(-36, 0),
  'aphaser.out_gain': ParamView.level(-36, 12, plus: true),
  'aphaser.speed': _lfo,
  'aphaseshift.shift': ParamView(unit: '×180°', digits: 2, plus: true),
  'apsyclip.clip': ParamView.level(-36, 0),
  'apulsator.bpm': ParamView(unit: 'bpm', digits: 0),
  'apulsator.hz': _lfo,
  'apulsator.width': ParamView(digits: 2),
  'asoftclip.threshold': ParamView.level(-36, 0),
  'asoftclip.output': ParamView.level(-36, 24, plus: true),
  'asoftclip.param': ParamView(digits: 2, log: true),
  'asubboost.boost': _times,
  'asubboost.delay': ParamView(unit: 'ms', digits: 0),
  'asuperpass.qfactor': _q,
  'asuperstop.qfactor': _q,
  'asupercut.cutoff': ParamView.hz(20000, 96000),
  'atempo.tempo': ParamView(unit: '×', digits: 2, log: true, lo: 0.5, hi: 4),
  'atilt.freq': ParamView.hz(20, 20000),
  'atilt.level': ParamView.level(-36, 12, plus: true),
  'atilt.width': ParamView.hz(100, 10000),
  'chorus.delay': ParamView(unit: 'ms', digits: 1, lo: 1, hi: 200),
  'chorus.decay': ParamView.share(),
  'chorus.speed': _lfo,
  'chorus.depth': ParamView(unit: 'ms', digits: 2, lo: 0, hi: 20),
  'chorus.in_gain': ParamView.level(-36, 0),
  'chorus.out_gain': ParamView.level(-36, 0),
  'aecho.delay': _late,
  'aecho.decay': ParamView.share(),
  'aecho.in_gain': ParamView.level(-36, 0),
  'aecho.out_gain': ParamView.level(-36, 0),
  'compand.in': ParamView(unit: 'dB', digits: 1),
  'compand.out': ParamView(unit: 'dB', digits: 1),
  'compand.delay': _seconds,
  'compand.gain': _gain,
  'compand.soft-knee': ParamView(unit: 'dB', digits: 2, lo: 0.01, hi: 20),
  'compand.volume': ParamView(unit: 'dB', digits: 0, lo: -90, hi: 0),
  'dcshift.limitergain': ParamView(digits: 2),
  'dcshift.shift': ParamView(digits: 2, plus: true),
  'drmeter.length': ParamView(unit: 's', digits: 1),
  'dynaudnorm.maxgain': ParamView.level(0, 40, plus: true),
  'dynaudnorm.peak': ParamView.level(-24, 0),
  'dynaudnorm.targetrms': ParamView.level(-60, 0),
  'dynaudnorm.threshold': ParamView.level(-90, 0),
  'ebur128.panlaw': ParamView(unit: 'dB', digits: 2),
  'extrastereo.m': ParamView(unit: '×', digits: 2, lo: 0, hi: 8),
  'firequalizer.accuracy': ParamView(
    unit: 'Hz',
    digits: 1,
    log: true,
    lo: 3,
    hi: 100,
  ),
  'firequalizer.delay': ParamView(
    unit: 's',
    digits: 3,
    log: true,
    lo: 0.001,
    hi: 1,
  ),
  'flanger.delay': ParamView(unit: 'ms', digits: 1),
  'flanger.depth': ParamView(unit: 'ms', digits: 1),
  'flanger.phase': _percent,
  'flanger.regen': ParamView(unit: '%', digits: 0, plus: true),
  'flanger.speed': _lfo,
  'flanger.width': _percent,
  'haas.left_delay': ParamView(unit: 'ms', digits: 2),
  'haas.right_delay': ParamView(unit: 'ms', digits: 2),
  'loudnorm.I': ParamView(unit: 'LUFS', digits: 1),
  'loudnorm.LRA': ParamView(unit: 'LU', digits: 1),
  'loudnorm.TP': ParamView(unit: 'dBTP', digits: 1),
  'loudnorm.offset': ParamView(
    unit: 'LU',
    digits: 1,
    plus: true,
    lo: -24,
    hi: 24,
  ),
  'loudnorm.measured_I': ParamView(unit: 'LUFS', digits: 1),
  'loudnorm.measured_LRA': ParamView(unit: 'LU', digits: 1),
  'loudnorm.measured_TP': ParamView(unit: 'dBTP', digits: 1, lo: -60, hi: 12),
  'loudnorm.measured_thresh': ParamView(unit: 'LUFS', digits: 1),
  'mcompand.crossover': ParamView.hz(20, 24000),
  'mcompand.threshold': ParamView(unit: 'dB', digits: 1),
  'mcompand.attack': ParamView(
    unit: 'ms',
    show: _toMs,
    store: _fromMs,
    adaptive: true,
    log: true,
  ),
  'mcompand.release': ParamView(
    unit: 'ms',
    show: _toMs,
    store: _fromMs,
    adaptive: true,
    log: true,
  ),
  'mcompand.knee': ParamView(unit: 'dB', digits: 1),
  'mcompand.makeup': _gain,
  'silenceremove.start_duration': _seconds,
  'silenceremove.start_silence': _seconds,
  'silenceremove.start_threshold': ParamView.level(-90, 0),
  'silenceremove.stop_duration': _seconds,
  'silenceremove.stop_silence': _seconds,
  'silenceremove.stop_threshold': ParamView.level(-90, 0),
  'silenceremove.window': ParamView(unit: 's', digits: 2),
  'speechnorm.compression': ParamView.level(0, 34),
  'speechnorm.expansion': ParamView.level(0, 34),
  'speechnorm.fall': ParamView(digits: 4),
  'speechnorm.raise': ParamView(digits: 4),
  'speechnorm.peak': ParamView.level(-24, 0),
  'speechnorm.rms': ParamView.level(-60, 0),
  'speechnorm.threshold': ParamView.level(-90, 0),
  'stereotools.delay': ParamView(unit: 'ms', digits: 1, plus: true),
  'stereotools.phase': ParamView(unit: '°', digits: 0),
  'stereotools.sclevel': _times,
  'stereowiden.delay': ParamView(unit: 'ms', digits: 0),
  'surround.angle': ParamView(unit: '°', digits: 0),
  'tremolo.f': _lfo,
  'vibrato.f': _lfo,
  'virtualbass.cutoff': ParamView.hz(100, 500),
};

/// The view of [p] on [e].
ParamView paramView(DoubleParam p, AudioEffect e) {
  final given = _views['${e.filterName}.${p.name}'];
  if (given != null) return given;
  switch (p.name) {
    case 'gain':
      return _gain;
    case 'frequency':
      return const ParamView.hz(20, 20000);
    case 'width':
      return _widthView(e);
    case 'ratio':
      return const ParamView(unit: ':1', digits: 1);
    case 'attack' || 'release':
      return ParamView.time(p.min, p.max);
  }
  // A linear level from −36 to +36 dB, whatever it is called.
  if (p.min == 0.015625 && p.max == 64) {
    return const ParamView.level(-36, 36, plus: true);
  }
  if (p.min == 0 && p.max == 64) {
    return const ParamView.level(-36, 36, plus: true);
  }
  // A share from none to whole.
  if (p.min == 0 && p.max <= 1 && p.max >= 0.8) return const ParamView.share();
  final log = logScaled(p.name, p.min);
  if (log && isHzParam(p.name)) {
    final (lo, hi) = logRange(p.name, p.min, p.max);
    return ParamView.hz(lo, hi);
  }
  final a = math.max(p.min.abs(), p.max.abs());
  return ParamView(digits: a >= 1000 ? 0 : (a >= 100 ? 1 : 2), log: log);
}

/// The width of a biquad, by the unit it is set in.
ParamView _widthView(AudioEffect e) => switch (widthTypeOf(e)) {
  'q' => const ParamView(unit: 'Q', digits: 2, log: true, lo: 0.1, hi: 20),
  'o' => const ParamView(unit: 'oct', digits: 2, log: true, lo: 0.05, hi: 6),
  's' => const ParamView(unit: 'slope', digits: 2, lo: 0.1, hi: 1),
  'h' => const ParamView(unit: 'Hz', digits: 0, log: true, lo: 10, hi: 10000),
  'k' => const ParamView(unit: 'kHz', digits: 2, log: true, lo: 0.01, hi: 10),
  _ => const ParamView(digits: 2),
};

/// FFmpeg's letter for the unit of a biquad's width: q, o, s, h or k.
String? widthTypeOf(AudioEffect e) {
  final Object? type = switch (e) {
    BassEffect f => f.widthType,
    TrebleEffect f => f.widthType,
    EqualizerEffect f => f.widthType,
    LowshelfEffect f => f.widthType,
    HighshelfEffect f => f.widthType,
    TiltshelfEffect f => f.widthType,
    LowpassEffect f => f.widthType,
    HighpassEffect f => f.widthType,
    BandpassEffect f => f.widthType,
    BandrejectEffect f => f.widthType,
    AllpassEffect f => f.widthType,
    _ => null,
  };
  return type == null ? null : (type as dynamic).mpvValue as String;
}

/// The units of the whole-number parameters.
const Map<String, String> _intUnits = {
  'apulsator.ms': 'ms',
  'aresample.sample_rate': 'Hz',
  'asetrate.sample_rate': 'Hz',
  'compensationdelay.cm': 'cm',
  'compensationdelay.m': 'm',
  'compensationdelay.mm': 'mm',
  'compensationdelay.temp': '°C',
  'dynaudnorm.framelen': 'ms',
  'dynaudnorm.gausssize': 'frames',
  'ebur128.target': 'LUFS',
  'hdcd.cdt_ms': 'ms',
  'surround.lfe_high': 'Hz',
  'surround.lfe_low': 'Hz',
};

/// The ends of the track of a whole number whose own limits are far beyond
/// use. A typed value may still go past them.
const Map<String, (int, int)> _intEnds = {
  'asetrate.sample_rate': (8000, 192000),
};

/// The ends of the track of [p] on [e].
(int, int) intRange(IntParam p, AudioEffect e) =>
    _intEnds['${e.filterName}.${p.name}'] ?? (p.min, p.max);

/// The unit of [p] on [e], when it has one.
String? paramUnit(ParamSpec p, AudioEffect e) => switch (p) {
  DoubleParam d => paramView(d, e).unit,
  IntParam i => _intUnits['${e.filterName}.${i.name}'],
  _ => null,
};

const _tone = ['frequency', 'gain', 'width', 'width_type', 'poles', 'mix'];
const _pass = ['frequency', 'width', 'width_type', 'poles', 'mix'];

/// The parameters shown as cells before "Advanced", in order, by filter.
/// A filter not here shows its first six.
const Map<String, List<String>> kMainParams = {
  'acompressor': [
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
  'acrusher': ['bits', 'samples', 'mix', 'mode', 'aa', 'dc'],
  'adynamicequalizer': [
    'threshold',
    'ratio',
    'range',
    'tfrequency',
    'tqfactor',
    'tftype',
    'attack',
    'release',
    'mode',
  ],
  'aecho': ['in_gain', 'out_gain'],
  'aexciter': ['amount', 'drive', 'blend', 'freq', 'ceil', 'listen'],
  'afade': ['type', 'start_time', 'duration', 'curve'],
  'afftdn': [
    'noise_reduction',
    'noise_floor',
    'noise_type',
    'track_noise',
    'residual_floor',
    'gain_smooth',
  ],
  'agate': [
    'threshold',
    'ratio',
    'range',
    'attack',
    'release',
    'knee',
    'detection',
    'link',
    'mode',
  ],
  'alimiter': ['limit', 'attack', 'release', 'level_in', 'level_out', 'level'],
  'allpass': ['frequency', 'width', 'width_type', 'order', 'mix'],
  'anequalizer': [],
  'anlmdn': ['strength', 'patch', 'research', 'smooth', 'output'],
  'apad': ['pad_dur', 'whole_dur'],
  'aphaser': ['speed', 'delay', 'decay', 'in_gain', 'out_gain', 'type'],
  'apulsator': ['mode', 'amount', 'timing', 'hz', 'bpm', 'ms', 'width'],
  'asoftclip': ['type', 'threshold', 'output', 'param', 'oversample'],
  'asubboost': ['boost', 'cutoff', 'dry', 'wet', 'slope', 'decay'],
  'asubcut': ['cutoff', 'order', 'level'],
  'asupercut': ['cutoff', 'order', 'level'],
  'asuperpass': ['centerf', 'qfactor', 'order', 'level'],
  'asuperstop': ['centerf', 'qfactor', 'order', 'level'],
  'atilt': ['freq', 'slope', 'width', 'order', 'level'],
  'bandpass': ['frequency', 'width', 'width_type', 'csg', 'mix'],
  'bandreject': ['frequency', 'width', 'width_type', 'mix'],
  'chorus': ['in_gain', 'out_gain'],
  'compand': ['attacks', 'decays', 'soft-knee', 'gain', 'delay'],
  'crossfeed': ['strength', 'range', 'slope', 'level_in', 'level_out'],
  'dynaudnorm': [
    'peak',
    'maxgain',
    'framelen',
    'gausssize',
    'targetrms',
    'compress',
  ],
  'firequalizer': ['accuracy', 'delay', 'wfunc', 'zero_phase', 'min_phase'],
  'mcompand': [],
  'equalizer': ['frequency', 'gain', 'width', 'width_type', 'mix'],
  'flanger': ['speed', 'depth', 'delay', 'regen', 'width', 'shape'],
  'haas': [
    'left_delay',
    'right_delay',
    'side_gain',
    'left_gain',
    'right_gain',
    'middle_source',
  ],
  'highpass': _pass,
  'highshelf': _tone,
  'loudnorm': ['I', 'LRA', 'TP', 'offset', 'linear', 'dual_mono'],
  'lowpass': _pass,
  'lowshelf': _tone,
  'silenceremove': [
    'start_periods',
    'start_threshold',
    'start_duration',
    'stop_periods',
    'stop_threshold',
    'stop_duration',
  ],
  'speechnorm': [
    'peak',
    'expansion',
    'compression',
    'threshold',
    'raise',
    'fall',
  ],
  'stereotools': ['mode', 'base', 'mlev', 'slev', 'balance_out', 'delay'],
  'stereowiden': ['delay', 'feedback', 'crossfeed', 'drymix'],
  'superequalizer': [],
  'tiltshelf': _tone,
  'tremolo': ['f', 'd'],
  'vibrato': ['f', 'd'],
  'virtualbass': ['cutoff', 'strength'],
};

/// The phone's cells, two to a row: the times paired, the knee after the
/// makeup.
const Map<String, List<String>> kPhoneMainParams = {
  'acompressor': [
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

/// The options the filter takes and does nothing with here: a sidechain
/// it has no input for, the picture of a curve that is never shown.
const Map<String, Set<String>> _inert = {
  'acompressor': {'level_sc'},
  'agate': {'level_sc'},
  'anequalizer': {'size', 'mgain', 'fscale', 'colors'},
};

/// The parameters of [d] split as the inspector shows them: the cells,
/// then the rest under "Advanced". [e] is the stage as it is set, whose
/// choices decide which others apply; the [phone]'s cells are its own;
/// without [items] the lists come first, as text.
(List<ParamSpec>, List<ParamSpec>) boardParams(
  FilterDescriptor d, {
  AudioEffect? e,
  bool phone = false,
  bool items = true,
}) {
  final inert = {
    ...?_inert[d.name],
    // One of the three sets the rate, by the timing.
    if (e is ApulsatorEffect)
      for (final t in const ['hz', 'bpm', 'ms'])
        if (t != e.timing.mpvValue) t,
    // The bands are the graph's own.
    if (d.name == 'superequalizer')
      for (final p in d.params) p.name,
  };
  final params = [
    for (final p in d.params)
      if ((p is! StringParam || !d.fileBacked) && !inert.contains(p.name)) p,
  ];
  final order =
      (phone ? kPhoneMainParams[d.name] : null) ?? kMainParams[d.name];
  if (order == null) {
    return (params.take(6).toList(), params.skip(6).toList());
  }
  final byName = {for (final p in params) p.name: p};
  final main = [
    // The list as text, where its items have no editor.
    if (!items)
      for (final n in kItemText[d.name] ?? const <String>{}) ?byName[n],
    for (final n in order) ?byName[n],
  ];
  final rest = [
    for (final p in params)
      if (!main.contains(p)) p,
  ];
  // Choices before levels, as the board lists them.
  return (
    main,
    [...rest.whereType<EnumParam>(), ...rest.where((p) => p is! EnumParam)],
  );
}
