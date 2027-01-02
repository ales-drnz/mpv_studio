import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../ui/tokens.dart';
import '../../../ui/widgets/controls.dart';
import '../../../ui/widgets/meta_line.dart';
import '../../../ui/widgets/studio_chip.dart';
import '../impulse_stages.dart';

/// A change to a stage: [live] while a slider moves.
typedef ImpulseChange = void Function(AudioEffect next, {bool live});

/// The editor of a convolution or headphone stage, `null` for any other
/// stage. Used by the stage editor and the board's inspector alike.
Widget? impulseEditorOf(
  AudioEffect e, {
  required ImpulseChange onChange,
  required VoidCallback onEnd,
  required ValueChanged<String> onError,
}) => switch (e) {
  ConvolutionEffect c => ConvolutionEditor(
    effect: c,
    onChange: onChange,
    onEnd: onEnd,
    onError: onError,
  ),
  HeadphoneEffect h => HeadphoneEditor(
    effect: h,
    onChange: onChange,
    onEnd: onEnd,
    onError: onError,
  ),
  _ => null,
};

const _irTypes = [
  XTypeGroup(label: 'Impulse response', extensions: ['wav', 'flac']),
];

/// Opens the picker and reads the response chosen, or `null` when none
/// was, or it could not be read ([onError] says why).
Future<ImpulseResponse?> _pickIr(ValueChanged<String> onError) async {
  final XFile? file;
  try {
    file = await openFile(acceptedTypeGroups: _irTypes);
  } on Object catch (err) {
    onError('The file picker could not open: $err');
    return null;
  }
  if (file == null) return null;
  return _read(() => ImpulseResponse.load(file!.path), onError);
}

Future<T?> _read<T>(
  Future<T> Function() load,
  ValueChanged<String> onError,
) async {
  try {
    return await load();
  } on ImpulseResponseException catch (err) {
    onError('That response cannot be used: ${err.message}');
  } on Object catch (err) {
    onError('That response cannot be used: $err');
  }
  return null;
}

String _db(double v) => '${v > 0 ? '+' : ''}${v.toStringAsFixed(1)} dB';

/// What is known of [ir], in one line.
String irFacts(ImpulseResponse ir) {
  final ms = ir.frames * 1000 / ir.sampleRate;
  final length = ms >= 1000
      ? '${(ms / 1000).toStringAsFixed(2)} s'
      : '${ms.round()} ms';
  final latency = ir.analysis?.latencySamples;
  return [
    '${ir.channels} ch',
    '${(ir.sampleRate / 1000).toStringAsFixed(1)} kHz',
    length,
    if (latency != null && latency > 0)
      'latency ${(latency * 1000 / ir.sampleRate).toStringAsFixed(1)} ms',
  ].join(metaSeparator);
}

class _Section extends StatelessWidget {
  const _Section(this.title, {required this.children, this.note});
  final String title;
  final String? note;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: Tokens.s8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: Tokens.s8,
      children: [
        Text(title, style: Tokens.label),
        Wrap(spacing: Tokens.s8, runSpacing: Tokens.s8, children: children),
        if (note != null)
          MetaLine.text(
            note!,
            style: Tokens.caption,
            maxLines: null,
            overflow: TextOverflow.clip,
          ),
      ],
    ),
  );
}

/// The editor of a [ConvolutionEffect]: the response, bundled or the
/// user's, then its gain and its mix, both moving on the running graph.
class ConvolutionEditor extends StatelessWidget {
  const ConvolutionEditor({
    super.key,
    required this.effect,
    required this.onChange,
    required this.onEnd,
    required this.onError,
  });

  final ConvolutionEffect effect;
  final ImpulseChange onChange;
  final VoidCallback onEnd;
  final ValueChanged<String> onError;

  void _use(ImpulseResponse? ir) {
    if (ir == null) return;
    onChange(effect.copyWith(ir: ir, gainDb: levelFor(ir)));
  }

  @override
  Widget build(BuildContext context) {
    final asset = bundledAssetOf(effect.ir.path);
    const live = ('live', 'Moves on the running filter, without a gap');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Section(
          'Response',
          note: '${irName(effect.ir)}$metaSeparator${irFacts(effect.ir)}',
          children: [
            for (final b in kBundledIrs)
              StudioChip(
                label: b.name,
                selected: asset == b.asset,
                onTap: () async =>
                    _use(await _read(() => loadBundledIr(b.asset), onError)),
              ),
            StudioChip(
              label: 'Your file…',
              icon: Icons.folder_open_rounded,
              selected: asset == null,
              tooltip: 'A WAV or FLAC response of up to 8 channels',
              onTap: () async => _use(await _pickIr(onError)),
            ),
          ],
        ),
        SliderRow(
          label: 'Gain',
          description:
              'Level of the wet signal. A new response starts '
              'at the gain that keeps its loudest frequency at 0 dB.',
          tag: live.$1,
          tagTooltip: live.$2,
          value: effect.gainDb,
          min: ConvolutionEffect.minGainDb,
          max: ConvolutionEffect.maxGainDb,
          resetTo: levelFor(effect.ir),
          format: _db,
          onChanged: (v) => onChange(effect.copyWith(gainDb: v), live: true),
          onChangeEnd: (_) => onEnd(),
        ),
        SliderRow(
          label: 'Mix',
          description: 'Wet against dry: 0% is the sound as it was.',
          tag: live.$1,
          tagTooltip: live.$2,
          value: effect.mix,
          min: 0,
          max: 1,
          resetTo: 1,
          format: (v) => '${(v * 100).round()}%',
          onChanged: (v) => onChange(effect.copyWith(mix: v), live: true),
          onChangeEnd: (_) => onEnd(),
        ),
      ],
    );
  }
}

