import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../ui/glyphs.dart';
import '../../../ui/layout/layout.dart';
import '../../../ui/tokens.dart';
import '../../../ui/widgets/meta_line.dart';
import '../rack_catalog.dart';
import '../rack_edits.dart' show placeText;
import 'ab_switch.dart';
import 'fx_parts.dart';
import 'match_toggle.dart' show matchDb;
import 'stage_preset_button.dart';
import 'stage_text.dart';

/// The head of the desktop's inspector: the stage's badge, its title over
/// its wire name and place, then the preset, A/B, power and more.
class InspectorHeader extends StatelessWidget {
  const InspectorHeader({
    super.key,
    required this.effect,
    required this.index,
    required this.count,
    required this.preset,
    required this.onPreset,
    required this.slot,
    required this.onSlot,
    required this.onPower,
    required this.onMenu,
    this.levels,
  });

  /// How much A and B are lowered to play at one level; null while they
  /// are not matched or there is no B yet.
  final (double?, double?)? levels;

  final AudioEffect effect;

  /// Its place among the stages, from 1, and how many there are.
  final int index, count;
  final String? preset;
  final ValueChanged<StagePreset> onPreset;
  final int slot;
  final ValueChanged<int> onSlot;
  final VoidCallback onPower;
  final void Function(Rect at) onMenu;

  @override
  Widget build(BuildContext context) {
    final e = effect;
    final d = descriptorOf(e.filter);
    final title = stageTitle(e);
    final kind = (kFeaturedSubtitles[e.filter] ?? d?.category ?? '')
        .toLowerCase();
    final sub = [
      d?.wire ?? e.filterName,
      if (kind.isNotEmpty && (e is BassEffect || e is TrebleEffect)) kind,
      '${placeText(index)} / ${placeText(count)}',
    ];
    final presets = stagePresetsOf(e);
    final on = e.enabled;
    return LayoutBuilder(
      builder: (context, box) => SizedBox(
        // Two lines: they grow with the text.
        height: math.max(44, MediaQuery.textScalerOf(context).scale(39)),
        child: Row(
          spacing: 10,
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: ShapeDecoration(
                color: Tokens.tonal,
                shape: Tokens.shape(Tokens.rSm),
              ),
              alignment: Alignment.center,
              child: GlyphIcon(stageGlyph(e), size: 22, color: Tokens.onTonal),
            ),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Semantics(
                    header: true,
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Tokens.heading.copyWith(height: 1.35),
                    ),
                  ),
                  const SizedBox(height: 2),
                  MetaLine(
                    sub,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Tokens.numeric.copyWith(
                      fontSize: 11,
                      color: Tokens.fgFaint,
                    ),
                  ),
                ],
              ),
            ),
            if (presets.isNotEmpty)
              StagePresetButton(
                named: box.maxWidth >= 420,
                presets: presets,
                effect: e,
                from: preset,
                onPick: onPreset,
              ),
            if (levels case (final a, final b) when box.maxWidth >= 480)
              MetaLine(
                ['A ${matchDb(a)}', 'B ${matchDb(b)}'],
                maxLines: 1,
                style: Tokens.numeric.copyWith(
                  fontSize: 11.5,
                  color: Tokens.fgDim,
                ),
              ),
            AbSwitch(slot: slot, onSlot: onSlot),
            FxIconButton(
              glyph: Glyphs.power,
              tooltip: on ? 'Switch $title off' : 'Switch $title on',
              selected: on,
              size: 32,
              iconSize: 18,
              fill: on ? Tokens.accent : Tokens.tonal,
              color: on ? Tokens.onAccent : Tokens.onTonal,
              onTap: onPower,
            ),
            Builder(
              builder: (context) => FxIconButton(
                glyph: Glyphs.moreV,
                tooltip: 'More for $title',
                size: 32,
                onTap: () {
                  onMenu(menuAnchor(context));
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
