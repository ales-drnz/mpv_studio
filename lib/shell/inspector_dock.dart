import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../features/now_playing/transport_actions.dart';
import '../features/queue/queue_details.dart';
import '../features/queue/widgets/queue_tile.dart';
import '../studio/playback_issues.dart';
import 'dock_info.dart';
import 'status_notes.dart';
import '../ui/glyphs.dart';
import '../ui/layout/adaptive_menu.dart';
import '../ui/tokens.dart';
import '../ui/widgets/focus_ring.dart';
import '../util/duration_format.dart';
import '../util/reactive.dart';
import '../ui/widgets/meta_line.dart';

/// The tabs of the side panel.
enum DockTab {
  upNext('Up next'),
  info('Info'),
  chapters('Chapters');

  const DockTab(this.label);

  final String label;
}

/// Whether the side panel is open, on which tab and how wide. One for the
/// shell: the transport bar's toggle, the palette and the panel itself
/// share it.
class DockController extends ChangeNotifier {
  DockController({
    bool open = false,
    DockTab tab = DockTab.upNext,
    double width = defaultWidth,
  }) : _open = open,
       _tab = tab,
       _width = width.clamp(minWidth, maxWidth);

  static const double minWidth = 280;
  static const double maxWidth = 480;
  static const double defaultWidth = 340;

  bool _open;
  DockTab _tab;
  double _width;

  bool get isOpen => _open;
  DockTab get tab => _tab;
  double get width => _width;

  void toggle() {
    _open = !_open;
    notifyListeners();
  }

  void close() {
    if (!_open) return;
    _open = false;
    notifyListeners();
  }

  /// Opens the panel on [tab].
  void show(DockTab tab) {
    if (_open && _tab == tab) return;
    _open = true;
    _tab = tab;
    notifyListeners();
  }

  void resize(double delta) {
    final next = (_width + delta).clamp(minWidth, maxWidth);
    if (next == _width) return;
    _width = next;
    notifyListeners();
  }
}

/// Hands the shell's [DockController] down to the transport bar and the
/// pages; a null controller says this shell has no side panel.
class DockScope extends InheritedNotifier<DockController> {
  const DockScope({
    super.key,
    required DockController? controller,
    required super.child,
  }) : super(notifier: controller);

  static DockController? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<DockScope>()?.notifier;
}

/// The side panel of a wide window, to the right of the page: what plays
/// next, the current track's report and its chapters, in reach from every
/// section. It replaces the Track info dialog and the queue's detail
/// column; the Queue page stays for heavy edits.
class InspectorDock extends StatelessWidget {
  const InspectorDock({
    super.key,
    required this.controller,
    required this.player,
    this.guard = unguarded,
    this.loudnessSeed,
    this.details,
    this.onOpenQueue,
  });

  /// Opens the Queue page (the Up next tab's foot).
  final VoidCallback? onOpenQueue;

  /// What the engine read of each queued entry (its tags), for the rows'
  /// titles; without it they show what the queue was given.
  final ValueListenable<Map<Media, LoadedDetails>>? details;

  final DockController controller;
  final PlayerApi player;
  final CallGuard guard;
  final LoudnessScan? Function()? loudnessSeed;

  static final _infoKey = GlobalKey<DockInfoState>();

