import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../../../generated/filter_catalog.dart';
import '../../../ui/glyphs.dart';
import '../../../ui/layout/layout.dart';
import '../../../ui/tokens.dart';
import '../rack_catalog.dart';
import '../rack_chain.dart';
import '../widgets/stage_actions.dart';
import 'board_signal.dart';
import 'chain_response_card.dart';
import 'chain_wire.dart';
import 'fx_parts.dart';
import 'meter_tap.dart';
import 'rack_rows.dart';
import 'stage_browser_model.dart';
import 'stage_levels.dart';
import 'stage_text.dart';
import 'stage_tile.dart';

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
  final void Function(int id, Rect at) onMenu;

  /// The keyboard's way on the focused stage: Alt with the up and down
  /// arrows moves it, Delete removes it.
  final void Function(int id, StageAction action) onKey;

  /// Opens the stage browser to add a stage at an index.
  final ValueChanged<int> onInsert;
  final VoidCallback onAdd;
  final void Function(int from, int to) onMove;
  final void Function(Rect at) onRackMenu;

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
    return _chain();
  }

  Widget get _input => WirePort(
    label: 'Input',
    chip: widget.ports.input ?? 'No track',
    trailing: widget.ports.inputDetail,
  );

  Widget get _output =>
      WirePort(label: 'Output', chip: widget.ports.output ?? '→ volume');

  /// The stages' rows in order, meters as taps and the others numbered,
  /// each with its keys.
  List<Widget> _stages({bool drag = false}) {
    final shown = widget.stages.where((s) => !isMeterStage(s.effect)).length;
    var n = 0;
    return [
      for (final (i, s) in widget.stages.indexed)
        _keyed(
          s.id,
          i,
          _dragged(drag, s.id, i, switch (s.effect) {
            final e when isMeterStage(e) => MeterTap(
              reading: widget.meterReading,
              short: widget.phone,
              on: e.enabled,
              onMenu: (at) => widget.onMenu(s.id, at),
            ),
            final e => StageTile(
              index: ++n,
              of: shown,
              effect: e,
              selected: widget.browse == null && widget.selected == s.id,
              levels: widget.levels[s.id],
              phone: widget.phone,
              onTap: () => widget.onSelect(s.id),
              onPower: () => widget.onPower(s.id),
              onMenu: (at) => widget.onMenu(s.id, at),
            ),
          }),
        ),
    ];
  }

  Widget _dragged(bool on, int id, int index, Widget row) =>
      on ? _draggable(id, index, row) : row;

  /// The placeholder of a stage just removed, where it was: before the
  /// stage at [index], or past the last one.
  Widget? _goneAt(int index) {
    final gone = widget.gone;
    if (gone == null) return null;
    final here = index < widget.stages.length
        ? gone.index == index
        : gone.index >= index;
    return here ? GoneStage(text: gone.text, onUndo: gone.onUndo) : null;
  }

  Widget _chain() {
    final stages = widget.stages;
    final rate = widget.ports.rate;
    final rows = <Widget>[
      _input,
      for (final (i, row) in _stages(drag: true).indexed) ...[
        _gap(i),
        if (_goneAt(i) case final gone?) ...[gone, const SizedBox(height: 6)],
        row,
      ],
      if (_goneAt(stages.length) case final gone?) ...[
        const SizedBox(height: 6),
        gone,
      ],
      _gap(stages.length),
      _output,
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
                          onTap: () => widget.onRackMenu(menuAnchor(context)),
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
                child: ChainWire(children: rows),
              ),
            ),
            Padding(
              padding: right,
              child: ChainResponseCard(
                chain: [for (final s in stages) s.effect],
                rate: rate,
                narrow: widget.width < 320,
                // The chain comes first in a low window.
                low: box.maxHeight < 620,
              ),
            ),
            const SizedBox(height: 10),
            Padding(
              padding: right,
              child: AddStageField(onTap: widget.onAdd),
            ),
          ],
        ),
      ),
    );
  }

  Widget _browsing(RackBrowse b) {
    final rows = <Widget>[
      _input,
      for (final row in _stages().take(b.index)) ...[
        const SizedBox(height: 6),
        row,
      ],
    ];
    final rest = widget.stages.skip(b.index).toList();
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
              return ChainWire(
                foot: focus == null ? 17 : 26,
                children: [
                  ...rows,
                  if (focus != null) ...[
                    const SizedBox(height: 6),
                    GhostStage(d: focus, place: b.place, after: b.after),
                  ],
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
            MoreBelow(
              count: rest.length,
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
    final b = widget.browse;
    final at = b?.index ?? stages.length;
    final slot = b == null
        ? AddStageField(onTap: widget.onAdd, phone: true)
        : InlineBrowser(child: b.browser);
    final rows = <Widget>[
      _input,
      for (final (i, row) in _stages().indexed) ...[
        if (i == at) ...[const SizedBox(height: 6), slot],
        const SizedBox(height: 6),
        if (_goneAt(i) case final gone?) ...[gone, const SizedBox(height: 6)],
        row,
      ],
      if (_goneAt(stages.length) case final gone?) ...[
        const SizedBox(height: 6),
        gone,
      ],
      if (at >= stages.length) ...[const SizedBox(height: 6), slot],
      const SizedBox(height: 6),
      _output,
    ];
    return SingleChildScrollView(
      // The Output row's air under its chip (34 around 22, less the
      // node's ring) counts toward the page's end.
      padding: EdgeInsets.fromLTRB(12, 4, 12, PageEnd.of(context) - 7),
      child: ChainWire(children: rows),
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
              child: InsertSlot(onTap: () => widget.onInsert(index)),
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
