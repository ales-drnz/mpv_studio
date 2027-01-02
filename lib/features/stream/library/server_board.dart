import 'package:material_ui/material_ui.dart';

import '../../../shell/ui_memory.dart';
import '../../../ui/widgets/studio_snack.dart';
import '../favorites_controller.dart';
import '../media_server.dart';
import '../stream_actions.dart';
import 'account_chip.dart';
import 'board_chips.dart';
import 'board_toolbar.dart';
import 'board_view.dart';
import 'filter_row.dart';
import 'library_browse.dart';
import 'phone_server_board.dart';
import 'server_content.dart';
import 'server_library_state.dart';
import 'server_playback.dart';
import 'server_quality.dart';
import 'stream_options.dart';

/// A signed-in library on a desktop, as the design board draws it: a 64
/// high toolbar (where you are and how many, the search, the order, grid
/// or rows, the quality, the account), a row of quick filters, then the
/// albums as a grid of 168 covers or as rows; the songs, the artists, the
/// playlists and the favourites in their own views.
class ServerBoard extends StatefulWidget {
  const ServerBoard({
    super.key,
    required this.server,
    required this.state,
    required this.actions,
    required this.favorites,
    required this.view,
    required this.onSignOut,
    required this.onSessionExpired,
    this.onManage,
    this.phone = false,
    this.sources,
    this.onView,
  });

  /// A phone's library, as the board draws it: the search pill with the
  /// server, [sources], the views, the head over two columns of covers.
  final bool phone;

  /// The row of sources a phone shows under the search.
  final Widget? sources;

  /// Opens another view (the phone's row of views).
  final ValueChanged<BoardView>? onView;

  final MediaServer server;
  final ServerLibraryState state;
  final StreamActions actions;
  final FavoritesController favorites;
  final BoardView view;
  final VoidCallback onSignOut;
  final VoidCallback onSessionExpired;

  /// Opens the server's settings.
  final VoidCallback? onManage;

  @override
  State<ServerBoard> createState() => _ServerBoardState();
}

class _ServerBoardState extends State<ServerBoard> {
  final _search = TextEditingController();
  bool _grid = true;

  late final _browse = LibraryBrowse(
    server: widget.server,
    state: widget.state,
    view: widget.view,
    onExpired: _onExpired,
  );

  /// The quality the user chose for this server last, else the default.
  late StreamOptions _options = _keptOptions;

  StreamOptions get _keptOptions => ServerQuality.read(
    widget.server.kind,
    UiMemory.recall<String>(context, ServerQuality.key(widget.server.kind)),
  );

  /// Settings changed the quality of a server.
  void _onQuality() => setState(() => _options = _keptOptions);

  void _setOptions(StreamOptions o) {
    setState(() => _options = o);
    UiMemory.keep(
      context,
      ServerQuality.key(widget.server.kind),
      encodeStreamOptions(o),
    );
  }

  void _setGrid(bool grid) => setState(() => _grid = grid);

  MediaServer get _server => widget.server;

  void _onFailure(Object error) {
    if (!mounted) return;
    final kind = _server.classify(error);
    if (kind == FailureKind.auth) {
      widget.onSessionExpired();
      return;
    }
    showStudioSnack(
      context,
      describeFailure(kind, error),
      replace: false,
      tone: ToastTone.error,
    );
  }

  /// After the frame: a reading can fail while the lists build.
  void _onExpired() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted) widget.onSessionExpired();
  });

  void _onBrowse() => setState(() {});

  @override
  void initState() {
    super.initState();
    ServerQuality.changed.addListener(_onQuality);
    _browse.addListener(_onBrowse);
  }

  @override
  void didUpdateWidget(ServerBoard old) {
    super.didUpdateWidget(old);
    _browse
      ..attach(widget.server, widget.state)
      ..view = widget.view;
  }

  @override
  void dispose() {
    ServerQuality.changed.removeListener(_onQuality);
    _browse.dispose();
    _search.dispose();
    super.dispose();
  }

  String get _hostName {
    final host = _server.host;
    if (host == null) return _server.name;
    final uri = Uri.tryParse(host);
    final h = uri?.host ?? host;
    return widget.state.info?.serverName ?? (h.isEmpty ? host : h);
  }

  @override
  Widget build(BuildContext context) {
    final view = _browse.view;
    // The library's total, not the search's: none while a search shows.
    final count = _browse.query.isEmpty
        ? view.countIn(widget.state.counts)
        : null;
    final content = ServerContent(
      browse: _browse,
      state: widget.state,
      playback: ServerPlayback(
        server: _server,
        actions: widget.actions,
        favorites: widget.favorites,
        options: _options,
        onFailure: _onFailure,
      ),
      grid: _grid,
      phone: widget.phone,
      onSessionExpired: widget.onSessionExpired,
    );
    if (widget.phone) {
      return PhoneServerBoard(
        browse: _browse,
        server: _server,
        state: widget.state,
        search: _search,
        name: _hostName,
        count: count,
        options: _options,
        onOptions: _setOptions,
        grid: _grid,
        onGrid: _setGrid,
        onSignOut: widget.onSignOut,
        onManage: widget.onManage,
        sources: widget.sources,
        onView: widget.onView,
        content: content,
      );
    }
    final albums = view == BoardView.albums || view == BoardView.recent;
    final up = _browse.canGoUp;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        BoardToolbar(
          crumbs: [
            _server.name,
            view.label,
            ?_browse.artist?.name ?? _browse.playlist?.name,
          ],
          count: up ? null : count,
          onBack: up ? _browse.up : null,
          search: _search,
          searchHint: 'Search $_hostName',
          onSearch: (text) => _browse.search(text, albumCovers: false),
          trailing: [
            if (view == BoardView.albums)
              SortDropdown(
                value: _browse.sort,
                onChanged: (s) => _browse.sort = s,
              ),
            if (albums) GridRowsToggle(grid: _grid, onChanged: _setGrid),
            QualityChip(
              server: _server,
              options: _options,
              onChanged: _setOptions,
            ),
            AccountChip(
              server: _server,
              state: widget.state,
              name: _hostName,
              quality: describeStreamOptions(_options),
              onManage: widget.onManage,
              onSignOut: widget.onSignOut,
            ),
          ],
        ),
        if (albums)
          // The count the filters keep is known once the albums load.
          ListenableBuilder(
            listenable: _browse.albums,
            builder: (context, _) => FilterRow(
              lossless: _browse.lossless,
              hiRes: _browse.hiRes,
              favourites: _browse.favouritesOnly,
              genre: _browse.genre,
              year: _browse.year,
              server: _server,
              onLossless: (v) => _browse.lossless = v,
              onHiRes: (v) => _browse.hiRes = v,
              onFavourites: (v) => _browse.favouritesOnly = v,
              onGenre: (g) => _browse.genre = g,
              onYear: (y) => _browse.year = y,
              onFailure: _onFailure,
              summary: _browse.summary,
            ),
          ),
        Expanded(child: content),
      ],
    );
  }
}
