import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../shell/dock_info.dart';
import '../../../shell/sections.dart';
import '../../../studio/playback_issues.dart';
import '../../../ui/glyphs.dart';
import '../../../ui/tokens.dart';
import '../../../ui/widgets/button_group.dart';
import '../../../util/duration_format.dart';
import '../../../ui/widgets/controls/board_rows.dart';
import '../../../ui/widgets/escape_closes.dart';
import '../../../ui/widgets/focus_ring.dart';
import '../../../ui/widgets/state_pill.dart';
import '../../../ui/widgets/studio_snack.dart';
import '../../../util/delivery.dart';
import '../../../util/reactive.dart';
import '../../stream/favorites_controller.dart';
import '../../stream/media_server.dart';
import '../playback_scope.dart';
import '../track_identity.dart';
import '../transport_actions.dart';
import '../widgets/board_meters.dart';
import '../widgets/board_parts.dart'
    show GoLiveButton, LoopRegionBar, WaveToolIcon;
import '../widgets/cover_art.dart';
import '../widgets/double_tap_seek.dart';
import '../widgets/info_sheet.dart';
import '../widgets/playback_states.dart';
import '../widgets/speed_pitch.dart';
import '../widgets/volume_control.dart';
import '../widgets/waveform/waveform_board_painter.dart' show formatDurationMs;
import '../widgets/waveform/waveform_controls.dart';
import '../widgets/waveform/waveform_meter.dart';
import '../../../ui/layout/layout.dart';
import '../widgets/playback_busy.dart';
import '../../../ui/widgets/studio_spinner.dart';
import '../../queue/queue_groups.dart' show mediaFileName;
import '../../../ui/widgets/meta_line.dart';
import '../../../util/track_length.dart';

part 'phone_controls.dart';
part 'phone_meters.dart';
part 'phone_seek.dart';
part 'phone_track_info.dart';

/// The phone's full-screen Now Playing, as the design board draws it: a
/// top bar (close, where it plays from, a menu), the cover in the
/// expressive cookie shape, the title with the favourite, the technical
/// chips, the wavy seek line with the chapter, the transport (previous,
/// a play that morphs, next), a connected group of modes (Shuffle,
/// Repeat, Speed, A-B) and the speed and pitch opening in place under
/// it. It scrolls when the window is lower than the board.
///
/// [onClose] closes it (the arrow, a swipe down on the top half).
class PhoneNowPlaying extends StatefulWidget {
  const PhoneNowPlaying({
    super.key,
    this.onClose,
    this.favorites,
    this.waveformKey,
  });

  final VoidCallback? onClose;
  final FavoritesController? favorites;

  /// The waveform's identity, shared with the desktop's page, so a window
  /// resized from one to the other keeps the waveform it has read.
  final Key? waveformKey;

  /// The cover's side on the board.
  static const double cover = 232;

  /// The cover's side on a tablet standing up.
  static const double tabletCover = 320;

  /// The narrowest page that puts the player and its graphs side by side,
  /// when it is also wider than it is high.
  static const double sideWidth = 620;

  /// The narrowest page that shows the waveform and the meters.
  static const double cardsWidth = 300;

  @override
  State<PhoneNowPlaying> createState() => _PhoneNowPlayingState();
}

class _PhoneNowPlayingState extends State<PhoneNowPlaying> {
  /// Whether the speed and pitch are open under the modes.
  bool _speedOpen = false;

  /// A swipe down this fast closes the page.
  static const double _swipe = 300;

  /// A pull down past the top this far closes it, when the page scrolls.
  static const double _pull = 96;

  /// Whether the page is taller than the screen (a small phone, large
  /// text): the scroll then takes the drags, and a pull past the top
  /// closes it.
  bool _scrolls = false;
  double _pulled = 0;

  /// The pull under way has closed the page: once each.
  bool _asked = false;

  bool _onScroll(ScrollNotification n, VoidCallback? close) {
    if (n.depth != 0) return false;
    switch (n) {
      case OverscrollNotification(:final overscroll) when overscroll < 0:
        _pulled -= overscroll;
      case ScrollUpdateNotification(:final metrics) when metrics.pixels < 0:
        _pulled = -metrics.pixels;
      // A quick swipe down from the top closes it, as when nothing scrolls.
      case ScrollEndNotification(:final dragDetails, :final metrics):
        final swiped = (dragDetails?.primaryVelocity ?? 0) > _swipe;
        final pulled = _pulled > 0 && metrics.pixels <= 0;
        final asked = _asked;
        _pulled = 0;
        _asked = false;
        if (swiped && pulled && !asked) close?.call();
        return false;
      default:
    }
    if (close != null && _pulled > _pull && !_asked) {
      _asked = true;
      close();
    }
    return false;
  }

