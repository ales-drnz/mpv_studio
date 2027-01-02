import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../ui/glyphs.dart';
import '../../../ui/tokens.dart';
import '../../../ui/widgets/meta_line.dart';
import '../../../ui/widgets/studio_popover.dart';
import '../media_server.dart';
import 'board_chips.dart';
import 'grouped_count.dart';
import 'server_library_state.dart';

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

  /// What opens the popover, instead of the tonal chip: given whether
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
        return ToolbarChip(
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
            if (info?.tracks case final n?) '${groupedCount(n)} tracks',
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
