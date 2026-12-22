import 'dart:async';

import 'package:flutter/material.dart';

import '../../../ui/glyphs.dart';
import '../../../ui/layout/layout.dart';
import '../../../ui/tokens.dart';
import '../../../ui/widgets/button_group.dart';
import '../../../ui/widgets/focus_ring.dart';
import '../../../ui/widgets/studio_popover.dart';
import '../media_server.dart';
import 'server_state.dart';
import 'stream_options.dart';
import '../../../ui/widgets/meta_line.dart';

/// A toolbar too narrow for its labels: the order and the quality show
/// their glyphs alone.
class NarrowToolbar extends InheritedWidget {
  const NarrowToolbar({super.key, required super.child});

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<NarrowToolbar>() != null;

  @override
  bool updateShouldNotify(NarrowToolbar old) => false;
}

/// The toolbar's order: a tonal pill with the sort glyph, the order and
/// a chevron, its choices in a menu.
class SortDropdown extends StatelessWidget {
  const SortDropdown({super.key, required this.value, required this.onChanged});

  final AlbumSort value;
  final ValueChanged<AlbumSort> onChanged;

  @override
  Widget build(BuildContext context) => _TonalPill(
    glyph: Glyphs.sort,
    label: NarrowToolbar.of(context) ? null : value.label,
    semantics: 'Order: ${value.label}',
    onTap: (at) async {
      final picked = await showStudioMenu<AlbumSort>(
        context,
        position: at,
        title: 'Order',
        items: [
          for (final s in AlbumSort.values)
            StudioMenuItem(
              value: s,
              label: s.label,
              icon: s == value ? Icons.check_rounded : null,
            ),
        ],
      );
      if (picked != null) onChanged(picked);
    },
  );
}

class _TonalPill extends StatelessWidget {
  const _TonalPill({
    required this.glyph,
    required this.label,
    required this.semantics,
    required this.onTap,
  });

  final Glyph glyph;

  /// Null on a narrow toolbar: the glyph and the chevron alone.
  final String? label;
  final String semantics;
  final void Function(Offset at) onTap;

