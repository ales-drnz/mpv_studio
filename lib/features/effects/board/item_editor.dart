import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../generated/filter_catalog.dart';
import '../../../ui/glyphs.dart';
import '../../../ui/layout/layout.dart';
import '../../../ui/tokens.dart';
import '../stage_items.dart';
import 'fx_parts.dart';

/// A stage's bands, points, repeats or voices: which one is in hand, one
/// more, one less, and the parameters of the one in hand.
class ItemEditor extends StatelessWidget {
  const ItemEditor({
    super.key,
    required this.effect,
    required this.items,
    required this.selected,
    required this.onSelect,
    required this.onEdit,
    required this.params,
  });

  final AudioEffect effect;
  final StageItems items;

  /// The one in hand, held within what there is.
  final int selected;
  final ValueChanged<int> onSelect;

  /// The stage with an item more, or less.
  final ValueChanged<AudioEffect> onEdit;

  /// Draws the parameters of the item in hand.
  final Widget Function(List<ParamSpec> params) params;

  @override
  Widget build(BuildContext context) {
    final n = items.count;
    final at = n == 0 ? 0 : selected.clamp(0, n - 1);
    final noun = items.noun.toLowerCase();
    final size = context.layout.isTouch ? 40.0 : 28.0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        SizedBox(
          height: size,
          child: Row(
            spacing: 8,
            children: [
              Text(items.noun, style: fxLabel(Tokens.fg)),
              Expanded(
                child: n == 0
                    ? Text(
                        'None yet: add one here, or double click the graph.',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: fxCap(),
                      )
                    : SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: FxSegments<int>(
                          label: items.noun,
                          mono: true,
                          options: [
                            for (var i = 0; i < n; i++) (i, '${i + 1}'),
                          ],
                          selected: at,
                          onSelect: onSelect,
                        ),
                      ),
              ),
              if (items.locked)
                Text('by hand, edited as text', style: fxCap())
              else ...[
                FxIconButton(
                  glyph: Glyphs.fxPlus,
                  tooltip: 'Add a $noun',
                  size: size,
                  iconSize: 18,
                  onTap: () {
                    final next = items.add();
                    onSelect(addedItem(effect, next) ?? n);
                    onEdit(next);
                  },
                ),
                FxIconButton(
                  glyph: Glyphs.minus,
                  tooltip: n == 0
                      ? 'No $noun to remove'
                      : 'Remove $noun ${at + 1}',
                  size: size,
                  iconSize: 18,
                  onTap: n <= items.least
                      ? null
                      : () {
                          onSelect(math.max(0, at - 1));
                          onEdit(items.remove(at));
                        },
                ),
              ],
            ],
          ),
        ),
        if (n > 0 && !items.locked) params(items.params(at)),
      ],
    );
  }
}
