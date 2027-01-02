import 'package:material_ui/material_ui.dart';

import '../../../shell/command_palette_host.dart' show KeyCap;
import '../../../ui/glyphs.dart';
import '../../../ui/layout/layout.dart';
import '../../../ui/tokens.dart';
import '../../../ui/widgets/focus_ring.dart';
import '../../../ui/widgets/meta_line.dart';
import 'board_view.dart';
import 'grouped_count.dart';
import 'library_source.dart';
import 'server_library_state.dart';

/// The Library's column of sources on a desktop: the Lab; each server with
/// its connection, its views and their counts under the open one; the
/// share.
class SourcesColumn extends StatelessWidget {
  const SourcesColumn({
    super.key,
    required this.source,
    required this.view,
    required this.states,
    required this.sambaPlace,
    required this.onOpen,
    required this.onAdd,
  });

  final LibrarySource source;

  /// The view open in [source], when that is a server.
  final BoardView? view;
  final Map<LibrarySource, ServerLibraryState> states;

  /// Where the share is ("smb://nas/music"), null when not set up.
  final Future<String?> sambaPlace;
  final void Function(LibrarySource source, [BoardView? view]) onOpen;
  final ValueChanged<Rect> onAdd;

  @override
  Widget build(BuildContext context) {
    final platform = Theme.of(context).platform;
    final apple =
        platform == TargetPlatform.macOS || platform == TargetPlatform.iOS;
    return Container(
      width: 248,
      foregroundDecoration: const _RightLine(),
      // The right side is the list's, 12 for the scroll bar's gutter.
      padding: const EdgeInsets.fromLTRB(12, 12, 0, 12),
      child: ListenableBuilder(
        listenable: Listenable.merge(states.values.toList()),
        builder: (context, _) => SingleChildScrollView(
          padding: const EdgeInsets.only(right: Tokens.scrollGutter),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: Tokens.s4,
            children: [
              _Head(onAdd: onAdd),
              SourceRow(
                glyph: Glyphs.lab,
                title: 'Lab',
                place: 'url${metaSeparator}streams',
                trailing: KeyCap(apple ? 'Cmd U' : 'Ctrl U'),
                open: source == LibrarySource.lab,
                onTap: () => onOpen(LibrarySource.lab),
              ),
              const _GroupLabel('Servers'),
              for (final s in LibrarySource.servers) ...[
                _server(s, states[s]!),
                if (s == source && states[s]!.server.isConnected)
                  for (final v in BoardView.values)
                    _SubView(
                      label: v.label,
                      count: v.countIn(states[s]!.counts),
                      on: view == v,
                      onTap: () => onOpen(s, v),
                    ),
              ],
              FutureBuilder(
                future: sambaPlace,
                builder: (context, snap) => SourceRow(
                  glyph: Glyphs.folder,
                  title: 'Samba share',
                  place: snap.data ?? 'Not set up',
                  open: source == LibrarySource.samba,
                  onTap: () => onOpen(LibrarySource.samba),
                ),
              ),
              Builder(
                builder: (context) =>
                    _AddSource(onTap: () => onAdd(menuAnchor(context))),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _server(LibrarySource s, ServerLibraryState state) {
    final ms = state.latency?.inMilliseconds;
    return SourceRow(
      glyph: Glyphs.server,
      title: state.server.name,
      place: serverPlace(state),
      open: s == source,
      trailing: switch (SourceStanding.of(state)) {
        SourceStanding.offline => _Status(color: Tokens.red, text: 'Offline'),
        SourceStanding.connected => _Status(
          color: Tokens.green,
          text: ms == null ? '' : '$ms ms',
        ),
        SourceStanding.signedOut => _Status(
          color: Tokens.amber,
          text: 'Sign in',
          warn: true,
        ),
        SourceStanding.notSetUp => null,
      },
      onTap: () => onOpen(s),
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

  final void Function(Rect at) onAdd;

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
                    onAdd(menuAnchor(context));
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
                      groupedCount(n),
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

/// "+ Add source": a 40 high pill, filled.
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
          child: Ink(
            decoration: ShapeDecoration(
              color: Tokens.inset,
              shape: Tokens.pill,
            ),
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
