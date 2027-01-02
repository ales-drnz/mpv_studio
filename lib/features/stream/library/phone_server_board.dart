import 'package:material_ui/material_ui.dart';

import '../../../ui/glyphs.dart';
import '../../../ui/layout/layout.dart';
import '../../../ui/tokens.dart';
import '../../now_playing/phone/phone_now_playing.dart' show PhoneIconButton;
import '../media_server.dart';
import 'account_chip.dart';
import 'board_chips.dart';
import 'board_view.dart';
import 'library_browse.dart';
import 'phone_library.dart';
import 'server_library_state.dart';
import 'stream_options.dart';

/// A signed-in library on a phone, as the board draws it: the search pill
/// with the server, [sources], the views, then the head over [content].
class PhoneServerBoard extends StatelessWidget {
  const PhoneServerBoard({
    super.key,
    required this.browse,
    required this.server,
    required this.state,
    required this.search,
    required this.name,
    required this.count,
    required this.options,
    required this.onOptions,
    required this.grid,
    required this.onGrid,
    required this.onSignOut,
    required this.content,
    this.sources,
    this.onView,
    this.onManage,
  });

  final LibraryBrowse browse;
  final MediaServer server;
  final ServerLibraryState state;
  final TextEditingController search;

  /// What the server calls itself.
  final String name;

  /// How many items the view holds, when known.
  final int? count;
  final StreamOptions options;
  final ValueChanged<StreamOptions> onOptions;
  final bool grid;
  final ValueChanged<bool> onGrid;
  final VoidCallback onSignOut;
  final Widget content;
  final Widget? sources;
  final ValueChanged<BoardView>? onView;
  final VoidCallback? onManage;

  /// The views the row offers: Recently added is the albums' order.
  static const _views = [
    BoardView.songs,
    BoardView.albums,
    BoardView.artists,
    BoardView.playlists,
    BoardView.favourites,
  ];

  @override
  Widget build(BuildContext context) {
    final view = browse.view;
    final albums = view == BoardView.albums || view == BoardView.recent;
    final shown = view == BoardView.recent ? BoardView.albums : view;
    return PhoneTiles(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: PhoneSearchBar(
              controller: search,
              onChanged: (text) => browse.search(text, albumCovers: true),
              hint: 'Search library',
              trailing: AccountChip(
                server: server,
                state: state,
                name: name,
                quality: describeStreamOptions(options),
                onManage: onManage,
                onSignOut: onSignOut,
                trigger: (open, toggle) => PhoneServerPill(
                  name: name,
                  dot: state.unreachable ? Tokens.red : Tokens.green,
                  open: open,
                  onTap: toggle,
                ),
              ),
            ),
          ),
          ?sources,
          PhoneChipRow(
            spacing: 4,
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
            children: [
              for (final v in _views)
                PhoneViewTab(
                  label: v.label,
                  on: v == shown,
                  onTap: () => onView?.call(v),
                ),
            ],
          ),
          PhoneLibraryHead(
            title:
                browse.artist?.name ??
                browse.playlist?.name ??
                (albums ? browse.albumSort.label : view.label),
            count: browse.canGoUp ? null : count,
            back: browse.canGoUp
                ? PhoneIconButton(
                    glyph: Glyphs.back,
                    tooltip: 'Back',
                    diameter: 40,
                    onTap: browse.up,
                  )
                : null,
            actions: [
              if (view == BoardView.albums)
                Builder(
                  builder: (context) => PhoneIconButton(
                    glyph: Glyphs.sort,
                    tooltip: 'Order: ${browse.sort.label}',
                    diameter: 40,
                    color: Tokens.fgDim,
                    onTap: () async {
                      final picked = await pickAlbumSort(
                        context,
                        menuAnchor(context),
                        browse.sort,
                      );
                      if (picked != null) browse.sort = picked;
                    },
                  ),
                ),
              StreamOptionsButton(
                name: server.name,
                protocols: server.protocols,
                options: options,
                onChanged: onOptions,
                trigger: (open, toggle) => PhoneIconButton(
                  glyph: Glyphs.hd,
                  tooltip: 'Quality: ${describeStreamOptions(options)}',
                  diameter: 40,
                  color: open ? Tokens.accent : Tokens.fgDim,
                  onTap: toggle,
                ),
              ),
              if (albums)
                PhoneIconButton(
                  glyph: grid ? Glyphs.grid : Glyphs.rows,
                  tooltip: grid ? 'Show as rows' : 'Show as a grid',
                  diameter: 40,
                  color: Tokens.fgDim,
                  onTap: () => onGrid(!grid),
                ),
            ],
          ),
          Expanded(child: content),
        ],
      ),
    );
  }
}
