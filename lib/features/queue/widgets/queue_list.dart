import 'dart:async';

import 'package:flutter/gestures.dart' show kDoubleTapTimeout;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../ui/layout/layout.dart';
import '../../../ui/tokens.dart';
import '../../../ui/widgets/button_group.dart';
import '../../../ui/widgets/reorder_proxy.dart';
import '../queue_controller.dart';
import '../queue_details.dart';
import 'queue_tile.dart';

/// What the row menu offers.
enum QueueAction {
  play,
  playNext,
  moveToTop,
  moveToBottom,
  info,
  copyUrl,
  replace,
  remove,
}

/// The menu items for the entry at [index] of a queue of [count] entries
/// whose current entry is [current].
List<StudioMenuItem<QueueAction>> queueMenuItems({
  required int index,
  required int count,
  required int current,
}) => [
  const StudioMenuItem(
    value: QueueAction.play,
    label: 'Play',
    icon: Icons.play_arrow_rounded,
  ),
  StudioMenuItem(
    value: QueueAction.playNext,
    label: 'Play next',
    icon: Icons.queue_play_next_rounded,
    enabled: current >= 0 && index != current && index != current + 1,
  ),
  StudioMenuItem(
    value: QueueAction.moveToTop,
    label: 'Move to top',
    icon: Icons.vertical_align_top_rounded,
    enabled: index > 0,
  ),
  StudioMenuItem(
    value: QueueAction.moveToBottom,
    label: 'Move to bottom',
    icon: Icons.vertical_align_bottom_rounded,
    enabled: index < count - 1,
  ),
  const StudioMenuItem(
    value: QueueAction.info,
    label: 'Show info',
    icon: Icons.info_outline_rounded,
  ),
  const StudioMenuItem(
    value: QueueAction.copyUrl,
    label: 'Copy location',
    icon: Icons.link_rounded,
  ),
  const StudioMenuItem(
    value: QueueAction.replace,
    label: 'Replace with a file',
    icon: Icons.swap_horiz_rounded,
  ),
  const StudioMenuItem(
    value: QueueAction.remove,
    label: 'Remove',
    icon: Icons.close_rounded,
    destructive: true,
  ),
];

/// The queue as a reorderable list.
///
/// With a pointer: a click selects, a double click plays, right click
/// opens the menu, the arrow keys move the selection, Alt with an arrow
/// moves the selected entry, Enter plays it and Delete removes it (with
/// undo). Keys typed on a focused row button go to that button. On touch: a tap plays, a long press opens the
/// action sheet, a swipe removes (with undo) and the handle reorders after
/// a long press.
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
  });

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

class _QueueListState extends State<QueueList> {
  final _focus = FocusNode(debugLabel: 'queue list');
  final _scroll = ScrollController();
  final _rowKeys = <int, GlobalKey>{};

  /// A row swiped away whose removal is still in flight, hidden until the
  /// next playlist arrives.
  int? _dismissed;
  Playlist? _dismissedFrom;

  @override
  void didUpdateWidget(QueueList old) {
    super.didUpdateWidget(old);
    if (!identical(old.playlist, widget.playlist)) {
      _dismissed = null;
      _dismissedFrom = null;
      // Indices move when the entries do (a move, a removal): a picked set
      // from before would point at others. A new current entry keeps it.
      if (!listEquals(old.playlist.items, widget.playlist.items)) {
        _picked.clear();
      }
    }
  }

  /// The last pointer click, to tell a double click: a click selects at
  /// once, a second one on the same row soon after plays it.
  Timer? _clickTimer;
  int? _clickIndex;

  /// The entries picked for a bulk action (Ctrl or Shift click, Ctrl+A),
  /// beside the single [QueueList.selected]; empty for none.
  final _picked = <int>{};

