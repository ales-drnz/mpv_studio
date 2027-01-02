import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../../../shell/ui_memory.dart';
import '../../../ui/layout/layout.dart';
import '../../../ui/tokens.dart';
import '../../../ui/undo.dart' show isEditingText;
import '../favorites_controller.dart';
import '../media_server.dart';
import '../stream_actions.dart';
import '../widgets/stream_form.dart' show CentredSignIn;
import 'board_view.dart';
import 'library_source.dart';
import 'phone_sources.dart';
import 'server_board.dart';
import 'server_library_state.dart';
import 'server_library_tab.dart';
import 'sources_column.dart';

/// The Library on a desktop, as the design board draws it: a column of
/// sources (the Lab; each server with its connection, its views
/// and their counts under the open one; the share), and beside it what the
/// source holds: its library, its sign in, the share, the Lab.
class LibraryBoard extends StatefulWidget {
  const LibraryBoard({
    super.key,
    required this.jellyfin,
    required this.plex,
    required this.actions,
    required this.favorites,
    required this.samba,
    required this.lab,
    this.sambaPlace,
    this.onManage,
    this.requested,
    this.request,
    this.stacked = false,
  });

  /// A tablet, or a window without the transport bar: one column, as on a
  /// phone, which is always so.
  final bool stacked;

  /// The source a route asked for (`/stream?tab=plex`), opened on [request].
  final LibrarySource? requested;

  /// The navigation that asked for [requested]: a new one opens it again
  /// on the page that stays alive.
  final Object? request;

  final MediaServer jellyfin;
  final MediaServer plex;
  final StreamActions actions;
  final FavoritesController favorites;

  /// The share's page.
  final Widget samba;

  /// The Lab's page, [stacked] in one column or as a board; a new
  /// [urlRequest] puts the focus in its address field.
  final Widget Function({required bool stacked, Object? urlRequest}) lab;

  /// Where the share is ("smb://nas/music"), for its row.
  final Future<String?> Function()? sambaPlace;

  /// Opens a server's settings.
  final ValueChanged<MediaServer>? onManage;

  @override
  State<LibraryBoard> createState() => _LibraryBoardState();
}

class _LibraryBoardState extends State<LibraryBoard> {
  late LibrarySource _source =
      widget.requested ??
      LibrarySource.values.asNameMap()[UiMemory.recall<String>(
        context,
        'librarySource',
      )] ??
      LibrarySource.jellyfin;

  @override
  void didUpdateWidget(LibraryBoard old) {
    super.didUpdateWidget(old);
    final asked = widget.requested;
    if (asked != null && !identical(widget.request, old.request)) {
      _open(asked);
    }
  }

  late final Map<LibrarySource, BoardView> _views = {
    for (final s in LibrarySource.servers)
      s:
          BoardView.values.asNameMap()[UiMemory.recall<String>(
            context,
            'libraryView.${s.name}',
          )] ??
          BoardView.albums,
  };

  late final _states = {
    LibrarySource.jellyfin: ServerLibraryState(widget.jellyfin)..start(),
    LibrarySource.plex: ServerLibraryState(widget.plex)..start(),
  };

