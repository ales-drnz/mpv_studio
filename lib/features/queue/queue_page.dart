import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../shell/sections.dart';
import '../../shell/status_notes.dart';
import '../../studio/playback_issues.dart';
import '../../studio/player_scope.dart';
import '../../ui/layout/layout.dart';
import '../../ui/tokens.dart';
import '../../ui/widgets/studio_popover.dart';
import '../../ui/widgets/escape_closes.dart';
import '../../ui/widgets/round_icon_button.dart';
import '../../ui/widgets/studio_snack.dart';
import '../../util/home_folder.dart';
import '../../util/media_import.dart';
import '../../util/media_labels.dart';
import '../../util/reactive.dart';
import 'queue_controller.dart';
import 'queue_snapshot.dart';
import 'queue_details.dart';
import 'queue_groups.dart';
import 'widgets/playlist_banner.dart';
import 'widgets/queue_board.dart';
import 'widgets/queue_table.dart';
import 'widgets/queue_empty.dart';
import 'widgets/queue_entry_info.dart';
import 'widgets/queue_header.dart';
import 'widgets/queue_list.dart';
import 'widgets/queue_now_playing.dart';

/// The live playback queue, a view onto `player.stream.playlist`, for the
/// app's player.
class QueuePage extends StatelessWidget {
  const QueuePage({super.key});

  @override
  Widget build(BuildContext context) => QueueView(
    player: PlayerScope.of(context),
    guard: PlayerScope.issuesOf(context).guard,
    details: PlayerScope.queueDetailsOf(context),
  );
}

/// The queue page on [player]: add tracks with the header buttons or by
/// dropping files and folders, play, reorder and remove them, and see how
/// each one played. On wide windows the selected entry's details sit
/// beside the list.
class QueueView extends StatefulWidget {
  const QueueView({
    super.key,
    required this.player,
    required this.guard,
    required this.details,
    this.pickFiles = pickAudioFiles,
    this.pickFolder = pickFolderPath,
    this.scanFolder = scanAudioFolder,
    this.pickPlaylist = pickPlaylistFile,
  });

  final PlayerApi player;

  /// Runs every player call, turning failures into toasts.
  final CallGuard guard;
  final QueueDetails details;
  final PathPicker pickFiles;
  final FolderPicker pickFolder;
  final FolderScanner scanFolder;
  final PlaylistPicker pickPlaylist;

  @override
  State<QueueView> createState() => _QueueViewState();
}

class _QueueViewState extends State<QueueView> {
  late QueueController _queue = _controller();

  /// The selected entry (pointer layouts), shown in the detail pane. Kept
  /// by identity, so it follows the entry through moves, removals above
  /// it and changes made elsewhere (the Console, a shuffle).
  EntryRef? _selected;

  void _select(List<Media> items, int? index) => setState(
    () => _selected = index == null ? null : EntryRef(items[index], index),
  );

  /// Width of the list beside the details.
  static const _listWidth = 600.0;
  static const _detailWidth = 340.0;

  QueueController _controller() => QueueController(
    player: widget.player,
    guard: widget.guard,
    pickFiles: widget.pickFiles,
    pickFolder: widget.pickFolder,
    scanFolder: widget.scanFolder,
    pickPlaylist: widget.pickPlaylist,
    notify: (message) => showStudioSnack(context, message),
  );

  @override
  void didUpdateWidget(QueueView old) {
    super.didUpdateWidget(old);
    if (old.player != widget.player) {
      _queue.dispose();
      _queue = _controller();
    }
  }

  @override
  void dispose() {
    _queue.dispose();
    _find.dispose();
    _findFocus.dispose();
    _addUrl.dispose();
    super.dispose();
  }

  // ---- the desktop's table (the design board) ----

  final _find = TextEditingController();
  final _findFocus = FocusNode(debugLabel: 'find in queue');
  final _addUrl = StudioPopoverController();

  /// A desktop window with the transport bar: the board's table.
  bool get _boardShape =>
      TransportPresence.of(context) && context.layout.isPointer;

  /// Says what changed: in the status bar on a desktop, with its Undo;
  /// a toast elsewhere.
  void _say(String message, {VoidCallback? onUndo, VoidCallback? onGone}) {
    final notes = StatusNotesScope.read(context);
    if (notes != null && _boardShape) {
      notes.show(message, onUndo: onUndo, onGone: onGone);
      return;
    }
    final shown = ScaffoldMessenger.maybeOf(context)?.showStudioSnack(
      message,
      actionLabel: onUndo == null ? null : undoLabel,
      onAction: onUndo,
    );
    shown?.closed.then((r) {
      if (r != SnackBarClosedReason.action) onGone?.call();
    });
  }

