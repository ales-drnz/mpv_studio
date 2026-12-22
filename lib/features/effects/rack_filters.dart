import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../generated/filter_catalog.dart';
import 'param_meta.dart';

// The generated catalog as the rack offers it: people's names in place of
// FFmpeg's, the options the generator leaves out (every time, compand's
// soft knee), and stages that start where they are of use.

/// Every filter that is not featured, as the rack offers it, by name.
final List<FilterDescriptor> kRackFilters = [
  for (final d in kFilterCatalog) _refined(d),
]..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));

DoubleParam _seconds<E extends AudioEffect>(
  String name, {
  double min = 0,
  required double max,
  double def = 0,
  required Duration Function(E) get,
  required AudioEffect Function(E, Duration) set,
}) => DoubleParam(
  name,
  min: min,
  max: max,
  def: def,
  get: (e) {
    final s = get(e as E).inMicroseconds / 1e6;
    return s < min ? min : s;
  },
  set: (e, v) => set(e as E, Duration(microseconds: (v * 1e6).round())),
);

DoubleParam _milliseconds<E extends AudioEffect>(
  String name, {
  required double min,
  required double max,
  required double def,
  required Duration Function(E) get,
  required AudioEffect Function(E, Duration) set,
}) => DoubleParam(
  name,
  min: min,
  max: max,
  def: def,
  get: (e) => get(e as E).inMicroseconds / 1000,
  set: (e, v) => set(e as E, Duration(microseconds: (v * 1000).round())),
);

DoubleParam _level<E extends AudioEffect>(
  String name, {
  required double Function(E) get,
  required AudioEffect Function(E, double) set,
}) => DoubleParam(
  name,
  // FFmpeg takes any number: over full scale everything is silence.
  min: 0,
  max: 1,
  def: 0,
  get: (e) => get(e as E),
  set: (e, v) => set(e as E, v),
);

/// The options of a filter the generated catalog has no control for.
final Map<String, List<ParamSpec>> _added = {
  'silenceremove': [
    _seconds<SilenceremoveEffect>(
      'start_duration',
      max: 60,
      get: (s) => s.startDuration,
      set: (s, d) => s.copyWith(startDuration: d),
    ),
    _level<SilenceremoveEffect>(
      'start_threshold',
      get: (s) => s.startThreshold,
      set: (s, v) => s.copyWith(startThreshold: v),
    ),
    _seconds<SilenceremoveEffect>(
      'start_silence',
      max: 60,
      get: (s) => s.startSilence,
      set: (s, d) => s.copyWith(startSilence: d),
    ),
    _seconds<SilenceremoveEffect>(
      'stop_duration',
      max: 60,
      get: (s) => s.stopDuration,
      set: (s, d) => s.copyWith(stopDuration: d),
    ),
    _level<SilenceremoveEffect>(
      'stop_threshold',
      get: (s) => s.stopThreshold,
      set: (s, v) => s.copyWith(stopThreshold: v),
    ),
    _seconds<SilenceremoveEffect>(
      'stop_silence',
      max: 60,
      get: (s) => s.stopSilence,
      set: (s, d) => s.copyWith(stopSilence: d),
    ),
    _seconds<SilenceremoveEffect>(
      'window',
      max: 10,
      def: 0.02,
      get: (s) => s.window,
      set: (s, d) => s.copyWith(window: d),
    ),
  ],
  // The lengths in samples say the same as the times.
  'afade': [
    _seconds<AfadeEffect>(
      'start_time',
      max: 36000,
      get: (s) => s.startTime,
      set: (s, d) => s.copyWith(startTime: d),
    ),
    _seconds<AfadeEffect>(
      'duration',
      max: 600,
      def: 1,
      get: (s) => s.duration,
      set: (s, d) => s.copyWith(duration: d),
    ),
  ],
  'anlmdn': [
    _milliseconds<AnlmdnEffect>(
      'patch',
      min: 1,
      max: 100,
      def: 2,
      get: (s) => s.patch,
      set: (s, d) => s.copyWith(patch: d),
    ),
    _milliseconds<AnlmdnEffect>(
      'research',
      min: 2,
      max: 300,
      def: 6,
      get: (s) => s.research,
      set: (s, d) => s.copyWith(research: d),
    ),
  ],
  // FFmpeg takes one of the two, and with neither never ends the track.
  'apad': [
    _seconds<ApadEffect>(
      'pad_dur',
      max: 3600,
      def: 1,
      get: (s) => s.padDur,
      set: (s, d) => s.copyWith(
        padDur: d,
        padLen: -1,
        wholeDur: d > Duration.zero ? _unset : s.wholeDur,
        wholeLen: -1,
      ),
    ),
    _seconds<ApadEffect>(
      'whole_dur',
      max: 36000,
      get: (s) => s.wholeDur,
      set: (s, d) => d > Duration.zero
          ? s.copyWith(wholeDur: d, padDur: _unset, padLen: -1, wholeLen: -1)
          : s.copyWith(
              wholeDur: _unset,
              padDur: s.padDur < Duration.zero ? Duration.zero : s.padDur,
            ),
    ),
  ],
  'compand': [
    DoubleParam(
      'soft-knee',
      min: 0.01,
      max: 900,
      def: kCompandSoftKneeDefault,
      get: (e) => (e as CompandEffect).softKnee,
      set: (e, v) => (e as CompandEffect).withSoftKnee(v),
    ),
  ],
};

const _unset = Duration(microseconds: -1);

/// The stages that start other than with FFmpeg's own values, which do
/// nothing or harm: a bell at 0 Hz, a padding without an end.
final Map<String, AudioEffect Function()> _created = {
  'equalizer': () => const EqualizerEffect(frequency: 1000),
  'apad': () => const ApadEffect(padDur: Duration(seconds: 1)),
  'afade': () => const AfadeEffect(duration: Duration(seconds: 1)),
};

FilterDescriptor _refined(FilterDescriptor d) => FilterDescriptor(
  name: d.name,
  title: kFilterTitles[d.name] ?? d.title,
  wire: d.wire,
  category: d.category,
  advanced: d.advanced,
  icon: d.icon,
  fileBacked: d.fileBacked,
  fileParam: d.fileParam,
  params: [...d.params, ...?_added[d.name]],
  presets: d.presets,
  filter: d.filter,
  create: _created[d.name] ?? d.create,
  setEnabled: d.setEnabled,
);
