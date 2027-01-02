import 'package:material_ui/material_ui.dart';

import '../../shell/phone_more.dart' show PhoneMoreScope;
import '../../ui/glyphs.dart';
import '../../ui/layout/layout.dart';
import '../../ui/tokens.dart';
import '../../ui/widgets/meta_line.dart';
import '../effects/board/fx_parts.dart';
import 'board/analysis_card.dart';
import 'board/buffers_card.dart';
import 'board/engine_figures.dart';
import 'board/engine_parts.dart';
import 'board/path_column.dart';
import 'engine_frame.dart';
import 'engine_status.dart';
import 'signal_path.dart';

/// The Engine page in one column, for a phone held upright and for any
/// window without the desktop's frame: the same figures, path, buffers and
/// analysis as the board, stacked in the order they are read. The path
/// runs down the page, a step to a row, and a row opens what it is set by.
class EngineColumn extends StatelessWidget {
  const EngineColumn({
    super.key,
    required this.frame,
    required this.path,
    required this.builds,
    required this.frozen,
    required this.window,
    required this.onWindow,
    required this.onFreeze,
    required this.onCopy,
    required this.onMore,
    this.onSetting,
    this.onLink,
  });

  final EngineFrame frame;
  final SignalPath path;

  /// The versions and the time since the app started.
  final String builds;
  final bool frozen;
  final double window;
  final ValueChanged<double> onWindow;
  final VoidCallback onFreeze, onCopy;
  final ValueChanged<Rect> onMore;
  final ValueChanged<String>? onSetting;
  final ValueChanged<EngineLink>? onLink;

  /// The height of the buffers' chart.
  static const double chartHeight = 236;

  @override
  Widget build(BuildContext context) {
    final tap = context.layout.minTap;
    return PageFrame(
      title: 'Engine',
      onBack: PhoneMoreScope.maybeOf(context),
      actions: [
        FxIconButton(
          glyph: Glyphs.freeze,
          tooltip: 'Freeze',
          size: tap,
          selected: frozen,
          color: frozen ? Tokens.onAccent : null,
          fill: frozen ? Tokens.accent : null,
          onTap: onFreeze,
        ),
        FxIconButton(
          glyph: Glyphs.copy,
          tooltip: 'Copy diagnostics',
          size: tap,
          onTap: onCopy,
        ),
        Builder(
          builder: (context) => FxIconButton(
            glyph: Glyphs.moreV,
            tooltip: 'More',
            size: tap,
            onTap: () => onMore(menuAnchor(context)),
          ),
        ),
      ],
      bottom: Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Row(
          spacing: 10,
          children: [
            EngineStatePill(frame.phase),
            Expanded(
              child: MetaLine.text(
                builds,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: fxCap(mono: true),
              ),
            ),
          ],
        ),
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          if (engineStateNote(frame.state, frame.phase) case final note?)
            Text(note, style: Tokens.caption.copyWith(color: Tokens.amber)),
          EngineFigures(frame: frame, column: true),
          PathColumn(path: path, onSetting: onSetting, onLink: onLink),
          BuffersCard(
            frame: frame,
            narrow: true,
            chartHeight: chartHeight,
            window: window,
            onWindow: onWindow,
            onSetting: onSetting,
          ),
          AnalysisCard(frame: frame, column: true, onLink: onLink),
        ],
      ),
    );
  }
}