  /// The waveform card keeps its state when a turn of the device moves it
  /// to the other column.
  final _waveCard = GlobalKey(debugLabel: 'phone waveform card');

  @override
  Widget build(BuildContext context) {
    final scope = PlaybackScope.of(context);
    final close = widget.onClose;
    return LayoutBuilder(
      builder: (context, c) {
        final side =
            c.maxWidth >= PhoneNowPlaying.sideWidth && c.maxWidth > c.maxHeight;
        final low = side && c.maxHeight < 480;
        final bar = _TopBar(
          player: scope.player,
          guard: scope.guard,
          onClose: close,
        );
        final Widget page;
        if (side) {
          page = Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const PlaybackBanners(),
              _closing(close, bar),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: _player(
                        cover: low
                            ? 88
                            : math.min(
                                PhoneNowPlaying.cover,
                                c.maxHeight * 0.34,
                              ),
                        low: low,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: _graphs(),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: Tokens.s16),
            ],
          );
        } else {
          final tablet = c.maxWidth >= 560 && c.maxHeight >= 1000;
          final cover = tablet
              ? PhoneNowPlaying.tabletCover
              : PhoneNowPlaying.cover;
          page = Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const PlaybackBanners(),
              _closing(
                close,
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    bar,
                    const SizedBox(height: 4),
                    Center(
                      child: _CookieCover(player: scope.player, size: cover),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              ..._player(),
              // A window too narrow for their figures leaves them out.
              if (c.maxWidth >= PhoneNowPlaying.cardsWidth) ...[
                const SizedBox(height: 6),
                ..._graphs(),
              ] else
                PhoneChapters(player: scope.player, guard: scope.guard),
              const SizedBox(height: Tokens.s24),
            ],
          );
        }
        return NotificationListener<Notification>(
          onNotification: (n) {
            if (n is ScrollMetricsNotification && n.depth == 0) {
              final scrolls = n.metrics.maxScrollExtent > 0;
              if (scrolls != _scrolls) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted) setState(() => _scrolls = scrolls);
                });
              }
            } else if (n is ScrollNotification) {
              _onScroll(n, close);
            }
            return false;
          },
          child: SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: c.maxHeight),
              child: page,
            ),
          ),
        );
      },
    );
  }

  /// The top of the page closes on a swipe down; the controls below keep
  /// their own drags (the seek line, the sliders).
  Widget _closing(VoidCallback? close, Widget child) => GestureDetector(
    behavior: HitTestBehavior.translucent,
    onVerticalDragEnd: close == null || _scrolls
        ? null
        : (d) {
            if ((d.primaryVelocity ?? 0) > _swipe) close();
          },
    child: child,
  );

  /// The title, the chips, the seek line and the controls; the [cover]
  /// over them, or beside the title in a [low] window.
  List<Widget> _player({double? cover, bool low = false}) {
    final scope = PlaybackScope.of(context);
    final title = _TitleRow(
      player: scope.player,
      favorites: widget.favorites,
      low: low,
    );
    final chips = Padding(
      padding: EdgeInsets.symmetric(horizontal: low ? 16 : 24),
      // The track's delivery follows the track.
      child: Live<Playlist>(
        stream: scope.player.stream.playlist,
        initial: scope.player.state.playback.playlist,
        builder: (context, _) => _Chips(player: scope.player, scope: scope),
      ),
    );
    return [
      if (low && cover != null)
        Padding(
          padding: const EdgeInsets.only(left: 16),
          child: Row(
            children: [
              _CookieCover(player: scope.player, size: cover),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 8,
                  children: [title, chips],
                ),
              ),
            ],
          ),
        )
      else ...[
        if (cover != null) ...[
          Center(
            child: _CookieCover(player: scope.player, size: cover),
          ),
          const SizedBox(height: 16),
        ],
        title,
        const SizedBox(height: 12),
        chips,
      ],
      SizedBox(height: low ? 8 : 14),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: WavySeek(player: scope.player, guard: scope.guard),
      ),
      SizedBox(height: low ? 4 : 14),
      FittedBox(
        fit: BoxFit.scaleDown,
        child: _Transport(player: scope.player, guard: scope.guard),
      ),
      SizedBox(height: low ? 8 : 18),
      Padding(
        padding: EdgeInsets.symmetric(horizontal: cardSide(context)),
        child: _Modes(
          player: scope.player,
          guard: scope.guard,
          speedOpen: _speedOpen,
          onSpeed: () => setState(() => _speedOpen = !_speedOpen),
        ),
      ),
      AnimatedSize(
        duration: Tokens.motion(context, Tokens.motionMedium),
        curve: Curves.easeOutCubic,
        alignment: Alignment.topCenter,
        child: _speedOpen
            ? Padding(
                padding: EdgeInsets.fromLTRB(
                  cardSide(context),
                  3,
                  cardSide(context),
                  0,
                ),
                child: PhoneSpeedPanel(
                  player: scope.player,
                  guard: scope.guard,
                ),
              )
            : const SizedBox(width: double.infinity),
      ),
      const SizedBox(height: 6),
      const Padding(
        padding: EdgeInsets.only(left: 16, right: 24),
        child: VolumeControl(),
      ),
    ];
  }

  /// The waveform, the meters and the chapters.
  List<Widget> _graphs() {
    final scope = PlaybackScope.of(context);
    final sides = EdgeInsets.symmetric(horizontal: cardSide(context));
    return [
      Padding(
        padding: sides,
        child: PhoneWaveform(
          key: _waveCard,
          player: scope.player,
          guard: scope.guard,
          meterKey: widget.waveformKey,
        ),
      ),
      const SizedBox(height: 8),
      Padding(padding: sides, child: const PhoneMeters()),
      PhoneChapters(player: scope.player, guard: scope.guard),
    ];
  }
}

