import 'package:material_ui/material_ui.dart';

import '../../../ui/glyphs.dart';
import '../../../ui/layout/layout.dart';
import '../../../ui/tokens.dart';
import '../../../ui/widgets/focus_ring.dart';
import '../../../ui/widgets/meta_line.dart';
import '../media_server.dart';
import '../stream_actions.dart';
import 'phone_library.dart';
import 'server_cover.dart';

/// The width the tiles of a [FillingGrid] take.
class TileWidth extends InheritedWidget {
  const TileWidth({super.key, required this.width, required super.child});

  final double width;

  @override
  bool updateShouldNotify(TileWidth old) => old.width != width;
}

/// An album as the board draws it: the 168 cover in its 16 corner, the
/// title, the artist and year, the format in mono; under the pointer a
/// play square and a menu over the cover.
class AlbumTile extends StatefulWidget {
  const AlbumTile({
    super.key,
    required this.album,
    required this.format,
    required this.selected,
    required this.onOpen,
    required this.onPlay,
    required this.onAction,
  });

  final ServerAlbum album;
  final ServerFormat? format;
  final bool selected;
  final VoidCallback onOpen;
  final VoidCallback onPlay;
  final ValueChanged<RowAction> onAction;

  static const double size = 168;

  /// The corner of a phone's cover.
  static const double phoneRadius = 20;

  /// The narrowest cover of a phone's two columns.
  static const double phoneSize = 130;

  /// The tile's width where it is: the grid's, which fills its row, or
  /// [size].
  static double widthOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<TileWidth>()?.width ?? size;

  @override
  State<AlbumTile> createState() => _AlbumTileState();
}

