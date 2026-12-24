import 'package:flutter/material.dart';

import '../../../ui/tokens.dart';
import 'fx_parts.dart';
import 'stage_levels.dart';
import 'stage_meters.dart';

/// The chain's IN and OUT bars with the scale between, and the peak each
/// one holds.
class ChainMeters extends StatelessWidget {
  const ChainMeters({
    super.key,
    required this.input,
    required this.output,
    required this.height,
  });

  final SideLevels? input, output;

  /// The bars' height.
  final double height;

  @override
  Widget build(BuildContext context) {
    String peak(SideLevels? s) {
      final h = s?.hold;
      if (h == null || h <= SideLevels.floor) return Tokens.noValue;
      return signed(h, 1, plus: false);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ExcludeSemantics(
          child: SizedBox(
            height: height + 4 + MediaQuery.textScalerOf(context).scale(13),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _io('IN', input),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: SizedBox(
                    height: height,
                    child: const BoardMeterScale(),
                  ),
                ),
                _io('OUT', output),
              ],
            ),
          ),
        ),
        const SizedBox(height: 6),
        Semantics(
          container: true,
          label: 'Peak in ${peak(input)}, out ${peak(output)} dBFS',
          excludeSemantics: true,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              // Each under its own bars, the unit under the scale.
              _under(peak(input), _mono),
              SizedBox(
                width: BoardMeterScale.width,
                child: Text(
                  'dBFS',
                  textAlign: TextAlign.center,
                  softWrap: false,
                  style: fxCap(mono: true).copyWith(fontSize: 10),
                ),
              ),
              _under(peak(output), _mono),
            ],
          ),
        ),
      ],
    );
  }

  TextStyle get _mono =>
      Tokens.numeric.copyWith(fontSize: 11.5, color: Tokens.fgDim);

  /// A figure in the middle of the bars over it, 27 wide and 6 off the
  /// scale.
  Widget _under(String text, TextStyle style) => SizedBox(
    width: 39,
    child: Text(
      text,
      textAlign: TextAlign.center,
      softWrap: false,
      overflow: TextOverflow.visible,
      style: style,
    ),
  );

  Widget _io(String label, SideLevels? s) {
    final bars = BoardVMeter(
      levels: [s?.left ?? -60, s?.right ?? -60],
      peaks: s == null ? null : [s.holdLeft, s.holdRight],
      clips: s == null ? null : [s.holdLeft >= -0.1, s.holdRight >= -0.1],
      barWidth: 12,
      gap: 3,
    );
    return Column(
      spacing: 4,
      children: [
        SizedBox(height: height, width: bars.width, child: bars),
        Padding(
          padding: EdgeInsets.zero,
          child: Text(
            label,
            style: Tokens.label.copyWith(
              fontSize: 9.5,
              height: 1.35,
              fontWeight: FontWeight.w600,
              letterSpacing: 0,
              color: Tokens.fgFaint,
            ),
          ),
        ),
      ],
    );
  }
}
