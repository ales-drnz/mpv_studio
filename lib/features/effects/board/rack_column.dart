import 'package:flutter/material.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../ui/glyphs.dart';
import '../../../ui/tokens.dart';
import '../../../ui/widgets/focus_ring.dart';
import '../rack_catalog.dart';
import '../rack_chain.dart';
import 'board_graph.dart';
import 'fx_parts.dart';
import 'stage_levels.dart';
import 'stage_text.dart';

/// What comes into the chain and where it goes: "FLAC 96k/24" with
/// "2 ch · float", and "→ volume → PipeWire 48k".
@immutable
class RackPorts {
  const RackPorts({this.input, this.inputDetail, this.output, this.rate});

  final String? input, inputDetail, output;

  /// The rate the filters run at, in Hz.
  final int? rate;

  @override
  bool operator ==(Object other) =>
      other is RackPorts &&
      other.input == input &&
      other.inputDetail == inputDetail &&
      other.output == output &&
      other.rate == rate;

  @override
  int get hashCode => Object.hash(input, inputDetail, output, rate);
}

/// The rack column of the board: "Signal chain", the wire from Input to
/// Output with a node a stage (full when on, hollow when off), the stage
/// tiles with their live line and micro meter, the slot that appears
/// between two tiles under the pointer, the loudness meter as a tap on
/// the wire, then the chain's response and "Add stage…".
class RackColumn extends StatefulWidget {
  const RackColumn({
    super.key,
    required this.stages,
    required this.selected,
    required this.levels,
    required this.ports,
    required this.onSelect,
    required this.onPower,
    required this.onMenu,
    required this.onInsert,
    required this.onAdd,
    required this.onMove,
    required this.onRackMenu,
    this.meterReading,
  });

  final List<RackStage> stages;
  final int? selected;
  final Map<int, StageLevels> levels;
  final RackPorts ports;

  /// The short-term loudness at the meter tap, in LUFS.
  final double? meterReading;
  final ValueChanged<int> onSelect;
  final ValueChanged<int> onPower;
  final void Function(int id, Offset at) onMenu;

  /// Opens the stage browser to add a stage at an index.
  final ValueChanged<int> onInsert;
  final VoidCallback onAdd;
  final void Function(int from, int to) onMove;
  final void Function(Offset at) onRackMenu;

  @override
  State<RackColumn> createState() => _RackColumnState();
}

class _RackColumnState extends State<RackColumn> {
  /// The gap the pointer is over: a stage goes in at this index.
  int? _hot;

