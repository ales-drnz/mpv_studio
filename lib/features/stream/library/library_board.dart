import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../shell/command_palette.dart' show KeyCap;
import '../../../shell/ui_memory.dart';
import '../../../ui/glyphs.dart';
import '../../../ui/layout/layout.dart';
import '../../../ui/tokens.dart';
import '../../../ui/undo.dart' show isEditingText;
import '../../../ui/widgets/focus_ring.dart';
import '../favorites_controller.dart';
import '../lab_tab.dart' show UrlEntry;
import '../media_server.dart';
import '../stream_actions.dart';
import '../widgets/stream_form.dart' show CentredSignIn;
import 'phone_library.dart';
import 'server_board.dart';
import 'server_library_tab.dart';
import 'server_state.dart';
import '../../../ui/widgets/meta_line.dart';

/// Where the Library looks: one of the servers, the Samba share, or an
/// address typed in.
enum LibrarySource { jellyfin, plex, samba, url }

/// The Library on a desktop, as the design board draws it: a column of
/// sources (each server with its connection, its views and their counts
/// under the open one; the share; Open URL), and beside it what the
/// source holds: its library, its sign in, the share, the address bar.
class LibraryBoard extends StatefulWidget {
  const LibraryBoard({
    super.key,
    required this.jellyfin,
    required this.plex,
    required this.actions,
    required this.favorites,
    required this.samba,
    this.sambaPlace,
    this.hasGlobalUserAgent = _no,
    this.onManage,
    this.requested,
    this.request,
  });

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

  /// Where the share is ("smb://nas/music"), for its row.
  final Future<String?> Function()? sambaPlace;

  final bool Function() hasGlobalUserAgent;

  /// Opens a server's settings.
  final ValueChanged<MediaServer>? onManage;

  static bool _no() => false;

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
    for (final s in [LibrarySource.jellyfin, LibrarySource.plex])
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

  /// Ctrl+U (Cmd+U) opens the address bar while the Library shows and no
  /// text is being edited.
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
    _open(LibrarySource.url);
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