/// The editor of a [HeadphoneEffect]: the speakers placed around the
/// head, the head (bundled or a multichannel file of the user's), its
/// gains and how it is processed. Every change rebuilds the stage.
class HeadphoneEditor extends StatelessWidget {
  const HeadphoneEditor({
    super.key,
    required this.effect,
    required this.onChange,
    required this.onEnd,
    required this.onError,
  });

  final HeadphoneEffect effect;
  final ImpulseChange onChange;
  final VoidCallback onEnd;
  final ValueChanged<String> onError;

  static const _rebuild = (
    'rebuild',
    'Rebuilds the filter: a short gap in the sound',
  );

  Future<void> _speakers(String name) async {
    final map = kSpeakerSets[name]!;
    if (usesBundledHead(effect)) {
      final hrirs = await _read(() => bundledHrirs(map), onError);
      if (hrirs == null) return;
      onChange(effect.copyWith(map: map, hrirs: hrirs));
      return;
    }
    // A file of the user's holds a pair of ears per speaker.
    final want = 2 * map.length;
    if (effect.hrirs.first.channels != want) {
      onError(
        '$name needs a head file of $want channels: this one has '
        '${effect.hrirs.first.channels}.',
      );
      return;
    }
    onChange(effect.copyWith(map: map));
  }

  Future<void> _builtIn() async {
    final hrirs = await _read(() => bundledHrirs(effect.map), onError);
    if (hrirs == null) return;
    onChange(effect.copyWith(hrirs: hrirs, format: HeadphoneHrirFormat.stereo));
  }

  Future<void> _ownFile() async {
    final ir = await _pickIr(onError);
    if (ir == null) return;
    final map = kSpeakerSets.values
        .where((m) => 2 * m.length == ir.channels)
        .firstOrNull;
    if (map == null) {
      onError(
        'A head file holds a left and a right ear per speaker, in the '
        'order FL FR FC LFE then the rest: 4, 12 or 16 channels. This '
        'one has ${ir.channels}.',
      );
      return;
    }
    onChange(
      effect.copyWith(
        map: map,
        hrirs: [ir],
        format: HeadphoneHrirFormat.multichannel,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bundled = usesBundledHead(effect);
    final set = speakerSetOf(effect.map);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Section(
          'Speakers',
          note: effect.map.map((s) => s.ffmpegName).join(' '),
          children: [
            for (final name in kSpeakerSets.keys)
              StudioChip(
                label: name,
                selected: set == name,
                onTap: () => _speakers(name),
              ),
          ],
        ),
        _Section(
          'Head',
          note: bundled
              ? 'A spherical head, made from formulas'
              : '${irName(effect.hrirs.first)}$metaSeparator'
                    '${irFacts(effect.hrirs.first)}',
          children: [
            StudioChip(label: 'Built-in', selected: bundled, onTap: _builtIn),
            StudioChip(
              label: 'Your file…',
              icon: Icons.folder_open_rounded,
              selected: !bundled,
              tooltip: 'A multichannel WAV, a left and right ear per speaker',
              onTap: _ownFile,
            ),
          ],
        ),
        SliderRow(
          label: 'Gain',
          tag: _rebuild.$1,
          tagTooltip: _rebuild.$2,
          value: effect.gainDb,
          min: HeadphoneEffect.minGainDb,
          max: HeadphoneEffect.maxGainDb,
          resetTo: 0,
          format: _db,
          onChanged: (v) => onChange(effect.copyWith(gainDb: v), live: true),
          onChangeEnd: (_) => onEnd(),
        ),
        if (effect.map.contains(HeadphoneSpeaker.lowFrequency))
          SliderRow(
            label: 'LFE gain',
            tag: _rebuild.$1,
            tagTooltip: _rebuild.$2,
            value: effect.lfeGainDb,
            min: HeadphoneEffect.minGainDb,
            max: HeadphoneEffect.maxGainDb,
            resetTo: 0,
            format: _db,
            onChanged: (v) =>
                onChange(effect.copyWith(lfeGainDb: v), live: true),
            onChangeEnd: (_) => onEnd(),
          ),
        DropdownRow<HeadphoneProcessing>(
          label: 'Processing',
          value: effect.processing,
          items: const [
            DropdownMenuItem(
              value: HeadphoneProcessing.frequency,
              child: Text('Frequency domain'),
            ),
            DropdownMenuItem(
              value: HeadphoneProcessing.time,
              child: Text('Time domain'),
            ),
          ],
          onChanged: (v) {
            if (v != null) onChange(effect.copyWith(processing: v));
          },
        ),
      ],
    );
  }
}