  late final Future<String?> _sambaPlace =
      widget.sambaPlace?.call() ?? Future.value();

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onKey);
  }

  /// The last Ctrl+U, a new object for each.
  Object? _urlRequest;

  /// Ctrl+U (Cmd+U) goes to the Lab's address field while the Library shows
  /// and no text is being edited.
  bool _onKey(KeyEvent e) {
    if (e is! KeyDownEvent || e.logicalKey != LogicalKeyboardKey.keyU) {
      return false;
    }
    final k = HardwareKeyboard.instance;
    final apple =
        defaultTargetPlatform == TargetPlatform.macOS ||
        defaultTargetPlatform == TargetPlatform.iOS;
    if (!(apple ? k.isMetaPressed : k.isControlPressed) ||
        k.isShiftPressed ||
        k.isAltPressed ||
        !mounted ||
        !TickerMode.valuesOf(context).enabled ||
        isEditingText()) {
      return false;
    }
    _urlRequest = Object();
    _open(LibrarySource.lab);
    return true;
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    for (final s in _states.values) {
      s.dispose();
    }
    super.dispose();
  }

  MediaServer? _serverOf(LibrarySource s) => switch (s) {
    LibrarySource.jellyfin => widget.jellyfin,
    LibrarySource.plex => widget.plex,
    _ => null,
  };

  void _open(LibrarySource s, [BoardView? view]) {
    setState(() {
      _source = s;
      if (view != null) _views[s] = view;
    });
    UiMemory.keep(context, 'librarySource', s.name);
    if (view != null) {
      UiMemory.keep(context, 'libraryView.${s.name}', view.name);
    }
  }

  Future<void> _addSource(Rect at) async {
    final picked = await showStudioMenu<LibrarySource>(
      context,
      position: at,
      title: 'Add source',
      items: [
        for (final s in LibrarySource.servers)
          StudioMenuItem(
            value: s,
            label: _serverOf(s)!.name,
            icon: Icons.dns_outlined,
            enabled: !_serverOf(s)!.isConnected,
          ),
        const StudioMenuItem(
          value: LibrarySource.samba,
          label: 'Samba share',
          icon: Icons.folder_outlined,
        ),
      ],
    );
    if (picked != null) _open(picked);
  }

  /// The narrowest room for the Lab's board; under it, one column.
  static const double _labWidth = 1000;

  /// Whether the Lab was opened: from then on it stays alive, so a live
  /// signal keeps playing while another source shows.
  bool _labOpened = false;

  /// The source on screen, over the Lab once that was opened.
  Widget _pages() {
    final lab = _source == LibrarySource.lab;
    _labOpened |= lab;
    return Stack(
      fit: StackFit.expand,
      children: [
        if (!lab) _content(),
        if (_labOpened)
          Offstage(
            key: const ValueKey('library-lab'),
            offstage: !lab,
            child: TickerMode(
              enabled: lab,
              child: ExcludeFocus(
                excluding: !lab,
                child: LayoutBuilder(
                  builder: (context, page) => widget.lab(
                    stacked: _phone || page.maxWidth < _labWidth,
                    urlRequest: _urlRequest,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _content() {
    final server = _serverOf(_source);
    if (server != null) {
      final state = _states[_source]!;
      // A signed-out server's panel holds only its sign in: centred there.
      return CentredSignIn(
        child: ServerLibraryTab(
          key: ValueKey(_source),
          server: server,
          actions: widget.actions,
          favorites: widget.favorites,
          // The card off the page's sides, as the row of sources above it.
          signInPadding: EdgeInsets.symmetric(horizontal: _side),
          onSession: (_) {
            state.restart();
            setState(() {});
          },
          browser: (signOut, expired) => ServerBoard(
            server: server,
            state: state,
            actions: widget.actions,
            favorites: widget.favorites,
            view: _views[_source]!,
            phone: _phone,
            sources: _phone ? _phoneSources() : null,
            onView: (v) => _open(_source, v),
            onSignOut: signOut,
            onSessionExpired: expired,
            onManage: widget.onManage == null
                ? null
                : () => widget.onManage!(server),
          ),
        ),
      );
    }
    return switch (_source) {
      // The share's browser inset as the URL page is, off the divider.
      // The right side's room is the folder list's scroll bar's.
      LibrarySource.samba => Padding(
        padding: EdgeInsets.fromLTRB(_side, 12, _side - _room, 0),
        child: ScrollRoom(
          right: _room,
          child: CentredSignIn(child: widget.samba),
        ),
      ),
      _ => const SizedBox.shrink(),
    };
  }

  /// The board's single column, the sources a row of chips, as many
  /// covers across as the page holds.
  bool get _phone => widget.stacked || context.layout.isCompact;

  /// The page's side margin.
  double get _side => _phone ? 16 : 24;

  /// The part of the right margin a scrolling page keeps for its bar
  /// (see ScrollRoom).
  static const double _room = Tokens.scrollGutter;

  Widget _phoneSources() => PhoneSources(
    source: _source,
    states: _states,
    onOpen: _open,
    onAdd: _addSource,
  );

  /// A phone's page: a signed-in server draws the row of sources in its
  /// own head, under the search; the rest have it on top.
  Widget _phonePage() {
    final server = _serverOf(_source);
    final own = server != null && server.isConnected;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!own) _phoneSources(),
        Expanded(key: const ValueKey('library-content'), child: _pages()),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_phone) return _phonePage();
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SourcesColumn(
          source: _source,
          view: _views[_source],
          states: _states,
          sambaPlace: _sambaPlace,
          onOpen: _open,
          onAdd: _addSource,
        ),
        Expanded(child: _pages()),
      ],
    );
  }
}
