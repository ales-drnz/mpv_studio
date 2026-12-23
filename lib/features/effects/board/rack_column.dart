import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../ui/glyphs.dart';
import '../../../ui/layout/layout.dart';
import '../../../ui/tokens.dart';
import '../../../ui/widgets/focus_ring.dart';
import '../../../ui/widgets/meta_line.dart';
import '../../../generated/filter_catalog.dart';
import '../widgets/stage_actions.dart';
import '../rack_catalog.dart';
import '../rack_chain.dart';
import 'board_graph.dart';
import 'fx_parts.dart';
import 'stage_browser.dart';
import 'stage_levels.dart';
import 'stage_text.dart';

/// What comes into the chain and where it goes: "FLAC 96k/24" with
/// "2 ch" and "float" set apart, and "→ volume → PipeWire 48k".
/// The browser docked in the rack: the slot it adds at, the stage before
/// it, the place shown on the ghost (from 1), the browser itself.
typedef RackBrowse = ({
  int index,
  String? after,
  int place,
  StageBrowserModel model,
  Widget browser,
  VoidCallback onClose,
});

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
    required this.onKey,
    required this.onInsert,
    required this.onAdd,
    required this.onMove,
    required this.onRackMenu,
    this.meterReading,
    this.gone,
    this.browse,
    this.onDropNew,
    this.phone = false,
    this.width = 320,
  });

  /// The card's width, but a phone's.
  final double width;

  /// The phone's rack, as the design board draws it: the chain the page's
  /// width and scrolling, the tiles' power and menu at the finger's size,
  /// the browser in place at its slot, the add field at the chain's end.
  final bool phone;

  /// The stage browser, docked at a slot: the chain shows down to it,
  /// with the stage focused as a ghost there, and the rest in a line.
  final RackBrowse? browse;

  /// A stage of the browser dropped on the chain, at an index.
  final void Function(FilterDescriptor d, int index)? onDropNew;

  /// A stage just removed: a placeholder at its place, with its undo.
  final ({int index, String text, VoidCallback onUndo})? gone;

  final List<RackStage> stages;
  final int? selected;
  final Map<int, StageLevels> levels;
  final RackPorts ports;

  /// The short-term loudness at the meter tap, in LUFS: its tile alone
  /// rebuilds as it changes.
  final ValueListenable<double?>? meterReading;
  final ValueChanged<int> onSelect;
  final ValueChanged<int> onPower;
  final void Function(int id, Offset at) onMenu;

  /// The keyboard's way on the focused stage: Alt with the up and down
  /// arrows moves it, Delete removes it.
  final void Function(int id, StageAction action) onKey;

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
    if (widget.phone) return _phone(context);
    if (widget.browse case final b?) return _browsing(b);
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
    final gone = widget.gone;
    for (final (i, s) in stages.indexed) {
      items.add(_gap(i));
      if (gone != null && gone.index == i) {
        items
          ..add(_Gone(text: gone.text, onUndo: gone.onUndo))
          ..add(const SizedBox(height: 6));
      }
      if (isMeterStage(s.effect)) {
        items.add(
          _keyed(
            s.id,
            i,
            _draggable(
              s.id,
              i,
              _MeterTap(
                reading: widget.meterReading,
                on: s.effect.enabled,
                onMenu: (at) => widget.onMenu(s.id, at),
              ),
            ),
          ),
        );
      } else {
        n++;
        items.add(
          _keyed(
            s.id,
            i,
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
          ),
        );
      }
    }
    if (gone != null && gone.index >= stages.length) {
      items
        ..add(const SizedBox(height: 6))
        ..add(_Gone(text: gone.text, onUndo: gone.onUndo));
    }
    items
      ..add(_gap(stages.length))
      ..add(_Port(label: 'Output', chip: widget.ports.output ?? '→ volume'));
    final rate = widget.ports.rate;
    final fs = rate != null && rate > 0 ? rate.toDouble() : kCurveRate;
    final chain = [for (final s in stages) s.effect];
    final response = chainResponse(chain, fs: fs);
    final (peakHz, peakDb) = chainPeak(response);
    final unplotted = [
      for (final e in chainUnplotted(chain, fs: fs)) stageTitle(e),
    ];
    // The card's right 12 goes inside: the chain's scroll bar runs in it,
    // the rest keeps off it.
    const right = EdgeInsets.only(right: 12);
    return LayoutBuilder(
      builder: (context, box) => Container(
        // Narrower beside a narrow inspector.
        width: widget.width,
        padding: const EdgeInsets.fromLTRB(12, 12, 0, 12),
        decoration: ShapeDecoration(
          color: Tokens.surface,
          shape: Tokens.shape(Tokens.rMd),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: right,
              child: SizedBox(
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
                      // The rate the chain works at.
                      if (rate != null && rate > 0) ...[
                        Text(hz(rate.toDouble()), style: fxCap(mono: true)),
                        const SizedBox(width: 6),
                      ],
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
            ),
            const SizedBox(height: 6),
            Expanded(
              child: SingleChildScrollView(
                padding: right,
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
            Padding(
              padding: right,
              child: Container(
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
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                peakDb.abs() < 0.05
                                    ? 'flat'
                                    : '${widget.width < 320 ? '' : 'net '}${signed(peakDb, 1)} dB @ ${hz(peakHz)}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.end,
                                style: fxCap(mono: true),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    SizedBox(
                      // Half as tall in a low window: the chain comes first.
                      height: box.maxHeight < 620 ? 56 : 104,
                      child: BoardEqGraph(response: response, compact: true),
                    ),
                    if (unplotted.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
                        child: Text(
                          'without ${unplotted.join(', ')}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: fxCap(),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
            Padding(
              padding: right,
              child: _AddField(onTap: widget.onAdd),
            ),
          ],
        ),
      ),
    );
  }

  Widget _browsing(RackBrowse b) {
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
    for (final (i, s) in stages.take(b.index).indexed) {
      items.add(const SizedBox(height: 6));
      if (isMeterStage(s.effect)) {
        items.add(
          _keyed(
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
          _keyed(
            s.id,
            i,
            _StageTile(
              index: n,
              of: shown,
              effect: s.effect,
              selected: false,
              levels: widget.levels[s.id],
              onTap: () => widget.onSelect(s.id),
              onPower: () => widget.onPower(s.id),
              onMenu: (at) => widget.onMenu(s.id, at),
            ),
          ),
        );
      }
    }
    final rest = stages.skip(b.index).toList();
    return Container(
      width: 368,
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
                  Semantics(
                    button: true,
                    label: 'Close the browser',
                    excludeSemantics: true,
                    onTap: b.onClose,
                    child: InkWell(
                      onTap: b.onClose,
                      borderRadius: BorderRadius.circular(6),
                      child: Row(
                        spacing: 6,
                        children: [
                          const FxKey('Esc'),
                          Text('close browser', style: fxCap()),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 6),
          ListenableBuilder(
            listenable: b.model,
            builder: (context, _) {
              final focus = b.model.focused;
              return Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned(
                    left: 9,
                    width: 2,
                    top: 17,
                    bottom: focus == null ? 17 : 26,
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
                      children: [
                        ...items,
                        if (focus != null) ...[
                          const SizedBox(height: 6),
                          _Ghost(d: focus, place: b.place, after: b.after),
                        ],
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 8),
          Expanded(
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned(
                  left: 20,
                  top: -8,
                  width: 2,
                  height: 8,
                  child: ColoredBox(color: Tokens.accentDim),
                ),
                Positioned.fill(child: b.browser),
              ],
            ),
          ),
          if (rest.isNotEmpty) ...[
            const SizedBox(height: 8),
            _MoreBelow(
              count:
                  rest.where((s) => !isMeterStage(s.effect)).length +
                  rest.where((s) => isMeterStage(s.effect)).length,
              names: [
                for (final s in rest)
                  isMeterStage(s.effect) ? '◇' : stageTitle(s.effect),
              ],
              onTap: b.onClose,
            ),
          ],
        ],
      ),
    );
  }

  Widget _phone(BuildContext context) {
    final stages = widget.stages;
    final shown = stages.where((s) => !isMeterStage(s.effect)).length;
    final b = widget.browse;
    final at = b?.index ?? stages.length;
    final gone = widget.gone;
    final items = <Widget>[
      _Port(
        label: 'Input',
        chip: widget.ports.input ?? 'No track',
        trailing: widget.ports.inputDetail,
      ),
    ];
    void slot() {
      items.add(const SizedBox(height: 6));
      items.add(
        b == null
            ? _AddField(onTap: widget.onAdd, phone: true)
            : _InlineBrowser(child: b.browser),
      );
    }

    var n = 0;
    for (final (i, s) in stages.indexed) {
      if (i == at) slot();
      items.add(const SizedBox(height: 6));
      if (gone != null && gone.index == i) {
        items
          ..add(_Gone(text: gone.text, onUndo: gone.onUndo))
          ..add(const SizedBox(height: 6));
      }
      if (isMeterStage(s.effect)) {
        items.add(
          _keyed(
            s.id,
            i,
            _MeterTap(
              reading: widget.meterReading,
              short: widget.phone,
              on: s.effect.enabled,
              onMenu: (at) => widget.onMenu(s.id, at),
            ),
          ),
        );
      } else {
        n++;
        items.add(
          _keyed(
            s.id,
            i,
            _StageTile(
              index: n,
              of: shown,
              effect: s.effect,
              selected: false,
              levels: widget.levels[s.id],
              phone: true,
              onTap: () => widget.onSelect(s.id),
              onPower: () => widget.onPower(s.id),
              onMenu: (at) => widget.onMenu(s.id, at),
            ),
          ),
        );
      }
    }
    if (gone != null && gone.index >= stages.length) {
      items
        ..add(const SizedBox(height: 6))
        ..add(_Gone(text: gone.text, onUndo: gone.onUndo));
    }
    if (at >= stages.length) slot();
    items
      ..add(const SizedBox(height: 6))
      ..add(_Port(label: 'Output', chip: widget.ports.output ?? '→ volume'));
    return SingleChildScrollView(
      // The Output row's air under its chip (34 around 22, less the
      // node's ring) counts toward the page's end.
      padding: EdgeInsets.fromLTRB(12, 4, 12, PageEnd.of(context) - 7),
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
    );
  }

  /// The stage [id] at [index], with its keys. Its key keeps the focus on
  /// it as it moves.
  Widget _keyed(int id, int index, Widget child) => Focus(
    key: ValueKey('stage-$id'),
    canRequestFocus: false,
    skipTraversal: true,
    onKeyEvent: (_, event) {
      if (event is KeyUpEvent) return KeyEventResult.ignored;
      final keys = HardwareKeyboard.instance;
      final alt = keys.isAltPressed;
      final other =
          keys.isControlPressed || keys.isMetaPressed || keys.isShiftPressed;
      if (other) return KeyEventResult.ignored;
      final action = switch (event.logicalKey) {
        LogicalKeyboardKey.arrowUp when alt && index > 0 => StageAction.moveUp,
        LogicalKeyboardKey.arrowDown
            when alt && index < widget.stages.length - 1 =>
          StageAction.moveDown,
        LogicalKeyboardKey.delete when !alt => StageAction.remove,
        _ => null,
      };
      if (action == null) return KeyEventResult.ignored;
      widget.onKey(id, action);
      return KeyEventResult.handled;
    },
    child: child,
  );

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

  Widget _draggable(int id, int index, Widget child) => DragTarget<Object>(
    onWillAcceptWithDetails: (d) =>
        d.data is FilterDescriptor && widget.onDropNew != null ||
        d.data is int && d.data != id,
    onAcceptWithDetails: (d) {
      switch (d.data) {
        case final FilterDescriptor f:
          widget.onDropNew?.call(f, index);
        case final int moved:
          final from = widget.stages.indexWhere((s) => s.id == moved);
          if (from >= 0) widget.onMove(from, index);
      }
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
          color: candidates.isEmpty
              ? Colors.transparent
              : Tokens.fg.withValues(alpha: 0.3),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(Tokens.rSm),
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
    label:
        '$label: $chip${trailing == null ? '' : ', ${metaSpoken(trailing!)}'}',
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
                      child: MetaLine.text(
                        trailing!,
                        overflow: TextOverflow.clip,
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
    this.phone = false,
  });

  /// Power and the menu at the finger's size, the menu always there.
  final bool phone;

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
    final title = stageTitle(e);
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(Tokens.rSm),
    );
    final color = widget.selected ? Tokens.selected : Tokens.inset;
    final faint = on
        ? null
        : widget.selected
        ? Tokens.fgDim
        : Tokens.fgFaint;
    final quiet = widget.selected ? Tokens.fg : Tokens.fgDim;
    final levels = widget.levels;
    final more = widget.phone || widget.selected || _hover || _focus;
    final row = Row(
      children: [
        SizedBox(
          width: 16,
          child: Text(
            widget.index.toString().padLeft(2, '0'),
            style: Tokens.numeric.copyWith(
              fontSize: 11,
              color: widget.selected ? quiet : Tokens.fgFaint,
            ),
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
                  ? MetaLine.text(
                      stageLine(e),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Tokens.numeric.copyWith(
                        fontSize: 11,
                        height: 1.35,
                        color: faint ?? quiet,
                      ),
                    )
                  : ListenableBuilder(
                      listenable: levels,
                      builder: (context, _) => MetaLine.text(
                        stageLine(e, levels: levels),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Tokens.numeric.copyWith(
                          fontSize: 11,
                          height: 1.35,
                          color: faint ?? quiet,
                        ),
                      ),
                    ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        _MicroMeter(
          levels: on ? levels : null,
          reduction: stageTransfer(e)?.reduces ?? false,
        ),
        const SizedBox(width: 8),
        FxIconButton(
          glyph: Glyphs.power,
          tooltip: on ? 'Switch $title off' : 'Switch $title on',
          selected: on,
          size: widget.phone ? 40 : 28,
          iconSize: widget.phone ? 20 : 18,
          color: on ? Tokens.accent : Tokens.fgFaint,
          onTap: widget.onPower,
        ),
        if (more) ...[
          SizedBox(width: widget.phone ? 0 : 4),
          Builder(
            builder: (context) => FxIconButton(
              glyph: Glyphs.moreV,
              tooltip: 'More for $title',
              size: widget.phone ? 32 : 28,
              iconSize: 18,
              color: quiet,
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
                      '${metaSpoken(stageLine(e, levels: levels))}',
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
        final f = grShare(l.reduction ?? 0);
        v = [f, f];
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
            : RepaintBoundary(
                child: ListenableBuilder(
                  listenable: l,
                  builder: (context, _) => bars(),
                ),
              ),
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
  bool shouldRebuildSemantics(_Dashes oldDelegate) => false;

  @override
  bool shouldRepaint(_Dashes old) => old.color != color;
}

/// The loudness meter as a tap on the wire: where the bridge measures.
class _MeterTap extends StatelessWidget {
  const _MeterTap({
    required this.reading,
    required this.on,
    required this.onMenu,
    this.short = false,
  });

  final ValueListenable<double?>? reading;

  /// The figure alone, as the phone board writes it.
  final bool short;
  final bool on;
  final void Function(Offset at) onMenu;

  @override
  Widget build(BuildContext context) {
    final r = reading;
    if (r == null) return _tile(null);
    return ValueListenableBuilder<double?>(
      valueListenable: r,
      builder: (context, v, _) => _tile(v),
    );
  }

  Widget _tile(double? reading) {
    final figure = reading == null || reading <= -70
        ? Tokens.noValue
        : signed(reading, 1, plus: false);
    final value = short ? figure : 'S $figure LUFS';
    return Semantics(
      container: true,
      label: 'Meter tap: $figure LUFS. Drag to measure elsewhere.',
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
                      color: Tokens.inset,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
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
  const _AddField({required this.onTap, this.phone = false});

  final VoidCallback onTap;

  /// The phone's: 48 high, no key to show.
  final bool phone;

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
              height: phone ? 48 : 40,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                spacing: 10,
                children: [
                  GlyphIcon(
                    phone ? Glyphs.fxPlus : Glyphs.fxSearch,
                    size: 18,
                    color: Tokens.fgFaint,
                  ),
                  Expanded(
                    child: Text(
                      'Add stage…',
                      style: Tokens.body.copyWith(color: Tokens.fgFaint),
                    ),
                  ),
                  if (!phone) const FxKey('/'),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Where a stage was just removed: a hatched row with its undo, for a
/// few seconds.
class _Gone extends StatelessWidget {
  const _Gone({required this.text, required this.onUndo});

  final String text;
  final VoidCallback onUndo;

  @override
  Widget build(BuildContext context) => Container(
    height: 26,
    clipBehavior: Clip.antiAlias,
    decoration: ShapeDecoration(
      color: Tokens.inset,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
    ),
    child: CustomPaint(
      painter: _Hatch(Tokens.line),
      child: Padding(
        padding: const EdgeInsets.only(left: 10, right: 4),
        child: Row(
          children: [
            Expanded(
              child: Text(
                text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: fxCap(),
              ),
            ),
            Semantics(
              button: true,
              label: 'Undo: put it back',
              excludeSemantics: true,
              onTap: onUndo,
              child: InkWell(
                onTap: onUndo,
                borderRadius: BorderRadius.circular(6),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  child: Text(
                    'Undo',
                    style: Tokens.label.copyWith(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0,
                      color: Tokens.fg,
                      decoration: TextDecoration.underline,
                      decorationColor: Tokens.fg,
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

/// Thin lines at 135°, 7 apart: the board's hatching.
class _Hatch extends CustomPainter {
  _Hatch(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    final p = Paint()
      ..color = color
      ..strokeWidth = 1;
    for (var x = -size.height; x < size.width + 10; x += 7 * 1.414) {
      canvas.drawLine(Offset(x, size.height), Offset(x + size.height, 0), p);
    }
    canvas.restore();
  }

  @override
  bool shouldRebuildSemantics(_Hatch oldDelegate) => false;

  @override
  bool shouldRepaint(_Hatch old) => old.color != color;
}

/// The stage focused in the browser, where it would go: a ghost tile
/// with a hollow node on the wire.
class _Ghost extends StatelessWidget {
  const _Ghost({required this.d, required this.place, this.after});

  final FilterDescriptor d;
  final int place;
  final String? after;

  @override
  Widget build(BuildContext context) {
    final at = place.toString().padLeft(2, '0');
    final e = d.create();
    return Semantics(
      container: true,
      label:
          'Preview: ${stageTitle(e)} at $at${after == null ? '' : ', after $after'}',
      excludeSemantics: true,
      child: SizedBox(
        height: 52,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            _Node(
              size: 12,
              child: _Dot(
                fill: Tokens.surface,
                ring: Tokens.accent,
                ringWidth: 2.5,
              ),
            ),
            Positioned.fill(
              child: DecoratedBox(
                decoration: ShapeDecoration(
                  color: Tokens.accentWash,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(Tokens.rSm),
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.only(left: 10, right: 8),
                  child: Row(
                    spacing: 8,
                    children: [
                      SizedBox(
                        width: 16,
                        child: Text(at, style: fxCap(mono: true)),
                      ),
                      GlyphIcon(stageGlyph(e), size: 20, color: Tokens.fg),
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              stageTitle(e),
                              style: Tokens.body.copyWith(
                                fontSize: 13.5,
                                height: 1.35,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            MetaLine(
                              ['at $at', if (after != null) 'after $after'],
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Tokens.numeric.copyWith(
                                fontSize: 11,
                                height: 1.35,
                                color: Tokens.fgDim,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const PreviewTag(),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The chain after the slot, folded into a line while the browser shows.
class _MoreBelow extends StatelessWidget {
  const _MoreBelow({
    required this.count,
    required this.names,
    required this.onTap,
  });

  final int count;
  final List<String> names;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(10),
    );
    return Semantics(
      button: true,
      label: '$count more below: ${names.join(', ')}. Close the browser.',
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        color: Tokens.inset,
        shape: shape,
        child: InkWell(
          onTap: onTap,
          customBorder: shape,
          child: Container(
            height: 30,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Row(
              spacing: 8,
              children: [
                GlyphIcon(Glyphs.fxDown, size: 16, color: Tokens.fgDim),
                Text(
                  '$count more below',
                  style: Tokens.body.copyWith(
                    fontSize: 12,
                    color: Tokens.fgDim,
                  ),
                ),
                Expanded(
                  child: MetaLine(
                    names,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.right,
                    style: fxCap(mono: true),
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

/// The browser in place in the phone's chain, at its slot: a card with a
/// hollow node on the wire.
class _InlineBrowser extends StatelessWidget {
  const _InlineBrowser({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Stack(
    clipBehavior: Clip.none,
    children: [
      Container(
        padding: const EdgeInsets.all(8),
        decoration: ShapeDecoration(
          // The board's list on the page tone.
          color: Tokens.bg,
          shape: Tokens.shape(Tokens.rMd),
        ),
        child: child,
      ),
      Positioned(
        left: -24,
        top: 24,
        width: 12,
        height: 12,
        child: _Dot(fill: Tokens.surface, ring: Tokens.accent, ringWidth: 2.5),
      ),
    ],
  );
}
