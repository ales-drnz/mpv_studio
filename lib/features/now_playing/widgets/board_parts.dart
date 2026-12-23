import 'package:flutter/material.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../studio/playback_issues.dart';
import '../../../ui/glyphs.dart';
import '../../../ui/layout/adaptive_menu.dart';
import '../../../ui/tokens.dart';
import '../../../ui/widgets/button_group.dart';
import '../../../ui/widgets/focus_ring.dart';
import '../../../ui/widgets/state_pill.dart';
import '../../../util/delivery.dart';
import '../../../util/duration_format.dart' show markEstimated;
import '../../stream/favorites_controller.dart';
import '../../stream/media_server.dart' show ServerKind;
import '../../../util/reactive.dart';
import '../playback_scope.dart';
import '../track_identity.dart';
import '../transport_actions.dart';
import 'cover_art.dart';
import 'board_meters.dart';
import 'waveform/waveform_controls.dart';
import 'waveform/waveform_board_painter.dart';
import 'waveform/waveform_meter.dart';
import '../../../ui/widgets/meta_line.dart';
import '../../../util/track_length.dart';

/// The wide Now Playing of the design board, in three blocks on the
/// stage: the hero (cover, title, byline, technical chips, the view
/// switches), the waveform card and the meter card.

/// The hero: 192 high, the 188 cover in its 32 corner, the queue line,
/// the title at 52, the artist and the album, the chips; the Waveform and
/// Meters switches on its top right.
class BoardHero extends StatelessWidget {
  const BoardHero({
    super.key,
    this.favorites,
    required this.showWaveform,
    required this.showMeters,
    required this.onWaveform,
    required this.onMeters,
    this.low = false,
  });

  /// A low window: a smaller cover and title, the room to the cards.
  final bool low;

  /// The favourites of server tracks: the heart shows for those.
  final FavoritesController? favorites;

  final bool showWaveform;
  final bool showMeters;
  final VoidCallback onWaveform;
  final VoidCallback onMeters;

  static const double height = 192, lowHeight = 136;

