import 'package:material_ui/material_ui.dart';

import '../../../ui/glyphs.dart';
import '../../../ui/layout/layout.dart';
import '../../../ui/tokens.dart';
import '../../../ui/widgets/meta_line.dart';
import '../../../ui/widgets/studio_popover.dart';
import '../../../util/duration_format.dart';
import '../../effects/board/fx_parts.dart' show FxIconButton;
import 'queue_board.dart';

/// Add, on a phone: one button that opens the ways to add, the address
/// typed in a popover hung from it.
class QueueAddButton extends StatelessWidget {
  const QueueAddButton({
    super.key,
    required this.popover,
    required this.onMenu,
  });

  final StudioPopoverController popover;
  final ValueChanged<Rect> onMenu;

  @override
  Widget build(BuildContext context) => StudioPopover(
    controller: popover,
    maxWidth: 420,
    semanticLabel: 'Add an address',
    builder: (context) => QueueUrlForm(popover: popover),
    child: Builder(
      builder: (context) => FxIconButton(
        glyph: Glyphs.plus,
        tooltip: 'Add to the queue',
        size: context.layout.minTap,
        color: Tokens.onAccent,
        fill: Tokens.accent,
        onTap: () => onMenu(menuAnchor(context)),
      ),
    ),
  );
}

/// The line under the title on a phone: how many entries, how long they
/// play and how many failed; what is being added while it is.
class QueuePhoneSummary extends StatelessWidget {
  const QueuePhoneSummary({
    super.key,
    required this.count,
    required this.known,
    required this.unknown,
    required this.failed,
    required this.adding,
    required this.looking,
  });

  final int count;

  /// The length of the entries whose length is known, and how many have
  /// none yet.
  final Duration known;
  final int unknown;
  final int failed;

  /// Files still being added, and whether a folder is being searched.
  final int adding;
  final bool looking;

  @override
  Widget build(BuildContext context) {
    final busy = adding > 0 || looking;
    final style = Tokens.numeric.copyWith(fontSize: 12, color: Tokens.fgDim);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      spacing: 6,
      children: [
        Semantics(
          liveRegion: true,
          child: busy
              ? Text(
                  looking
                      ? 'Looking for audio files'
                      : 'Adding ${adding == 1 ? '1 file' : '$adding files'}',
                  style: style,
                )
              : Row(
                  children: [
                    Flexible(
                      child: MetaLine([
                        count == 1 ? '1 track' : '$count tracks',
                        if (unknown < count)
                          '${unknown == 0 ? '' : 'at least '}'
                              '${formatDuration(known)}',
                      ], style: style),
                    ),
                    if (failed > 0) ...[
                      MetaRule(style: style),
                      Text(
                        '$failed failed',
                        style: style.copyWith(color: Tokens.amber),
                      ),
                    ],
                  ],
                ),
        ),
        if (busy)
          ClipPath(
            clipper: const ShapeBorderClipper(shape: StadiumBorder()),
            child: LinearProgressIndicator(minHeight: Tokens.progressH),
          ),
      ],
    );
  }
}
