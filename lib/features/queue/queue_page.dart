import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../shell/sections.dart';
import '../../shell/status_notes.dart';
import '../../studio/playback_issues.dart';
import '../../studio/player_scope.dart';
import '../../ui/glyphs.dart';
import '../../ui/layout/layout.dart';
import '../../ui/tokens.dart';
import '../../ui/widgets/studio_popover.dart';
import '../../ui/widgets/escape_closes.dart';
import '../../ui/widgets/studio_snack.dart';
import '../../util/home_folder.dart';
import '../../util/media_import.dart';
import '../../util/media_labels.dart';
import '../../util/reactive.dart';
import '../../util/save_text.dart';
import '../effects/board/fx_parts.dart' show FxIconButton;
import 'queue_controller.dart';
import 'queue_snapshot.dart';
import 'queue_details.dart';
import 'queue_groups.dart';
import 'widgets/queue_board.dart';
import 'widgets/queue_table.dart';
import 'widgets/queue_empty.dart';
import 'widgets/queue_entry_info.dart';
import 'widgets/queue_header.dart';
import 'widgets/queue_list.dart';
import 'widgets/queue_phone.dart';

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
          _say(
            savesToFile
                ? 'Saved ${_tracks(picked.length)} as a playlist'
                : 'Copied ${_tracks(picked.length)} as a playlist',
          );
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
            final total = _length(items, details).$1;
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
                  onAddMenu: _openAddMenu,
                  onMore: _openMore,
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
                          groupHeader: (g) => _groupHeader(g, items, details),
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

  Widget _groupHeader(
    QueueGroup g,
    List<Media> items,
    Map<Media, LoadedDetails> details,
  ) {
    final playlist = g.source == QueueSource.playlist;
    return QueueGroupHeader(
      group: g,
      total: _length(items.sublist(g.start, g.end), details).$1,
      onPrevious: playlist
          ? () => _otherPlaylist(
              _queue.previousPlaylist,
              'This is the first playlist',
            )
          : null,
      onNext: playlist
          ? () =>
                _otherPlaylist(_queue.nextPlaylist, 'This is the last playlist')
          : null,
      onMenu: (at) => _groupMenu(g, at),
    );
  }

  /// Goes to another playlist, or says there is [none] that way.
  Future<void> _otherPlaylist(Future<bool?> Function() go, String none) async {
    if (await go() == false && mounted) _say(none);
  }

  /// How long [items] play, and how many have no known length.
  (Duration, int) _length(
    Iterable<Media> items,
    Map<Media, LoadedDetails> details,
  ) {
    var known = Duration.zero;
    var unknown = 0;
    for (final m in items) {
      final d = QueueRowInfo.of(m, details[m]).duration;
      d == null ? unknown++ : known += d;
    }
    return (known, unknown);
  }

  Future<void> _openAddMenu(Offset at) async {
    final way = await showAddMenu(context, at, canFolder: canPickFolder);
    if (way != null) await _add(way);
  }

  Future<void> _openMore(Offset at) async {
    final items = widget.player.state.playback.playlist.items;
    final picked = await showQueueMoreMenu(
      context,
      at,
      anyFailed: failedIn(items, widget.details.outcomes.value) > 0,
      empty: items.isEmpty,
    );
    if (picked != null) await _more(picked);
  }

  /// The search is open under the title (a phone).
  bool _finding = false;

  /// The queue on a phone, a tablet or a narrow window: the same ways to
  /// add, find, group, pick and clean up as the desktop's table, on rows
  /// for a finger.
  Widget _column(BuildContext context, Playlist playlist) {
    final items = playlist.items;
    final tap = context.layout.minTap;
    final router = GoRouter.maybeOf(context);
    return UrlEntry(
      onAdd: _queue.addUrl,
      child: ListenableBuilder(
        listenable: Listenable.merge([
          widget.details.details,
          widget.details.outcomes,
          _find,
          _queue.adding,
          _queue.looking,
        ]),
        builder: (context, _) {
          final details = widget.details.details.value;
          final outcomes = widget.details.outcomes.value;
          final (known, unknown) = _length(items, details);
          final busy = _queue.adding.value > 0 || _queue.looking.value;
          final finding = _finding && items.isNotEmpty;
          return PageFrame(
            title: 'Queue',
            scrollable: false,
            actions: [
              if (items.isNotEmpty)
                FxIconButton(
                  glyph: Glyphs.search,
                  tooltip: finding ? 'Close the search' : 'Find in queue',
                  size: tap,
                  selected: finding,
                  color: finding ? Tokens.onAccentContainer : null,
                  fill: finding ? Tokens.accentContainer : null,
                  onTap: () {
                    setState(() => _finding = !finding);
                    if (finding) {
                      _find.clear();
                    } else {
                      _findFocus.requestFocus();
                    }
                  },
                ),
              if (items.isNotEmpty)
                Builder(
                  builder: (context) => FxIconButton(
                    glyph: Glyphs.moreV,
                    tooltip: 'More',
                    size: tap,
                    onTap: () => _openMore(belowBox(context)),
                  ),
                ),
              const SizedBox(width: 4),
              QueueAddButton(popover: _addUrl, onMenu: _openAddMenu),
            ],
            bottom: items.isEmpty && !busy
                ? null
                : Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: 10,
                      children: [
                        QueuePhoneSummary(
                          count: items.length,
                          known: known,
                          unknown: unknown,
                          failed: failedIn(items, outcomes),
                          adding: _queue.adding.value,
                          looking: _queue.looking.value,
                        ),
                        if (finding)
                          QueueFindField(
                            controller: _find,
                            focus: _findFocus,
                            width: double.infinity,
                          ),
                      ],
                    ),
                  ),
            body: items.isEmpty
                ? QueueEmpty(
                    onAddFiles: _queue.addFiles,
                    onAddFolder: _queue.addFolder,
                    onLoadPlaylist: _loadPlaylist,
                    onBrowseStreams: router == null
                        ? null
                        : () => router.go(Section.stream.path),
                  )
                : QueueList(
                    filter: finding ? _find.text : '',
                    groups: groupsOf(
                      items,
                      playlistPath: widget.player.state.file.playlistPath,
                      home: homeFolder(),
                    ),
                    groupHeader: (g) => _groupHeader(g, items, details),
                    playlist: playlist,
                    details: details,
                    outcomes: outcomes,
                    controller: _queue,
                    selected: _selected?.resolve(items),
                    onSelect: (i) => _select(items, i),
                    onAction: (a, i) => _onAction(a, i, split: false),
                    onRemove: _removeAt,
                    onBulk: _bulk,
                  ),
          );
        },
      ),
    );
  }

  Future<void> _groupMenu(QueueGroup g, Offset at) async {
    final picked = await showStudioMenu<int>(
      context,
      position: at,
      title: g.title,
      items: [
        StudioMenuItem(
          value: 0,
          label: savesToFile ? 'Save as playlist' : 'Copy as playlist',
          icon: Icons.playlist_add_rounded,
        ),
        const StudioMenuItem(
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
      case QueueAction.select:
        // The list picks it itself.
        break;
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

  @override
  Widget build(BuildContext context) {
    final player = widget.player;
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
        return _column(context, playlist);
      },
    );
  }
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
                FxIconButton(
                  glyph: Glyphs.back,
                  tooltip: 'Back',
                  size: context.layout.minTap,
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
