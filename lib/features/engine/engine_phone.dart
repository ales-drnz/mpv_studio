part of 'engine_board.dart';

/// The Engine page in one column, for a phone held upright and for any
/// window without the desktop's frame: the same figures, path, buffers and
/// analysis as the board, stacked in the order they are read. The path
/// runs down the page, a step to a row, and a row opens what it is set by.
class _EngineColumn extends StatelessWidget {
  const _EngineColumn({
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

  final _Frame frame;
  final SignalPath path;

  /// The versions and the time since the app started.
  final String builds;
  final bool frozen;
  final double window;
  final ValueChanged<double> onWindow;
  final VoidCallback onFreeze, onCopy;
  final ValueChanged<Offset> onMore;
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
            onTap: () => onMore(_below(context)),
          ),
        ),
      ],
      bottom: Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Row(
          spacing: 10,
          children: [
            _StatePill(frame.phase),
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
          _Kpis(frame: frame, column: true),
          _PathColumn(path: path, onSetting: onSetting, onLink: onLink),
          _BuffersCard(
            frame: frame,
            narrow: true,
            chartHeight: chartHeight,
            window: window,
            onWindow: onWindow,
            onSetting: onSetting,
          ),
          _AnalysisCard(frame: frame, column: true, onLink: onLink),
        ],
      ),
    );
  }
}

/// The middle of the bottom edge of [context]'s box, for a menu.
Offset _below(BuildContext context) {
  final box = context.findRenderObject() as RenderBox?;
  return box?.localToGlobal(box.size.bottomCenter(Offset.zero)) ?? Offset.zero;
}

/// The signal path down the page.
class _PathColumn extends StatelessWidget {
  const _PathColumn({required this.path, this.onSetting, this.onLink});

  final SignalPath path;
  final ValueChanged<String>? onSetting;
  final ValueChanged<EngineLink>? onLink;

  /// The space between two steps, the link's.
  static const double gap = 8;

  @override
  Widget build(BuildContext context) => _Card(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _heading('Signal path'),
        const SizedBox(height: 8),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: _Tag(path.verdict, path.perfect ? Tokens.green : Tokens.amber),
        ),
        const SizedBox(height: 12),
        for (final (i, n) in path.nodes.indexed) ...[
          if (i > 0)
            // A line from the step above, under its icon.
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: Container(
                width: 2,
                height: gap,
                margin: const EdgeInsetsDirectional.only(start: 21),
                color: Tokens.line2,
              ),
            ),
          _StepRow(
            node: n,
            onTap: n.setting != null && onSetting != null
                ? () => onSetting!(n.setting!)
                : n.link != null && onLink != null
                ? () => onLink!(n.link!)
                : null,
          ),
        ],
      ],
    ),
  );
}

/// One step of the path as a row: its name and what comes out of it, its
/// details, and what it leaves the sound as a pill.
class _StepRow extends StatelessWidget {
  const _StepRow({required this.node, this.onTap});

  final PathNode node;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final n = node;
    final qc = n.grade.color;
    final shape = Tokens.shape(Tokens.rSm);
    final details = n.lines.where((l) => l.isNotEmpty);
    return Semantics(
      container: true,
      button: onTap != null,
      label:
          '${n.name}: ${metaSpoken(n.main)}, '
          '${details.map(metaSpoken).join(', ')}. ${metaSpoken(n.quality)}.',
      onTap: onTap,
      excludeSemantics: true,
      child: FocusRing(
        shape: shape,
        child: Material(
          color: Tokens.inset,
          shape: shape,
          child: InkWell(
            onTap: onTap,
            customBorder: shape,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 12,
                children: [
                  SizedBox(
                    height: 22,
                    child: GlyphIcon(n.glyph, size: 20, color: Tokens.fgDim),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 3,
                      children: [
                        Text(
                          n.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Tokens.label.copyWith(
                            fontSize: 13,
                            height: 22 / 13,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 0,
                            color: Tokens.fgDim,
                          ),
                        ),
                        for (final l in details)
                          monoText(
                            l,
                            maxLines: 2,
                            style: Tokens.numeric.copyWith(
                              fontSize: 11.5,
                              height: 1.35,
                              color: Tokens.fgFaint,
                            ),
                          ),
                      ],
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    spacing: 8,
                    children: [
                      monoText(
                        n.main,
                        maxLines: 1,
                        style: Tokens.numeric.copyWith(
                          fontSize: 14,
                          height: 22 / 14,
                          color: Tokens.fg,
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: ShapeDecoration(
                          color: qc.withValues(alpha: Tokens.semanticWash),
                          shape: Tokens.pill,
                        ),
                        child: MetaLine.text(
                          n.quality,
                          maxLines: 1,
                          style: Tokens.label.copyWith(
                            fontSize: 11.5,
                            height: 16 / 11.5,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 0,
                            color: qc,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
