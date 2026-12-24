import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../generated/filter_catalog.dart';
import 'bundled_models.dart';
import 'rack_catalog.dart';
import 'rack_controller.dart';

/// The mandatory text options of [e] that are still blank: mpv refuses a
/// chain with such a stage on.
List<String> missingOptions(AudioEffect e) => [
  for (final p
      in descriptorOf(e.filter)?.params.whereType<StringParam>() ??
          const <StringParam>[])
    if (p.required && p.get(e).trim().isEmpty) p.name,
];

/// Whether every mandatory text option of [e] has a value, so the stage
/// can be switched on without mpv refusing the chain.
bool stageReady(AudioEffect e) =>
    e is RawAudioEffect ? e.entry.trim().isNotEmpty : missingOptions(e).isEmpty;

/// Applies [preset] to stage [id] and switches it on. A bundled model that
/// cannot be copied out is reported on the rack and leaves the stage as
/// it was.
Future<void> applyPreset(
  RackController rack,
  int id,
  FilterDescriptor d,
  FilterPreset preset,
) async {
  var values = preset.values;
  final fp = d.fileParam;
  if (d.fileBacked && fp != null && values[fp] != null) {
    try {
      values = {fp: await materializeModel(values[fp]!)};
    } on Object catch (e) {
      rack.reportError('The model ${preset.name} could not be prepared: $e');
      return;
    }
  }
  final stage = rack.chain.stage(id);
  if (stage == null) return;
  var e = stage.effect;
  for (final p in d.params.whereType<StringParam>()) {
    final v = values[p.name];
    if (v != null) e = p.set(e, v);
  }
  rack.edit(id, d.setEnabled(e, true));
}

/// Applies a preset to stage [id]: whether it did. A bundled model it
/// plays is copied out first; one that cannot be is reported on the rack
/// and leaves the stage as it was.
Future<bool> setStage(
  RackController rack,
  int id,
  AudioEffect Function(AudioEffect) apply,
) async {
  final stage = rack.chain.stage(id);
  if (stage == null) return false;
  if (apply(stage.effect) case ArnndnEffect(:final model)) {
    if (modelAssetOf(model) case final asset?) {
      try {
        await materializeModel(asset);
      } on Object catch (e) {
        rack.reportError('The model could not be prepared: $e');
        return false;
      }
    }
  }
  // As it is now: it can have changed while the model was copied.
  final now = rack.chain.stage(id)?.effect;
  if (now == null) return false;
  rack.edit(id, apply(now));
  return true;
}

/// Switches stage [id] on or off. A filter with an empty mandatory option
/// would be refused: it starts from its first preset instead, or, with no
/// preset, opens and says what to fill in.
Future<void> powerStage(RackController rack, int id, bool on) async {
  final e = rack.chain.stage(id)?.effect;
  if (e == null) return;
  if (on && !stageReady(e)) {
    final d = descriptorOf(e.filter);
    if (d != null && d.presets.isNotEmpty) {
      await applyPreset(rack, id, d, d.presets.first);
      return;
    }
    rack.open(id);
    final missing = missingOptions(e);
    rack.reportError(
      missing.isEmpty
          ? 'Write the lavfi entry before switching the stage on.'
          : 'Fill in ${missing.join(', ')} before switching the stage on.',
    );
    return;
  }
  rack.setEnabled(id, on);
}
