import 'package:material_ui/material_ui.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../ui/tokens.dart';
import '../stage_curve.dart';
import 'fx_parts.dart';
import 'stage_levels.dart';
import 'stage_meters.dart';

/// The desktop's display of a stage: its graphic, the IN and OUT bars at
/// the edge, and the gain reduction of a stage that has one.
class StageDisplay extends StatelessWidget {
  const StageDisplay({
    super.key,
    required this.graphic,
    required this.effect,
    required this.levels,
  });

  /// The stage's own graphic.
  final Widget graphic;
  final AudioEffect effect;
  final StageLevels? levels;

  @override
  Widget build(BuildContext context) {
    final l = levels;
    final reduces = stageTransfer(effect)?.reduces ?? false;
    Widget named(String label, Widget meter) => Column(
      spacing: 4,
      children: [
        Expanded(child: meter),
        Text(
          label,
          style: Tokens.label.copyWith(
            fontSize: 9.5,
            height: 1.35,
            fontWeight: FontWeight.w600,
            letterSpacing: 0,
            color: Tokens.fgFaint,
          ),
        ),
      ],
    );
    Widget bars(String label, SideLevels? side) => named(
      label,
      BoardVMeter(
        levels: [side?.left ?? -60, side?.right ?? -60],
        peaks: side == null ? null : [side.holdLeft, side.holdRight],
        barWidth: 5,
        gap: 2,
      ),
    );
    Widget meters() => Padding(
      padding: EdgeInsets.only(top: reduces ? 12 : 6),
      child: Row(
        spacing: reduces ? 12 : 8,
        children: [
          if (reduces)
            named(
              'GR',
              BoardGrMeter(reduction: l?.reduction ?? 0, hold: l?.drop),
            ),
          bars('IN', l?.pre),
          bars('OUT', l?.post),
        ],
      ),
    );
    return Container(
      padding: const EdgeInsets.fromLTRB(4, 8, 8, 6),
      decoration: ShapeDecoration(
        color: Tokens.palette.isDark ? Tokens.surface2 : Tokens.bg,
        shape: Tokens.shape(Tokens.rSm),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          Expanded(child: graphic),
          ExcludeSemantics(
            child: l == null
                ? meters()
                : RepaintBoundary(
                    child: ListenableBuilder(
                      listenable: l,
                      builder: (context, _) => meters(),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

/// The phone's display of a stage: its graphic the width, then its gain
/// reduction (a compressor) or input, and its output, as bars.
class PhoneStageDisplay extends StatelessWidget {
  const PhoneStageDisplay({
    super.key,
    required this.graphic,
    required this.effect,
    required this.levels,
  });

  /// The stage's own graphic.
  final Widget graphic;
  final AudioEffect effect;
  final StageLevels? levels;

  @override
  Widget build(BuildContext context) {
    final l = levels;
    final reduces = stageTransfer(effect)?.reduces ?? false;
    Widget bar(String label, double fill, String value, Color color) => Padding(
      padding: const EdgeInsets.fromLTRB(10, 0, 6, 0),
      child: Row(
        spacing: 8,
        children: [
          SizedBox(
            width: 26,
            child: Text(
              label,
              style: Tokens.label.copyWith(
                fontSize: 10,
                fontWeight: FontWeight.w600,
                letterSpacing: 0,
                color: Tokens.fgFaint,
              ),
            ),
          ),
          Expanded(
            child: Container(
              height: 8,
              alignment: Alignment.centerLeft,
              decoration: ShapeDecoration(
                color: Tokens.surface4,
                shape: Tokens.shape(4),
              ),
              child: FractionallySizedBox(
                widthFactor: fill.clamp(0.0, 1.0),
                heightFactor: 1,
                child: DecoratedBox(
                  decoration: ShapeDecoration(
                    color: color,
                    shape: Tokens.shape(4),
                  ),
                ),
              ),
            ),
          ),
          SizedBox(
            width: 60,
            child: Text(
              value,
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.visible,
              textAlign: TextAlign.end,
              style: Tokens.numeric.copyWith(
                fontSize: 11,
                color: color == Tokens.amber ? Tokens.amber : Tokens.fgDim,
              ),
            ),
          ),
        ],
      ),
    );
    String db(double? v) => v == null || v <= SideLevels.floor
        ? Tokens.noValue
        : '${signed(v, 1, plus: false)} dB';
    Widget bars() {
      final gr = l?.reduction;
      final first = reduces
          ? bar('GR', grShare(gr ?? 0), db(gr), Tokens.amber)
          : bar(
              'IN',
              ((l?.pre.level ?? SideLevels.floor) + 60) / 60,
              db(l?.pre.level),
              Tokens.fg.withValues(alpha: 0.85),
            );
      return ExcludeSemantics(
        child: Column(
          spacing: 10,
          children: [
            first,
            bar(
              'OUT',
              ((l?.post.level ?? SideLevels.floor) + 60) / 60,
              db(l?.post.level),
              Tokens.fg.withValues(alpha: 0.85),
            ),
          ],
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.fromLTRB(0, 6, 6, 10),
      decoration: ShapeDecoration(
        color: Tokens.palette.isDark ? Tokens.surface2 : Tokens.bg,
        shape: Tokens.shape(Tokens.rSm),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 6,
        children: [
          SizedBox(height: 200, child: graphic),
          if (l == null)
            bars()
          else
            ListenableBuilder(listenable: l, builder: (context, _) => bars()),
        ],
      ),
    );
  }
}
