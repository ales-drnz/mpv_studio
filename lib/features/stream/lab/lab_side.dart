import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../ui/glyphs.dart';
import '../../../ui/layout/layout.dart';
import '../../../ui/tokens.dart';
import '../../../ui/widgets/focus_ring.dart';
import '../../../util/duration_format.dart';
import '../signed_url_resolver.dart';
import '../stream_actions.dart';
import 'lab_parts.dart';
import 'lab_probe.dart';
import 'lab_recent.dart';
import 'probe_readings.dart';

/// The tabs of the Lab's side panel.
enum LabSideTab { probe, chapters, recent }

/// The side panel's width.
const double kLabSideWidth = 340;

/// The Lab's side panel: what the engine reads of the stream playing
/// (Probe), its chapters, and the URLs the Lab opened this session.
/// Follows the player while it shows.
class LabSide extends StatefulWidget {
  const LabSide({
    super.key,
    required this.actions,
    required this.recent,
    required this.tab,
    required this.onTab,
    this.bare = false,
  });

  /// Without its row of tabs and its margins: a narrow page has them in
  /// its own.
  final bool bare;

  final StreamActions actions;
  final LabRecent recent;
  final LabSideTab tab;
  final ValueChanged<LabSideTab> onTab;

  @override
  State<LabSide> createState() => _LabSideState();
}

class _LabSideState extends State<LabSide> {
  final _subs = <StreamSubscription<dynamic>>[];

  final _rates = BitrateHistory();

  PlayerApi get _player => widget.actions.player;

  @override
  void initState() {
    super.initState();
    final s = _player.stream;
    void again(Object? _) {
      if (mounted) setState(() {});
    }

    _subs.addAll([
      s.playlist.listen(again),
      s.audioParams.listen(again),
      s.audioOutParams.listen(again),
      s.metadata.listen(again),
      s.tracks.listen(again),
      s.demuxerCacheState.listen(again),
      s.networkWait.listen(again),
      s.chapters.listen(again),
      s.currentChapter.listen(again),
      s.audioBitrate.listen((v) {
        if (!mounted) return;
        setState(
          () => _rates.add(_player.state.playback.playlist.current?.uri, v),
        );
      }),
    ]);
    widget.recent.addListener(_recentChanged);
  }

