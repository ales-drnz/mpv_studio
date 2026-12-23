import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../shell/sections.dart';
import '../../../ui/glyphs.dart';
import '../../../ui/layout/layout.dart';
import '../../../ui/tokens.dart';
import '../../../ui/widgets/focus_ring.dart';
import '../http_options.dart' show formatChunkSize;
import '../signed_url_resolver.dart';
import '../stream_actions.dart';
import 'lab_parts.dart';
import '../../../ui/widgets/meta_line.dart';
import '../../../util/network_wait.dart';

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

  /// The bitrates read since the current entry began, oldest first.
  final _rates = <double>[];
  String? _ratesFor;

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
        setState(() => _rate(v));
      }),
    ]);
    widget.recent.addListener(_recentChanged);
  }

  void _recentChanged() {
    if (mounted) setState(() {});
  }

  void _rate(double? v) {
    final uri = _player.state.playback.playlist.current?.uri;
    if (uri != _ratesFor) {
      _rates.clear();
      _ratesFor = uri;
    }
    if (v == null || v <= 0) return;
    _rates.add(v);
    if (_rates.length > 60) _rates.removeAt(0);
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

  Widget _h3(String text) => Padding(
    padding: const EdgeInsets.only(top: 2),
    child: Text(text, style: labHeading),
  );

  // ---- Probe -------------------------------------------------------------

  Widget _probe(PlayerState state) {
    final media = state.playback.playlist.current;
    if (media == null) {
      return _quiet('Play a stream to see what the engine reads of it.');
    }
    _rate(null);
    final f = state.file;
    final net = state.network;
    final url = SignedUrlResolver.unwrap(media.uri) ?? media.uri;
    final title =
        (media.extras?['title'] as String?) ??
        (f.mediaTitle.isNotEmpty ? f.mediaTitle : url);
    final track = f.currentAudioTrack;
    final icy = f.metadata.keys.any((k) => k.startsWith('icy-'));
    final ahead = state.settings.demuxer.readahead.inMilliseconds / 1000;
    final cached = net.bufferDuration.inMilliseconds / 1000;
    final onAir = f.metadata['icy-title'];
    final sent = <(String, String)>[
      for (final h in (media.httpHeaders ?? const {}).entries) (h.key, h.value),
      if (media.httpChunkSize != null)
        ('Chunk size', formatChunkSize(media.httpChunkSize!)),
      if (media.streamLavfOptions?['reconnect_streamed'] == '1')
        ('Reconnect', 'on'),
      if (media.streamLavfOptions?['reconnect_on_network_error'] == '0')
        ('Fail fast', 'on'),
    ];
    return ListView(
      padding: _pad(const EdgeInsets.all(12)),
      children: [
        LabCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Tokens.body.copyWith(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 3),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      url.replaceFirst(RegExp('^https?://'), ''),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Tokens.numeric.copyWith(
                        fontSize: 12,
                        fontWeight: FontWeight.w400,
                        color: Tokens.fgDim,
                      ),
                    ),
                  ),
                  LabIconButton(
                    glyph: Glyphs.copy,
                    tooltip: 'Copy URL',
                    size: context.layout.isTouch ? 40 : 28,
                    onTap: () async {
                      await Clipboard.setData(ClipboardData(text: url));
                      widget.actions.toast?.call('URL copied');
                    },
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        _h3('What the engine reads'),
        const SizedBox(height: 10),
        LabCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              LabFacts([
                (
                  'Demuxer',
                  [
                    if (f.currentDemuxer.isNotEmpty) f.currentDemuxer,
                    if (icy) 'ICY',
                  ].join(metaSeparator).ifEmpty('—'),
                ),
                ('Codec', _codec(track, f.audioParams)),
                (
                  'Decoded',
                  _decoded(f.audioParams, state.output.audioOutParams),
                ),
                (
                  'Bitrate',
                  f.audioBitrate == null || f.audioBitrate! <= 0
                      ? '—'
                      : '${(f.audioBitrate! / 1000).toStringAsFixed(1)} kbps',
                ),
              ]),
              if (_rates.length > 1) ...[
                const SizedBox(height: 8),
                SizedBox(
                  height: 34,
                  child: CustomPaint(
                    painter: _Spark(
                      List.of(_rates),
                      Tokens.fgDim,
                      Tokens.surface3,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 10),
        _h3('Network'),
        const SizedBox(height: 10),
        LabCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              LabFacts([
                ('Via network', net.demuxerViaNetwork ? 'yes' : 'no'),
                if (net.wait.phase != NetworkWaitPhase.none)
                  ('Connection', networkWaitBrief(net.wait, DateTime.now())),
                (
                  'Cache ahead',
                  ahead > 0
                      ? '${cached.toStringAsFixed(1)} s of ${_secs(ahead)} s'
                      : '${cached.toStringAsFixed(1)} s',
                ),
              ]),
              if (ahead > 0) ...[
                const SizedBox(height: 6),
                LabBar(cached / ahead),
              ],
              const SizedBox(height: 8),
              LabFacts([
                ('Speed', _speed(net.cacheSpeed)),
                ('Buffering', '${net.cacheBufferingState} %'),
                if (onAir != null && onAir.isNotEmpty) ('Now on air', onAir),
              ]),
            ],
          ),
        ),
        const SizedBox(height: 10),
        _h3('Sent with it'),
        const SizedBox(height: 10),
        LabCard(
          child: sent.isEmpty
              ? Text(
                  'The defaults only: no header, no option of its own',
                  style: Tokens.body.copyWith(
                    fontSize: 12.5,
                    color: Tokens.fgFaint,
                  ),
                )
              : LabFacts(sent),
        ),
        const SizedBox(height: 14),
        _Link(
          glyph: Glyphs.engine,
          label: 'Signal path in Engine',
          onTap: () => GoRouter.maybeOf(context)?.go(Section.engine.path),
        ),
        _Link(
          glyph: Glyphs.console,
          label: 'Its log in Console',
          onTap: () => GoRouter.maybeOf(context)?.go(Section.console.path),
        ),
      ],
    );
  }

  static String _secs(double s) =>
      s == s.roundToDouble() ? '${s.round()}' : s.toStringAsFixed(1);

  static String _speed(double bytes) => bytes <= 0
      ? '—'
      : bytes >= 1 << 20
      ? '${(bytes / (1 << 20)).toStringAsFixed(1)} MB/s'
      : '${(bytes / 1024).round()} KB/s';

  static String _codec(MpvTrack? t, AudioParams p) {
    final name = t?.codec ?? p.codecName ?? p.codec;
    if (name == null || name.isEmpty) return '—';
    final rate = t?.sampleRate ?? p.sampleRate;
    final ch = t?.channelCount ?? p.channelCount;
    return [
      if (t?.codecProfile != null && t!.codecProfile!.isNotEmpty)
        '$name (${t.codecProfile})'
      else
        name,
      if (rate != null && rate > 0) _khz(rate),
      if (ch != null && ch > 0) '${ch}ch',
    ].join(' ');
  }

  static String _decoded(AudioParams inp, AudioParams out) {
    final a = inp.format;
    final b = out.format;
    if (a == null || a == Format.auto) return '—';
    final rate = out.sampleRate;
    return [
      a.mpvValue,
      if (b != null && b != Format.auto) ...[
        '→',
        b.mpvValue,
        if (rate != null && rate > 0) _khz(rate),
      ],
    ].join(' ');
  }

  static String _khz(int hz) {
    final k = hz / 1000;
    return '${k == k.roundToDouble() ? k.round() : k.toStringAsFixed(1)} kHz';
  }

  // ---- Chapters ----------------------------------------------------------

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

  // ---- Recent ------------------------------------------------------------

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