  @override
  Widget build(BuildContext context) {
    final stages = widget.stages;
    final shown = stages.where((s) => !isMeterStage(s.effect)).length;
    final items = <Widget>[
      _Port(
        label: 'Input',
        chip: widget.ports.input ?? 'No track',
        trailing: widget.ports.inputDetail,
      ),
    ];
    var n = 0;
    for (final (i, s) in stages.indexed) {
      items.add(_gap(i));
      if (isMeterStage(s.effect)) {
        items.add(
          _draggable(
            s.id,
            i,
            _MeterTap(
              reading: widget.meterReading,
              on: s.effect.enabled,
              onMenu: (at) => widget.onMenu(s.id, at),
            ),
          ),
        );
      } else {
        n++;
        items.add(
          _draggable(
            s.id,
            i,
            _StageTile(
              index: n,
              of: shown,
              effect: s.effect,
              selected: widget.selected == s.id,
              levels: widget.levels[s.id],
              onTap: () => widget.onSelect(s.id),
              onPower: () => widget.onPower(s.id),
              onMenu: (at) => widget.onMenu(s.id, at),
            ),
          ),
        );
      }
    }
    items
      ..add(_gap(stages.length))
      ..add(_Port(label: 'Output', chip: widget.ports.output ?? '→ volume'));
    final response = chainResponse([for (final s in stages) s.effect]);
    final (peakHz, peakDb) = chainPeak(response);
    final rate = widget.ports.rate;
    return Container(
      width: 320,
      padding: const EdgeInsets.all(12),
      decoration: ShapeDecoration(
        color: Tokens.surface,
        shape: Tokens.shape(Tokens.rMd),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 28,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Row(
                children: [
                  Semantics(
                    header: true,
                    child: Text('Signal chain', style: fxLabel(Tokens.fg)),
                  ),
                  const Spacer(),
                  Builder(
                    builder: (context) => FxIconButton(
                      glyph: Glyphs.moreH,
                      tooltip: 'Chain actions',
                      size: 28,
                      iconSize: 18,
                      color: Tokens.fgDim,
                      onTap: () => widget.onRackMenu(_centre(context)),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 6),
          Expanded(
            child: SingleChildScrollView(
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned(
                    left: 9,
                    width: 2,
                    top: 17,
                    bottom: 17,
                    child: DecoratedBox(
                      decoration: ShapeDecoration(
                        color: Tokens.lineRef,
                        shape: Tokens.shape(1),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(left: 28),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: items,
                    ),
                  ),
                ],
              ),
            ),
          ),
          Container(
            padding: const EdgeInsets.fromLTRB(8, 8, 8, 6),
            decoration: ShapeDecoration(
              color: Tokens.palette.isDark ? Tokens.surface2 : Tokens.bg,
              shape: Tokens.shape(Tokens.rSm),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  height: 20,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(4, 0, 4, 2),
                    child: Row(
                      children: [
                        Text('Chain response', style: fxLabel(Tokens.fg)),
                        const Spacer(),
                        Text(
                          peakDb.abs() < 0.05
                              ? 'flat'
                              : 'net ${signed(peakDb, 1)} dB @ ${hz(peakHz)}',
                          style: fxCap(mono: true),
                        ),
                      ],
                    ),
                  ),
                ),
                SizedBox(
                  height: 104,
                  child: BoardEqGraph(response: response, compact: true),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 8, 4, 10),
            child: Row(
              children: [
                const Spacer(),
                if (rate != null && rate > 0)
                  Text(hz(rate.toDouble()), style: fxCap(mono: true)),
              ],
            ),
          ),
          _AddField(onTap: widget.onAdd),
        ],
      ),
    );
  }

  /// The gap before the stage at [index]: 6 high, and the insertion
  /// slot while the pointer is over it.
  Widget _gap(int index) {
    final hot = _hot == index;
    return MouseRegion(
      onEnter: (_) => setState(() => _hot = index),
      onExit: (_) {
        if (_hot == index) setState(() => _hot = null);
      },
      child: hot
          ? Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: _Slot(onTap: () => widget.onInsert(index)),
            )
          : const SizedBox(height: 6),
    );
  }

  Widget _draggable(int id, int index, Widget child) => DragTarget<int>(
    onWillAcceptWithDetails: (d) => d.data != id,
    onAcceptWithDetails: (d) {
      final from = widget.stages.indexWhere((s) => s.id == d.data);
      if (from >= 0) widget.onMove(from, index);
    },
    builder: (context, candidates, _) => Draggable<int>(
      data: id,
      axis: Axis.vertical,
      feedback: Material(
        type: MaterialType.transparency,
        child: SizedBox(width: 268, child: Opacity(opacity: 0.9, child: child)),
      ),
      childWhenDragging: Opacity(opacity: 0.35, child: child),
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: ShapeDecoration(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(Tokens.rSm),
            side: candidates.isEmpty
                ? BorderSide.none
                : BorderSide(color: Tokens.accent, width: 2),
          ),
        ),
        child: child,
      ),
    ),
  );
}

Offset _centre(BuildContext context) {
  final box = context.findRenderObject() as RenderBox?;
  return box?.localToGlobal(box.size.center(Offset.zero)) ?? Offset.zero;
}

/// A node on the wire, centred 18 left of the item, on its middle.
class _Node extends StatelessWidget {
  const _Node({required this.size, required this.child});

  final double size;
  final Widget child;