  @override
  Widget build(BuildContext context) {
    final fg = Tokens.onTonal;
    void tap() {
      final box = context.findRenderObject() as RenderBox?;
      onTap(
        box?.localToGlobal(box.size.bottomLeft(Offset.zero)) ?? Offset.zero,
      );
    }

    return Semantics(
      button: true,
      label: semantics,
      excludeSemantics: true,
      onTap: tap,
      child: FocusRing(
        shape: Tokens.pill,
        child: Material(
          color: Tokens.tonal,
          shape: Tokens.pill,
          child: InkWell(
            onTap: tap,
            customBorder: Tokens.pill,
            child: Container(
              height: 36,
              padding: const EdgeInsets.only(left: 12, right: 10),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 6,
                children: [
                  GlyphIcon(glyph, size: 18, color: fg),
                  if (label case final label?)
                    Text(
                      label,
                      style: Tokens.label.copyWith(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: fg,
                      ),
                    ),
                  GlyphIcon(Glyphs.chevronDown, size: 16, color: fg),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Grid or rows: two connected 40 by 36 segments, the one shown in the
/// accent.
class GridRowsToggle extends StatelessWidget {
  const GridRowsToggle({
    super.key,
    required this.grid,
    required this.onChanged,
  });

  final bool grid;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    Widget seg(bool forGrid) {
      final on = grid == forGrid;
      final shape = on
          ? Tokens.pill
          : connectedSegmentShape(first: forGrid, last: !forGrid, outer: 18);
      return Semantics(
        button: true,
        selected: on,
        inMutuallyExclusiveGroup: true,
        label: forGrid ? 'Grid' : 'Rows',
        excludeSemantics: true,
        onTap: () => onChanged(forGrid),
        child: Tooltip(
          message: forGrid ? 'Grid' : 'Rows',
          child: FocusRing(
            shape: shape,
            child: Material(
              color: on ? Tokens.accent : Tokens.tonal,
              shape: shape,
              child: InkWell(
                onTap: () => onChanged(forGrid),
                customBorder: shape,
                child: SizedBox(
                  width: 40,
                  height: 36,
                  child: Center(
                    child: GlyphIcon(
                      forGrid ? Glyphs.grid : Glyphs.rows,
                      size: 18,
                      color: on ? Tokens.onAccent : Tokens.onTonal,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 2,
      children: [seg(true), seg(false)],
    );
  }
}

/// An outlined chip of the toolbar, 36 high in its 12 corner; filled in
/// the accent while its popover shows.
class _OutlinedChip extends StatelessWidget {
  const _OutlinedChip({
    required this.children,
    required this.semantics,
    required this.onTap,
    this.open = false,
  });

  final List<Widget> children;
  final String semantics;
  final VoidCallback onTap;
  final bool open;

  @override
  Widget build(BuildContext context) {
    final shape = Tokens.shape(
      Tokens.rSm,
      side: BorderSide(color: open ? Tokens.accent : Tokens.line2),
    );
    return Semantics(
      button: true,
      expanded: open,
      label: semantics,
      excludeSemantics: true,
      onTap: onTap,
      child: FocusRing(
        shape: Tokens.shape(Tokens.rSm),
        child: Material(
          color: open ? Tokens.accent : Colors.transparent,
          shape: shape,
          child: InkWell(
            onTap: onTap,
            customBorder: shape,
            child: Container(
              height: 36,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: IconTheme.merge(
                data: IconThemeData(color: open ? Tokens.onAccent : Tokens.fg),
                child: DefaultTextStyle.merge(
                  style: Tokens.label.copyWith(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: open ? Tokens.onAccent : Tokens.fg,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 7,
                    children: children,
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

/// The quality of the next tracks played: "Direct" or the transcode, its
/// choices in a popover.
class QualityChip extends StatelessWidget {
  const QualityChip({
    super.key,
    required this.server,
    required this.options,
    required this.onChanged,
  });

  final MediaServer server;
  final StreamOptions options;
  final ValueChanged<StreamOptions> onChanged;

  static String labelOf(StreamOptions o) => o.transcodes
      ? '${o.codec.label} ${o.bitrateKbps}'
      : PlaybackMode.direct.label;

  @override
  Widget build(BuildContext context) => StreamOptionsButton(
    name: server.name,
    protocols: server.protocols,
    options: options,
    onChanged: onChanged,
    trigger: (open, toggle) {
      final fg = open ? Tokens.onAccent : Tokens.fg;
      return _OutlinedChip(
        open: open,
        semantics: 'Quality: ${describeStreamOptions(options)}',
        onTap: toggle,
        children: [
          GlyphIcon(Glyphs.hd, size: 18, color: fg),
          if (!NarrowToolbar.of(context)) Text(labelOf(options)),
          GlyphIcon(
            open ? Glyphs.chevronUp : Glyphs.chevronDown,
            size: 16,
            color: fg,
          ),
        ],
      );
    },
  );
}

/// The session: a chip with the connection's dot and the server's name;
/// its popover says who, where and how fast, with Manage and Sign out.
class AccountChip extends StatefulWidget {
  const AccountChip({
    super.key,
    required this.server,
    required this.state,
    required this.name,
    required this.onSignOut,
    this.onManage,
    this.quality,
    this.trigger,
  });

  final MediaServer server;
  final ServerLibraryState state;
  final String name;
  final VoidCallback onSignOut;
  final VoidCallback? onManage;
  final String? quality;

  /// What opens the popover, instead of the outlined chip: given whether
  /// it is open and the toggle (the phone's pill in the search).
  final Widget Function(bool open, VoidCallback toggle)? trigger;

  @override
  State<AccountChip> createState() => _AccountChipState();
}

class _AccountChipState extends State<AccountChip> {
  final _popover = StudioPopoverController();

  @override
  void dispose() {
    _popover.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => StudioPopover(
    controller: _popover,
    maxWidth: 344,
    semanticLabel: '${widget.name} account',
    builder: (context) => AccountPanel(
      server: widget.server,
      state: widget.state,
      name: widget.name,
      quality: widget.quality,
      onManage: widget.onManage == null
          ? null
          : () {
              _popover.close();
              widget.onManage!();
            },
      onSignOut: () {
        _popover.close();
        widget.onSignOut();
      },
    ),
    child: ListenableBuilder(
      listenable: Listenable.merge([_popover, widget.state]),
      builder: (context, _) {
        final open = _popover.isOpen;
        if (widget.trigger case final t?) return t(open, _popover.toggle);
        final fg = open ? Tokens.onAccent : Tokens.fg;
        return _OutlinedChip(
          open: open,
          semantics: '${widget.name} account',
          onTap: _popover.toggle,
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                color: widget.state.unreachable ? Tokens.red : Tokens.green,
                shape: BoxShape.circle,
                border: open
                    ? Border.all(color: Tokens.accent, width: 2)
                    : null,
              ),
            ),
            // A long name gives way before the toolbar does.
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 160),
              child: Text(
                widget.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            GlyphIcon(
              open ? Glyphs.chevronUp : Glyphs.chevronDown,
              size: 16,
              color: fg,
            ),
          ],
        );
      },
    ),
  );
}

/// What the account popover says: the server and its version, who is
/// signed in, the connection with its last answer time, the server's
/// address, the user, the library and the quality the next tracks play
/// at; Manage in Settings, Sign out.
class AccountPanel extends StatefulWidget {
  const AccountPanel({
    super.key,
    required this.server,
    required this.state,
    required this.name,
    required this.onSignOut,
    this.onManage,
    this.quality,
  });

  final MediaServer server;
  final ServerLibraryState state;
  final String name;
  final VoidCallback onSignOut;
  final VoidCallback? onManage;

  /// The quality the library plays at, when the caller knows it.
  final String? quality;

  @override
  State<AccountPanel> createState() => _AccountPanelState();
}

class _AccountPanelState extends State<AccountPanel> {
  /// Keeps "checked 4 s ago" true while the panel shows.
  late final Timer _tick = Timer.periodic(
    const Duration(seconds: 1),
    (_) => mounted ? setState(() {}) : null,
  );

  @override
  void initState() {
    super.initState();
    _tick;
    widget.state.addListener(_changed);
  }

  void _changed() => setState(() {});

  @override
  void dispose() {
    _tick.cancel();
    widget.state.removeListener(_changed);
    super.dispose();
  }

  static String _grouped(int v) {
    final s = '$v';
    final b = StringBuffer();
    for (var i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) b.write(' ');
      b.write(s[i]);
    }
    return b.toString();
  }

  @override
  Widget build(BuildContext context) {
    final st = widget.state;
    final info = st.info;
    final host = widget.server.host;
    final address = host == null
        ? Tokens.noValue
        : (Uri.tryParse(host)?.authority.isNotEmpty ?? false)
        ? Uri.parse(host).authority
        : host;
    final latency = st.latency;
    final checked = st.checkedAt;
    final ago = checked == null
        ? null
        : DateTime.now().difference(checked).inSeconds;
    final mono = Tokens.numeric.copyWith(fontSize: 12, color: Tokens.fgDim);
    Widget kv(String k, String v) => SizedBox(
      height: 28,
      child: Row(
        children: [
          SizedBox(
            width: 104,
            child: Text(
              k,
              style: Tokens.body.copyWith(fontSize: 13, color: Tokens.fgDim),
            ),
          ),
          Expanded(
            child: MetaLine.text(
              v,
              textAlign: TextAlign.end,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Tokens.numeric.copyWith(fontSize: 12.5),
            ),
          ),
        ],
      ),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          spacing: 12,
          children: [
            Container(
              width: 44,
              height: 44,
              alignment: Alignment.center,
              decoration: ShapeDecoration(
                color: Tokens.tonal,
                shape: Tokens.shape(14),
              ),
              child: GlyphIcon(Glyphs.server, size: 22, color: Tokens.onTonal),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.name,
                    style: Tokens.heading.copyWith(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  MetaLine(
                    [
                      [widget.server.name, ?info?.version].join(' '),
                      if (info?.user case final u?) 'signed in as $u',
                    ],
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
          ],
        ),
        Container(
          height: 36,
          margin: const EdgeInsets.only(top: 14, bottom: 6),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: ShapeDecoration(
            color: Tokens.surface,
            shape: Tokens.shape(Tokens.rSm),
          ),
          child: Row(
            spacing: 8,
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: st.unreachable ? Tokens.red : Tokens.green,
                  shape: BoxShape.circle,
                ),
              ),
              Text(
                st.unreachable ? 'Not reachable' : 'Connected',
                style: Tokens.body.copyWith(fontSize: 13),
              ),
              const Spacer(),
              if (latency != null || ago != null)
                MetaLine(
                  [
                    if (latency != null && !st.unreachable)
                      '${latency.inMilliseconds} ms',
                    if (ago != null) 'checked $ago s ago',
                  ],
                  overflow: TextOverflow.clip,
                  style: mono,
                ),
            ],
          ),
        ),
        kv('Server', address),
        kv('User', info?.user ?? Tokens.noValue),
        kv(
          'Library',
          [
            info?.library ?? 'Music',
            if (info?.tracks case final n?) '${_grouped(n)} tracks',
          ].join(metaSeparator),
        ),
        if (widget.quality case final q?) kv('Default quality', q),
        Container(
          margin: const EdgeInsets.only(top: 12),
          padding: const EdgeInsets.only(top: 12),
          foregroundDecoration: const _TopLine(),
          child: Row(
            spacing: 8,
            children: [
              if (widget.onManage != null)
                SmallBoardButton(
                  glyph: Glyphs.settings,
                  label: 'Manage in Settings',
                  tonal: true,
                  onTap: widget.onManage!,
                ),
              SmallBoardButton(
                glyph: Glyphs.signout,
                label: 'Sign out',
                onTap: widget.onSignOut,
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(
            'Signing out keeps the server: “Sign in again” is one tap away.',
            style: Tokens.body.copyWith(fontSize: 11.5, color: Tokens.fgFaint),
          ),
        ),
      ],
    );
  }
}

class _TopLine extends Decoration {
  const _TopLine();

  @override
  BoxPainter createBoxPainter([VoidCallback? onChanged]) => _TopLinePainter();
}

class _TopLinePainter extends BoxPainter {
  @override
  void paint(Canvas canvas, Offset offset, ImageConfiguration configuration) {
    final size = configuration.size;
    if (size == null) return;
    canvas.drawRect(
      Rect.fromLTWH(offset.dx, offset.dy, size.width, 1),
      Paint()..color = Tokens.line,
    );
  }
}

/// The quick filters over the albums: Lossless, Hi-res, Favourites, a
/// genre, a year; on the right how many the filters keep.
class FilterRow extends StatelessWidget {
  const FilterRow({
    super.key,
    required this.server,
    required this.lossless,
    required this.hiRes,
    required this.favourites,
    required this.genre,
    required this.year,
    required this.onLossless,
    required this.onHiRes,
    required this.onFavourites,
    required this.onGenre,
    required this.onYear,
    required this.onFailure,
    this.summary,
  });

  final MediaServer server;

  /// Told when the genres or years cannot be read (an expired session
  /// signs in again).
  final ValueChanged<Object> onFailure;
  final bool lossless, hiRes, favourites;
  final ServerGenre? genre;
  final int? year;
  final ValueChanged<bool> onLossless, onHiRes, onFavourites;
  final ValueChanged<ServerGenre?> onGenre;
  final ValueChanged<int?> onYear;
  final String? summary;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 40,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Row(
        children: [
          // The chips scroll sideways on a pane too narrow for them.
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                spacing: 8,
                children: [
                  FilterChipBoard(
                    label: 'Lossless',
                    on: lossless,
                    onTap: () => onLossless(!lossless),
                  ),
                  FilterChipBoard(
                    label: 'Hi-res ≥ 88.2 kHz',
                    on: hiRes,
                    onTap: () => onHiRes(!hiRes),
                  ),
                  FilterChipBoard(
                    label: 'Favourites',
                    glyph: Glyphs.heart,
                    on: favourites,
                    onTap: () => onFavourites(!favourites),
                  ),
                  Builder(
                    builder: (context) => FilterChipBoard(
                      label: genre?.name ?? 'Genre',
                      on: genre != null,
                      dropdown: true,
                      onTap: () async {
                        final at = _below(context);
                        final List<ServerGenre> genres;
                        try {
                          genres = await server.fetchGenres();
                        } catch (e) {
                          onFailure(e);
                          return;
                        }
                        if (!context.mounted) return;
                        final picked = await showStudioMenu<int>(
                          context,
                          position: at,
                          title: 'Genre',
                          items: [
                            const StudioMenuItem(value: -1, label: 'Any genre'),
                            for (final (i, g) in genres.indexed)
                              StudioMenuItem(
                                value: i,
                                label: g.name,
                                icon: g == genre ? Icons.check_rounded : null,
                              ),
                          ],
                        );
                        if (picked == null) return;
                        onGenre(picked < 0 ? null : genres[picked]);
                      },
                    ),
                  ),
                  Builder(
                    builder: (context) => FilterChipBoard(
                      label: year == null ? 'Year' : '$year',
                      on: year != null,
                      dropdown: true,
                      onTap: () async {
                        final at = _below(context);
                        final List<int> years;
                        try {
                          years = await server.fetchYears();
                        } catch (e) {
                          onFailure(e);
                          return;
                        }
                        if (!context.mounted) return;
                        final picked = await showStudioMenu<int>(
                          context,
                          position: at,
                          title: 'Year',
                          items: [
                            const StudioMenuItem(value: -1, label: 'Any year'),
                            for (final y in years)
                              StudioMenuItem(
                                value: y,
                                label: '$y',
                                icon: y == year ? Icons.check_rounded : null,
                              ),
                          ],
                        );
                        if (picked == null) return;
                        onYear(picked < 0 ? null : picked);
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (summary case final s?)
            Padding(
              padding: const EdgeInsets.only(left: 8),
              child: MetaLine.text(
                s,
                maxLines: null,
                overflow: TextOverflow.clip,
                style: Tokens.numeric.copyWith(
                  fontSize: 11,
                  color: Tokens.fgFaint,
                ),
              ),
            ),
        ],
      ),
    ),
  );

  static Offset _below(BuildContext context) {
    final box = context.findRenderObject() as RenderBox?;
    return box?.localToGlobal(box.size.bottomLeft(Offset.zero)) ?? Offset.zero;
  }
}

/// A quick filter: 32 high in its 8 corner, a hairline; on, washed with
/// a check.
class FilterChipBoard extends StatelessWidget {
  const FilterChipBoard({
    super.key,
    required this.label,
    required this.on,
    required this.onTap,
    this.glyph,
    this.dropdown = false,
  });

  final String label;
  final bool on;
  final VoidCallback onTap;
  final Glyph? glyph;
  final bool dropdown;

  @override
  Widget build(BuildContext context) {
    final shape = Tokens.shape(
      Tokens.rXs,
      side: on ? BorderSide.none : BorderSide(color: Tokens.line2),
    );
    final fg = on ? Tokens.fg : Tokens.fgDim;
    return Semantics(
      button: true,
      toggled: dropdown ? null : on,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: FocusRing(
        shape: Tokens.shape(Tokens.rXs),
        child: Material(
          color: on ? Tokens.accentWash : Colors.transparent,
          shape: shape,
          child: InkWell(
            onTap: onTap,
            customBorder: shape,
            child: Container(
              height: 32,
              padding: EdgeInsets.only(left: 12, right: dropdown ? 8 : 12),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 6,
                children: [
                  if (on && !dropdown)
                    GlyphIcon(Glyphs.check, size: 16, color: fg)
                  else if (glyph case final g?)
                    GlyphIcon(g, size: 16, color: fg),
                  Text(
                    label,
                    style: Tokens.body.copyWith(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      color: fg,
                    ),
                  ),
                  if (dropdown)
                    GlyphIcon(Glyphs.chevronDown, size: 16, color: fg),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A small button of the board (`.btn.sm`): 32 high, a pill, its 16 icon
/// and 13 label; tonal, or bare text.
class SmallBoardButton extends StatelessWidget {
  const SmallBoardButton({
    super.key,
    required this.glyph,
    required this.label,
    required this.onTap,
    this.tonal = false,
  });

  final Glyph glyph;
  final String label;
  final VoidCallback onTap;
  final bool tonal;

  @override
  Widget build(BuildContext context) {
    final fg = tonal ? Tokens.onTonal : Tokens.fg;
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: FocusRing(
        shape: Tokens.pill,
        child: Material(
          color: tonal ? Tokens.tonal : Colors.transparent,
          shape: Tokens.pill,
          child: InkWell(
            onTap: onTap,
            customBorder: Tokens.pill,
            child: Container(
              height: 32,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 8,
                children: [
                  GlyphIcon(glyph, size: 16, color: fg),
                  Text(
                    label,
                    style: Tokens.label.copyWith(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: fg,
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