extension on String {
  String ifEmpty(String other) => isEmpty ? other : this;
}

String _time(Duration d) {
  final h = d.inHours;
  final m = d.inMinutes.remainder(60).toString().padLeft(h > 0 ? 2 : 1, '0');
  final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
  return h > 0 ? '$h:$m:$s' : '$m:$s';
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
      label: '$title, ${_time(at)}',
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
                  Text(_time(at), style: labMono),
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

class _Link extends StatelessWidget {
  const _Link({required this.glyph, required this.label, required this.onTap});

  final Glyph glyph;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final shape = Tokens.shape(8);
    return Semantics(
      link: true,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: FocusRing(
        child: Material(
          type: MaterialType.transparency,
          shape: shape,
          child: InkWell(
            onTap: onTap,
            customBorder: shape,
            child: Container(
              height: context.layout.isTouch ? 48 : 32,
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Row(
                spacing: 8,
                children: [
                  GlyphIcon(glyph, size: 16, color: Tokens.fg),
                  Expanded(
                    child: Text(
                      label,
                      style: Tokens.body.copyWith(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  GlyphIcon(Glyphs.chevronRight, size: 16, color: Tokens.fgDim),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The bitrate's line over the last readings, filled under it.
class _Spark extends CustomPainter {
  _Spark(this.values, this.line, this.fill);

  final List<double> values;
  final Color line, fill;

  @override
  void paint(Canvas canvas, Size size) {
    var lo = values.reduce((a, b) => a < b ? a : b);
    var hi = values.reduce((a, b) => a > b ? a : b);
    if (hi - lo < hi * 0.1) {
      final mid = (hi + lo) / 2;
      lo = mid * 0.9;
      hi = mid * 1.1;
    }
    final path = Path();
    for (final (i, v) in values.indexed) {
      final x = size.width * i / (values.length - 1);
      final y = size.height - 2 - (size.height - 4) * (v - lo) / (hi - lo);
      i == 0 ? path.moveTo(x, y) : path.lineTo(x, y);
    }
    final area = Path.from(path)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(area, Paint()..color = fill);
    canvas.drawPath(
      path,
      Paint()
        ..color = line
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
  }

  @override
  bool shouldRepaint(_Spark old) =>
      old.values.length != values.length ||
      old.line != line ||
      (values.isNotEmpty && old.values.last != values.last);
}
