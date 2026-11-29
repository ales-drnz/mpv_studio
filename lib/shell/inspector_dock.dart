import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../features/now_playing/transport_actions.dart';
import '../features/now_playing/widgets/info_sheet.dart';
import '../features/queue/queue_details.dart';
import '../studio/playback_issues.dart';
import '../ui/tokens.dart';
import '../ui/widgets/button_group.dart';
import '../ui/widgets/focus_ring.dart';
import '../ui/widgets/round_icon_button.dart';
import '../util/duration_format.dart';
import '../util/reactive.dart';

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
  });

  /// What the engine read of each queued entry (its tags), for the rows'
  /// titles; without it they show what the queue was given.
  final ValueListenable<Map<Media, LoadedDetails>>? details;

  final DockController controller;
  final PlayerApi player;
  final CallGuard guard;
  final LoudnessScan? Function()? loudnessSeed;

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
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    Tokens.s12,
                    Tokens.s12,
                    Tokens.s8,
                    Tokens.s8,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: ConnectedButtonGroup(
                            items: [
                              for (final t in DockTab.values)
                                ButtonGroupItem(
                                  label: t.label,
                                  selected: t == tab,
                                  onPressed: () => controller.show(t),
                                ),
                            ],
                          ),
                        ),
                      ),
                      RoundIconButton(
                        icon: Icons.close_rounded,
                        tooltip: 'Close the side panel',
                        size: Tokens.iconMd,
                        onTap: controller.close,
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: switch (tab) {
                    DockTab.upNext => _UpNext(
                      player: player,
                      guard: guard,
                      details: details,
                    ),
                    DockTab.info => SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(
                        Tokens.s16,
                        Tokens.s8,
                        Tokens.s16,
                        Tokens.s24,
                      ),
                      child: TrackInfoReport(
                        player: player,
                        loudnessSeed: loudnessSeed?.call(),
                      ),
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

/// A caption over a part of a list ("Now playing", "Up next").
class _ListCaption extends StatelessWidget {
  const _ListCaption(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(
      Tokens.s12,
      Tokens.s16,
      Tokens.s12,
      Tokens.s8,
    ),
    child: Semantics(header: true, child: Text(text, style: Tokens.labelLg)),
  );
}

/// A row of the panel's lists: a leading mark, two lines, a time.
class _DockRow extends StatelessWidget {
  const _DockRow({
    required this.title,
    required this.onTap,
    this.subtitle,
    this.lead,
    this.trailing,
    this.current = false,
  });

  final String title;
  final String? subtitle;
  final Widget? lead;
  final String? trailing;
  final bool current;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final shape = Tokens.shape(Tokens.rSm);
    return Semantics(
      button: onTap != null,
      selected: current,
      label: [title, ?subtitle, ?trailing].join(', '),
      excludeSemantics: true,
      onTap: onTap,
      child: FocusRing(
        shape: shape,
        inside: true,
        child: Material(
          color: current ? Tokens.accentWash : Colors.transparent,
          shape: shape,
          child: InkWell(
            onTap: onTap,
            customBorder: shape,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: Tokens.s48),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: Tokens.s12,
                  vertical: Tokens.s4,
                ),
                child: Row(
                  children: [
                    SizedBox(
                      width: Tokens.s24,
                      child: Center(child: lead),
                    ),
                    const SizedBox(width: Tokens.s12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Tokens.body.copyWith(
                              fontWeight: current
                                  ? FontWeight.w600
                                  : FontWeight.w500,
                            ),
                          ),
                          if (subtitle != null)
                            Text(
                              subtitle!,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Tokens.label,
                            ),
                        ],
                      ),
                    ),
                    if (trailing != null) ...[
                      const SizedBox(width: Tokens.s12),
                      Text(trailing!, style: Tokens.numeric),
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
  const _UpNext({required this.player, required this.guard, this.details});

  final PlayerApi player;
  final CallGuard guard;
  final ValueListenable<Map<Media, LoadedDetails>>? details;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: details ?? _noDetails,
    builder: (context, loaded, _) => _list(context, loaded),
  );

  static final _noDetails = ValueNotifier<Map<Media, LoadedDetails>>(const {});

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
            return _DockRow(
              title: info.title,
              subtitle: info.artist ?? info.origin.label,
              trailing: info.duration == null
                  ? null
                  : formatDuration(info.duration!),
              current: current,
              lead: current
                  ? Icon(
                      Icons.graphic_eq_rounded,
                      size: Tokens.iconMd,
                      color: Tokens.accent,
                    )
                  : Text('${i + 1}', style: Tokens.numeric),
              onTap: current ? null : () => guard(() => player.jump(i)),
            );
          }

          // Built as it scrolls: a queue can hold thousands of entries.
          final current = playlist.index >= 0;
          final head = current ? 2 : 0;
          final rest = items.length - next;
          return ListView.builder(
            padding: const EdgeInsets.fromLTRB(
              Tokens.s8,
              0,
              Tokens.s8,
              Tokens.s16,
            ),
            itemCount: head + 1 + math.max(rest, 0),
            itemBuilder: (context, i) {
              if (current && i == 0) return const _ListCaption('Now playing');
              if (current && i == 1) return row(playlist.index);
              if (i == head) {
                return rest > 0
                    ? const _ListCaption('Up next')
                    : const Padding(
                        padding: EdgeInsets.only(top: Tokens.s16),
                        child: _Empty('Nothing after this track'),
                      );
              }
              return row(next + i - head - 1);
            },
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
          padding: const EdgeInsets.fromLTRB(
            Tokens.s8,
            Tokens.s8,
            Tokens.s8,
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