  static String? _tag(Map<String, String> tags, List<String> keys) {
    for (final k in keys) {
      for (final e in tags.entries) {
        if (e.key.toLowerCase() == k && e.value.trim().isNotEmpty) {
          return e.value.trim();
        }
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final scope = PlaybackScope.of(context);
    final player = scope.player;
    return SizedBox(
      height: low ? lowHeight : height,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
        child: Stack(
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                CoverArtView(
                  player: player,
                  size: low ? 132 : 188,
                  radius: low ? 24 : 32,
                ),
                const SizedBox(width: 24),
                Expanded(
                  child: LiveTrackIdentity(
                    player: player,
                    builder: (context, id) {
                      final pl = player.state.playback.playlist;
                      final tags = player.state.file.metadata;
                      final year = _tag(tags, ['date', 'year']);
                      final track = _tag(tags, ['track', 'tracknumber']);
                      final path = player.state.file.playlistPath;
                      final from = path.isEmpty
                          ? null
                          : path.split(RegExp(r'[\\/]')).last;
                      final over = Tokens.label.copyWith(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: Tokens.fgFaint,
                      );
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 2),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.end,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (pl.index >= 0 && pl.items.isNotEmpty)
                              Row(
                                children: [
                                  Text('Queue', style: over),
                                  const SizedBox(width: 8),
                                  Text(
                                    '${pl.index + 1} / ${pl.items.length}',
                                    style: Tokens.numeric.copyWith(
                                      fontSize: 12,
                                      color: Tokens.fgFaint,
                                    ),
                                  ),
                                  if (from != null) ...[
                                    MetaRule(style: over),
                                    Flexible(
                                      child: Text(
                                        'from $from',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: over,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            SizedBox(height: low ? 4 : 8),
                            Semantics(
                              header: true,
                              child: Text(
                                id.displayTitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Tokens.display.copyWith(
                                  fontSize: low ? 36 : 52,
                                  height: 1.02,
                                  letterSpacing: -1,
                                ),
                              ),
                            ),
                            SizedBox(height: low ? 4 : 8),
                            _Byline(
                              artist: id.artist,
                              album: id.album,
                              extra: [
                                ?year,
                                if (track != null) 'track $track',
                              ].join(metaSeparator),
                            ),
                            SizedBox(height: low ? 8 : 14),
                            BoardChips(player: player, scope: scope),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
            Positioned(
              right: 0,
              top: 0,
              child: Row(
                children: [
                  if (favorites case final f?) ...[
                    _Heart(player: player, favorites: f),
                    const SizedBox(width: 8),
                  ],
                  _ViewSwitch(
                    label: 'Waveform',
                    on: showWaveform,
                    onTap: onWaveform,
                    first: true,
                  ),
                  const SizedBox(width: 2),
                  _ViewSwitch(label: 'Meters', on: showMeters, onTap: onMeters),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Byline extends StatelessWidget {
  const _Byline({this.artist, this.album, this.extra = ''});

  final String? artist;
  final String? album;
  final String extra;

  @override
  Widget build(BuildContext context) {
    final link = Tokens.body.copyWith(
      fontSize: 16,
      fontWeight: FontWeight.w500,
      color: Tokens.fg,
    );
    return Row(
      children: [
        if (artist != null) Flexible(child: _one(artist!, link)),
        if (artist != null && album != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: GlyphIcon(
              Glyphs.chevronRight,
              size: 16,
              color: Tokens.fgDim,
            ),
          ),
        if (album != null) Flexible(child: _one(album!, link)),
        if (extra.isNotEmpty) ...[
          const SizedBox(width: 10),
          MetaLine.text(
            extra,
            maxLines: null,
            overflow: TextOverflow.clip,
            style: Tokens.numeric.copyWith(fontSize: 16, color: Tokens.fgFaint),
          ),
        ],
      ],
    );
  }

  /// A link of the byline, underlined in the hairline tone 4 under the
  /// baseline, as the board has it.
  static Widget _one(String text, TextStyle style) => IntrinsicWidth(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: style.copyWith(height: 1.25),
        ),
        Container(height: 1, color: Tokens.line2),
      ],
    ),
  );
}

/// The view switches of the hero: a connected pair, each in the
/// secondary selection fill with a check while its card shows.
class _ViewSwitch extends StatelessWidget {
  const _ViewSwitch({
    required this.label,
    required this.on,
    required this.onTap,
    this.first = false,
  });

  final String label;
  final bool on;
  final VoidCallback onTap;
  final bool first;

  @override
  Widget build(BuildContext context) {
    final shape = connectedSegmentShape(first: first, last: !first);
    final fg = on ? Tokens.onAccentContainer : Tokens.onTonal;
    return Semantics(
      button: true,
      toggled: on,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: FocusRing(
        shape: shape,
        child: Material(
          color: on ? Tokens.accentContainer : Tokens.tonal,
          shape: shape,
          child: InkWell(
            onTap: onTap,
            customBorder: shape,
            child: SizedBox(
              height: 32,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (on) ...[
                      GlyphIcon(Glyphs.check, size: 16, color: fg),
                      const SizedBox(width: 6),
                    ],
                    Text(
                      label,
                      style: Tokens.labelLg.copyWith(fontSize: 12.5, color: fg),
                    ),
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

/// The track's technical chips: codec, rate, channels, loudness, the
/// ReplayGain of its tags.
class BoardChips extends StatelessWidget {
  const BoardChips({super.key, required this.player, required this.scope});

  final PlayerApi player;
  final PlaybackScope scope;

  static String? _channels(AudioParams p) => switch (p.channelCount) {
    1 => '1.0',
    2 => '2.0',
    6 => '5.1',
    8 => '7.1',
    null => switch (p.hrChannels) {
      'mono' => '1.0',
      'stereo' => '2.0',
      _ => p.hrChannels,
    },
    final n => '$n ch',
  };

  /// A ReplayGain tag ("-6.10 dB") as a number.
  static double? _gain(String? tag) => tag == null
      ? null
      : double.tryParse(
          RegExp(r'[-+]?\d+(\.\d+)?').firstMatch(tag)?.group(0) ?? '',
        );

  @override
  Widget build(BuildContext context) => Live<AudioParams>(
    stream: player.stream.audioParams,
    initial: player.state.file.audioParams,
    builder: (context, p) => Live<LoudnessScan?>(
      stream: player.stream.loudnessScan,
      initial: scope.loudnessSeed?.call(),
      builder: (context, scan) {
        final hz = p.sampleRate;
        final rg = BoardHero._tag(player.state.file.metadata, [
          'replaygain_track_gain',
        ]);
        final lufs = scan?.integrated;
        final chips = [
          ?(p.codecName ?? p.codec)?.toUpperCase(),
          if (hz != null && hz > 0)
            '${(hz / 1000).toStringAsFixed(hz % 1000 == 0 ? 0 : 1)} kHz',
          ?_channels(p),
          if (lufs != null && lufs.isFinite)
            '${lufs < 0 ? '−' : ''}${lufs.abs().toStringAsFixed(1)} LUFS',
          if (_gain(rg) case final g?)
            'RG ${g < 0 ? '−' : '+'}${g.abs().toStringAsFixed(1)} dB',
        ];
        // One row, as the board has it: a narrow window clips the last.
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          physics: const NeverScrollableScrollPhysics(),
          child: Row(
            spacing: 6,
            children: [
              for (final c in chips)
                Container(
                  height: 26,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  alignment: Alignment.center,
                  decoration: ShapeDecoration(
                    color: Tokens.surface3,
                    shape: Tokens.shape(Tokens.rXs),
                  ),
                  child: Text(
                    c,
                    style: Tokens.numeric.copyWith(
                      fontSize: 11.5,
                      color: Tokens.fgDim,
                    ),
                  ),
                ),
              if (player.state.playback.playlist.current case final m?)
                if (deliveryOf(m) case final d?) _DeliveryChip(d),
            ],
          ),
        );
      },
    ),
  );
}

/// A small icon button of a card's toolbar: [size] across, washed when
/// [on].
class WaveToolIcon extends StatelessWidget {
  const WaveToolIcon({
    super.key,
    this.size = 32,
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.on = false,
    this.toggle = false,
  });

  final double size;
  final Glyph icon;
  final String tooltip;
  final VoidCallback? onTap;
  final bool on;

  /// Reads as a switch to a screen reader.
  final bool toggle;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: tooltip,
    toggled: toggle ? on : null,
    excludeSemantics: true,
    onTap: onTap,
    child: Tooltip(
      message: tooltip,
      child: FocusRing(
        shape: const CircleBorder(),
        child: Material(
          color: on ? Tokens.accentWash : Colors.transparent,
          shape: const CircleBorder(),
          child: InkWell(
            onTap: onTap,
            customBorder: const CircleBorder(),
            child: SizedBox.square(
              dimension: size,
              child: Center(
                child: GlyphIcon(
                  icon,
                  size: size >= 40 ? 20 : 18,
                  color: onTap == null
                      ? Tokens.fgFaint
                      : on
                      ? Tokens.fg
                      : Tokens.fgDim,
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class _Sep extends StatelessWidget {
  const _Sep();

  @override
  Widget build(BuildContext context) => Container(
    width: 1,
    height: 20,
    margin: const EdgeInsets.symmetric(horizontal: 6),
    color: Tokens.line2,
  );
}

/// The waveform card: its toolbar (zoom out, in, the whole track, the
/// zoom factor; following the playhead, the A-B loop, the chapters; the
/// time under the pointer and the position to the millisecond), the
/// meter (with the ruler and the chapter lane), and the A-B loop bar
/// while a loop is set.
class WaveformCard extends StatelessWidget {
  const WaveformCard({
    super.key,
    required this.meter,
    required this.controller,
    required this.showChapters,
    required this.onChapters,
  });

  /// The waveform itself, made by the page (it keeps one identity across
  /// layouts).
  final Widget meter;
  final WaveformController controller;
  final bool showChapters;
  final VoidCallback onChapters;

  static String _ms(Duration d) => formatDurationMs(d);

  @override
  Widget build(BuildContext context) {
    final scope = PlaybackScope.of(context);
    final player = scope.player;
    final notify = feedbackFor(context);
    final ro = Tokens.numeric.copyWith(fontSize: 12, color: Tokens.fgDim);
    final strong = ro.copyWith(color: Tokens.fg);
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 12),
      decoration: ShapeDecoration(
        color: Tokens.surface,
        shape: Tokens.shape(Tokens.rLg),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 40,
            child: ListenableBuilder(
              listenable: controller,
              builder: (context, _) => Row(
                spacing: 4,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: Text(
                      'Waveform',
                      style: Tokens.label.copyWith(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: Tokens.fgDim,
                      ),
                    ),
                  ),
                  WaveToolIcon(
                    icon: Glyphs.zoomOut,
                    tooltip: 'Zoom out',
                    onTap: controller.canZoomOut ? controller.zoomOut : null,
                  ),
                  WaveToolIcon(
                    icon: Glyphs.zoomIn,
                    tooltip: 'Zoom in',
                    onTap: controller.canZoomIn ? controller.zoomIn : null,
                  ),
                  WaveToolIcon(
                    icon: Glyphs.fit,
                    tooltip: 'The whole track',
                    onTap: controller.canZoomOut ? controller.fit : null,
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Text(
                      '×${controller.factor.toStringAsFixed(1)}',
                      style: ro,
                    ),
                  ),
                  const _Sep(),
                  WaveToolIcon(
                    icon: Glyphs.follow,
                    tooltip: 'Follow the playhead',
                    toggle: true,
                    on: controller.follow,
                    onTap: () => controller.follow = !controller.follow,
                  ),
                  Live<Duration?>(
                    stream: player.stream.abLoopA,
                    initial: player.state.playback.abLoopA,
                    builder: (context, a) => WaveToolIcon(
                      icon: Glyphs.loop,
                      tooltip: a == null ? 'Loop from here' : 'Clear the loop',
                      toggle: true,
                      on: a != null,
                      onTap: () => a == null
                          ? cycleAbLoop(player, scope.guard, notify: notify)
                          : clearLoop(player, scope.guard),
                    ),
                  ),
                  WaveToolIcon(
                    icon: Glyphs.chapters,
                    tooltip: showChapters
                        ? 'Hide the chapters'
                        : 'Show the chapters',
                    toggle: true,
                    onTap: onChapters,
                  ),
                  const Spacer(),
                  // The time under the pointer takes its place.
                  if (controller.scan case final scan?
                      when controller.hover == null) ...[
                    WaveformScanIndicator(fraction: scan.fraction),
                    const SizedBox(width: 8),
                  ],
                  if (controller.hover case final at?) ...[
                    Text.rich(
                      TextSpan(
                        children: [
                          const TextSpan(text: 'cursor '),
                          TextSpan(text: _ms(at), style: strong),
                        ],
                      ),
                      style: ro,
                    ),
                    const _Sep(),
                  ],
                  Live<Duration>(
                    stream: player.stream.position,
                    initial: player.state.playback.position,
                    builder: (context, pos) => Live<Duration>(
                      stream: player.lengthChanges,
                      initial: player.length,
                      // No length but playing on: a live stream says so.
                      builder: (context, dur) =>
                          dur <= Duration.zero && pos <= Duration.zero
                          ? Text('-:--', style: ro)
                          : dur <= Duration.zero
                          ? Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(_ms(pos), style: strong),
                                const SizedBox(width: 8),
                                // The card's own live mark: behind the
                                // newest audio, the way back to it.
                                if (controller.awayFromLive)
                                  GoLiveButton(onTap: controller.goLive)
                                else
                                  const StatePill('LIVE'),
                              ],
                            )
                          : Text.rich(
                              TextSpan(
                                children: [
                                  TextSpan(text: _ms(pos), style: strong),
                                  TextSpan(
                                    text:
                                        ' / ${markEstimated(_ms(dur), player.state.playback.durationEstimated)}',
                                  ),
                                ],
                              ),
                              style: ro,
                            ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Expanded(child: meter),
          LoopRegionBar(player: player, guard: scope.guard),
        ],
      ),
    );
  }
}

/// Brings a live stream back to its newest audio.
class GoLiveButton extends StatelessWidget {
  const GoLiveButton({super.key, required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: 'Follow the live end',
    child: Semantics(
      button: true,
      label: 'Go live',
      excludeSemantics: true,
      onTap: onTap,
      child: FocusRing(
        child: Material(
          color: Tokens.surface3,
          shape: Tokens.pill,
          child: InkWell(
            onTap: onTap,
            customBorder: Tokens.pill,
            child: Container(
              height: 28,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              alignment: Alignment.center,
              child: Text(
                'Go live',
                style: Tokens.label.copyWith(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: Tokens.fg,
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// The A-B loop under the waveform while one is set: a switch that
/// clears it, A and B to the millisecond, the length, how many times it
/// repeats, Clear.
class LoopRegionBar extends StatelessWidget {
  const LoopRegionBar({
    super.key,
    required this.player,
    required this.guard,
    this.stacked = false,
  });

  /// A phone's: the points on one line, the repeats and Clear under them.
  final bool stacked;

  final PlayerApi player;
  final CallGuard guard;

  static const _counts = <int?>[null, 1, 2, 3, 5, 10];

  Future<void> _repeat(BuildContext context, int? count) async {
    final box = context.findRenderObject() as RenderBox?;
    final at = box?.localToGlobal(box.size.bottomLeft(Offset.zero));
    final picked = await showStudioMenu<int>(
      context,
      position: at,
      title: 'Repeat',
      items: [
        for (final n in _counts)
          StudioMenuItem(
            value: n ?? 0,
            label: switch (n) {
              null => 'Forever',
              1 => 'Once',
              _ => '$n times',
            },
            icon: n == count ? Icons.check_rounded : null,
          ),
      ],
    );
    if (picked == null) return;
    await guard(() => player.setAbLoopCount(picked == 0 ? null : picked));
  }

  @override
  Widget build(BuildContext context) => Live<Duration?>(
    stream: player.stream.abLoopA,
    initial: player.state.playback.abLoopA,
    builder: (context, a) => Live<Duration?>(
      stream: player.stream.abLoopB,
      initial: player.state.playback.abLoopB,
      builder: (context, b) {
        if (a == null) return const SizedBox.shrink();
        final k = Tokens.label.copyWith(fontSize: 12, color: Tokens.fgDim);
        final mono = Tokens.numeric.copyWith(fontSize: 12.5, color: Tokens.fg);
        Widget value(String v) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: ShapeDecoration(
            color: Tokens.surface2,
            shape: Tokens.shape(Tokens.rXs),
          ),
          child: Text(v, style: mono),
        );
        final h = stacked ? 40.0 : 30.0;
        final repeat = Live<int?>(
          stream: player.stream.abLoopCount,
          initial: player.state.playback.abLoopCount,
          builder: (context, count) => Builder(
            builder: (context) => Semantics(
              button: true,
              label: 'Repeat',
              value: count == null ? 'forever' : '$count times',
              excludeSemantics: true,
              onTap: () => _repeat(context, count),
              child: FocusRing(
                shape: Tokens.shape(Tokens.rXs),
                child: Material(
                  color: Tokens.surface2,
                  shape: Tokens.shape(Tokens.rXs),
                  child: InkWell(
                    onTap: () => _repeat(context, count),
                    customBorder: Tokens.shape(Tokens.rXs),
                    child: Container(
                      height: h,
                      padding: const EdgeInsets.only(left: 10, right: 8),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        spacing: 4,
                        children: [
                          Text(count == null ? '∞' : '$count×', style: mono),
                          // How many are still to come, once it runs.
                          if (count != null)
                            Live<int?>(
                              stream: player.stream.remainingAbLoops,
                              initial: player.state.playback.remainingAbLoops,
                              builder: (context, left) => left == null
                                  ? const SizedBox.shrink()
                                  : Text('$left left', style: k),
                            ),
                          GlyphIcon(
                            Glyphs.chevronDown,
                            size: 16,
                            color: Tokens.fg,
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
        final clear = Semantics(
          button: true,
          label: 'Clear the loop',
          excludeSemantics: true,
          onTap: () => clearLoop(player, guard),
          child: FocusRing(
            shape: Tokens.pill,
            child: Material(
              type: MaterialType.transparency,
              shape: Tokens.pill,
              child: InkWell(
                onTap: () => clearLoop(player, guard),
                customBorder: Tokens.pill,
                child: Container(
                  height: h,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 8,
                    children: [
                      GlyphIcon(Glyphs.close, size: 16, color: Tokens.fg),
                      Text(
                        'Clear',
                        style: Tokens.label.copyWith(
                          fontSize: 12.5,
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
        );
        if (stacked) {
          return Container(
            margin: const EdgeInsets.only(top: 8),
            padding: const EdgeInsets.all(8),
            decoration: ShapeDecoration(
              color: Tokens.surface3,
              shape: Tokens.shape(Tokens.rMd),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 8,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Row(
                      spacing: 8,
                      children: [
                        Text('A', style: k),
                        Text(WaveformCard._ms(a), style: mono),
                        const SizedBox(width: 2),
                        Text('B', style: k),
                        Text(
                          b == null ? 'set B' : WaveformCard._ms(b),
                          style: mono,
                        ),
                        if (b != null) ...[
                          const SizedBox(width: 2),
                          Text('length', style: k),
                          Text(WaveformCard._ms(b - a), style: mono),
                        ],
                      ],
                    ),
                  ),
                ),
                Row(
                  children: [
                    const SizedBox(width: 8),
                    Text('Repeat', style: k),
                    const SizedBox(width: 8),
                    repeat,
                    const Spacer(),
                    clear,
                  ],
                ),
              ],
            ),
          );
        }
        return Container(
          height: 40,
          margin: const EdgeInsets.only(top: 8),
          padding: const EdgeInsets.only(left: 10, right: 5),
          decoration: ShapeDecoration(
            color: Tokens.surface3,
            shape: Tokens.shape(Tokens.rSm),
          ),
          child: LayoutBuilder(
            builder: (context, box) => Row(
              spacing: 8,
              children: [
                Semantics(
                  toggled: true,
                  label: 'Loop A-B',
                  onTap: () => clearLoop(player, guard),
                  excludeSemantics: true,
                  child: GestureDetector(
                    onTap: () => clearLoop(player, guard),
                    child: const _SmallSwitch(),
                  ),
                ),
                Text(
                  'Loop A–B',
                  style: Tokens.label.copyWith(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: Tokens.fg,
                  ),
                ),
                const SizedBox(width: 0),
                Text('A', style: k),
                value(WaveformCard._ms(a)),
                const SizedBox(width: 0),
                Text('B', style: k),
                value(b == null ? 'set B' : WaveformCard._ms(b)),
                // A narrow card leaves out what A and B already say.
                if (b != null &&
                    box.maxWidth >=
                        MediaQuery.textScalerOf(context).scale(640)) ...[
                  const SizedBox(width: 0),
                  Text('length', style: k),
                  Text(WaveformCard._ms(b - a), style: mono),
                ],
                const Spacer(),
                Text('Repeat', style: k),
                repeat,
                clear,
              ],
            ),
          ),
        );
      },
    ),
  );
}

/// The loop bar's switch, on: a 36 by 20 accent track, its 14 knob at the
/// right.
class _SmallSwitch extends StatelessWidget {
  const _SmallSwitch();

  @override
  Widget build(BuildContext context) => Container(
    width: 36,
    height: 20,
    padding: const EdgeInsets.all(3),
    alignment: Alignment.centerRight,
    decoration: ShapeDecoration(color: Tokens.accent, shape: Tokens.pill),
    child: Container(
      width: 14,
      height: 14,
      decoration: BoxDecoration(color: Tokens.onAccent, shape: BoxShape.circle),
    ),
  );
}

/// The meter card: the output spectrum, the PPM and the loudness, side
/// by side, 16 apart, a hairline after the spectrum.
class MeterCard extends StatelessWidget {
  const MeterCard({super.key});

  @override
  Widget build(BuildContext context) => Container(
    // The right 12 is the loudness column's, where its scroll bar runs.
    padding: const EdgeInsets.fromLTRB(12, 10, 0, 12),
    decoration: ShapeDecoration(
      color: Tokens.surface,
      shape: Tokens.shape(Tokens.rLg),
    ),
    child: LayoutBuilder(
      builder: (context, card) => Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 16,
        children: [
          const Expanded(child: BoardSpectrum()),
          Container(width: 1, color: Tokens.line),
          // The figures beside the bars where the spectrum keeps its room.
          if (card.maxWidth >= 720)
            const SizedBox(
              width: BoardPpm.wideWidth,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  MeterHead('Level${metaSeparator}dBFS'),
                  Expanded(child: BoardPpm(narrow: false)),
                ],
              ),
            )
          else
            const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                MeterHead('Level${metaSeparator}dBFS'),
                Expanded(child: BoardPpm()),
              ],
            ),
          SizedBox(
            width: 132 + Tokens.scrollGutter,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Padding(
                  padding: EdgeInsets.only(right: Tokens.scrollGutter),
                  child: MeterHead('Loudness${metaSeparator}LUFS'),
                ),
                // A short card sets each box on one line, so the three
                // still show; shorter still, the boxes scroll rather than
                // clip, the card's right 12 left to the bar.
                Flexible(
                  child: LayoutBuilder(
                    builder: (context, c) =>
                        c.maxHeight >= BoardLoudness.fullHeight
                        ? const Padding(
                            padding: EdgeInsets.only(
                              right: Tokens.scrollGutter,
                            ),
                            child: BoardLoudness(fill: true),
                          )
                        : const SingleChildScrollView(
                            padding: EdgeInsets.only(
                              right: Tokens.scrollGutter,
                            ),
                            child: BoardLoudness(dense: true),
                          ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

/// Whether the track is played as it is or re-encoded on the way: a chip
/// with a dot, green or amber.
class _DeliveryChip extends StatelessWidget {
  const _DeliveryChip(this.delivery);

  final Delivery delivery;

  @override
  Widget build(BuildContext context) {
    final color = delivery == Delivery.direct ? Tokens.green : Tokens.amber;
    return Container(
      height: 26,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: ShapeDecoration(
        color: Tokens.surface3,
        shape: Tokens.shape(Tokens.rXs),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 6,
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          Text(
            delivery.label,
            style: Tokens.label.copyWith(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

/// The heart of a server track: in its favourites or not, toggled with a
/// click; nothing for a track that is no server's.
class _Heart extends StatelessWidget {
  const _Heart({required this.player, required this.favorites});

  final PlayerApi player;
  final FavoritesController favorites;

  @override
  Widget build(BuildContext context) => Live<Playlist>(
    stream: player.stream.playlist,
    initial: player.state.playback.playlist,
    builder: (context, pl) {
      final extras = pl.current?.extras;
      final id = extras?['serverId'];
      final kind = ServerKind.values
          .where((k) => k.name == extras?['server'])
          .firstOrNull;
      if (id is! String || kind == null) return const SizedBox.shrink();
      return ListenableBuilder(
        listenable: favorites,
        builder: (context, _) {
          final on = favorites.resolved(
            kind,
            id,
            extras?['isFavorite'] == true,
          );
          void flip() => favorites.setFavorite(kind, id, !on);
          return Semantics(
            button: true,
            toggled: on,
            label: 'Favourite',
            excludeSemantics: true,
            onTap: flip,
            child: Tooltip(
              message: on ? 'Remove from favourites' : 'Add to favourites',
              child: FocusRing(
                shape: const CircleBorder(),
                child: Material(
                  type: MaterialType.transparency,
                  shape: const CircleBorder(),
                  child: InkWell(
                    onTap: flip,
                    customBorder: const CircleBorder(),
                    child: SizedBox.square(
                      dimension: 32,
                      child: Center(
                        child: GlyphIcon(
                          on ? Glyphs.heartFilled : Glyphs.heart,
                          size: 18,
                          color: on ? Tokens.fg : Tokens.fgDim,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      );
    },
  );
}