  void _recentChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    widget.recent.removeListener(_recentChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = _player.state;
    final chapters = state.file.chapters;
    final playing = state.playback.playlist.current != null;
    final page = switch (widget.tab) {
      LabSideTab.probe => _probe(state),
      LabSideTab.chapters => _chapters(state),
      LabSideTab.recent => _recent(),
    };
    if (widget.bare) return page;
    return ColoredBox(
      color: Tokens.bg,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            height: 48,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: FittedBox(
              // With larger text the tabs shrink to the panel rather than overflow it.
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 2,
                children: [
                  LabPanelTab(
                    glyph: Glyphs.eye,
                    label: 'Probe',
                    on: widget.tab == LabSideTab.probe,
                    onTap: () => widget.onTab(LabSideTab.probe),
                  ),
                  LabPanelTab(
                    glyph: Glyphs.book,
                    label: 'Chapters',
                    count: playing && chapters.isNotEmpty
                        ? '${chapters.length}'
                        : '—',
                    on: widget.tab == LabSideTab.chapters,
                    onTap: () => widget.onTab(LabSideTab.chapters),
                  ),
                  LabPanelTab(
                    glyph: Glyphs.history,
                    label: 'Recent',
                    count: '${widget.recent.entries.length}',
                    on: widget.tab == LabSideTab.recent,
                    onTap: () => widget.onTab(LabSideTab.recent),
                  ),
                ],
              ),
            ),
          ),
          Container(height: 1, color: Tokens.line),
          Expanded(child: page),
        ],
      ),
    );
  }

  EdgeInsets _pad(EdgeInsets board) =>
      widget.bare ? PageEnd.padding(context, top: 4) : board;

  Widget _quiet(String text) => Padding(
    padding: EdgeInsets.symmetric(
      horizontal: widget.bare ? 4 : 20,
      vertical: 20,
    ),
    child: Text(
      text,
      style: Tokens.body.copyWith(fontSize: 13, color: Tokens.fgFaint),
    ),
  );

  Widget _probe(PlayerState state) {
    final media = state.playback.playlist.current;
    if (media == null) {
      return _quiet('Play a stream to see what the engine reads of it.');
    }
    return LabProbe(
      media: media,
      state: state,
      rates: _rates.of(media.uri),
      actions: widget.actions,
      padding: _pad(const EdgeInsets.all(12)),
    );
  }

  Widget _chapters(PlayerState state) {
    final chapters = state.file.chapters;
    if (state.playback.playlist.current == null || chapters.isEmpty) {
      return _quiet('No chapters in this stream.');
    }
    final now = state.playback.currentChapter;
    return ListView(
      padding: _pad(const EdgeInsets.fromLTRB(12, 10, 12, 14)),
      children: [
        for (final (i, c) in chapters.indexed) ...[
          if (i > 0) const SizedBox(height: Tokens.s4),
          _ChapterRow(
            index: i,
            title: c.title?.isNotEmpty == true ? c.title! : 'Chapter ${i + 1}',
            at: c.time,
            current: i == now,
            onTap: () => widget.actions.guard(() => _player.setChapter(i)),
          ),
        ],
      ],
    );
  }

  Widget _recent() {
    final entries = widget.recent.entries;
    if (entries.isEmpty) {
      return _quiet(
        'The URLs and streams you open here are listed, newest first.',
      );
    }
    return ListView(
      padding: _pad(const EdgeInsets.fromLTRB(12, 10, 12, 14)),
      children: [
        for (final (i, e) in entries.indexed) ...[
          if (i > 0) const SizedBox(height: Tokens.s4),
          _RecentRow(
            entry: e,
            onTap: () {
              widget.recent.add(e.media, label: e.label);
              widget.actions.play(e.media);
            },
          ),
        ],
      ],
    );
  }
}

class _ChapterRow extends StatelessWidget {
  const _ChapterRow({
    required this.index,
    required this.title,
    required this.at,
    required this.current,
    required this.onTap,
  });

  final int index;
  final String title;
  final Duration at;
  final bool current;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final shape = Tokens.shape(10);
    return Semantics(
      button: true,
      selected: current,
      label: '$title, ${formatDuration(at)}',
      excludeSemantics: true,
      onTap: onTap,
      child: FocusRing(
        child: Material(
          color: current ? Tokens.accentWash : Colors.transparent,
          shape: shape,
          child: InkWell(
            onTap: onTap,
            customBorder: shape,
            child: Container(
              height: context.layout.isTouch ? 48 : 36,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Row(
                spacing: 10,
                children: [
                  SizedBox(
                    width: 20,
                    child: Text(
                      '${index + 1}',
                      style: labMono.copyWith(color: Tokens.fgFaint),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Tokens.body.copyWith(
                        fontSize: 13,
                        fontWeight: current ? FontWeight.w600 : FontWeight.w400,
                      ),
                    ),
                  ),
                  Text(formatDuration(at), style: labMono),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _RecentRow extends StatelessWidget {
  const _RecentRow({required this.entry, required this.onTap});

  final LabRecentEntry entry;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final shape = Tokens.shape(10);
    final url = SignedUrlResolver.unwrap(entry.media.uri) ?? entry.media.uri;
    return Semantics(
      button: true,
      label: 'Play ${entry.label}',
      excludeSemantics: true,
      onTap: onTap,
      child: FocusRing(
        child: Material(
          type: MaterialType.transparency,
          shape: shape,
          child: InkWell(
            onTap: onTap,
            customBorder: shape,
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: 10,
                vertical: context.layout.isTouch ? 12 : 8,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 2,
                children: [
                  Text(
                    entry.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Tokens.body.copyWith(fontSize: 13),
                  ),
                  Text(
                    url.replaceFirst(RegExp('^https?://'), ''),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: labMono.copyWith(fontSize: 11.5),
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