  Future<void> _addSource(Offset at) async {
    final picked = await showStudioMenu<LibrarySource>(
      context,
      position: at,
      title: 'Add source',
      items: [
        for (final s in [LibrarySource.jellyfin, LibrarySource.plex])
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
      _ => SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(_side, _phone ? 20 : 0, _side, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // On a desktop, in a head as high as a server's toolbar: the
            // title level with "Sources" and the field with its filters.
            Container(
              height: _phone ? null : 64,
              alignment: AlignmentDirectional.centerStart,
              padding: EdgeInsets.only(bottom: _phone ? 16 : 0),
              margin: EdgeInsets.only(bottom: _phone ? 0 : 4),
              child: Semantics(
                header: true,
                child: Text(
                  'Open URL',
                  style: Tokens.heading.copyWith(
                    fontSize: 20,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
            UrlEntry(
              actions: widget.actions,
              hasGlobalUserAgent: widget.hasGlobalUserAgent,
            ),
          ],
        ),
      ),
    };
  }

  /// A phone: the board's single column, the sources a row of chips.
  bool get _phone => context.layout.isCompact;

  /// The page's side margin.
  double get _side => _phone ? 16 : 24;

  /// The part of the right margin a scrolling page keeps for its bar
  /// (see ScrollRoom).
  static const double _room = Tokens.scrollGutter;

  /// A phone's row of sources: the servers (a dot when one asks to sign
  /// in or is offline), the share, the address bar, Add.
  Widget _phoneSources() => ListenableBuilder(
    listenable: Listenable.merge(_states.values.toList()),
    builder: (context, _) => PhoneChipRow(
      spacing: 8,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      children: [
        for (final s in [LibrarySource.jellyfin, LibrarySource.plex])
          Builder(
            builder: (context) {
              final server = _serverOf(s)!;
              final state = _states[s]!;
              final Color? dot;
              final String note;
              if (server.isConnected && state.unreachable) {
                (dot, note) = (Tokens.red, 'offline');
              } else if (!server.isConnected && server.host != null) {
                (dot, note) = (Tokens.amber, 'sign in');
              } else {
                (dot, note) = (null, server.isConnected ? 'connected' : '');
              }
              return PhoneSourceChip(
                label: server.name,
                glyph: Glyphs.server,
                dot: dot,
                on: _source == s,
                semantics: [server.name, if (note.isNotEmpty) note].join(', '),
                onTap: () => _open(s),
              );
            },
          ),
        PhoneSourceChip(
          label: 'Samba',
          glyph: Glyphs.folder,
          on: _source == LibrarySource.samba,
          semantics: 'Samba share',
          onTap: () => _open(LibrarySource.samba),
        ),
        PhoneSourceChip(
          label: 'URL',
          glyph: Glyphs.link,
          on: _source == LibrarySource.url,
          semantics: 'Open URL',
          onTap: () => _open(LibrarySource.url),
        ),
        Builder(
          builder: (context) => PhoneSourceChip(
            label: 'Add',
            glyph: Glyphs.plus,
            on: false,
            semantics: 'Add source',
            onTap: () {
              final box = context.findRenderObject() as RenderBox?;
              _addSource(
                box?.localToGlobal(box.size.bottomLeft(Offset.zero)) ??
                    Offset.zero,
              );
            },
          ),
        ),
      ],
    ),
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
        Expanded(key: const ValueKey('library-content'), child: _content()),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_phone) return _phonePage();
    final apple =
        Theme.of(context).platform == TargetPlatform.macOS ||
        Theme.of(context).platform == TargetPlatform.iOS;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          width: 248,
          foregroundDecoration: const _RightLine(),
          // The right side is the list's, 12 for the scroll bar's gutter.
          padding: const EdgeInsets.fromLTRB(12, 12, 0, 12),
          child: ListenableBuilder(
            listenable: Listenable.merge(_states.values.toList()),
            builder: (context, _) => SingleChildScrollView(
              padding: const EdgeInsets.only(right: Tokens.scrollGutter),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: Tokens.s4,
                children: [
                  _Head(onAdd: _addSource),
                  for (final s in [
                    LibrarySource.jellyfin,
                    LibrarySource.plex,
                  ]) ...[
                    _serverRow(s),
                    if (s == _source && _serverOf(s)!.isConnected)
                      for (final v in BoardView.values)
                        _SubView(
                          label: v.label,
                          count: v.countIn(_states[s]!.counts),
                          on: _views[s] == v,
                          onTap: () => _open(s, v),
                        ),
                  ],
                  FutureBuilder(
                    future: _sambaPlace,
                    builder: (context, snap) => SourceRow(
                      glyph: Glyphs.folder,
                      title: 'Samba share',
                      place: snap.data ?? 'Not set up',
                      open: _source == LibrarySource.samba,
                      onTap: () => _open(LibrarySource.samba),
                    ),
                  ),
                  const _GroupLabel('Network'),
                  SourceRow(
                    glyph: Glyphs.link,
                    title: 'Open URL…',
                    place: 'http${metaSeparator}hls',
                    open: _source == LibrarySource.url,
                    trailing: KeyCap(apple ? 'Cmd U' : 'Ctrl U'),
                    onTap: () => _open(LibrarySource.url),
                  ),
                  Builder(
                    builder: (context) => _AddSource(
                      onTap: () {
                        final box = context.findRenderObject() as RenderBox?;
                        _addSource(
                          box?.localToGlobal(
                                box.size.bottomLeft(Offset.zero),
                              ) ??
                              Offset.zero,
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        Expanded(child: _content()),
      ],
    );
  }

  Widget _serverRow(LibrarySource s) {
    final server = _serverOf(s)!;
    final state = _states[s]!;
    final host = server.host;
    final place =
        state.info?.serverName ??
        (host == null
            ? 'Not set up'
            : (Uri.tryParse(host)?.host.isNotEmpty ?? false)
            ? Uri.parse(host).host
            : host);
    final Widget? status;
    if (server.isConnected) {
      final ms = state.latency?.inMilliseconds;
      status = _Status(
        color: state.unreachable ? Tokens.red : Tokens.green,
        text: state.unreachable
            ? 'Offline'
            : ms == null
            ? ''
            : '$ms ms',
      );
    } else if (host != null) {
      status = _Status(color: Tokens.amber, text: 'Sign in', warn: true);
    } else {
      status = null;
    }
    return SourceRow(
      glyph: Glyphs.server,
      title: server.name,
      place: place,
      open: s == _source,
      trailing: status,
      onTap: () => _open(s),
    );
  }
}

class _RightLine extends Decoration {
  const _RightLine();

  @override
  BoxPainter createBoxPainter([VoidCallback? onChanged]) => _RightLinePainter();
}

class _RightLinePainter extends BoxPainter {
  @override
  void paint(Canvas canvas, Offset offset, ImageConfiguration configuration) {
    final size = configuration.size;
    if (size == null) return;
    canvas.drawRect(
      Rect.fromLTWH(offset.dx + size.width - 1, offset.dy, 1, size.height),
      Paint()..color = Tokens.line,
    );
  }
}

class _Head extends StatelessWidget {
  const _Head({required this.onAdd});

  final void Function(Offset at) onAdd;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 40,
    child: Padding(
      padding: const EdgeInsets.only(left: 12, right: 4),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(
                'Sources',
                style: Tokens.label.copyWith(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: Tokens.fgDim,
                ),
              ),
            ),
          ),
          Builder(
            builder: (context) => Semantics(
              button: true,
              label: 'Add source',
              excludeSemantics: true,
              child: Tooltip(
                message: 'Add source',
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: () {
                    final box = context.findRenderObject() as RenderBox?;
                    onAdd(
                      box?.localToGlobal(box.size.bottomLeft(Offset.zero)) ??
                          Offset.zero,
                    );
                  },
                  child: SizedBox.square(
                    dimension: 32,
                    child: Center(
                      child: GlyphIcon(
                        Glyphs.plus,
                        size: 18,
                        color: Tokens.fgDim,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

/// A source of the column: its glyph on a 32 tonal square, its name over
/// where it is, its state on the right; on the card tone while open.
class SourceRow extends StatelessWidget {
  const SourceRow({
    super.key,
    required this.glyph,
    required this.title,
    required this.place,
    required this.open,
    required this.onTap,
    this.trailing,
  });

  final Glyph glyph;
  final String title;
  final String place;
  final bool open;
  final VoidCallback onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final shape = Tokens.shape(14);
    return Semantics(
      button: true,
      selected: open,
      label: '$title, ${metaSpoken(place)}',
      onTap: onTap,
      child: FocusRing(
        shape: shape,
        child: Material(
          color: open ? Tokens.surface : Colors.transparent,
          shape: shape,
          child: InkWell(
            onTap: onTap,
            customBorder: shape,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 52),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Row(
                  spacing: 10,
                  children: [
                    Container(
                      width: 32,
                      height: 32,
                      alignment: Alignment.center,
                      decoration: ShapeDecoration(
                        color: Tokens.tonal,
                        shape: Tokens.shape(10),
                      ),
                      child: GlyphIcon(glyph, size: 18, color: Tokens.onTonal),
                    ),
                    Expanded(
                      child: ExcludeSemantics(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              title,
                              style: Tokens.body.copyWith(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            MetaLine.text(
                              place,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Tokens.numeric.copyWith(
                                fontSize: 11,
                                color: Tokens.fgFaint,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    ?trailing,
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Status extends StatelessWidget {
  const _Status({required this.color, required this.text, this.warn = false});

  final Color color;
  final String text;
  final bool warn;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    spacing: 5,
    children: [
      Container(
        width: 8,
        height: 8,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      ),
      if (text.isNotEmpty)
        Text(
          text,
          style: Tokens.numeric.copyWith(
            fontSize: 11,
            color: warn ? Tokens.amber : Tokens.fgDim,
          ),
        ),
    ],
  );
}

/// A view of the open source: 34 high, indented under it, its count on
/// the right; the open view in the accent.
class _SubView extends StatelessWidget {
  const _SubView({
    required this.label,
    required this.count,
    required this.on,
    required this.onTap,
  });

  final String label;
  final int? count;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final fg = on ? Tokens.onAccent : Tokens.fgDim;
    return Semantics(
      button: true,
      selected: on,
      label: label,
      value: count == null ? null : '$count',
      excludeSemantics: true,
      onTap: onTap,
      child: FocusRing(
        shape: Tokens.pill,
        child: Material(
          color: on ? Tokens.accent : Colors.transparent,
          shape: Tokens.pill,
          child: InkWell(
            onTap: onTap,
            customBorder: Tokens.pill,
            child: Container(
              height: 34,
              padding: const EdgeInsets.only(left: 54, right: 12),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      label,
                      style: Tokens.body.copyWith(
                        fontSize: 13,
                        fontWeight: on ? FontWeight.w600 : FontWeight.w500,
                        color: fg,
                      ),
                    ),
                  ),
                  if (count case final n?)
                    Text(
                      _grouped(n),
                      style: Tokens.numeric.copyWith(
                        fontSize: 11,
                        color: on
                            ? Tokens.onAccent.withValues(alpha: 0.7)
                            : Tokens.fgFaint,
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

  static String _grouped(int v) {
    final s = '$v';
    final b = StringBuffer();
    for (var i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) b.write(' ');
      b.write(s[i]);
    }
    return b.toString();
  }
}

class _GroupLabel extends StatelessWidget {
  const _GroupLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(12, 14, 12, 6),
    child: Semantics(
      header: true,
      child: Text(
        text,
        style: Tokens.label.copyWith(
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
          color: Tokens.fgFaint,
        ),
      ),
    ),
  );
}

/// "+ Add source": a 40 high pill with a dashed hairline.
class _AddSource extends StatelessWidget {
  const _AddSource({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 6),
    child: Semantics(
      button: true,
      label: 'Add source',
      excludeSemantics: true,
      onTap: onTap,
      child: FocusRing(
        shape: Tokens.pill,
        child: InkWell(
          onTap: onTap,
          customBorder: Tokens.pill,
          child: CustomPaint(
            painter: _DashedPill(Tokens.line2),
            child: SizedBox(
              height: 40,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  spacing: 10,
                  children: [
                    GlyphIcon(Glyphs.plus, size: 18, color: Tokens.fg),
                    Text(
                      'Add source',
                      style: Tokens.label.copyWith(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: Tokens.fg,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class _DashedPill extends CustomPainter {
  _DashedPill(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final r = RRect.fromRectAndRadius(
      (Offset.zero & size).deflate(0.5),
      Radius.circular(size.height / 2),
    );
    final path = Path()..addRRect(r);
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    for (final metric in path.computeMetrics()) {
      for (var d = 0.0; d < metric.length; d += 6) {
        canvas.drawPath(metric.extractPath(d, d + 3), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_DashedPill old) => old.color != color;
}