  /// The Up next tab's menu.
  Future<void> _more(BuildContext context) async {
    final box = context.findRenderObject() as RenderBox?;
    final at = box?.localToGlobal(box.size.bottomLeft(Offset.zero));
    final picked = await showStudioMenu<int>(
      context,
      position: at,
      items: const [
        StudioMenuItem(value: 0, label: 'Open Queue', icon: Icons.queue_music),
      ],
    );
    if (picked == 0) onOpenQueue?.call();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final tab = controller.tab;
        return Semantics(
          container: true,
          explicitChildNodes: true,
          label: 'Side panel',
          child: Material(
            color: Tokens.bg,
            shape: Tokens.shape(Tokens.rLg),
            clipBehavior: Clip.antiAlias,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // The head: the tabs in a pill, then close.
                SizedBox(
                  height: 56,
                  child: Padding(
                    padding: const EdgeInsets.only(left: 12, right: 8),
                    child: Row(
                      children: [
                        _PillTabs(selected: tab, onSelect: controller.show),
                        const Spacer(),
                        // A queue selection's summary has its own copy.
                        if (tab == DockTab.info &&
                            (QueueSelectionScope.maybeOf(context)?.value ??
                                    const [])
                                .isEmpty)
                          _HeadIcon(
                            glyph: Glyphs.copy,
                            tooltip: 'Copy the report',
                            onTap: () => _infoKey.currentState?.copy(),
                          )
                        else if (tab == DockTab.upNext && onOpenQueue != null)
                          Builder(
                            builder: (context) => _HeadIcon(
                              glyph: Glyphs.more,
                              tooltip: 'More',
                              onTap: () => _more(context),
                            ),
                          ),
                        _HeadIcon(
                          glyph: Glyphs.close,
                          tooltip: 'Close the side panel',
                          onTap: controller.close,
                        ),
                      ],
                    ),
                  ),
                ),
                Expanded(
                  child: switch (tab) {
                    DockTab.upNext => _UpNext(
                      player: player,
                      guard: guard,
                      details: details,
                      onOpenQueue: onOpenQueue,
                    ),
                    DockTab.info => DockInfo(
                      key: _infoKey,
                      player: player,
                      loudnessSeed: loudnessSeed,
                      details: details,
                    ),
                    DockTab.chapters => _Chapters(player: player, guard: guard),
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// A caption over a part of a list ("Now playing", "Up next"), with an
/// optional note on its right in mono ("from road-trip.m3u").
class _ListCaption extends StatelessWidget {
  const _ListCaption(this.text, {this.note});

  final String text;
  final String? note;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(8, 12, 8, 6),
    child: Row(
      children: [
        Semantics(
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
        const SizedBox(width: 8),
        if (note != null)
          Expanded(
            child: Text(
              note!,
              textAlign: TextAlign.end,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Tokens.numeric.copyWith(
                fontSize: 11,
                color: Tokens.fgFaint,
              ),
            ),
          ),
      ],
    ),
  );
}

/// A row of the panel's lists, 48 high: a number or the playing glyph,
/// a cover, two lines, a time; the row playing on the card tone.
class _DockRow extends StatelessWidget {
  const _DockRow({
    required this.title,
    required this.onTap,
    this.subtitle,
    this.lead,
    this.cover,
    this.trailing,
    this.current = false,
  });

  final String title;
  final String? subtitle;
  final Widget? lead;
  final Widget? cover;
  final String? trailing;
  final bool current;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final shape = Tokens.shape(Tokens.rSm);
    return Semantics(
      button: onTap != null,
      selected: current,
      label: [
        title,
        if (subtitle case final s?) metaSpoken(s),
        ?trailing,
      ].join(', '),
      excludeSemantics: true,
      onTap: onTap,
      child: FocusRing(
        shape: shape,
        inside: true,
        child: Material(
          color: current ? Tokens.surface : Colors.transparent,
          shape: shape,
          child: InkWell(
            onTap: onTap,
            customBorder: shape,
            child: SizedBox(
              height: 48,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Row(
                  children: [
                    SizedBox(
                      width: 20,
                      child: Align(
                        alignment: AlignmentDirectional.centerEnd,
                        child: lead,
                      ),
                    ),
                    const SizedBox(width: 10),
                    ?cover,
                    if (cover != null) const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Tokens.body.copyWith(
                              fontSize: 13.5,
                              fontWeight: current
                                  ? FontWeight.w600
                                  : FontWeight.w500,
                            ),
                          ),
                          if (subtitle != null) ...[
                            const SizedBox(height: 1),
                            MetaLine.text(
                              subtitle!,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Tokens.body.copyWith(
                                fontSize: 12,
                                color: Tokens.fgDim,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    if (trailing != null) ...[
                      const SizedBox(width: 10),
                      Text(
                        trailing!,
                        style: Tokens.numeric.copyWith(
                          fontSize: 12,
                          color: Tokens.fgDim,
                        ),
                      ),
                    ],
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

class _UpNext extends StatelessWidget {
  const _UpNext({
    required this.player,
    required this.guard,
    this.details,
    this.onOpenQueue,
  });

  final VoidCallback? onOpenQueue;

  final PlayerApi player;
  final CallGuard guard;
  final ValueListenable<Map<Media, LoadedDetails>>? details;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: details ?? _noDetails,
    builder: (context, loaded, _) => _list(context, loaded),
  );

  static final _noDetails = ValueNotifier<Map<Media, LoadedDetails>>(const {});

  /// Where the queue came from, as the caption's note: the playlist file.
  String? _from() {
    final path = player.state.file.playlistPath;
    if (path.isEmpty) return null;
    return 'from ${path.split(RegExp(r'[\\/]')).last}';
  }

  Widget _list(BuildContext context, Map<Media, LoadedDetails> loaded) =>
      Live<Playlist>(
        stream: player.stream.playlist,
        initial: player.state.playback.playlist,
        builder: (context, playlist) {
          final items = playlist.items;
          if (items.isEmpty) {
            return const _Empty('The queue is empty');
          }
          // The first entry after the current one (all of them before
          // the queue starts).
          final next = playlist.index + 1;
          Widget row(int i) {
            final info = QueueRowInfo.of(items[i], loaded[items[i]]);
            final current = i == playlist.index;
            final sub = [?info.artist, ?info.album].join(metaSeparator);
            return _DockRow(
              title: info.title,
              subtitle: sub.isEmpty ? info.origin.label : sub,
              trailing: info.duration == null
                  ? null
                  : formatDuration(info.duration!),
              current: current,
              cover: QueueThumb(
                artUrl: info.artUrl,
                current: current,
                player: player,
                size: 36,
                radius: Tokens.rXs,
                seed: info.album ?? info.title,
              ),
              lead: current
                  ? GlyphIcon(Glyphs.eq, size: 14, color: Tokens.fg)
                  : Text(
                      '${i + 1}',
                      style: Tokens.numeric.copyWith(
                        fontSize: 11.5,
                        color: Tokens.fgFaint,
                      ),
                    ),
              onTap: current ? null : () => guard(() => player.jump(i)),
            );
          }

          // Built as it scrolls: a queue can hold thousands of entries.
          final current = playlist.index >= 0;
          final head = current ? 2 : 0;
          final rest = items.length - next;
          // The foot: how many come after this one, how long they last,
          // and the way to the Queue page.
          var known = Duration.zero;
          for (var i = next; i < items.length; i++) {
            known +=
                QueueRowInfo.of(items[i], loaded[items[i]]).duration ??
                Duration.zero;
          }
          final foot = Container(
            height: 40,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            foregroundDecoration: _TopHairline(Tokens.line),
            child: Row(
              children: [
                MetaLine(
                  [
                    '${math.max(rest, 0)} after this',
                    if (known > Duration.zero) formatDuration(known),
                  ],
                  overflow: TextOverflow.clip,
                  style: Tokens.numeric.copyWith(
                    fontSize: 11.5,
                    color: Tokens.fgDim,
                  ),
                ),
                const Spacer(),
                if (onOpenQueue != null)
                  Semantics(
                    button: true,
                    label: 'Open Queue',
                    excludeSemantics: true,
                    onTap: onOpenQueue,
                    child: FocusRing(
                      child: InkWell(
                        onTap: onOpenQueue,
                        customBorder: Tokens.shape(Tokens.rXs),
                        child: SizedBox(
                          height: 40,
                          child: Center(
                            widthFactor: 1,
                            child: Text(
                              'Open Queue',
                              style: Tokens.label.copyWith(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: Tokens.fg,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          );
          final list = ListView.builder(
            // The right 12 is the scroll bar's gutter.
            padding: const EdgeInsets.fromLTRB(8, 0, Tokens.scrollGutter, 8),
            itemCount: head + 1 + math.max(rest, 0),
            itemBuilder: (context, i) {
              if (current && i == 0) return const _ListCaption('Now playing');
              if (current && i == 1) return _gap(row(playlist.index));
              if (i == head) {
                return rest > 0
                    ? _ListCaption('Up next', note: _from())
                    : const Padding(
                        padding: EdgeInsets.only(top: Tokens.s16),
                        child: _Empty('Nothing after this track'),
                      );
              }
              return _gap(row(next + i - head - 1));
            },
          );
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: list),
              foot,
            ],
          );
        },
      );
}

class _Chapters extends StatelessWidget {
  const _Chapters({required this.player, required this.guard});

  final PlayerApi player;
  final CallGuard guard;

  @override
  Widget build(BuildContext context) => Live<List<Chapter>>(
    stream: player.stream.chapters,
    initial: player.state.file.chapters,
    builder: (context, chapters) => Live<int?>(
      stream: player.stream.currentChapter,
      initial: player.state.playback.currentChapter,
      builder: (context, current) {
        if (chapters.isEmpty) {
          return const _Empty('This track has no chapters');
        }
        return ListView(
          // The right 12 is the scroll bar's gutter.
          padding: const EdgeInsets.fromLTRB(
            Tokens.s8,
            Tokens.s8,
            Tokens.scrollGutter,
            Tokens.s16,
          ),
          children: [
            for (final (i, c) in chapters.indexed)
              _DockRow(
                title: chapterTitle(player.state, i),
                trailing: formatDuration(c.time),
                current: i == current,
                lead: Text('${i + 1}', style: Tokens.numeric),
                onTap: () => guard(() => player.setChapter(i)),
              ),
          ],
        );
      },
    ),
  );
}

class _Empty extends StatelessWidget {
  const _Empty(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(Tokens.s24),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: Tokens.body.copyWith(color: Tokens.fgDim),
      ),
    ),
  );
}

/// The side panel's tabs: a pill track on the card tone, the selected tab
/// a pill in the accent.
class _PillTabs extends StatelessWidget {
  const _PillTabs({required this.selected, required this.onSelect});

  final DockTab selected;
  final ValueChanged<DockTab> onSelect;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(3),
    decoration: ShapeDecoration(color: Tokens.surface, shape: Tokens.pill),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (i, t) in DockTab.values.indexed) ...[
          if (i > 0) const SizedBox(width: 2),
          Semantics(
            button: true,
            selected: t == selected,
            inMutuallyExclusiveGroup: true,
            label: t.label,
            excludeSemantics: true,
            onTap: () => onSelect(t),
            child: FocusRing(
              child: Material(
                color: t == selected ? Tokens.accent : Colors.transparent,
                shape: Tokens.pill,
                child: InkWell(
                  onTap: () => onSelect(t),
                  customBorder: Tokens.pill,
                  child: SizedBox(
                    height: 30,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Center(
                        widthFactor: 1,
                        child: Text(
                          t.label,
                          style: Tokens.label.copyWith(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: t == selected
                                ? Tokens.onAccent
                                : Tokens.fgDim,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ],
    ),
  );
}

/// A 32 icon button of the panel's head, in the dim tone.
class _HeadIcon extends StatelessWidget {
  const _HeadIcon({
    required this.glyph,
    required this.tooltip,
    required this.onTap,
  });

  final Glyph glyph;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: tooltip,
    excludeSemantics: true,
    onTap: onTap,
    child: Tooltip(
      message: tooltip,
      child: FocusRing(
        shape: const CircleBorder(),
        child: Material(
          type: MaterialType.transparency,
          shape: const CircleBorder(),
          child: InkWell(
            onTap: onTap,
            customBorder: const CircleBorder(),
            child: SizedBox.square(
              dimension: 32,
              child: Center(
                child: GlyphIcon(glyph, size: 18, color: Tokens.fgDim),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// A hairline along the top edge of a box.
class _TopHairline extends Decoration {
  const _TopHairline(this.color);

  final Color color;

  @override
  BoxPainter createBoxPainter([VoidCallback? onChanged]) => _TopPainter(color);
}

class _TopPainter extends BoxPainter {
  _TopPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Offset offset, ImageConfiguration configuration) {
    final size = configuration.size;
    if (size == null) return;
    canvas.drawRect(
      Rect.fromLTWH(offset.dx, offset.dy, size.width, 1),
      Paint()..color = color,
    );
  }
}

/// [row] with the space under it that every list of the app keeps
/// between two rows, as the sidebar does.
Widget _gap(Widget row) => Padding(
  padding: const EdgeInsets.only(bottom: Tokens.s4),
  child: row,
);
