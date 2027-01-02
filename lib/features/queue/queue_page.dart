import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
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
import '../../ui/widgets/studio_snack.dart';
import '../../util/home_folder.dart';
import '../../util/media_import.dart';
import '../../util/media_labels.dart';
import '../../util/reactive.dart';
import '../effects/board/fx_parts.dart' show FxIconButton;
import 'entry_ref.dart';
import 'queue_controller.dart';
import 'queue_details.dart';
import 'queue_edits.dart';
import 'queue_groups.dart';
import 'queue_totals.dart';
import 'widgets/queue_board.dart';
import 'widgets/queue_empty.dart';
import 'widgets/queue_entry_info.dart';
import 'widgets/queue_entry_page.dart';
import 'widgets/queue_header.dart';
import 'widgets/queue_list.dart';
import 'widgets/queue_menus.dart';
import 'widgets/queue_phone.dart';
import 'widgets/queue_table.dart';

export 'widgets/queue_entry_page.dart';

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
  late final _edits = QueueEdits(
    queue: _queue,
    details: widget.details,
    say: _say,
    namesQueue: () => _boardShape,
  )..addListener(_onSelected);

  void _onSelected() => setState(() {});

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
      _edits.queue = _queue = _controller();
    }
    _edits.details = widget.details;
  }

  @override
  void dispose() {
    _edits.dispose();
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

  Future<void> _more(QueueMore action) => switch (action) {
    QueueMore.removeFailed => _edits.removeFailed(),
    QueueMore.removeDuplicates => _edits.removeDuplicates(),
    QueueMore.shuffleOnce => _edits.shuffleOnce(),
    QueueMore.clear => _edits.clear(),
  };

  Future<void> _add(QueueAddWay way) async {
    switch (way) {
      case QueueAddWay.files:
        await _queue.addFiles();
      case QueueAddWay.folder:
        await _queue.addFolder();
      case QueueAddWay.url:
        _addUrl.open();
      case QueueAddWay.playlist:
        await _edits.loadPlaylist();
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
            final total = lengthOf(items, details).$1;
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
                      ? _empty()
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
                          selected: _edits.selectedIn(items),
                          onSelect: (i) => _edits.select(items, i),
                          onAction: (a, i) => _onAction(a, i, split: true),
                          onRemove: _edits.removeAt,
                          onPicked: _onPicked,
                          onBulk: _edits.bulk,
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
      total: lengthOf(items.sublist(g.start, g.end), details).$1,
      onPrevious: playlist ? _edits.previousPlaylist : null,
      onNext: playlist ? _edits.nextPlaylist : null,
      onMenu: (at) => _groupMenu(g, at),
    );
  }

  /// The ways to fill an empty queue.
  Widget _empty() {
    final router = GoRouter.maybeOf(context);
    return QueueEmpty(
      onAddFiles: _queue.addFiles,
      onAddFolder: _queue.addFolder,
      onLoadPlaylist: _edits.loadPlaylist,
      onBrowseStreams: router == null
          ? null
          : () => router.go(Section.stream.path),
    );
  }

  Future<void> _openAddMenu(Rect at) async {
    final way = await showAddMenu(context, at, canFolder: canPickFolder);
    if (way != null) await _add(way);
  }

  Future<void> _openMore(Rect at) async {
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
          final (known, unknown) = lengthOf(items, details);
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
                    onTap: () => _openMore(menuAnchor(context)),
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
                ? _empty()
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
                    selected: _edits.selectedIn(items),
                    onSelect: (i) => _edits.select(items, i),
                    onAction: (a, i) => _onAction(a, i, split: false),
                    onRemove: _edits.removeAt,
                    onBulk: _edits.bulk,
                  ),
          );
        },
      ),
    );
  }

  Future<void> _groupMenu(QueueGroup g, Rect at) async {
    final picked = await showQueueGroupMenu(context, g, at);
    switch (picked) {
      case QueueGroupAction.savePlaylist:
        await _edits.saveGroup(g);
      case QueueGroupAction.remove:
        await _edits.removeGroup(g);
      case null:
        break;
    }
  }

  void _toast(String message) {
    showStudioSnack(context, message, duration: const Duration(seconds: 3));
  }

  Future<void> _copy(Media media) async {
    await Clipboard.setData(ClipboardData(text: shareableLocation(media)));
    if (mounted) _toast('Location copied');
  }

  Future<void> _showInfo(int index, {required bool split}) async {
    final items = widget.player.state.playback.playlist.items;
    if (index >= items.length) return;
    if (split) {
      _edits.select(items, index);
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
        await _edits.removeAt(index);
    }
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
        // Follows the selected entry through each change, shown or not.
        _edits.selectedIn(playlist.items);
        if (_boardShape) return _board(context, playlist);
        return _column(context, playlist);
      },
    );
  }
}