  String _tracks(int n) => n == 1 ? '1 track' : '$n tracks';

  Future<void> _bulk(QueueBulk action, List<int> picked) async {
    switch (action) {
      case QueueBulk.playNext || QueueBulk.toTop || QueueBulk.toBottom:
        final moved = await _queue.moveMany(picked, switch (action) {
          QueueBulk.toTop => QueueMoveTarget.top,
          QueueBulk.toBottom => QueueMoveTarget.bottom,
          _ => QueueMoveTarget.afterCurrent,
        });
        if (moved == null || !mounted) return;
        final (n, undo) = moved;
        _say(switch (action) {
          QueueBulk.toTop => 'Moved ${_tracks(n)} to the top',
          QueueBulk.toBottom => 'Moved ${_tracks(n)} to the bottom',
          _ => 'Moved ${_tracks(n)} after the playing one',
        }, onUndo: undo);
      case QueueBulk.savePlaylist:
        final items = widget.player.state.playback.playlist.items;
        final saved = await _queue.saveAsPlaylist([
          for (final i in picked)
            if (i < items.length) items[i],
        ]);
        if (saved && mounted) {
          _say('Saved ${_tracks(picked.length)} as a playlist');
        }
      case QueueBulk.remove:
        break;
    }
  }

  Future<void> _more(QueueMore action) async {
    switch (action) {
      case QueueMore.removeFailed:
        final outcomes = widget.details.outcomes.value;
        final (n, undo) = await _queue.removeWhere(
          (_, m) => outcomes[m]?.end == EntryEnd.failed,
        );
        if (n > 0 && mounted) {
          _say('Removed ${_tracks(n)} that failed', onUndo: undo);
        }
      case QueueMore.removeDuplicates:
        final (n, undo) = await _queue.removeDuplicates();
        if (!mounted) return;
        _say(
          n == 0 ? 'No duplicates' : 'Removed ${_tracks(n)} twice in the queue',
          onUndo: n == 0 ? null : undo,
        );
      case QueueMore.shuffleOnce:
        final undo = await _queue.shuffleOnce();
        if (undo != null && mounted) _say('Shuffled the queue', onUndo: undo);
      case QueueMore.clear:
        await _clear();
    }
  }

  Future<void> _add(QueueAddWay way) async {
    switch (way) {
      case QueueAddWay.files:
        await _queue.addFiles();
      case QueueAddWay.folder:
        await _queue.addFolder();
      case QueueAddWay.url:
        _addUrl.open();
      case QueueAddWay.playlist:
        await _loadPlaylist();
    }
  }

  /// The indices last told to the side panel.
  List<int> _shownPicked = const [];

  void _onPicked(List<int> picked) {
    _shownPicked = picked;
    _publishSelection();
  }

  /// Hands the picked entries to the side panel while this page shows.
  void _publishSelection() {
    final selection = QueueSelectionScope.read(context);
    if (selection == null) return;
    final items = widget.player.state.playback.playlist.items;
    final shown = TickerMode.valuesOf(context).enabled;
    final next = !shown
        ? const <Media>[]
        : [
            for (final i in _shownPicked)
              if (i < items.length) items[i],
          ];
    if (listEquals(next, selection.value)) return;
    selection.value = next;
  }

