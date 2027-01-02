import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart' show kDoubleTapTimeout;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../ui/layout/layout.dart';
import '../../../ui/studio_icon.dart';
import '../../../ui/tokens.dart';
import '../../../ui/widgets/reorder_proxy.dart';
import '../../../util/media_labels.dart';
import '../queue_controller.dart';
import '../queue_details.dart';
import '../queue_edits.dart' show QueueBulk;
import '../queue_filter.dart';
import '../queue_groups.dart';
import '../queue_keys.dart';
import '../queue_picks.dart';
import 'queue_menus.dart';
import 'queue_pick_bar.dart';
import 'queue_table.dart';
import 'queue_tile.dart';

export 'queue_menus.dart' show QueueAction, queueMenuItems;

/// The queue as a reorderable list.
///
/// With a pointer: a click selects, a double click plays, right click
/// opens the menu, the arrow keys move the selection, Alt with an arrow
/// moves the selected entry, Enter plays it and Delete removes it (with
/// undo). Keys typed on a focused row button go to that button. With a
/// filter on, the keys and the picks keep to the rows it shows. On touch:
/// a tap plays, a long press opens the menu, a swipe removes (with undo)
/// and the handle reorders after a long press; Select in the menu starts
/// picking, where a tap picks and Back lets the picked ones go.
class QueueList extends StatefulWidget {
  const QueueList({
    super.key,
    required this.playlist,
    required this.details,
    required this.outcomes,
    required this.controller,
    required this.selected,
    required this.onSelect,
    required this.onAction,
    required this.onRemove,
    this.table = false,
    this.side = 0,
    this.filter = '',
    this.groups = const [],
    this.groupHeader,
    this.onPicked,
    this.onBulk,
  });

  /// The design board's dense table (a desktop): rows of 44 in columns,
  /// a header for each run of [groups], the selection's toolbar with
  /// Play next, Move, Save as playlist and Remove.
  final bool table;

  /// The table's margin at its sides, inside its scroll view: the rows
  /// and the head stand [side] in, and the scroll bar runs in the right
  /// one.
  final double side;

  /// Shows only the entries whose title, artist or album holds it,
  /// ignoring case; reordering waits while it is set.
  final String filter;

  /// The runs of entries from one source, in the table.
  final List<QueueGroup> groups;

  /// Builds a group's header in the table.
  final Widget Function(QueueGroup group)? groupHeader;

  /// The picked entries changed (Ctrl and Shift clicks, Ctrl+A), with the
  /// single selection when nothing is picked.
  final ValueChanged<List<int>>? onPicked;

  /// Runs the selection toolbar's [QueueBulk] on the picked entries.
  final Future<void> Function(QueueBulk action, List<int> picked)? onBulk;

  final Playlist playlist;
  final Map<Media, LoadedDetails> details;
  final Map<Media, EntryOutcome> outcomes;
  final QueueController controller;

  /// The selected entry, null for none.
  final int? selected;
  final ValueChanged<int?> onSelect;

  /// Runs a menu [QueueAction] on an entry.
  final void Function(QueueAction action, int index) onAction;

  /// Removes an entry, with undo; completes with whether it went.
  final Future<bool> Function(int index) onRemove;

  @override
  State<QueueList> createState() => _QueueListState();
}

