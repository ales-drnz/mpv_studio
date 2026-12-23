import '../../../ui/studio_icon.dart';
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
import '../../../util/media_labels.dart';
import '../../../util/save_text.dart';
import '../queue_controller.dart';
import '../queue_details.dart';
import '../../../ui/glyphs.dart';
import '../queue_groups.dart';
import 'queue_table.dart';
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

  /// Starts picking entries from this one (touch: a pointer has Ctrl and
  /// Shift clicks).
  select,
  remove,
}

/// What the selection's toolbar does to the picked entries.
enum QueueBulk { playNext, toTop, toBottom, savePlaylist, remove }

/// The menu items for the entry at [index] of a queue of [count] entries
/// whose current entry is [current].
List<StudioMenuItem<QueueAction>> queueMenuItems({
  required int index,
  required int count,
  required int current,
  bool selects = false,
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
  if (selects)
    const StudioMenuItem(
      value: QueueAction.select,
      label: 'Select',
      icon: Icons.check_box_outlined,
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
    // A narrower filter lets go of the rows it hides.
    if (old.filter != widget.filter && _picked.isNotEmpty) {
      final shown = _shown.toSet();
      _picked.retainWhere(shown.contains);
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
      // The range runs over the rows shown, not the ones a filter hides.
      final rows = _shown;
      final b = rows.indexOf(index);
      final at = rows.indexOf(anchor);
      final a = at < 0 ? b : at;
      final (from, to) = a <= b ? (a, b) : (b, a);
      setState(() {
        _picked
          ..clear()
          ..addAll(rows.sublist(from, to + 1));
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

  /// The indices of the rows shown: in the table, those the filter keeps.
  /// The keys and the Shift range pick and move among these only.
  List<int> get _shown => [
    for (var i = 0; i < _items.length; i++)
      if (_matches(i)) i,
  ];

  Future<void> _openMenu(int index, Offset? position) async {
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
      if (mounted) setState(() => _picked.add(index));
    } else if (picked != null) {
      widget.onAction(picked, index);
    }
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
    final rows = _shown;
    if (rows.isEmpty) return KeyEventResult.ignored;
    final selected = widget.selected;
    // Where the selection is among the rows shown; -1 when it is hidden.
    final at = selected == null ? -1 : rows.indexOf(selected);
    final key = event.logicalKey;
    final onButton = !node.hasPrimaryFocus;
    final keys = HardwareKeyboard.instance;
    if (key == LogicalKeyboardKey.keyA &&
        (keys.isControlPressed || keys.isMetaPressed) &&
        !onButton) {
      setState(
        () => _picked
          ..clear()
          ..addAll(rows),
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
      // Reordering waits while a filter hides rows.
      if (selected == null ||
          selected >= count ||
          widget.filter.trim().isNotEmpty) {
        return KeyEventResult.handled;
      }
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
      _select(at < 0 ? rows.first : rows[(at + 1).clamp(0, rows.length - 1)]);
      return KeyEventResult.handled;
    }
    if (up) {
      _select(at < 0 ? rows.last : rows[(at - 1).clamp(0, rows.length - 1)]);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.home) {
      _select(rows.first);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.end) {
      _select(rows.last);
      return KeyEventResult.handled;
    }
    // Nothing runs on an entry the filter hides.
    if (selected == null || at < 0) return KeyEventResult.ignored;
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

  /// The picked set last told to [QueueList.onPicked].
  List<int>? _told;

  void _tellPicked() {
    final now = _picked.isNotEmpty
        ? (_picked.toList()..sort())
        : [?widget.selected];
    if (_told != null && listEquals(_told, now)) return;
    _told = now;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onPicked?.call(now);
    });
  }

  void _toggle(int i) => setState(() {
    if (!_picked.remove(i)) _picked.add(i);
  });

  /// The entry's format, or why it failed; its source is on the row
  /// already.
  String? _format(Media item) {
    final outcome = widget.outcomes[item];
    if (outcome?.end == EntryEnd.failed) return null;
    final format = entryFormat(item, widget.details[item]);
    final origin = originOf(item);
    return format == origin.label || format == 'Stream' ? null : format;
  }

  bool _matches(int i) {
    final f = widget.filter.trim().toLowerCase();
    if (f.isEmpty) return true;
    final info = QueueRowInfo.of(_items[i], widget.details[_items[i]]);
    return [
      info.title,
      ?info.artist,
      ?info.album,
    ].any((t) => t.toLowerCase().contains(f));
  }

  Future<void> _bulk(QueueBulk action) async {
    final picked = _picked.toList()..sort();
    if (action == QueueBulk.remove) {
      await _removePicked();
      return;
    }
    if (action != QueueBulk.savePlaylist) setState(_picked.clear);
    await widget.onBulk?.call(action, picked);
  }

  /// What can be done to the picked entries, floating over the list. With
  /// no room for the names the buttons are their icons, named by their
  /// tooltips.
  Widget _pickBar() => LayoutBuilder(
    builder: (context, box) {
      final touch = context.layout.isTouch;
      final compact = box.maxWidth < 760;
      final side = touch ? 40.0 : 32.0;
      final fg = Tokens.onAccent;
      final n = _picked.length;
      Widget action(Glyph g, String label, QueueBulk a, {bool danger = false}) {
        final color = danger ? Tokens.onAccentRed : fg;
        return _BarButton(
          glyph: g,
          label: label,
          color: color,
          compact: compact,
          onTap: () => _bulk(a),
        );
      }

      return FloatingToolbar(
        vibrant: true,
        semanticLabel: 'Selected tracks',
        children: [
          Padding(
            padding: EdgeInsets.only(
              left: compact ? 0 : 6,
              right: compact ? 10 : 14,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 8,
              children: [
                Semantics(
                  button: true,
                  label: 'Clear the selection',
                  excludeSemantics: true,
                  onTap: () => setState(_picked.clear),
                  child: Tooltip(
                    message: touch
                        ? 'Clear the selection'
                        : 'Clear the selection (Esc)',
                    child: InkWell(
                      onTap: () => setState(_picked.clear),
                      customBorder: const CircleBorder(),
                      child: Container(
                        width: side,
                        height: side,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: Tokens.onAccentWash,
                          shape: BoxShape.circle,
                        ),
                        child: GlyphIcon(Glyphs.close, size: 18, color: fg),
                      ),
                    ),
                  ),
                ),
                Text(
                  semanticsLabel: '$n selected',
                  compact ? '$n' : '$n selected',
                  style: Tokens.label.copyWith(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: fg,
                  ),
                ),
              ],
            ),
          ),
          Container(
            width: 1,
            height: 24,
            margin: const EdgeInsets.symmetric(horizontal: 4),
            color: fg.withValues(alpha: 0.2),
          ),
          // A finger has no Ctrl+A.
          if (touch)
            _BarButton(
              glyph: Glyphs.stack,
              label: 'Select all',
              compact: compact,
              color: fg,
              onTap: () => setState(() => _picked.addAll(_shown)),
            ),
          action(Glyphs.playnext, 'Play next', QueueBulk.playNext),
          Builder(
            builder: (context) => _BarButton(
              glyph: Glyphs.move,
              label: 'Move',
              compact: compact,
              trailing: Glyphs.chevronDown,
              color: fg,
              onTap: () async {
                final box = context.findRenderObject() as RenderBox?;
                final at = box?.localToGlobal(box.size.topLeft(Offset.zero));
                final picked = await showStudioMenu<QueueBulk>(
                  context,
                  position: at,
                  items: const [
                    StudioMenuItem(
                      value: QueueBulk.toTop,
                      label: 'To the top',
                      icon: Icons.vertical_align_top_rounded,
                    ),
                    StudioMenuItem(
                      value: QueueBulk.playNext,
                      label: 'After the playing track',
                      icon: Icons.queue_play_next_rounded,
                    ),
                    StudioMenuItem(
                      value: QueueBulk.toBottom,
                      label: 'To the bottom',
                      icon: Icons.vertical_align_bottom_rounded,
                    ),
                  ],
                );
                if (picked != null) await _bulk(picked);
              },
            ),
          ),
          action(
            Glyphs.playlistSave,
            savesToFile ? 'Save as playlist' : 'Copy as playlist',
            QueueBulk.savePlaylist,
          ),
          action(Glyphs.trash, 'Remove', QueueBulk.remove, danger: true),
        ],
      );
    },
  );

  Widget _table(BuildContext context) {
    final items = _items;
    final filtering = widget.filter.trim().isNotEmpty;
    final rows = [
      for (var i = 0; i < items.length; i++)
        if (_matches(i)) i,
    ];
    final starts = {for (final g in widget.groups) g.start: g};
    bool washed(int i) => i == widget.selected || _picked.contains(i);
    final list = Focus(
      focusNode: _focus,
      onKeyEvent: _onKey,
      child: ReorderableListView.builder(
        scrollController: _scroll,
        padding:
            PageEnd.padding(context) +
            EdgeInsets.symmetric(horizontal: widget.side) +
            // The selection's bar stands clear of the last row.
            EdgeInsets.only(bottom: _picked.isEmpty ? 0 : 76),
        buildDefaultDragHandles: false,
        proxyDecorator: reorderProxy(shape: Tokens.shape(10)),
        itemCount: rows.length,
        onReorderItem: (from, to) {
          if (!filtering) widget.controller.move(rows[from], rows[to]);
        },
        itemBuilder: (context, row) {
          final i = rows[row];
          final item = items[i];
          final rowKey = _rowKeys.putIfAbsent(i, GlobalKey.new);
          final outcome = widget.outcomes[item];
          final failed = outcome?.end == EntryEnd.failed;
          final group = filtering ? null : starts[i];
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
            child: KeyedSubtree(
              key: rowKey,
              child: group == null || widget.groupHeader == null
                  ? tile
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [widget.groupHeader!(group), tile],
                    ),
            ),
          );
        },
      ),
    );
    final n = _picked.length;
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
              if (n > 0)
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
      for (var i = 0; i < items.length; i++)
        if (i != hidden && _matches(i)) i,
    ];
    final filtering = widget.filter.trim().isNotEmpty;
    final picking = touch && _picked.isNotEmpty;
    final starts = {
      if (!filtering && widget.groupHeader != null)
        for (final g in widget.groups) g.start: g,
    };

    final list = Focus(
      focusNode: _focus,
      onKeyEvent: _onKey,
      child: ReorderableListView.builder(
        scrollController: _scroll,
        padding:
            PageEnd.padding(context) +
            // The picked ones' bar stands clear of the last row.
            EdgeInsets.only(bottom: picking ? 76 : 0),
        // Each row brings its own handle.
        buildDefaultDragHandles: false,
        // The row lifts in its own shape; the gap under it stays clear.
        proxyDecorator: reorderProxy(
          shape: Tokens.shape(Tokens.rMd),
          inset: const EdgeInsets.only(bottom: Tokens.s4),
        ),
        itemCount: rows.length,
        onReorderItem: (from, to) {
          if (!filtering) widget.controller.move(rows[from], rows[to]);
        },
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
              selected: touch
                  ? _picked.contains(i)
                  : i == widget.selected || _picked.contains(i),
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
              onMore: (position) =>
                  picking ? _toggle(i) : _openMenu(i, position),
              gap: gap,
            ),
          );
          final key = ValueKey('${item.uri}#$i');
          if (!touch) return KeyedSubtree(key: key, child: tile);
          final swiped = Dismissible(
            key: key,
            direction: picking
                ? DismissDirection.none
                : DismissDirection.endToStart,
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
            children: [widget.groupHeader!(group), swiped],
          );
        },
      ),
    );
    if (touch) {
      return PopScope(
        canPop: !picking,
        onPopInvokedWithResult: (popped, _) {
          if (!popped) setState(_picked.clear);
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
    final fg = Tokens.onAccent;
    return Stack(
      children: [
        Positioned.fill(child: list),
        if (_picked.isNotEmpty)
          Positioned(
            left: 0,
            // Centred on the rows, off the scroll bar's room.
            right: ScrollRoom.of(context),
            bottom: PageEnd.of(context) + Tokens.s16,
            child: Center(
              child: FloatingToolbar(
                vibrant: true,
                semanticLabel: 'Selected tracks',
                children: [
                  IconButton(
                    tooltip: 'Clear the selection',
                    color: fg,
                    icon: const StudioIcon(Icons.close_rounded),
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
                    icon: const StudioIcon(Icons.delete_outline_rounded),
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

/// A button of the selection's toolbar: its icon, its label, maybe a
/// chevron, in [color] on the accent.
class _BarButton extends StatelessWidget {
  const _BarButton({
    required this.glyph,
    required this.label,
    required this.color,
    required this.onTap,
    this.trailing,
    this.compact = false,
  });

  /// The icon alone.
  final bool compact;

  final Glyph glyph;
  final String label;
  final Color color;
  final VoidCallback onTap;
  final Glyph? trailing;

  @override
  Widget build(BuildContext context) => _tip(
    Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: InkWell(
        onTap: onTap,
        customBorder: Tokens.pill,
        child: Container(
          height: 40,
          constraints: const BoxConstraints(minWidth: 40),
          padding: EdgeInsets.symmetric(horizontal: compact ? 11 : 14),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 8,
            children: [
              GlyphIcon(glyph, size: 18, color: color),
              if (!compact)
                Text(
                  label,
                  style: Tokens.label.copyWith(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: color,
                  ),
                ),
              if (!compact && trailing != null)
                GlyphIcon(trailing!, size: 16, color: color),
            ],
          ),
        ),
      ),
    ),
  );

  Widget _tip(Widget child) =>
      compact ? Tooltip(message: label, child: child) : child;
}