/// A 48 round icon button of the board's phone bars.
class PhoneIconButton extends StatelessWidget {
  const PhoneIconButton({
    super.key,
    required this.glyph,
    required this.tooltip,
    required this.onTap,
    this.size = 20,
    this.diameter = 48,
    this.color,
  });

  final Glyph glyph;
  final String tooltip;
  final VoidCallback? onTap;
  final double size;
  final double diameter;
  final Color? color;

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
              dimension: diameter,
              child: Center(
                child: GlyphIcon(glyph, size: size, color: color ?? Tokens.fg),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// What the page plays from: the queue's position and the playlist file,
/// between the close arrow and the menu.
class _TopBar extends StatelessWidget {
  const _TopBar({required this.player, required this.guard, this.onClose});

  final PlayerApi player;
  final CallGuard guard;
  final VoidCallback? onClose;

  Future<void> _menu(BuildContext context) async {
    final picked = await showStudioMenu<String>(
      context,
      title: 'Now Playing',
      items: const [
        StudioMenuItem(
          value: 'info',
          label: 'Track info',
          icon: Icons.info_outline_rounded,
        ),
        StudioMenuItem(
          value: 'undoSeek',
          label: 'Undo the last seek',
          icon: Icons.undo_rounded,
        ),
        StudioMenuItem(value: 'stop', label: 'Stop', icon: Icons.stop_rounded),
      ],
    );
    if (!context.mounted) return;
    switch (picked) {
      case 'info':
        await openTrackInfo(context);
      case 'undoSeek':
        await guard(player.revertSeek);
      case 'stop':
        await stopKeepingQueue(player, guard);
    }
  }

  @override
  Widget build(BuildContext context) => Live<String>(
    stream: player.stream.playlistPath,
    initial: player.state.file.playlistPath,
    builder: (context, path) => Live<Playlist>(
      stream: player.stream.playlist,
      initial: player.state.playback.playlist,
      builder: (context, pl) {
        final name = path.isEmpty ? null : path.split(RegExp(r'[/\\]')).last;
        final n = pl.items.length;
        return SizedBox(
          height: 56,
          child: Padding(
            // The buttons' round ends 8 outside the cards.
            padding: EdgeInsets.symmetric(horizontal: cardSide(context) - 8),
            child: Row(
              spacing: 4,
              children: [
                // Where it is a section of the rail there is nothing to
                // close: the arrow's room keeps the text centred.
                if (onClose == null)
                  const SizedBox(width: 48)
                else
                  PhoneIconButton(
                    glyph: Glyphs.chevronDown,
                    tooltip: 'Close Now Playing',
                    onTap: onClose,
                  ),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      MetaLine(
                        [
                          'Playing from Queue',
                          if (n > 0 && pl.index >= 0) '${pl.index + 1} / $n',
                        ],
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Tokens.label.copyWith(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: Tokens.fgFaint,
                        ),
                      ),
                      if (name != null)
                        Text(
                          name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Tokens.label.copyWith(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            color: Tokens.fg,
                          ),
                        ),
                    ],
                  ),
                ),
                Builder(
                  builder: (context) => PhoneIconButton(
                    glyph: Glyphs.more,
                    tooltip: 'More actions',
                    onTap: () => _menu(context),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}

/// The cover clipped to the nine-lobe cookie of Material 3 Expressive:
/// the one special shape, kept for what is playing.
class _CookieCover extends StatelessWidget {
  const _CookieCover({required this.player, required this.size});

  final PlayerApi player;
  final double size;

  @override
  Widget build(BuildContext context) {
    final scope = PlaybackScope.of(context);
    // The gesture of the cover under a finger: a double tap on a half
    // skips 10 s back or on.
    return DoubleTapSeek(
      enabled: context.layout.isTouch,
      onSeek: (by) => scope.guard(() => player.seek(by, relative: true)),
      child: ClipPath(
        clipper: const CookieClipper(),
        child: CoverArtView(player: player, size: size, radius: 0),
      ),
    );
  }
}

/// The board's cookie: [lobes] waves [depth] deep round the circle.
class CookieClipper extends CustomClipper<Path> {
  const CookieClipper({this.lobes = 9, this.depth = 0.05});

  final int lobes;
  final double depth;

  @override
  Path getClip(Size size) {
    final r = math.min(size.width, size.height) / 2;
    final c = size.center(Offset.zero);
    final path = Path();
    const n = 360;
    for (var i = 0; i < n; i++) {
      final t = 2 * math.pi * i / n;
      final rr = r * (1 - depth + depth * math.cos(lobes * t));
      final p =
          c +
          Offset(
            rr * math.cos(t - math.pi / 2),
            rr * math.sin(t - math.pi / 2),
          );
      i == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
    }
    return path..close();
  }

  @override
  bool shouldReclip(CookieClipper old) =>
      old.lobes != lobes || old.depth != depth;
}

/// The title in display type, who and from what album under it, and the
/// favourite of a server track at the end.
class _TitleRow extends StatelessWidget {
  const _TitleRow({required this.player, this.favorites, this.low = false});

  final PlayerApi player;

  /// A low window: one line of a smaller title.
  final bool low;
  final FavoritesController? favorites;

  @override
  Widget build(BuildContext context) => Live<Playlist>(
    stream: player.stream.playlist,
    initial: player.state.playback.playlist,
    builder: (context, pl) => Live<Map<String, String>>(
      stream: player.stream.metadata,
      initial: player.state.file.metadata,
      builder: (context, tags) {
        final m = pl.current;
        String? pick(String extra, List<String> keys) {
          final e = m?.extras?[extra];
          if (e is String && e.trim().isNotEmpty) return e.trim();
          for (final k in tags.entries) {
            if (keys.contains(k.key.toLowerCase()) &&
                k.value.trim().isNotEmpty) {
              return k.value.trim();
            }
          }
          return null;
        }

        final title =
            pick('title', const ['title']) ??
            (m == null ? '' : mediaFileName(m.uri));
        final by = [
          ?pick('artist', const ['artist', 'album_artist']),
          ?pick('album', const ['album']),
        ];
        final fav = favorites;
        return Padding(
          padding: EdgeInsets.symmetric(horizontal: low ? 16 : 24),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            spacing: 8,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Semantics(
                      header: true,
                      child: Text(
                        title,
                        maxLines: low ? 1 : 2,
                        overflow: TextOverflow.ellipsis,
                        style: Tokens.display.copyWith(
                          fontSize: low ? 22 : 30,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.4,
                          height: 1.1,
                          color: Tokens.fg,
                        ),
                      ),
                    ),
                    if (by.isNotEmpty)
                      MetaLine(
                        by,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Tokens.body.copyWith(
                          fontSize: 15,
                          height: 1.35,
                          color: Tokens.fgDim,
                        ),
                      ),
                  ],
                ),
              ),
              if (fav != null) _Heart(media: m, favorites: fav),
            ],
          ),
        );
      },
    ),
  );
}

/// The heart of a server track, 48 round; nothing for another track.
class _Heart extends StatelessWidget {
  const _Heart({required this.media, required this.favorites});

  final Media? media;
  final FavoritesController favorites;

  @override
  Widget build(BuildContext context) {
    final extras = media?.extras;
    final id = extras?['serverId'];
    final kind = ServerKind.values
        .where((k) => k.name == extras?['server'])
        .firstOrNull;
    if (id is! String || kind == null) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: favorites,
      builder: (context, _) {
        final on = favorites.resolved(kind, id, extras?['isFavorite'] == true);
        return Semantics(
          toggled: on,
          child: PhoneIconButton(
            glyph: on ? Glyphs.heartFilled : Glyphs.heart,
            tooltip: on ? 'Remove from favourites' : 'Add to favourites',
            onTap: () => favorites.setFavorite(kind, id, !on),
          ),
        );
      },
    );
  }
}

/// The technical chips of the board's phone: the codec with its rate
/// (and depth, where it is known), the integrated loudness and how the
/// track reaches the player.
class _Chips extends StatelessWidget {
  const _Chips({required this.player, required this.scope});

  final PlayerApi player;
  final PlaybackScope scope;

  /// "96/24", "44.1/16"; "96 kHz" where the depth is not the file's (mpv
  /// decodes 24 bit FLAC to s32).
  static String? _rate(AudioParams p) {
    final hz = p.sampleRate;
    if (hz == null || hz <= 0) return null;
    final k = (hz / 1000).toStringAsFixed(hz % 1000 == 0 ? 0 : 1);
    final bits = switch (p.format) {
      Format.u8 || Format.u8Planar => 8,
      Format.s16 || Format.s16Planar => 16,
      _ => null,
    };
    return bits == null ? '$k kHz' : '$k/$bits';
  }

  @override
  Widget build(BuildContext context) => Live<AudioParams>(
    stream: player.stream.audioParams,
    initial: player.state.file.audioParams,
    builder: (context, p) => Live<LoudnessScan?>(
      stream: player.stream.loudnessScan,
      initial: scope.loudnessSeed?.call(),
      builder: (context, scan) {
        final codec = (p.codecName ?? p.codec)?.toUpperCase();
        final format = [?codec, ?_rate(p)].join(' ');
        final lufs = scan?.integrated;
        final m = player.state.playback.playlist.current;
        final delivery = m == null ? null : deliveryOf(m);
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          physics: const NeverScrollableScrollPhysics(),
          child: Row(
            spacing: 6,
            children: [
              if (format.isNotEmpty) _Chip(format),
              if (lufs != null && lufs.isFinite)
                _Chip(
                  '${lufs < 0 ? '−' : ''}${lufs.abs().toStringAsFixed(1)} LUFS',
                ),
              if (delivery != null)
                _Chip(
                  delivery.label,
                  mono: false,
                  color: delivery == Delivery.direct
                      ? Tokens.green
                      : Tokens.amber,
                ),
            ],
          ),
        );
      },
    ),
  );
}

class _Chip extends StatelessWidget {
  const _Chip(this.text, {this.mono = true, this.color});

  final String text;
  final bool mono;

  /// A state chip: a dot and the text in this colour.
  final Color? color;

  @override
  Widget build(BuildContext context) => Container(
    // No alignment: in a Wrap it would stretch the chip to the line.
    height: 24,
    padding: const EdgeInsets.symmetric(horizontal: 10),
    decoration: ShapeDecoration(
      color: Tokens.surface3,
      shape: Tokens.shape(Tokens.rXs),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 6,
      children: [
        if (color case final c?)
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: c, shape: BoxShape.circle),
          ),
        Text(
          text,
          style: mono
              ? Tokens.numeric.copyWith(
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
                  color: Tokens.fgDim,
                )
              : Tokens.label.copyWith(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: color ?? Tokens.fgDim,
                ),
        ),
      ],
    ),
  );
}

/// The speed as the board writes it: "1.25×", "1×".
String phoneRate(double rate) => formatRate(rate).replaceFirst('x', '×');