class _AlbumTileState extends State<AlbumTile> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final a = widget.album;
    // A phone's tile: the board's 20 corner, the artist alone under the
    // title, the menu on a long press.
    final phone = PhoneTiles.of(context);
    final sub = [
      if (a.artist.isNotEmpty) a.artist,
      if (a.year != null && !phone) '${a.year}',
    ];
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: SizedBox(
        width: AlbumTile.widthOf(context),
        child: Semantics(
          button: true,
          selected: widget.selected,
          label: [a.title, ...sub, ?widget.format?.label].join(', '),
          onTap: widget.onOpen,
          child: GestureDetector(
            onTap: widget.onOpen,
            onSecondaryTapUp: (d) =>
                _menu(context, d.globalPosition & Size.zero),
            onLongPressStart: phone
                ? (d) => _menu(context, d.globalPosition & Size.zero)
                : null,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                // Picked, it stands on a tone of its own.
                if (widget.selected)
                  Positioned(
                    left: -8,
                    top: -8,
                    right: -8,
                    bottom: -8,
                    child: DecoratedBox(
                      decoration: ShapeDecoration(
                        color: Tokens.selected,
                        shape: Tokens.shape(Tokens.rLg),
                      ),
                    ),
                  ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: phone ? 0 : 2,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Stack(
                        children: [
                          SizedBox.square(
                            dimension: AlbumTile.widthOf(context),
                            child: ServerCover(
                              url: a.artUrl,
                              radius: phone
                                  ? AlbumTile.phoneRadius
                                  : Tokens.rMd,
                              seed: a.title,
                            ),
                          ),
                          if (_hover) ...[
                            Positioned(
                              right: 10,
                              bottom: 10,
                              child: _CoverButton(
                                size: 48,
                                radius: 16,
                                glyph: Glyphs.play,
                                glyphSize: 22,
                                tooltip: 'Play',
                                filled: true,
                                onTap: widget.onPlay,
                              ),
                            ),
                            Positioned(
                              right: 10,
                              top: 10,
                              child: Builder(
                                builder: (context) => _CoverButton(
                                  size: 32,
                                  radius: 16,
                                  glyph: Glyphs.more,
                                  glyphSize: 18,
                                  tooltip: 'More',
                                  onTap: () {
                                    _menu(context, menuAnchor(context));
                                  },
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    Text(
                      a.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Tokens.body.copyWith(
                        fontSize: phone ? 14 : 13.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    MetaLine(
                      sub,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Tokens.body.copyWith(
                        fontSize: 12.5,
                        color: Tokens.fgDim,
                      ),
                    ),
                    Text(
                      widget.format?.label ?? '',
                      style: Tokens.numeric.copyWith(
                        fontSize: 11,
                        fontWeight: FontWeight.w500,
                        color: Tokens.fgFaint,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _menu(BuildContext context, Rect at) async {
    final picked = await showStudioMenu<RowAction>(
      context,
      position: at,
      title: widget.album.title,
      items: [for (final a in RowAction.queueActions) a.item],
    );
    if (picked != null) widget.onAction(picked);
  }
}

class _CoverButton extends StatelessWidget {
  const _CoverButton({
    required this.size,
    required this.radius,
    required this.glyph,
    required this.glyphSize,
    required this.tooltip,
    required this.onTap,
    this.filled = false,
  });

  final double size, radius, glyphSize;
  final Glyph glyph;
  final String tooltip;
  final VoidCallback onTap;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final shape = Tokens.shape(radius);
    return Semantics(
      button: true,
      label: tooltip,
      excludeSemantics: true,
      onTap: onTap,
      child: Tooltip(
        message: tooltip,
        child: FocusRing(
          shape: shape,
          child: Material(
            color: filled ? Tokens.accent : Tokens.coverScrim,
            shape: shape,
            child: InkWell(
              onTap: onTap,
              customBorder: shape,
              child: SizedBox.square(
                dimension: size,
                child: Center(
                  child: GlyphIcon(
                    glyph,
                    size: glyphSize,
                    color: filled ? Tokens.onAccent : Tokens.onScrim,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// An artist or a playlist tile: the cover (round for an artist), the
/// name, a line under it.
class NamedTile extends StatelessWidget {
  const NamedTile({
    super.key,
    required this.title,
    required this.artUrl,
    required this.seed,
    required this.onOpen,
    this.subtitle = '',
    this.round = false,
  });

  final String title;
  final String? artUrl;
  final String seed;
  final String subtitle;
  final bool round;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: AlbumTile.widthOf(context),
    child: Semantics(
      button: true,
      label: subtitle.isEmpty ? title : '$title, ${metaSpoken(subtitle)}',
      excludeSemantics: true,
      onTap: onOpen,
      child: InkWell(
        onTap: onOpen,
        customBorder: Tokens.shape(Tokens.rMd),
        child: Column(
          crossAxisAlignment: round
              ? CrossAxisAlignment.center
              : CrossAxisAlignment.start,
          spacing: 2,
          children: [
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: SizedBox.square(
                dimension: AlbumTile.widthOf(context),
                child: ServerCover(
                  url: artUrl,
                  radius: round
                      ? AlbumTile.widthOf(context) / 2
                      : PhoneTiles.of(context)
                      ? AlbumTile.phoneRadius
                      : Tokens.rMd,
                  seed: seed,
                ),
              ),
            ),
            Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Tokens.body.copyWith(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
              ),
            ),
            if (subtitle.isNotEmpty)
              MetaLine.text(
                subtitle,
                maxLines: null,
                overflow: TextOverflow.clip,
                style: Tokens.numeric.copyWith(
                  fontSize: 11,
                  color: Tokens.fgFaint,
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

/// An album as a row: the cover, the title over the artist, the year,
/// the format, the menu.
class AlbumRow extends StatelessWidget {
  const AlbumRow({
    super.key,
    required this.album,
    required this.format,
    required this.selected,
    required this.onOpen,
    required this.onAction,
  });

  final ServerAlbum album;
  final ServerFormat? format;
  final bool selected;
  final VoidCallback onOpen;
  final ValueChanged<RowAction> onAction;

  @override
  Widget build(BuildContext context) {
    final shape = Tokens.shape(Tokens.rSm);
    return Semantics(
      button: true,
      selected: selected,
      label: [album.title, album.artist, ?format?.label].join(', '),
      excludeSemantics: true,
      onTap: onOpen,
      child: Material(
        color: selected ? Tokens.accentWash : Colors.transparent,
        shape: shape,
        child: InkWell(
          onTap: onOpen,
          customBorder: shape,
          child: SizedBox(
            height: 56,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Row(
                spacing: 12,
                children: [
                  SizedBox.square(
                    dimension: 40,
                    child: ServerCover(
                      url: album.artUrl,
                      radius: Tokens.rXs,
                      seed: album.title,
                    ),
                  ),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          album.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Tokens.body.copyWith(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          album.artist,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Tokens.body.copyWith(
                            fontSize: 12.5,
                            color: Tokens.fgDim,
                          ),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(
                    width: 56,
                    child: Text(
                      album.year == null ? '' : '${album.year}',
                      style: Tokens.numeric.copyWith(
                        fontSize: 12,
                        color: Tokens.fgDim,
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 112,
                    child: Text(
                      format?.label ?? '',
                      style: Tokens.numeric.copyWith(
                        fontSize: 11.5,
                        color: Tokens.fgDim,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