  @override
  Widget build(BuildContext context) => Positioned(
    left: -18 - size / 2,
    top: 0,
    bottom: 0,
    child: Center(
      child: SizedBox.square(dimension: size, child: child),
    ),
  );
}

/// A dot with a ring of the rack's surface around it, so the wire stops
/// short of it.
class _Dot extends StatelessWidget {
  const _Dot({required this.fill, this.ring, this.ringWidth = 0});

  final Color fill;
  final Color? ring;
  final double ringWidth;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: ShapeDecoration(
      color: fill,
      shape: CircleBorder(
        side: ring == null
            ? BorderSide.none
            : BorderSide(
                color: ring!,
                width: ringWidth,
                strokeAlign: BorderSide.strokeAlignInside,
              ),
      ),
      shadows: [BoxShadow(color: Tokens.surface, spreadRadius: 3)],
    ),
  );
}

class _Port extends StatelessWidget {
  const _Port({required this.label, required this.chip, this.trailing});

  final String label, chip;
  final String? trailing;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    label: '$label: $chip${trailing == null ? '' : ', $trailing'}',
    excludeSemantics: true,
    child: SizedBox(
      height: 34,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          _Node(
            size: 14,
            child: _Dot(
              fill: Tokens.surface,
              ring: Tokens.accent,
              ringWidth: 2.5,
            ),
          ),
          Positioned.fill(
            child: Padding(
              padding: const EdgeInsets.only(left: 2, right: 4),
              child: Row(
                spacing: 8,
                children: [
                  Text(
                    label,
                    style: Tokens.body.copyWith(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (trailing == null)
                    Flexible(child: FxTag(chip, mono: true))
                  else ...[
                    FxTag(chip, mono: true),
                    Expanded(
                      child: Text(
                        trailing!,
                        maxLines: 1,
                        textAlign: TextAlign.right,
                        style: fxCap(mono: true),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

class _StageTile extends StatefulWidget {
  const _StageTile({
    required this.index,
    required this.of,
    required this.effect,
    required this.selected,
    required this.levels,
    required this.onTap,
    required this.onPower,
    required this.onMenu,
  });

  final int index, of;
  final AudioEffect effect;
  final bool selected;
  final StageLevels? levels;
  final VoidCallback onTap, onPower;
  final void Function(Offset at) onMenu;

  @override
  State<_StageTile> createState() => _StageTileState();
}

class _StageTileState extends State<_StageTile> {
  bool _hover = false;
  bool _focus = false;

  @override
  Widget build(BuildContext context) {
    final e = widget.effect;
    final on = e.enabled;
    final light = !Tokens.palette.isDark;
    final title = stageTitle(e);
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(Tokens.rSm),
      side: widget.selected
          ? BorderSide(
              color: light ? Tokens.accent : Tokens.accentDim,
              width: 2,
              strokeAlign: BorderSide.strokeAlignInside,
            )
          : BorderSide.none,
    );
    final color = widget.selected
        ? (light ? Tokens.surface : Tokens.surface4)
        : Tokens.inset;
    final faint = on ? null : Tokens.fgFaint;
    final levels = widget.levels;
    final more = widget.selected || _hover || _focus;
    final row = Row(
      children: [
        SizedBox(
          width: 16,
          child: Text(
            widget.index.toString().padLeft(2, '0'),
            style: Tokens.numeric.copyWith(fontSize: 11, color: Tokens.fgFaint),
          ),
        ),
        const SizedBox(width: 8),
        GlyphIcon(stageGlyph(e), size: 20, color: faint ?? Tokens.fg),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Tokens.body.copyWith(
                  fontSize: 13.5,
                  height: 1.35,
                  fontWeight: FontWeight.w600,
                  color: faint ?? Tokens.fg,
                ),
              ),
              levels == null
                  ? Text(
                      stageLine(e),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Tokens.numeric.copyWith(
                        fontSize: 11,
                        height: 1.35,
                        color: faint ?? Tokens.fgDim,
                      ),
                    )
                  : ListenableBuilder(
                      listenable: levels,
                      builder: (context, _) => Text(
                        stageLine(e, levels: levels),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Tokens.numeric.copyWith(
                          fontSize: 11,
                          height: 1.35,
                          color: faint ?? Tokens.fgDim,
                        ),
                      ),
                    ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        _MicroMeter(
          levels: on ? levels : null,
          reduction: e is AcompressorEffect,
        ),
        const SizedBox(width: 8),
        FxIconButton(
          glyph: Glyphs.power,
          tooltip: on ? 'Switch $title off' : 'Switch $title on',
          selected: on,
          size: 28,
          iconSize: 18,
          color: on ? Tokens.accent : Tokens.fgFaint,
          onTap: widget.onPower,
        ),
        if (more) ...[
          const SizedBox(width: 4),
          Builder(
            builder: (context) => FxIconButton(
              glyph: Glyphs.moreV,
              tooltip: 'More for $title',
              size: 28,
              iconSize: 18,
              color: Tokens.fgDim,
              onTap: () => widget.onMenu(_centre(context)),
            ),
          ),
        ],
      ],
    );
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: Focus(
        canRequestFocus: false,
        onFocusChange: (f) => setState(() => _focus = f),
        child: SizedBox(
          height: 52,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              _Node(
                size: 10,
                child: on
                    ? _Dot(fill: Tokens.accent)
                    : _Dot(
                        fill: Tokens.surface,
                        ring: Tokens.lineRef,
                        ringWidth: 2,
                      ),
              ),
              Positioned.fill(
                child: Semantics(
                  button: true,
                  selected: widget.selected,
                  label:
                      'Stage ${widget.index} of ${widget.of}: $title, '
                      '${stageLine(e, levels: levels)}',
                  onTap: widget.onTap,
                  child: FocusRing(
                    shape: shape,
                    child: Material(
                      color: color,
                      shape: shape,
                      child: InkWell(
                        onTap: widget.onTap,
                        onSecondaryTapUp: (d) =>
                            widget.onMenu(d.globalPosition),
                        customBorder: shape,
                        child: Padding(
                          padding: const EdgeInsets.only(left: 10, right: 6),
                          child: row,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The tile's meter after the stage: two 3 px bars, 24 high; for a
/// compressor, the gain it takes off, in amber from the top.
class _MicroMeter extends StatelessWidget {
  const _MicroMeter({required this.levels, required this.reduction});

  final StageLevels? levels;
  final bool reduction;

  @override
  Widget build(BuildContext context) {
    final l = levels;
    Widget bars() {
      double fill(double db) => ((db + 60) / 60).clamp(0.0, 1.0);
      final List<double> v;
      if (l == null) {
        v = const [0, 0];
      } else if (reduction) {
        final gr = gainReduction(l) ?? 0;
        final f = (-gr / 12).clamp(0.0, 1.0);
        v = [f, f * 0.9];
      } else {
        v = [fill(l.post.left), fill(l.post.right)];
      }
      return Row(
        spacing: 2,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (final f in v)
            Container(
              width: 3,
              height: 24,
              clipBehavior: Clip.antiAlias,
              decoration: ShapeDecoration(
                color: Tokens.palette.isDark
                    ? Tokens.surface4
                    : Tokens.surface3,
                shape: Tokens.shape(1.5),
              ),
              alignment: reduction
                  ? Alignment.topCenter
                  : Alignment.bottomCenter,
              child: FractionallySizedBox(
                heightFactor: f,
                widthFactor: 1,
                child: ColoredBox(
                  color: reduction
                      ? Tokens.amber
                      : Tokens.fg.withValues(alpha: 0.8),
                ),
              ),
            ),
        ],
      );
    }

    return ExcludeSemantics(
      child: SizedBox(
        width: 8,
        height: 24,
        child: l == null
            ? bars()
            : ListenableBuilder(listenable: l, builder: (context, _) => bars()),
      ),
    );
  }
}

/// The slot between two tiles: a dashed line with "+" on the wire.
class _Slot extends StatelessWidget {
  const _Slot({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: 'Insert a stage here',
    excludeSemantics: true,
    onTap: onTap,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: SizedBox(
          height: 22,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              _Node(
                size: 24,
                child: DecoratedBox(
                  decoration: ShapeDecoration(
                    color: Tokens.accent,
                    shape: const CircleBorder(),
                    shadows: [
                      BoxShadow(color: Tokens.surface, spreadRadius: 3),
                    ],
                  ),
                  child: Center(
                    child: GlyphIcon(
                      Glyphs.fxPlus,
                      size: 16,
                      strokeWidth: 2.6,
                      color: Tokens.onAccent,
                    ),
                  ),
                ),
              ),
              Positioned.fill(
                child: Row(
                  children: [
                    Expanded(
                      child: CustomPaint(
                        size: const Size.fromHeight(2),
                        painter: _Dashes(Tokens.accentDim),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: Text(
                        'Insert stage here',
                        style: Tokens.label.copyWith(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0,
                          color: Tokens.fg,
                        ),
                      ),
                    ),
                    const FxKey('/'),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _Dashes extends CustomPainter {
  _Dashes(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..strokeWidth = 2;
    for (var x = 0.0; x < size.width; x += 12) {
      canvas.drawLine(
        Offset(x, size.height / 2),
        Offset((x + 6).clamp(0, size.width), size.height / 2),
        p,
      );
    }
  }

  @override
  bool shouldRepaint(_Dashes old) => old.color != color;
}

/// The loudness meter as a tap on the wire: where the bridge measures.
class _MeterTap extends StatelessWidget {
  const _MeterTap({
    required this.reading,
    required this.on,
    required this.onMenu,
  });

  final double? reading;
  final bool on;
  final void Function(Offset at) onMenu;

  @override
  Widget build(BuildContext context) {
    final value = reading == null || reading! <= -70
        ? 'S ${Tokens.noValue} LUFS'
        : 'S ${signed(reading!, 1, plus: false)} LUFS';
    return Semantics(
      container: true,
      label: 'Meter tap: $value. Drag to measure elsewhere.',
      excludeSemantics: true,
      child: GestureDetector(
        onSecondaryTapUp: (d) => onMenu(d.globalPosition),
        child: MouseRegion(
          cursor: SystemMouseCursors.grab,
          child: SizedBox(
            height: 30,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                _Node(
                  size: 16,
                  child: ColoredBox(
                    color: Tokens.surface,
                    child: GlyphIcon(
                      Glyphs.diamond,
                      size: 16,
                      strokeWidth: 2.4,
                      color: on ? Tokens.accent : Tokens.fgFaint,
                    ),
                  ),
                ),
                Positioned.fill(
                  child: DecoratedBox(
                    decoration: ShapeDecoration(
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                        side: BorderSide(
                          color: Tokens.line2,
                          strokeAlign: BorderSide.strokeAlignInside,
                        ),
                      ),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.only(left: 10, right: 4),
                      child: Row(
                        spacing: 8,
                        children: [
                          Text(
                            'Meter tap',
                            style: Tokens.body.copyWith(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const Spacer(),
                          Text(value, style: fxCap(mono: true)),
                          GlyphIcon(
                            Glyphs.dragDots,
                            size: 16,
                            color: Tokens.fgFaint,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _AddField extends StatelessWidget {
  const _AddField({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final shape = Tokens.shape(Tokens.rSm);
    return Semantics(
      button: true,
      label: 'Add stage',
      hint: 'Slash',
      excludeSemantics: true,
      onTap: onTap,
      child: FocusRing(
        shape: shape,
        child: Material(
          color: Tokens.inset,
          shape: shape,
          child: InkWell(
            onTap: onTap,
            customBorder: shape,
            child: Container(
              height: 40,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                spacing: 10,
                children: [
                  GlyphIcon(Glyphs.fxSearch, size: 18, color: Tokens.fgFaint),
                  Expanded(
                    child: Text(
                      'Add stage…',
                      style: Tokens.body.copyWith(color: Tokens.fgFaint),
                    ),
                  ),
                  const FxKey('/'),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