  Widget _board(BuildContext context, Playlist playlist) {
    final items = playlist.items;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _publishSelection();
    });
    final apple =
        Theme.of(context).platform == TargetPlatform.macOS ||
        Theme.of(context).platform == TargetPlatform.iOS;
    return CallbackShortcuts(
      bindings: {
        SingleActivator(LogicalKeyboardKey.keyF, control: !apple, meta: apple):
            _findFocus.requestFocus,
      },
      child: UrlEntry(
        onAdd: _queue.addUrl,
        child: ListenableBuilder(
          listenable: Listenable.merge([
            widget.details.details,
            widget.details.outcomes,
            _find,
          ]),
          builder: (context, _) {
            final details = widget.details.details.value;
            final outcomes = widget.details.outcomes.value;
            var total = Duration.zero;
            for (final m in items) {
              total += QueueRowInfo.of(m, details[m]).duration ?? Duration.zero;
            }
            final path = widget.player.state.file.playlistPath;
            final groups = groupsOf(
              items,
              playlistPath: path,
              home: homeFolder(),
            );
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                QueueBoardToolbar(
                  count: items.length,
                  total: total,
                  failed: failedIn(items, outcomes),
                  find: _find,
                  findFocus: _findFocus,
                  onAddFiles: _queue.addFiles,
                  addUrl: _addUrl,
                  onAddMenu: (at) async {
                    final way = await showAddMenu(
                      context,
                      at,
                      canFolder: canPickFolder,
                    );
                    if (way != null) await _add(way);
                  },
                  onMore: (at) async {
                    final picked = await showQueueMoreMenu(
                      context,
                      at,
                      anyFailed: failedIn(items, outcomes) > 0,
                      empty: items.isEmpty,
                    );
                    if (picked != null) await _more(picked);
                  },
                ),
                Expanded(
                  child: items.isEmpty
                      ? QueueEmpty(
                          onAddFiles: _queue.addFiles,
                          onAddFolder: _queue.addFolder,
                          onLoadPlaylist: _loadPlaylist,
                          onBrowseStreams: GoRouter.maybeOf(context) == null
                              ? null
                              : () => GoRouter.of(
                                  context,
                                ).go(Section.stream.path),
                        )
                      : QueueList(
                          table: true,
                          // 12 in, the right 12 for the scroll bar.
                          side: Tokens.scrollGutter,
                          filter: _find.text,
                          groups: groups,
                          groupHeader: (g) {
                            var t = Duration.zero;
                            for (var i = g.start; i < g.end; i++) {
                              t +=
                                  QueueRowInfo.of(
                                    items[i],
                                    details[items[i]],
                                  ).duration ??
                                  Duration.zero;
                            }
                            return QueueGroupHeader(
                              group: g,
                              total: t,
                              onPrevious: g.source == QueueSource.playlist
                                  ? _queue.previousPlaylist
                                  : null,
                              onNext: g.source == QueueSource.playlist
                                  ? _queue.nextPlaylist
                                  : null,
                              onMenu: (at) => _groupMenu(g, at),
                            );
                          },
                          playlist: playlist,
                          details: details,
                          outcomes: outcomes,
                          controller: _queue,
                          selected: _selected?.resolve(items),
                          onSelect: (i) => _select(items, i),
                          onAction: (a, i) => _onAction(a, i, split: true),
                          onRemove: _removeAt,
                          onPicked: _onPicked,
                          onBulk: _bulk,
                        ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Future<void> _groupMenu(QueueGroup g, Offset at) async {
    final picked = await showStudioMenu<int>(
      context,
      position: at,
      title: g.title,
      items: const [
        StudioMenuItem(
          value: 0,
          label: 'Save as playlist',
          icon: Icons.playlist_add_rounded,
        ),
        StudioMenuItem(
          value: 1,
          label: 'Remove these',
          icon: Icons.close_rounded,
          destructive: true,
        ),
      ],
    );
    if (picked == 0) {
      await _bulk(QueueBulk.savePlaylist, [
        for (var i = g.start; i < g.end; i++) i,
      ]);
    } else if (picked == 1) {
      final (n, undo) = await _queue.removeWhere(
        (i, _) => i >= g.start && i < g.end,
      );
      if (n > 0 && mounted) _say('Removed ${_tracks(n)}', onUndo: undo);
    }
  }

  /// Empties the queue at once, with an undo instead of a question.
  Future<void> _clear() async {
    final before = await _queue.clear();
    if (!mounted) return;
    setState(() => _selected = null);
    if (before != null) _offerUndo('Queue cleared', before);
  }

  Future<void> _loadPlaylist() async {
    final before = await _queue.loadPlaylist();
    if (mounted && before != null) _offerUndo('Queue replaced', before);
  }

  void _offerUndo(String message, QueueSnapshot before) {
    _say(
      message,
      onUndo: () async {
        if (!await _queue.putBack(before) && mounted) {
          _say(QueueSnapshot.changedMessage);
        }
      },
    );
  }

  void _toast(String message) {
    showStudioSnack(context, message, duration: const Duration(seconds: 3));
  }

  Future<void> _copy(Media media) async {
    await Clipboard.setData(ClipboardData(text: shareableLocation(media)));
    _toast('Location copied');
  }

  Future<void> _showInfo(int index, {required bool split}) async {
    final items = widget.player.state.playback.playlist.items;
    if (index >= items.length) return;
    if (split) {
      _select(items, index);
      return;
    }
    // A page of its own, not a sheet; it follows the entry while the
    // queue changes under it.
    var ref = EntryRef(items[index], index);
    await Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: 'queue-entry'),
        builder: (context) => QueueEntryPage(
          child: Live<Playlist>(
            stream: widget.player.stream.playlist,
            initial: widget.player.state.playback.playlist,
            builder: (context, pl) {
              final at = ref.resolve(pl.items);
              if (at == null) {
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: Tokens.s24),
                  child: Text(
                    'This track is no longer in the queue.',
                    style: Tokens.body,
                    textAlign: TextAlign.center,
                  ),
                );
              }
              ref = EntryRef(ref.media, at);
              return _info(pl, at, close: () => Navigator.pop(context));
            },
          ),
        ),
      ),
    );
  }

  Future<void> _onAction(
    QueueAction action,
    int index, {
    required bool split,
  }) async {
    final items = widget.player.state.playback.playlist.items;
    if (index < 0 || index >= items.length) return;
    switch (action) {
      case QueueAction.play:
        await _queue.play(index);
      case QueueAction.playNext:
        await _queue.playNext(index);
      case QueueAction.moveToTop:
        await _queue.moveToTop(index);
      case QueueAction.moveToBottom:
        await _queue.moveToBottom(index);
      case QueueAction.info:
        await _showInfo(index, split: split);
      case QueueAction.copyUrl:
        await _copy(items[index]);
      case QueueAction.replace:
        await _queue.replace(index);
      case QueueAction.remove:
        await _removeAt(index);
    }
  }

  /// Bumped by each removal toast, so only the latest one forgets the
  /// removals when it goes.
  int _undoToast = 0;

  /// Removes the entry at [index] with an undo that also brings back the
  /// ones removed just before. Returns whether it went.
  Future<bool> _removeAt(int index) {
    // One at a time: each removal reads the queue the last one left.
    final done = _removing.then((_) => _removeNow(index));
    _removing = done.then((_) {}, onError: (_) {});
    return done;
  }

  Future<void> _removing = Future.value();

  Future<bool> _removeNow(int index) async {
    final items = widget.player.state.playback.playlist.items;
    if (index < 0 || index >= items.length) return false;
    final title = QueueRowInfo.of(
      items[index],
      widget.details.details.value[items[index]],
    ).title;
    // Removing the selected entry hands the selection to the entry after
    // it, else the one before.
    final selectedAt = _selected?.resolve(items);
    final neighbour = index + 1 < items.length ? index + 1 : index - 1;
    final count = await _queue.removeForUndo(index);
    if (count == null) return false;
    if (!mounted) return true;
    if (selectedAt == index) {
      setState(
        () => _selected = neighbour < 0
            ? null
            : EntryRef(items[neighbour], neighbour),
      );
    }
    final toast = ++_undoToast;
    final board = _boardShape;
    _say(
      count == 1
          ? 'Removed "$title"${board ? ' from the queue' : ''}'
          : 'Removed $count tracks${board ? ' from the queue' : ''}',
      onUndo: _queue.undoRemovals,
      onGone: () {
        if (toast == _undoToast) _queue.forgetRemovals();
      },
    );
    return true;
  }

  Widget _info(Playlist pl, int index, {VoidCallback? close}) {
    final media = pl.items[index];
    return ListenableBuilder(
      listenable: Listenable.merge([
        widget.details.details,
        widget.details.outcomes,
      ]),
      builder: (context, _) => QueueEntryInfo(
        index: index,
        count: pl.items.length,
        media: media,
        info: QueueRowInfo.of(media, widget.details.details.value[media]),
        outcome: widget.details.outcomes.value[media],
        current: index == pl.index,
        player: widget.player,
        onPlay: () {
          close?.call();
          _queue.play(index);
        },
        onCopy: () => _copy(media),
        onRemove: () {
          close?.call();
          _onAction(QueueAction.remove, index, split: close == null);
        },
      ),
    );
  }

  /// The header's actions; none while the queue is empty, where the empty
  /// state offers the same ways in.
  List<QueueHeaderAction> _headerActions(bool empty) => empty
      ? const []
      : [
          QueueHeaderAction(
            icon: Icons.add_rounded,
            label: 'Add files',
            onPressed: _queue.addFiles,
            primary: true,
          ),
          QueueHeaderAction(
            icon: Icons.folder_open_rounded,
            label: 'Add folder',
            onPressed: canPickFolder ? _queue.addFolder : null,
            disabledReason: 'Folders cannot be picked on this device',
          ),
          QueueHeaderAction(
            icon: Icons.playlist_play_rounded,
            label: 'Load playlist',
            onPressed: _loadPlaylist,
          ),
          QueueHeaderAction(
            icon: Icons.clear_all_rounded,
            label: 'Clear queue',
            onPressed: _clear,
            destructive: true,
          ),
        ];

  @override
  Widget build(BuildContext context) {
    final player = widget.player;
    final router = GoRouter.maybeOf(context);
    // Drops land anywhere on the window: the shell's FileDropHost.
    return Live<Playlist>(
      stream: player.stream.playlist,
      initial: player.state.playback.playlist,
      builder: (context, playlist) {
        final items = playlist.items;
        final selected = _selected?.resolve(items);
        // Remember where the entry is now, for the next change.
        if (selected != null) {
          _selected = EntryRef(items[selected], selected);
        }
        if (_boardShape) return _board(context, playlist);
        // The detail pane follows the selection, else the current entry.
        final shown = selected ?? (playlist.index >= 0 ? playlist.index : null);
        return LayoutBuilder(
          builder: (context, constraints) {
            final gutter = context.layout.gutter;
            final available = constraints.maxWidth - 2 * gutter;
            // With room for three columns, what plays and what comes
            // next stand beside the list and the details.
            // The width follows the window, the column the queue: the
            // header stays put when the first file comes in.
            final three =
                context.layout.isPointer &&
                available >= Breakpoints.threeColumns;
            final content = math.min(
              available,
              three ? Breakpoints.full : Breakpoints.wide,
            );
            // In three columns the list takes the room beyond a detail
            // card at its readable width; a fixed list left the card
            // twice as wide as its values.
            final gap = context.layout.gap;
            final listWidth = three
                ? math.max(
                    _listWidth,
                    content - _nowPlayingWidth - 2 * gap - _detailMax,
                  )
                : _listWidth;
            // The width follows the window, not whether there is a
            // detail yet: the header stays put when the first file
            // comes in.
            final roomy =
                context.layout.isPointer &&
                TwoPane.splitsAt(
                  content,
                  listWidth: listWidth,
                  minDetailWidth: _detailWidth,
                );
            final split = items.isNotEmpty && roomy;
            return PageFrame(
              title: 'Queue',
              scrollable: false,
              maxWidth: three
                  ? Breakpoints.full
                  : roomy
                  ? Breakpoints.wide
                  : Breakpoints.readable,
              actions: queueHeaderButtons(
                context,
                _headerActions(items.isEmpty),
                available: content,
              ),
              body: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ScrollRoom.fixed(child: _summary(playlist)),
                  ScrollRoom.fixed(
                    child: Live<String>(
                      stream: player.stream.playlistPath,
                      initial: player.state.file.playlistPath,
                      builder: (context, path) => path.isEmpty
                          ? const SizedBox.shrink()
                          : PlaylistBanner(
                              path: path,
                              onPrevious: _queue.previousPlaylist,
                              onNext: _queue.nextPlaylist,
                            ),
                    ),
                  ),
                  Expanded(
                    child: items.isEmpty
                        ? QueueEmpty(
                            onAddFiles: _queue.addFiles,
                            onAddFolder: _queue.addFolder,
                            onLoadPlaylist: _loadPlaylist,
                            onBrowseStreams: router == null
                                ? null
                                : () => router.go(Section.stream.path),
                          )
                        : split
                        ? _withNowPlaying(
                            three && items.isNotEmpty,
                            playlist,
                            TwoPane(
                              listWidth: listWidth,
                              minDetailWidth: _detailWidth,
                              list: _list(playlist, selected, split),
                              // A card at its content's height, scrolling
                              // when it does not fit.
                              detail: shown == null
                                  ? null
                                  : Builder(
                                      builder: (context) =>
                                          SingleChildScrollView(
                                            padding: PageEnd.padding(context),
                                            child: Container(
                                              padding: const EdgeInsets.all(
                                                Tokens.s16,
                                              ),
                                              decoration: ShapeDecoration(
                                                color: Tokens.surface,
                                                shape: Tokens.shape(Tokens.rLg),
                                              ),
                                              child: _info(playlist, shown),
                                            ),
                                          ),
                                    ),
                              placeholder: const _DetailPlaceholder(),
                            ),
                          )
                        : _list(playlist, selected, split),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  /// [panes] with the Now playing column, when [three].
  Widget _withNowPlaying(bool three, Playlist playlist, Widget panes) {
    if (!three) return panes;
    return Builder(
      builder: (context) {
        final gap = context.layout.gap;
        // The panes' scroll bar runs in the gap.
        final room = math.min(gap, Tokens.scrollGutter);
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: ScrollRoom(right: room, child: panes),
            ),
            SizedBox(width: gap - room),
            SizedBox(
              // With the page margin's room for its scroll bar.
              width: _nowPlayingWidth + ScrollRoom.of(context),
              child: SingleChildScrollView(
                padding: PageEnd.padding(context),
                child: QueueNowPlaying(
                  player: widget.player,
                  details: widget.details,
                  playlist: playlist,
                  onJump: _queue.play,
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  /// The Now playing column's width.
  static const double _nowPlayingWidth = 320;

  /// The widest the detail card runs beside a three column list.
  static const double _detailMax = 520;

  Widget _summary(Playlist playlist) => ListenableBuilder(
    listenable: Listenable.merge([
      widget.details.details,
      _queue.adding,
      _queue.looking,
    ]),
    builder: (context, _) {
      if (playlist.items.isEmpty &&
          _queue.adding.value == 0 &&
          !_queue.looking.value) {
        return const SizedBox.shrink();
      }
      var known = Duration.zero;
      var unknown = 0;
      for (final m in playlist.items) {
        final d = QueueRowInfo.of(m, widget.details.details.value[m]).duration;
        if (d == null) {
          unknown++;
        } else {
          known += d;
        }
      }
      return QueueSummary(
        count: playlist.items.length,
        known: known,
        unknown: unknown,
        adding: _queue.adding.value,
        looking: _queue.looking.value,
      );
    },
  );

  Widget _list(Playlist playlist, int? selected, bool split) =>
      ListenableBuilder(
        listenable: Listenable.merge([
          widget.details.details,
          widget.details.outcomes,
        ]),
        builder: (context, _) => QueueList(
          playlist: playlist,
          details: widget.details.details.value,
          outcomes: widget.details.outcomes.value,
          controller: _queue,
          selected: selected,
          onSelect: (i) => _select(playlist.items, i),
          onAction: (action, i) => _onAction(action, i, split: split),
          onRemove: _removeAt,
        ),
      );
}

class _DetailPlaceholder extends StatelessWidget {
  const _DetailPlaceholder();

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(Tokens.s24),
      child: Text(
        'Select a track to see its details.',
        style: Tokens.caption,
        textAlign: TextAlign.center,
      ),
    ),
  );
}

/// A queue entry known by identity, with the index it was last seen at to
/// tell duplicates apart.
@immutable
class EntryRef {
  const EntryRef(this.media, this.index);

  final Media media;
  final int index;

  /// Where the entry is in [items] now: at [index] when it is still there,
  /// else its occurrence nearest to [index]; null once it left the queue.
  int? resolve(List<Media> items) {
    if (index < items.length && items[index] == media) return index;
    int? best;
    for (var i = 0; i < items.length; i++) {
      if (items[i] != media) continue;
      if (best == null || (i - index).abs() < (best - index).abs()) best = i;
    }
    return best;
  }
}

/// A queue entry's details on a page of its own (a phone, a touch
/// window), with a back arrow.
class QueueEntryPage extends StatelessWidget {
  const QueueEntryPage({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => EscapeCloses(
    child: Scaffold(
      backgroundColor: Tokens.bg,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(Tokens.s16),
          children: [
            Row(
              children: [
                RoundIconButton(
                  icon: Icons.arrow_back_rounded,
                  tooltip: 'Back',
                  onTap: () => Navigator.of(context).pop(),
                ),
                const SizedBox(width: Tokens.s8),
                Semantics(
                  header: true,
                  namesRoute: true,
                  child: Text('Track', style: Tokens.title),
                ),
              ],
            ),
            const SizedBox(height: Tokens.s16),
            child,
          ],
        ),
      ),
    ),
  );
}