class _QueueListState extends State<QueueList>
    with SingleTickerProviderStateMixin {
  final _focus = FocusNode(debugLabel: 'queue list');
  final _scroll = ScrollController();

  /// The height of each row as last drawn, and the rows' places, for
  /// [_reveal].
  double Function(int row) _extent = (_) => 0;
  List<int> _rows = const [];
  final _picks = QueuePicks();
  late var _filter = QueueFilter(widget.filter);

  /// A row swiped away whose removal is still in flight, hidden until the
  /// next playlist arrives.
  int? _dismissed;
  Playlist? _dismissedFrom;

  /// A row swiped away that closes up, in step with its [Dismissible].
  int? _closing;
  late final _close = AnimationController(
    vsync: this,
    duration: Tokens.motionLong,
  )..addListener(() => setState(() {}));

  void _closeUp(int index) {
    if (_closing == index) return;
    _closing = index;
    _close.forward(from: 0);
  }

  /// How much of row [index] is still open.
  double _open(int index) => index == _closing
      ? 1 - const Interval(0.4, 1, curve: Curves.ease).transform(_close.value)
      : 1;

  @override
  void didUpdateWidget(QueueList old) {
    super.didUpdateWidget(old);
    if (!identical(old.playlist, widget.playlist)) {
      _dismissed = null;
      _dismissedFrom = null;
      _closing = null;
      // Indices move when the entries do (a move, a removal): a picked set
      // from before would point at others. A new current entry keeps it.
      if (!listEquals(old.playlist.items, widget.playlist.items)) {
        _picks.clear();
      }
    }
    if (old.filter != widget.filter) {
      _filter = QueueFilter(widget.filter);
      // A narrower filter lets go of the rows it hides.
      if (_picks.isNotEmpty) _picks.keepOnly(_shown);
    }
  }

  /// The last pointer click, to tell a double click: a click selects at
  /// once, a second one on the same row soon after plays it.
  Timer? _clickTimer;
  int? _clickIndex;

  void _click(int index) {
    final keys = HardwareKeyboard.instance;
    final anchor = widget.selected;
    if (keys.isControlPressed || keys.isMetaPressed) {
      setState(() => _picks.toggleBeside(anchor, index));
      _focus.requestFocus();
      return;
    }
    if (keys.isShiftPressed && anchor != null) {
      setState(() => _picks.pickRun(_shown, anchor: anchor, index: index));
      _focus.requestFocus();
      return;
    }
    if (_picks.isNotEmpty) _clearPicks();
    if ((_clickTimer?.isActive ?? false) && _clickIndex == index) {
      _clickTimer!.cancel();
      widget.onAction(QueueAction.play, index);
      return;
    }
    _clickTimer?.cancel();
    _clickIndex = index;
    _clickTimer = Timer(kDoubleTapTimeout, () {});
    _focus.requestFocus();
    widget.onSelect(index);
  }

  @override
  void dispose() {
    _clickTimer?.cancel();
    _close.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  List<Media> get _items => widget.playlist.items;

  /// The indices of the rows the filter keeps. The keys and the Shift
  /// range pick and move among these only.
  List<int> get _shown => _filter.rowsOf(_items, widget.details);

  Future<void> _openMenu(int index, Rect? position) async {
    final picked = await showStudioMenu<QueueAction>(
      context,
      items: queueMenuItems(
        index: index,
        count: _items.length,
        current: widget.playlist.index,
        selects: context.layout.isTouch,
      ),
      position: position,
      title: QueueRowInfo.of(
        _items[index],
        widget.details[_items[index]],
      ).title,
    );
    if (picked == QueueAction.select) {
      if (mounted) setState(() => _picks.addAll([index]));
    } else if (picked != null) {
      widget.onAction(picked, index);
    }
  }

  void _select(int index) {
    widget.onSelect(index);
    WidgetsBinding.instance.addPostFrameCallback((_) => _reveal(index));
  }

  /// Scrolls the entry at [index] into view, whether its row is built or
  /// far off.
  void _reveal(int index) {
    final row = _rows.indexOf(index);
    if (row < 0 || !_scroll.hasClients) return;
    var top = 0.0;
    for (var i = 0; i < row; i++) {
      top += _extent(i);
    }
    final position = _scroll.position;
    final last = top + _extent(row) - position.viewportDimension;
    final to = top < position.pixels ? top : math.max(last, position.pixels);
    if (to != position.pixels) {
      position.jumpTo(
        to.clamp(position.minScrollExtent, position.maxScrollExtent),
      );
    }
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final keys = HardwareKeyboard.instance;
    final onButton = !node.hasPrimaryFocus;
    final action = queueKeyAction(
      event.logicalKey,
      held: (
        control: keys.isControlPressed || keys.isMetaPressed,
        alt: keys.isAltPressed,
        shift: keys.isShiftPressed,
      ),
      repeated: event is KeyRepeatEvent,
      onButton: onButton,
      rows: _shown,
      count: _items.length,
      selected: widget.selected,
      anyPicked: _picks.isNotEmpty,
      filtering: _filter.isOn,
    );
    switch (action) {
      case null:
        return KeyEventResult.ignored;
      case NoQueueKey():
        break;
      case PickAllRows():
        setState(() => _picks.pickOnly(_shown));
      case ClearPicks():
        _clearPicks();
      case RemovePicks():
        _removePicked();
      case MoveEntry(:final from, :final to):
        // The selection follows its entry; the view follows the selection.
        widget.controller.move(from, to).then((_) {
          if (mounted) {
            WidgetsBinding.instance.addPostFrameCallback((_) => _reveal(to));
          }
        });
      case SelectEntry(:final index):
        // The focus comes along off a row button, so the ring and the
        // highlight never part.
        if (onButton) _focus.requestFocus();
        _select(index);
      case PlayEntry(:final index):
        widget.onAction(QueueAction.play, index);
      case RemoveEntry(:final index):
        widget.onRemove(index);
      case OpenEntryMenu(:final index):
        _openMenu(index, null);
    }
    return KeyEventResult.handled;
  }

  void _clearPicks() => setState(_picks.clear);

  /// Removes every picked entry, last first so the indices hold; the page
  /// gathers them under one undo.
  Future<void> _removePicked() async {
    final picked = _picks.inOrder.reversed;
    _clearPicks();
    for (final i in picked) {
      await widget.onRemove(i);
    }
  }

  /// Removes a swiped row; the page offers to put it back.
  Future<void> _dismiss(int index) async {
    setState(() {
      _dismissed = index;
      _dismissedFrom = widget.playlist;
    });
    final removed = await widget.onRemove(index);
    if (mounted && !removed) {
      setState(() => _dismissed = _closing = null);
    }
  }

  /// The picked set last told to [QueueList.onPicked].
  List<int>? _told;

  void _tellPicked() {
    final now = _picks.isNotEmpty ? _picks.inOrder : [?widget.selected];
    if (_told != null && listEquals(_told, now)) return;
    _told = now;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onPicked?.call(now);
    });
  }

  void _toggle(int i) => setState(() => _picks.toggle(i));

  /// The entry's format, or why it failed; its source is on the row
  /// already.
  String? _format(Media item) {
    final outcome = widget.outcomes[item];
    if (outcome?.end == EntryEnd.failed) return null;
    final format = entryFormat(item, widget.details[item]);
    final origin = originOf(item);
    return format == origin.label || format == 'Stream' ? null : format;
  }

  Future<void> _bulk(QueueBulk action) async {
    if (action == QueueBulk.remove) return _removePicked();
    final picked = _picks.inOrder;
    if (action != QueueBulk.savePlaylist) _clearPicks();
    await widget.onBulk?.call(action, picked);
  }

  Widget _pickBar() => QueuePickBar(
    count: _picks.length,
    onClear: _clearPicks,
    onSelectAll: () => setState(() => _picks.addAll(_shown)),
    onBulk: _bulk,
  );

  /// The [rows] of the queue, dragged into another order by the handle
  /// each one brings, but while a filter hides some. [extent] is a row's
  /// height: a long queue is placed by it, not by building every row down
  /// to the one shown.
  Widget _reorderable({
    required List<int> rows,
    required double Function(int row) extent,
    required EdgeInsets padding,
    required ReorderItemProxyDecorator proxy,
    required IndexedWidgetBuilder itemBuilder,
  }) {
    _rows = rows;
    _extent = extent;
    return Focus(
      focusNode: _focus,
      onKeyEvent: _onKey,
      child: ReorderableListView.builder(
        itemExtentBuilder: (row, _) => row < rows.length ? extent(row) : null,
        scrollController: _scroll,
        padding: padding,
        buildDefaultDragHandles: false,
        proxyDecorator: proxy,
        itemCount: rows.length,
        onReorderItem: (from, to) {
          if (!_filter.isOn) widget.controller.move(rows[from], rows[to]);
        },
        itemBuilder: itemBuilder,
      ),
    );
  }

  Widget _table(BuildContext context) {
    final items = _items;
    final rows = _shown;
    final starts = {for (final g in widget.groups) g.start: g};
    final height = QueueTable.rowHeightOf(context);
    final headers = _filter.isOn || widget.groupHeader == null
        ? const <int, double>{}
        : {
            for (final g in widget.groups)
              g.start: QueueGroupHeader.extentOf(context, g),
          };
    bool washed(int i) => i == widget.selected || _picks.contains(i);
    final list = _reorderable(
      rows: rows,
      extent: (row) => height + (headers[rows[row]] ?? 0),
      padding:
          PageEnd.padding(context) +
          EdgeInsets.symmetric(horizontal: widget.side) +
          // The selection's bar stands clear of the last row.
          EdgeInsets.only(bottom: _picks.isEmpty ? 0 : 76),
      proxy: reorderProxy(shape: Tokens.shape(10)),
      itemBuilder: (context, row) {
        final i = rows[row];
        final item = items[i];
        final outcome = widget.outcomes[item];
        final failed = outcome?.end == EntryEnd.failed;
        final group = _filter.isOn ? null : starts[i];
        final prev = row > 0 ? rows[row - 1] : null;
        final tile = QueueTableRow(
          index: i,
          row: row,
          media: item,
          info: QueueRowInfo.of(item, widget.details[item]),
          format: failed
              ? failureShort(outcome!)
              : entryFormat(item, widget.details[item]),
          player: widget.controller.player,
          failed: failed,
          current: i == widget.playlist.index,
          selected: washed(i),
          lineAbove:
              prev != null && group == null && !washed(i) && !washed(prev),
          onTap: () => _click(i),
          onPlay: () => widget.onAction(QueueAction.play, i),
          onMore: (at) => _openMenu(i, at),
        );
        return KeyedSubtree(
          key: ValueKey('${item.uri}#$i'),
          child: group == null || widget.groupHeader == null
              ? tile
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [widget.groupHeader!(group), tile],
                ),
        );
      },
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.symmetric(horizontal: widget.side),
          child: const QueueTableHead(),
        ),
        Expanded(
          child: Stack(
            children: [
              Positioned.fill(child: list),
              if (_picks.isNotEmpty)
                Positioned(
                  left: 0,
                  right: 0,
                  // 20 over the foot of the table, as the board has it.
                  bottom: 20,
                  child: Center(child: _pickBar()),
                ),
            ],
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    _tellPicked();
    if (widget.table) return _table(context);
    final layout = context.layout;
    final touch = layout.isTouch;
    final items = _items;
    final hidden = identical(_dismissedFrom, widget.playlist)
        ? _dismissed
        : null;
    final rows = [
      for (final i in _shown)
        if (i != hidden) i,
    ];
    final filtering = _filter.isOn;
    final picking = touch && _picks.isNotEmpty;
    final starts = {
      if (!filtering && widget.groupHeader != null)
        for (final g in widget.groups) g.start: g,
    };
    // Gaps between the rows only: the last one ends at the page end.
    double gapUnder(int row) => row < rows.length - 1 ? Tokens.s4 : 0;
    final height = QueueTile.heightOf(context);
    final headers = {
      for (final g in starts.values)
        g.start: QueueGroupHeader.extentOf(context, g),
    };

    final list = _reorderable(
      rows: rows,
      extent: (row) {
        final i = rows[row];
        return (height + gapUnder(row)) * _open(i) + (headers[i] ?? 0);
      },
      padding:
          PageEnd.padding(context) +
          // The picked ones' bar stands clear of the last row.
          EdgeInsets.only(bottom: picking ? 76 : 0),
      // The row lifts in its own shape; the gap under it stays clear.
      proxy: reorderProxy(
        shape: Tokens.shape(Tokens.rMd),
        inset: const EdgeInsets.only(bottom: Tokens.s4),
      ),
      itemBuilder: (context, row) {
        final i = rows[row];
        final item = items[i];
        final gap = gapUnder(row);
        final tile = QueueTile(
          index: i,
          row: row,
          info: QueueRowInfo.of(item, widget.details[item]),
          outcome: widget.outcomes[item],
          current: i == widget.playlist.index,
          selected: touch
              ? _picks.contains(i)
              : i == widget.selected || _picks.contains(i),
          picking: picking,
          movable: !filtering && !picking,
          format: touch ? _format(item) : null,
          player: widget.controller.player,
          onTap: () => picking
              ? _toggle(i)
              : touch
              ? widget.onAction(QueueAction.play, i)
              : _click(i),
          onPlay: () => widget.onAction(QueueAction.play, i),
          onRemove: () => widget.onRemove(i),
          onMore: (position) => picking ? _toggle(i) : _openMenu(i, position),
          gap: gap,
        );
        final key = ValueKey('${item.uri}#$i');
        if (!touch) return KeyedSubtree(key: key, child: tile);
        final swiped = Dismissible(
          key: key,
          direction: picking
              ? DismissDirection.none
              : DismissDirection.endToStart,
          resizeDuration: Tokens.motionLong,
          onResize: () => _closeUp(i),
          onDismissed: (_) => _dismiss(i),
          background: _SwipeBackground(gap: gap),
          child: tile,
        );
        final group = starts[i];
        if (group == null) return swiped;
        return Column(
          key: ValueKey('group ${item.uri}#$i'),
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            widget.groupHeader!(group),
            Expanded(child: swiped),
          ],
        );
      },
    );
    if (touch) {
      return PopScope(
        canPop: !picking,
        onPopInvokedWithResult: (popped, _) {
          if (!popped) _clearPicks();
        },
        child: Stack(
          children: [
            Positioned.fill(child: list),
            if (picking)
              Positioned(
                left: 0,
                right: ScrollRoom.of(context),
                bottom: PageEnd.of(context),
                child: Center(child: _pickBar()),
              ),
          ],
        ),
      );
    }
    // A bulk selection is a mode: the vibrant toolbar floats over the
    // list with what can be done to it. The list keeps its place in the
    // tree either way, so its scroll stays put.
    return Stack(
      children: [
        Positioned.fill(child: list),
        if (_picks.isNotEmpty)
          Positioned(
            left: 0,
            // Centred on the rows, off the scroll bar's room.
            right: ScrollRoom.of(context),
            bottom: PageEnd.of(context) + Tokens.s16,
            child: Center(
              child: QueueRemoveBar(
                count: _picks.length,
                onClear: _clearPicks,
                onRemove: _removePicked,
              ),
            ),
          ),
      ],
    );
  }
}

class _SwipeBackground extends StatelessWidget {
  const _SwipeBackground({required this.gap});

  /// The row's space below, left clear.
  final double gap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(bottom: gap),
    child: DecoratedBox(
      decoration: ShapeDecoration(
        color: Tokens.red.withValues(alpha: 0.14),
        shape: Tokens.shape(Tokens.rMd),
      ),
      child: Align(
        alignment: Alignment.centerRight,
        child: Padding(
          padding: const EdgeInsets.only(right: Tokens.s24),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              StudioIcon(Icons.delete_outline_rounded, color: Tokens.red),
              const SizedBox(width: Tokens.s8),
              Text('Remove', style: Tokens.label.copyWith(color: Tokens.red)),
            ],
          ),
        ),
      ),
    ),
  );
}
