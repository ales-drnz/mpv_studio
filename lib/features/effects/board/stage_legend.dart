import 'package:flutter/material.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../ui/tokens.dart';
import '../stage_curve.dart';
import 'fx_parts.dart';
import 'stage_graph.dart';
import 'stage_levels.dart';

/// The legend under a stage's display, and at its end what the display
/// can be set to or reads: the gain axis of a response, the reduction of
/// a transfer curve.
class StageLegend extends StatelessWidget {
  const StageLegend({
    super.key,
    required this.effect,
    required this.levels,
    required this.range,
    required this.onRange,
  });

  final AudioEffect effect;
  final StageLevels? levels;

  /// The gain axis as picked; the filter's own for null.
  final double? range;
  final ValueChanged<double> onRange;

  /// Whether the display of [e] has a legend.
  static bool explains(AudioEffect e) => switch (stageView(e)) {
    StageView.response || StageView.spectrum || StageView.transfer => true,
    _ => false,
  };

  @override
  Widget build(BuildContext context) {
    final e = effect;
    final l = levels;
    Widget line() => Container(width: 14, height: 2, color: Tokens.accent);
    Widget dashes() => SizedBox(
      width: 14,
      height: 2,
      child: CustomPaint(painter: _DashLine(Tokens.fgFaint)),
    );
    Widget row(List<Widget> legend, [Widget? end]) => SizedBox(
      height: 28,
      child: Row(
        children: [
          // The legend gives way in a narrow panel, the control stays.
          Expanded(
            child: ClipRect(
              child: OverflowBox(
                alignment: Alignment.centerLeft,
                maxWidth: double.infinity,
                child: Row(mainAxisSize: MainAxisSize.min, children: legend),
              ),
            ),
          ),
          ?end,
        ],
      ),
    );
    switch (stageView(e)) {
      case StageView.response:
        final second = stageSecond(e);
        final curve = stageResponse(e) != null || canAddNodes(e);
        return row([
          if (curve) _Legend(label: second?.first ?? 'curve', mark: line()),
          if (second != null) _Legend(label: second.second, mark: dashes()),
          if (stageSpan(e) != null)
            _Legend(
              label: 'moves between',
              mark: Container(
                width: 14,
                height: 8,
                decoration: ShapeDecoration(
                  color: Tokens.accentWash,
                  shape: Tokens.shape(2),
                ),
              ),
            ),
          ..._spectrumLegend(),
        ], _rangePick());
      case StageView.spectrum:
        return row(_spectrumLegend());
      case StageView.transfer:
        final t = stageTransfer(e)!;
        Widget reading() {
          final gr = l?.reduction;
          return Text(
            gr == null ? '${Tokens.noValue} GR' : '${signed(gr, 1)} dB GR',
            style: Tokens.numeric.copyWith(fontSize: 12.5, color: Tokens.amber),
          );
        }
        return row(
          [
            _Legend(label: 'transfer', mark: line()),
            if (t.bare != null)
              _Legend(label: 'without makeup', mark: dashes()),
            if (e is! McompandEffect)
              _Legend(
                label: 'input now',
                mark: Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: Tokens.amber,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
          ],
          !t.reduces
              ? null
              : l == null
              ? reading()
              : ListenableBuilder(
                  listenable: l,
                  builder: (context, _) => reading(),
                ),
        );
      case _:
        return const SizedBox.shrink();
    }
  }

  List<Widget> _spectrumLegend() => [
    _Legend(
      label: 'spectrum in',
      mark: Container(
        width: 14,
        height: 8,
        decoration: ShapeDecoration(
          color: Tokens.fg.withValues(alpha: 0.22),
          shape: Tokens.shape(2),
        ),
      ),
    ),
    _Legend(
      label: 'out',
      mark: Container(
        width: 14,
        height: 1.5,
        color: Tokens.fg.withValues(alpha: 0.6),
      ),
    ),
  ];

  Widget _rangePick() => FxSegments<double>(
    label: 'Display range',
    mono: true,
    options: const [(6, '±6'), (12, '±12'), (24, '±24')],
    selected: range ?? stageRange(effect),
    onSelect: onRange,
  );
}

class _Legend extends StatelessWidget {
  const _Legend({required this.label, required this.mark});

  final String label;
  final Widget mark;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(right: 16),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 6,
      children: [
        mark,
        Text(label, style: fxCap()),
      ],
    ),
  );
}

class _DashLine extends CustomPainter {
  _DashLine(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..strokeWidth = 1.5;
    for (var x = 0.0; x < size.width; x += 6) {
      canvas.drawLine(
        Offset(x, size.height / 2),
        Offset(x + 3, size.height / 2),
        p,
      );
    }
  }

  @override
  bool shouldRebuildSemantics(_DashLine oldDelegate) => false;

  @override
  bool shouldRepaint(_DashLine old) => old.color != color;
}
