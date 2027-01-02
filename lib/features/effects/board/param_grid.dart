import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../generated/filter_catalog.dart';
import '../../../ui/layout/layout.dart';
import '../../../ui/tokens.dart';
import '../../../ui/widgets/controls/knob.dart';
import 'param_cell.dart';
import 'stage_levels.dart';
import 'stage_text.dart';

/// Parameters of a stage in cells, [columns] a row where they fit; with
/// [knobs], those set by ear on a panel over the cells.
class ParamGrid extends StatelessWidget {
  const ParamGrid({
    super.key,
    required this.params,
    required this.effect,
    required this.editing,
    required this.onEditing,
    required this.onChange,
    required this.onEnd,
    this.onStart,
    this.levels,
    this.columns = 3,
    this.knobs = false,
  });

  final List<ParamSpec> params;
  final AudioEffect effect;

  /// The parameter whose value is being typed, by name; null for none.
  final String? editing;

  /// The field of a parameter opened, or closed.
  final void Function(String name, bool on) onEditing;
  final void Function(AudioEffect next, {bool live}) onChange;
  final VoidCallback? onStart;
  final VoidCallback onEnd;
  final StageLevels? levels;
  final int columns;

  /// Draws the values set by ear as knobs, where there is a pointer to
  /// turn them with and the cells have the room.
  final bool knobs;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      // Three in a narrow inspector cut the names and the choices.
      final columns = c.maxWidth < MediaQuery.textScalerOf(context).scale(420)
          ? math.min(2, this.columns)
          : this.columns;
      // A hair less than the share, or rounding wraps the last one.
      final w = (c.maxWidth - 8 * (columns - 1)) / columns - 0.01;
      final turned = [
        if (knobs &&
            !context.layout.isTouch &&
            MediaQuery.textScalerOf(context).scale(10) <= 13 &&
            stageTurns(effect, params))
          for (final p in params)
            if (turnsParam(p)) p,
      ];
      final cells = [
        for (final p in params)
          if (!turned.contains(p)) p,
      ];
      // Under the panel what is left shares the row: no hole at its end.
      final wide = turned.isEmpty || cells.length >= columns
          ? w
          : (c.maxWidth - 8 * (cells.length - 1)) / math.max(1, cells.length) -
                0.01;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          if (turned.isNotEmpty) _panel(context, turned, c.maxWidth),
          if (cells.isNotEmpty)
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final p in cells)
                  SizedBox(
                    // A line of text has the row to itself.
                    width: p is StringParam ? c.maxWidth : wide,
                    child: _cell(p),
                  ),
              ],
            ),
        ],
      );
    },
  );

  Widget _cell(ParamSpec p, {KnobSize? knob}) => ParamCell(
    key: ValueKey(p.name),
    param: p,
    effect: effect,
    editing: editing == p.name,
    onEditing: (on) => onEditing(p.name, on),
    knob: knob,
    levels: levels,
    onStart: onStart,
    onChange: onChange,
    onEnd: onEnd,
  );

  /// The knobs side by side on one surface, up to six in a row and the
  /// rows about as long, so the hand goes from one to the next.
  Widget _panel(BuildContext context, List<ParamSpec> params, double width) {
    const inset = 8.0, least = 78.0;
    final room = width - inset * 2;
    final fit = (room / least).floor().clamp(1, 6);
    final rows = (params.length / fit).ceil();
    final across = (params.length / rows).ceil();
    // Few knobs keep to the hand's reach on a wide window.
    final each = math.min(room / across, 168.0);
    final size = each >= 140 && MediaQuery.heightOf(context) >= 900
        ? KnobSize.extra
        : each >= 104
        ? KnobSize.large
        : KnobSize.medium;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: inset, vertical: 10),
      decoration: ShapeDecoration(
        color: Tokens.inset,
        shape: Tokens.shape(Tokens.rSm),
      ),
      child: Column(
        spacing: 12,
        children: [
          for (var i = 0; i < params.length; i += across)
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (final p in params.skip(i).take(across))
                  SizedBox(
                    width: each - 0.01,
                    child: _cell(p, knob: size),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}
