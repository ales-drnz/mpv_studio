import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../generated/filter_catalog.dart';
import '../../../ui/glyphs.dart';
import '../../../ui/layout/layout.dart';
import '../../../ui/tokens.dart';
import '../../../ui/widgets/focus_ring.dart';
import '../bundled_models.dart';
import '../rack_catalog.dart';
import 'fx_parts.dart';

/// A preset of a stage: a name and the stage it makes.
typedef StagePreset = ({String name, AudioEffect Function(AudioEffect) apply});

/// The presets the board offers for a stage of [filter]: the filter's
/// own (for the advanced filters), then the tone shapes.
List<StagePreset> stagePresetsOf(AudioEffect e) {
  final d = descriptorOf(e.filter);
  return [
    ...switch (e) {
      BassEffect() => [
        (name: 'Warm lift', apply: _bass(3, 120)),
        (name: 'Deep', apply: _bass(6, 60)),
        (name: 'Thin out', apply: _bass(-4, 150)),
      ],
      AcompressorEffect() => [
        (name: 'Gentle glue', apply: _comp(-18, 2, 20, 250)),
        (name: 'Vocal level', apply: _comp(-24, 3, 10, 150)),
        (name: 'Peak catcher', apply: _comp(-10, 8, 1, 80)),
      ],
      TrebleEffect() => [
        (name: 'Air', apply: _treble(3, 10000)),
        (name: 'Presence', apply: _treble(2, 5000)),
        (name: 'Soften', apply: _treble(-3, 6000)),
      ],
      _ => const <StagePreset>[],
    },
    for (final p in d?.presets ?? const <FilterPreset>[])
      (
        name: p.name,
        apply: (AudioEffect from) {
          var e = from;
          for (final s in d!.params.whereType<StringParam>()) {
            final v = p.values[s.name];
            if (v == null) continue;
            // mpv opens the copy of a bundled model, not the asset.
            final file = d.fileBacked && s.name == d.fileParam;
            e = s.set(e, file ? modelCopy(v) : v);
          }
          return e;
        },
      ),
  ];
}

AudioEffect Function(AudioEffect) _bass(double gain, double f) =>
    (e) => (e as BassEffect).copyWith(gain: gain, frequency: f);

AudioEffect Function(AudioEffect) _comp(
  double thresholdDb,
  double ratio,
  double attack,
  double release,
) =>
    (e) => (e as AcompressorEffect).copyWith(
      threshold: math.pow(10, thresholdDb / 20).toDouble(),
      ratio: ratio,
      attack: attack,
      release: release,
      makeup: 1,
    );

AudioEffect Function(AudioEffect) _treble(double gain, double f) =>
    (e) => (e as TrebleEffect).copyWith(gain: gain, frequency: f);

/// The stage's preset: its name (Custom for none), a dot while the
/// stage differs from it, a menu of the others.
class StagePresetButton extends StatelessWidget {
  const StagePresetButton({
    super.key,
    required this.presets,
    required this.effect,
    required this.from,
    required this.onPick,
    this.height = 36,
    this.named = true,
  });

  final double height;

  /// Whether the preset's name shows (a narrow header has its star only).
  final bool named;

  final List<StagePreset> presets;
  final AudioEffect effect;
  final String? from;
  final ValueChanged<StagePreset> onPick;

  @override
  Widget build(BuildContext context) {
    final exact = presets
        .where((p) => p.apply(effect) == effect)
        .map((p) => p.name)
        .firstOrNull;
    final name = exact ?? from ?? 'Custom';
    final changed = exact == null && from != null;
    final shape = Tokens.shape(Tokens.rSm);
    Future<void> open() async {
      final at = menuAnchor(context);
      final picked = await showStudioMenu<StagePreset>(
        context,
        position: at,
        items: [
          for (final p in presets) StudioMenuItem(value: p, label: p.name),
        ],
      );
      if (picked != null) onPick(picked);
    }

    return Semantics(
      button: true,
      label: 'Stage preset: $name${changed ? ', changed' : ''}',
      excludeSemantics: true,
      onTap: open,
      child: FocusRing(
        shape: shape,
        child: Material(
          color: Tokens.inset,
          shape: shape,
          child: InkWell(
            onTap: open,
            customBorder: shape,
            child: Container(
              height: height,
              padding: const EdgeInsets.only(left: 12, right: 8),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 8,
                children: [
                  GlyphIcon(Glyphs.starFx, size: 15, color: Tokens.fg),
                  // The name gives way in a narrow row (the phone's).
                  if (named)
                    Flexible(
                      child: Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Tokens.label.copyWith(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0,
                          color: Tokens.fg,
                        ),
                      ),
                    ),
                  if (changed) const ModDot(tooltip: 'Changed from the preset'),
                  GlyphIcon(Glyphs.fxDown, size: 16, color: Tokens.fg),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