  void _click(int index) {
    final keys = HardwareKeyboard.instance;
    final anchor = widget.selected;
    if (keys.isControlPressed || keys.isMetaPressed) {
      setState(() {
        if (_picked.isEmpty && anchor != null) _picked.add(anchor);
        if (!_picked.remove(index)) _picked.add(index);
      });
      _focus.requestFocus();
      return;
    }
    if (keys.isShiftPressed && anchor != null) {
      final (from, to) = anchor <= index ? (anchor, index) : (index, anchor);
      setState(() {
        _picked
          ..clear()
          ..addAll([for (var i = from; i <= to; i++) i]);
      });
      _focus.requestFocus();
      return;
    }
    if (_picked.isNotEmpty) setState(_picked.clear);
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
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  List<Media> get _items => widget.playlist.items;

  Future<void> _openMenu(int index, Offset? position) async {
    final picked = await showStudioMenu<QueueAction>(
      context,
      items: queueMenuItems(
        index: index,
        count: _items.length,
        current: widget.playlist.index,
      ),
      position: position,
      title: QueueRowInfo.of(
        _items[index],
        widget.details[_items[index]],
      ).title,
    );
    if (picked != null) widget.onAction(picked, index);
  }

  void _select(int index) {
    widget.onSelect(index);
    WidgetsBinding.instance.addPostFrameCallback((_) => _reveal(index));
  }

  /// Scrolls the row at [index] into view.
  void _reveal(int index) {
    final ctx = _rowKeys[index]?.currentContext;
    if (ctx != null) {
      Scrollable.ensureVisible(
        ctx,
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      );
      Scrollable.ensureVisible(
        ctx,
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtStart,
      );
    }
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final count = _items.length;
    if (count == 0) return KeyEventResult.ignored;
    final selected = widget.selected;
    final key = event.logicalKey;
    final onButton = !node.hasPrimaryFocus;
    final keys = HardwareKeyboard.instance;
    if (key == LogicalKeyboardKey.keyA &&
        (keys.isControlPressed || keys.isMetaPressed) &&
        !onButton) {
      setState(
        () => _picked
          ..clear()
          ..addAll([for (var i = 0; i < count; i++) i]),
      );
      return KeyEventResult.handled;
    }
    if (_picked.isNotEmpty && key == LogicalKeyboardKey.escape) {
      setState(_picked.clear);
      return KeyEventResult.handled;
    }
    if (_picked.isNotEmpty &&
        key == LogicalKeyboardKey.delete &&
        event is KeyDownEvent &&
        !onButton) {
      _removePicked();
      return KeyEventResult.handled;
    }
    final up = key == LogicalKeyboardKey.arrowUp;
    final down = key == LogicalKeyboardKey.arrowDown;
    if ((up || down) && HardwareKeyboard.instance.isAltPressed) {
      if (selected == null || selected >= count) return KeyEventResult.handled;
      final to = (selected + (up ? -1 : 1)).clamp(0, count - 1);
      // The selection follows its entry; the view follows the selection.
      if (to != selected) {
        widget.controller.move(selected, to).then((_) {
          if (mounted) {
            WidgetsBinding.instance.addPostFrameCallback((_) => _reveal(to));
          }
        });
      }
      return KeyEventResult.handled;
    }
    // The arrows move the selection, and the focus with it off a row
    // button, so the ring and the highlight never part.
    if (up ||
        down ||
        key == LogicalKeyboardKey.home ||
        key == LogicalKeyboardKey.end) {
      if (onButton) _focus.requestFocus();
    }
    if (down) {
      _select(selected == null ? 0 : (selected + 1).clamp(0, count - 1));
      return KeyEventResult.handled;
    }
    if (up) {
      _select(
        selected == null ? count - 1 : (selected - 1).clamp(0, count - 1),
      );
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.home) {
      _select(0);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.end) {
      _select(count - 1);
      return KeyEventResult.handled;
    }
    if (selected == null || selected >= count) return KeyEventResult.ignored;
    // Enter and Delete belong to a focused row button: Enter runs it.
    if (onButton) return KeyEventResult.ignored;
    if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter) {
      widget.onAction(QueueAction.play, selected);
      return KeyEventResult.handled;
    }
    // Delete only: Backspace is normal speed everywhere in the app. One
    // entry per press: a held key would remove from a selection that has
    // not caught up yet.
    if (key == LogicalKeyboardKey.delete) {
      if (event is KeyDownEvent) widget.onRemove(selected);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.contextMenu ||
        (key == LogicalKeyboardKey.f10 &&
            HardwareKeyboard.instance.isShiftPressed)) {
      _openMenu(selected, null);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  /// Removes every picked entry, last first so the indices hold; the page
  /// gathers them under one undo.
  Future<void> _removePicked() async {
    final picked = _picked.toList()..sort((a, b) => b.compareTo(a));
    setState(_picked.clear);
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
    if (mounted && !removed) setState(() => _dismissed = null);
  }

  @override
  Widget build(BuildContext context) {
    final layout = context.layout;
    final touch = layout.isTouch;
    final items = _items;
    final hidden = identical(_dismissedFrom, widget.playlist)
        ? _dismissed
        : null;
    final rows = [
      for (var i = 0; i < items.length; i++)
        if (i != hidden) i,
    ];

    final list = Focus(
      focusNode: _focus,
      onKeyEvent: _onKey,
      child: ReorderableListView.builder(
        scrollController: _scroll,
        padding: PageEnd.padding(context),
        // Each row brings its own handle.
        buildDefaultDragHandles: false,
        // The row lifts in its own shape; the gap under it stays clear.
        proxyDecorator: reorderProxy(
          shape: Tokens.shape(Tokens.rMd),
          inset: const EdgeInsets.only(bottom: Tokens.s4),
        ),
        itemCount: rows.length,
        onReorderItem: (from, to) =>
            widget.controller.move(rows[from], rows[to]),
        itemBuilder: (context, row) {
          final i = rows[row];
          final item = items[i];
          final rowKey = _rowKeys.putIfAbsent(i, GlobalKey.new);
          // Gaps between the rows only: the last one ends at the page end.
          final gap = row < rows.length - 1 ? Tokens.s4 : 0.0;
          final tile = KeyedSubtree(
            key: rowKey,
            child: QueueTile(
              index: i,
              row: row,
              info: QueueRowInfo.of(item, widget.details[item]),
              outcome: widget.outcomes[item],
              current: i == widget.playlist.index,
              selected: !touch && (i == widget.selected || _picked.contains(i)),
              player: widget.controller.player,
              onTap: () =>
                  touch ? widget.onAction(QueueAction.play, i) : _click(i),
              onPlay: () => widget.onAction(QueueAction.play, i),
              onRemove: () => widget.onRemove(i),
              onMore: (position) => _openMenu(i, position),
              gap: gap,
            ),
          );
          final key = ValueKey('${item.uri}#$i');
          if (!touch) return KeyedSubtree(key: key, child: tile);
          return Dismissible(
            key: key,
            direction: DismissDirection.endToStart,
            onDismissed: (_) => _dismiss(i),
            background: _SwipeBackground(gap: gap),
            child: tile,
          );
        },
      ),
    );
    // A bulk selection is a mode: the vibrant toolbar floats over the
    // list with what can be done to it. The list keeps its place in the
    // tree either way, so its scroll stays put.
    final fg = Tokens.onAccent;
    return Stack(
      children: [
        Positioned.fill(child: list),
        if (_picked.isNotEmpty)
          Positioned(
            left: 0,
            right: 0,
            bottom: PageEnd.of(context) + Tokens.s16,
            child: Center(
              child: FloatingToolbar(
                vibrant: true,
                semanticLabel: 'Selected tracks',
                children: [
                  IconButton(
                    tooltip: 'Clear the selection',
                    color: fg,
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () => setState(_picked.clear),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: Tokens.s8),
                    child: Text(
                      _picked.length == 1
                          ? '1 selected'
                          : '${_picked.length} selected',
                    ),
                  ),
                  TextButton.icon(
                    style: TextButton.styleFrom(foregroundColor: fg),
                    onPressed: _removePicked,
                    icon: const Icon(Icons.delete_outline_rounded),
                    label: const Text('Remove'),
                  ),
                ],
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
              Icon(Icons.delete_outline_rounded, color: Tokens.red),
              const SizedBox(width: Tokens.s8),
              Text('Remove', style: Tokens.label.copyWith(color: Tokens.red)),
            ],
          ),
        ),
      ),
    ),
  );
}
