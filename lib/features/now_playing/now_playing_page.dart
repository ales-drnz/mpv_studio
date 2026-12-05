import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../shell/mobile_shell.dart';
import '../../shell/sections.dart';
import '../../shell/ui_memory.dart';
import '../onboarding/onboarding.dart';
import '../onboarding/welcome_stage.dart';
import '../queue/queue_controller.dart';
import '../../studio/playback_issues.dart';
import '../../ui/layout/layout.dart';
import '../../ui/glyphs.dart';
import '../../ui/tokens.dart';
import '../../ui/widgets/resize_handle.dart';
import '../../util/media_import.dart';
import '../../util/reactive.dart';
import '../../studio/player_scope.dart';
import '../stream/favorites_controller.dart';
import 'phone/phone_now_playing.dart';
import 'playback_scope.dart';
import 'transport_actions.dart';
import 'widgets/board_parts.dart';
import 'widgets/cover_art.dart';
import 'widgets/double_tap_seek.dart';
import 'widgets/playback_states.dart';
import 'widgets/position_bar.dart';
import 'widgets/spectrum_curve.dart';
import 'widgets/track_hero.dart';
import 'widgets/track_info.dart';
import 'widgets/transport_controls.dart';
import 'widgets/volume_control.dart';
import 'widgets/vu_meter.dart';
import 'widgets/waveform/waveform_meter.dart';

/// The Playback page: the current track's cover and title, the transport,
/// the waveform meter with the chapters and the A-B loop, the volume, the
/// level meter and the spectrum. Laid out for the space it gets:
///
/// * a column on phones in portrait and tall tablets, scrolling when the
///   text is large;
/// * side by side on short windows (phones in landscape): the deck on the
///   left, the waveform on the right;
/// * a stage on medium windows: the waveform on top, the deck in a row,
///   the spectrum under it;
/// * two columns on large and ultrawide windows: the deck on the left,
///   the waveform on the right, the spectrum across the foot.
///
/// The spectrum is the one part that leaves the gutters: it runs full
/// bleed to the sides and the bottom edge of the page (the stage panel,
/// or the screen sides and the bottom chrome on a phone), while the rest
/// keeps to the page padding.
///
/// With no current track it shows how to start one. It reads the player
/// from the app; tests hand one in with [player] and [guard].
class NowPlayingPage extends StatelessWidget {
  const NowPlayingPage({
    super.key,
    this.player,
    this.guard = unguarded,
    this.failed,
    this.onOpenFiles,
    this.onOpenStream,
    this.pickFiles,
    this.pickFolder,
    this.favorites,
  });

  /// Replaces the folder picker of the welcome (tests).
  final PathPicker? pickFolder;

  /// The favourites of server tracks, instead of the app's.
  final FavoritesController? favorites;

  /// The player to show, instead of the app's.
  final PlayerApi? player;

  /// The guard of [player]'s calls.
  final CallGuard guard;

  /// The failed queue entries, with [player].
  final ValueListenable<Set<Media>>? failed;

  /// Replaces opening the file picker (tests).
  final VoidCallback? onOpenFiles;

  /// Replaces going to the Stream section (tests).
  final VoidCallback? onOpenStream;

  /// Replaces the system file picker (tests).
  final PathPicker? pickFiles;

  @override
  Widget build(BuildContext context) {
    final body = _PlaybackBody(
      pickFolder: pickFolder,
      onOpenFiles: onOpenFiles,
      onOpenStream: onOpenStream,
      pickFiles: pickFiles,
      favorites: favorites ?? PlayerScope.maybeFavoritesOf(context),
    );
    final given = player;
    if (given != null) {
      return PlaybackScope(
        player: given,
        guard: guard,
        failed: failed,
        child: body,
      );
    }
    return PlaybackScope.fromApp(context, child: body)!;
  }
}

/// How the page is laid out for the space it has.
enum _Shape { column, side, stage, split }

_Shape _shapeFor(Size size) {
  final wide = WidthClass.of(size.width);
  if (HeightClass.of(size.height) == HeightClass.short &&
      size.width > size.height) {
    return _Shape.side;
  }
  if (size.width >= Breakpoints.splitContent) return _Shape.split;
  // Phones, and tablets standing up: one column.
  if (wide == WidthClass.compact || size.height > size.width * 1.2) {
    return _Shape.column;
  }
  return _Shape.stage;
}

class _PlaybackBody extends StatefulWidget {
  const _PlaybackBody({
    this.pickFolder,
    this.onOpenFiles,
    this.onOpenStream,
    this.pickFiles,
    this.favorites,
  });

  final FavoritesController? favorites;
  final VoidCallback? onOpenFiles;
  final VoidCallback? onOpenStream;
  final PathPicker? pickFiles;
  final PathPicker? pickFolder;

  @override
  State<_PlaybackBody> createState() => _PlaybackBodyState();
}

class _PlaybackBodyState extends State<_PlaybackBody> {
  /// Whether the shell's transport bar is under the page (a desktop
  /// window): the page then keeps only the modes, so the controls are in
  /// one place, the same on every section.
  bool get _transportBar => TransportPresence.of(context);

  /// The waveform's height where the user can resize it; null until they
  /// do, so each shape starts at its own default.
  /// The waveform height the user dragged to, kept between launches.
  late double? _meterHeight = UiMemory.recall<double>(context, 'meterHeight');

  // One identity for the waveform meter, so a change of shape reparents
  // it (its State and waveform subscription live on) instead of making a
  // new one: a new one would drop the stream's only listener, which
  // restarts the analysis and wipes a streaming waveform.
  final GlobalKey _waveformKey = GlobalKey(debugLabel: 'waveform');

  /// Adds picked files to the queue, like the Queue page does: they play
  /// at once only when the queue is empty.
  Future<void> _openFiles() async {
    final open = widget.onOpenFiles;
    if (open != null) return open();
    final scope = PlaybackScope.of(context);
    final notify = feedbackFor(context);
    final List<String> paths;
    try {
      paths = await (widget.pickFiles ?? pickAudioFiles)();
    } on PlatformException catch (e) {
      notify('Could not open the file picker: ${e.message ?? e.code}');
      return;
    }
    final queue = QueueController(player: scope.player, guard: scope.guard);
    try {
      await queue.enqueue(paths);
    } finally {
      queue.dispose();
    }
  }

  /// Adds the audio of a picked folder to the queue.
  Future<void> _openFolder() async {
    final scope = PlaybackScope.of(context);
    final notify = feedbackFor(context);
    final List<String> paths;
    try {
      paths = await (widget.pickFolder ?? OnboardingActions.pickFolderFiles)();
    } on PlatformException catch (e) {
      notify('Could not open the folder picker: ${e.message ?? e.code}');
      return;
    }
    if (paths.isEmpty) return;
    final queue = QueueController(player: scope.player, guard: scope.guard);
    try {
      await queue.enqueue(paths);
    } finally {
      queue.dispose();
    }
  }

  /// The welcome, in place of the player: on an empty queue, or asked for
  /// again from Settings.
  Widget _welcome(BuildContext context, Playlist pl) {
    final scope = PlaybackScope.of(context);
    void done() => WelcomeRequest.shown.value = false;
    return WelcomeStage(
      onOpenFiles: () {
        done();
        unawaited(_openFiles());
      },
      onOpenFolder: () {
        done();
        unawaited(_openFolder());
      },
      onServer: (s) {
        done();
        final router = GoRouter.maybeOf(context);
        if (s != null && router != null) {
          router.go(s.location);
        } else {
          _openStream();
        }
      },
      onDemo: () {
        done();
        unawaited(scope.guard(() => scope.player.open(demoStream, play: true)));
      },
      onClose: pl.items.isEmpty ? null : done,
    );
  }

  /// The welcome on a tablet: the phone's, without the Library's note.
  Widget _touchWelcome(BuildContext context, Playlist pl) {
    final scope = PlaybackScope.of(context);
    void done() => WelcomeRequest.shown.value = false;
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: PhoneWelcome.maxWidth),
        child: PhoneWelcome(
          libraryNote: false,
          onOpenFiles: () {
            done();
            unawaited(_openFiles());
          },
          onOpenFolder: () {
            done();
            unawaited(_openFolder());
          },
          onServer: (s) {
            done();
            final router = GoRouter.maybeOf(context);
            if (router != null) {
              router.go(s.location);
            } else {
              _openStream();
            }
          },
          onDemo: () {
            done();
            unawaited(
              scope.guard(() => scope.player.open(demoStream, play: true)),
            );
          },
          onClose: pl.items.isEmpty ? null : done,
        ),
      ),
    );
  }

  void _openStream() {
    final open = widget.onOpenStream;
    if (open != null) return open();
    StatefulNavigationShell.maybeOf(context)?.goBranch(Section.stream.index);
  }

  @override
  Widget build(BuildContext context) {
    final scope = PlaybackScope.of(context);
    final player = scope.player;
    return ValueListenableBuilder<bool>(
      valueListenable: WelcomeRequest.shown,
      builder: (context, asked, _) => Live<Playlist>(
        stream: player.stream.playlist,
        initial: player.state.playback.playlist,
        builder: (context, pl) {
          // A desktop window: the design board's first run is the empty
          // state of this page, and Settings can ask for it again.
          if (_transportBar && (pl.items.isEmpty || asked)) {
            return _welcome(context, pl);
          }
          // A tablet: the touch welcome, its ways in stacked, centred.
          // A phone has it in the Library.
          if (!_transportBar &&
              !context.layout.isCompact &&
              (pl.items.isEmpty || asked)) {
            return _touchWelcome(context, pl);
          }
          // A phone: the design board's full-screen page, with its own
          // top bar (the shell's close arrow in it).
          if (!_transportBar) {
            final phone = _phone(context, pl);
            if (phone != null) return phone;
          }
          if (pl.current == null) {
            // The header sits where it will once a track plays, so it does
            // not jump when the first one starts.
            return LayoutBuilder(
              builder: (context, c) {
                final shape = _shapeFor(c.biggest);
                return PageFrame(
                  title: _hasHeader(shape, c.maxWidth) ? 'Now Playing' : null,
                  scrollable: false,
                  maxWidth: _maxWidthOf(shape),
                  body: EmptyPlayback(
                    onOpenFiles: _openFiles,
                    onOpenStream: _openStream,
                    onPlayQueue: pl.items.isEmpty
                        ? null
                        : () => scope.guard(() => player.jump(0)),
                  ),
                );
              },
            );
          }
          // A desktop window: the design board's layout, under the shell's
          // transport bar.
          if (_transportBar) return _boardLayout(context);
          return LayoutBuilder(
            builder: (context, c) {
              final shape = _shapeFor(c.biggest);
              final page = c.maxWidth;
              // Phones keep the height for the player: the tab bar already
              // says where they are. The info button lives in the transport
              // on every shape, so the header has no actions.
              return PageFrame(
                title: _hasHeader(shape, page) ? 'Now Playing' : null,
                scrollable: false,
                maxWidth: _maxWidthOf(shape),
                body: switch (shape) {
                  _Shape.column => _columnLayout(context, page),
                  _Shape.side => _sideLayout(context),
                  _Shape.stage => _stageLayout(context, page),
                  _Shape.split => _splitLayout(context, page),
                },
              );
            },
          );
        },
      ),
    );
  }

  /// The phone's page, or null where the window is not a phone's (wide,
  /// or a phone on its side): the board's [PhoneNowPlaying] while a track
  /// is on; the empty state under the close arrow while none is.
  Widget? _phone(BuildContext context, Playlist pl) {
    final size = MediaQuery.sizeOf(context);
    if (WidthClass.of(size.width) != WidthClass.compact ||
        _shapeFor(size) == _Shape.side) {
      return null;
    }
    final close = CloseNowPlaying.of(context);
    if (pl.current != null) {
      return PhoneNowPlaying(onClose: close, favorites: widget.favorites);
    }
    final scope = PlaybackScope.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.all(Tokens.s4),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: PhoneIconButton(
              glyph: Glyphs.chevronDown,
              tooltip: 'Close Now Playing',
              onTap: close,
            ),
          ),
        ),
        Expanded(
          child: EmptyPlayback(
            onOpenFiles: _openFiles,
            onOpenStream: _openStream,
            onPlayQueue: pl.items.isEmpty
                ? null
                : () => scope.guard(() => scope.player.jump(0)),
          ),
        ),
      ],
    );
  }

  /// What the board shows, as the user left it.
  late bool _showWave = UiMemory.recall<bool>(context, 'boardWave') ?? true;
  late bool _showMeters = UiMemory.recall<bool>(context, 'boardMeters') ?? true;

  void _onToggleMeters() =>
      _flip('boardMeters', !_showMeters, (v) => _showMeters = v);

  @override
  void initState() {
    super.initState();
    NowPlayingRequests.toggleMeters.addListener(_onToggleMeters);
  }

  late bool _showChapters =
      UiMemory.recall<bool>(context, 'boardChapters') ?? true;
  final _wave = WaveformController();

  @override
  void dispose() {
    NowPlayingRequests.toggleMeters.removeListener(_onToggleMeters);
    _wave.dispose();
    super.dispose();
  }

  void _flip(String key, bool value, void Function(bool) set) {
    setState(() => set(value));
    UiMemory.keep(context, key, value);
  }

  /// The design board's Now Playing: the hero, then the waveform card and
  /// the meter card sharing the height left, each one the user can hide.
  Widget _boardLayout(BuildContext context) {
    final cards = <Widget>[
      if (_showWave)
        Expanded(
          flex: 310,
          child: WaveformCard(
            controller: _wave,
            showChapters: _showChapters,
            onChapters: () => _flip(
              'boardChapters',
              !_showChapters,
              (v) => _showChapters = v,
            ),
            meter: WaveformMeter(
              key: _waveformKey,
              controller: _wave,
              ownZoom: false,
              board: true,
              lane: _showChapters ? const ChapterLane(gapBelow: 0) : null,
            ),
          ),
        ),
      if (_showMeters) const Expanded(flex: 238, child: MeterCard()),
    ];
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const PlaybackBanners(),
          BoardHero(
            favorites: widget.favorites,
            showWaveform: _showWave,
            showMeters: _showMeters,
            onWaveform: () =>
                _flip('boardWave', !_showWave, (v) => _showWave = v),
            onMeters: () =>
                _flip('boardMeters', !_showMeters, (v) => _showMeters = v),
          ),
          for (final card in cards) ...[const SizedBox(height: 12), card],
          if (cards.isEmpty) const Spacer(),
        ],
      ),
    );
  }

  Widget _waveform({double? height}) {
    final meter = DecoratedBox(
      decoration: ShapeDecoration(
        color: Tokens.surface,
        shape: Tokens.shape(Tokens.rLg),
      ),
      child: ClipPath(
        clipper: ShapeBorderClipper(shape: Tokens.shape(Tokens.rLg)),
        child: WaveformMeter(key: _waveformKey),
      ),
    );
    return height == null ? meter : SizedBox(height: height, child: meter);
  }

  Widget _cover(double size) {
    final scope = PlaybackScope.of(context);
    // A phone gesture, like on the waveform: a mouse has the keys and the
    // seek bar, and a double click is not a seek on the desktop.
    return DoubleTapSeek(
      enabled: context.layout.isTouch,
      onSeek: (by) => scope.guard(() => scope.player.seek(by, relative: true)),
      child: CoverArtView(player: scope.player, size: size),
    );
  }

  /// A waveform the user resizes by its bottom seam, above [below]; or
  /// [pane] at that height, holding the waveform.
  Widget _resizable({
    required double initial,
    required double min,
    required double max,
    required Widget below,
    Widget Function(double height)? pane,
  }) {
    final top = math.max(min, max);
    final height = (_meterHeight ?? initial).clamp(min, top).toDouble();
    final touch = context.layout.isTouch;
    // The gap between the panes; on touch the grab area is a full touch
    // target laid over the panes around the gap.
    final grip = touch ? 24.0 : 12.0;
    final hit = touch ? math.max(grip, context.layout.minTap) : grip;
    return Stack(
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (pane != null)
              SizedBox(height: height, child: pane(height))
            else
              _waveform(height: height),
            SizedBox(height: grip),
            Expanded(child: below),
          ],
        ),
        ResizeHandle.overlay(
          offset: height + grip / 2,
          hit: hit,
          handle: ResizeHandle(
            axis: Axis.horizontal,
            hitThickness: hit,
            label: 'Waveform height',
            // From the current height: several drag events can arrive
            // before the next build.
            onDelta: (dy) {
              setState(
                () => _meterHeight = ((_meterHeight ?? height) + dy)
                    .clamp(min, top)
                    .toDouble(),
              );
              UiMemory.keep(context, 'meterHeight', _meterHeight);
            },
          ),
        ),
      ],
    );
  }

  /// [above] at its own height, then the spectrum taking what is left,
  /// at least a strip of it, down to the bottom edge and [side] past the
  /// body on both sides: the whole scrolls when [above] does not fit (a
  /// failure banner or a chapter line on a low window).
  Widget _fillBelow(List<Widget> above, double side) {
    return Builder(
      builder: (context) {
        final end = PageEnd.of(context);
        return _bleedingScroll(
          side: side,
          slivers: [
            SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: above,
              ),
            ),
            SliverFillRemaining(
              hasScrollBody: false,
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: 48 + end),
                child: _spectrum(side),
              ),
            ),
          ],
        );
      },
    );
  }

  /// Whether the page shows its title at [shape] in [width]: phones keep
  /// the height for the player (the tab bar already says where they are),
  /// as does the side shape of a low window.
  static bool _hasHeader(_Shape shape, double width) =>
      shape != _Shape.side &&
      // The wide hero names the track in display type: no page title.
      shape != _Shape.split &&
      !WidthClass.of(width).below(WidthClass.medium);

  /// The page's widest content at [shape].
  static double _maxWidthOf(_Shape shape) => switch (shape) {
    _Shape.column => Breakpoints.medium,
    _Shape.stage => Breakpoints.wide,
    _Shape.side || _Shape.split => double.infinity,
  };

  /// The spectrum, full bleed: [side] wider than its slot on both sides,
  /// out to the edges of the page. Its slot runs down to the bottom edge.
  static Widget _spectrum(double side) => _Bleed(
    side: side,
    child: SpectrumCurve(inset: side),
  );

  /// A scroll view of [slivers] that clips top and bottom at its own
  /// edges but [side] past them at the sides, so the spectrum in it
  /// shows full bleed.
  static Widget _bleedingScroll({
    required double side,
    required List<Widget> slivers,
  }) => ClipRect(
    clipper: _WideClip(side),
    child: CustomScrollView(clipBehavior: Clip.none, slivers: slivers),
  );

  /// The least waveform meter height: on touch its bottom row (the
  /// scrollbar and the zoom pill) is a touch target tall, so the meter
  /// grows by as much to keep the same wave.
  static double _leastMeter(BuildContext context) =>
      context.layout.isTouch ? 144 : 96;

  /// Phones in portrait, tall tablets: one column, the spectrum filling
  /// what is left, scrolling when the content does not fit. [page] is the
  /// width of the page, the spectrum's.
  Widget _columnLayout(BuildContext context, double page) {
    return LayoutBuilder(
      builder: (context, c) {
        final h = c.maxHeight;
        final side = math.max(0.0, (page - c.maxWidth) / 2);
        // The cover gives the wave room: on a phone the meter's ruler
        // and controls took most of a smaller meter.
        final cover = math.min(c.maxWidth * 0.62, h * 0.22).clamp(120.0, 320.0);
        final least = _leastMeter(context);
        final meter = (_meterHeight ?? h * 0.2)
            .clamp(least, math.max(least, h * 0.4))
            .toDouble();
        final end = PageEnd.of(context);
        return _bleedingScroll(
          side: side,
          slivers: [
            SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const PlaybackBanners(),
                  Center(child: _cover(cover)),
                  const SizedBox(height: Tokens.s12),
                  const TrackInfo(),
                  const SizedBox(height: Tokens.s12),
                  _waveform(height: meter),
                  const PositionBar(),
                  const ChapterBar(),
                  const SizedBox(height: Tokens.s4),
                  const TransportControls(),
                  const SizedBox(height: Tokens.s8),
                  const VolumeControl(),
                ],
              ),
            ),
            SliverFillRemaining(
              hasScrollBody: false,
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: 88 + end),
                child: Column(
                  children: [
                    const SizedBox(height: Tokens.s8),
                    const VuMeter(),
                    const SizedBox(height: Tokens.s8),
                    Expanded(child: _spectrum(side)),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  /// Short windows: the deck on the left, the waveform on the right.
  Widget _sideLayout(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) {
        final deck = (c.maxWidth * 0.44).clamp(260.0, 420.0);
        final cover = (c.maxHeight * 0.26).clamp(56.0, 96.0);
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              width: deck,
              child: SingleChildScrollView(
                padding: PageEnd.padding(context),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        _cover(cover),
                        const SizedBox(width: Tokens.s12),
                        const Expanded(
                          child: TrackInfo(centered: false, compact: true),
                        ),
                      ],
                    ),
                    const SizedBox(height: Tokens.s8),
                    const TransportControls(dense: true),
                    const VolumeControl(),
                    const ChapterBar(),
                  ],
                ),
              ),
            ),
            SizedBox(width: context.layout.gap),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const PlaybackBanners(),
                  Expanded(child: _waveform()),
                  const PositionBar(),
                  SizedBox(height: PageEnd.of(context)),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  /// Medium windows: the waveform on top, the deck in a row, the spectrum
  /// under it.
  Widget _stageLayout(BuildContext context, double page) {
    return LayoutBuilder(
      builder: (context, c) {
        final h = c.maxHeight;
        final side = math.max(0.0, (page - c.maxWidth) / 2);
        final cover = (c.maxWidth * 0.18).clamp(120.0, 168.0);
        final tap = context.layout.minTap;
        // The title (56), the play row (80) and the mode row (a tap
        // target), 12 apart.
        final rowH = math.max(cover, 160.0 + tap);
        return _resizable(
          initial: h * 0.28,
          min: _leastMeter(context),
          max: h - rowH - 160,
          below: _fillBelow([
            const PositionBar(),
            const ChapterBar(),
            const PlaybackBanners(),
            const SizedBox(height: Tokens.s8),
            SizedBox(
              height: rowH,
              child: Row(
                children: [
                  _cover(cover),
                  const SizedBox(width: Tokens.s24),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const TrackInfo(),
                        const SizedBox(height: Tokens.s12),
                        TransportControls(modesOnly: _transportBar),
                      ],
                    ),
                  ),
                  const SizedBox(width: Tokens.s24),
                  if (!_transportBar) ...[
                    SizedBox(
                      width: tap,
                      child: const VolumeControl(axis: Axis.vertical),
                    ),
                    const SizedBox(width: Tokens.s12),
                  ],
                  const VuMeter(axis: Axis.vertical),
                ],
              ),
            ),
            const SizedBox(height: Tokens.s12),
          ], side),
        );
      },
    );
  }

  /// Large and ultrawide windows: a hero across the top (the cover, the
  /// title in display type with the queue position and the technical
  /// chips, the modes and the meter on the right), the waveform in a card
  /// with its seek line and chapters under it, and the spectrum across the
  /// foot, under the seam that resizes them.
  Widget _splitLayout(BuildContext context, double page) {
    return LayoutBuilder(
      builder: (context, c) {
        final h = c.maxHeight;
        final side = math.max(0.0, (page - c.maxWidth) / 2);
        final cover = (h * 0.24).clamp(128.0, 200.0).toDouble();
        final right = (c.maxWidth * 0.24).clamp(260.0, 360.0).toDouble();
        final hero = Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            _cover(cover),
            const SizedBox(width: Tokens.s32),
            const Expanded(child: TrackHero()),
            const SizedBox(width: Tokens.s24),
            SizedBox(
              width: right,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TransportControls(modesOnly: _transportBar),
                  const SizedBox(height: Tokens.s12),
                  if (!_transportBar) ...[
                    const VolumeControl(),
                    const SizedBox(height: Tokens.s8),
                  ],
                  const VuMeter(),
                ],
              ),
            ),
          ],
        );
        // What the hero and its gaps take; the rest is the waveform and
        // the spectrum, split by the seam.
        final top = cover + Tokens.s8 + Tokens.s24;
        final rest = math.max(240.0, h - top);
        final band = (rest * 0.3).clamp(120.0, 280.0);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const PlaybackBanners(),
            const SizedBox(height: Tokens.s8),
            hero,
            const SizedBox(height: Tokens.s24),
            Expanded(
              child: _resizable(
                initial: rest - band - Tokens.s12,
                min: math.min(220, rest / 2),
                max: rest - 120,
                pane: (height) => Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const ChapterLane(),
                    Expanded(child: _waveform()),
                    const PositionBar(),
                  ],
                ),
                below: _spectrum(side),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Lays its child [side] wider than its own slot on both sides, reaching
/// past it: the spectrum's full bleed out of the page padding. Hit tests
/// and the child's rect follow the wider box.
class _Bleed extends SingleChildRenderObjectWidget {
  const _Bleed({required this.side, super.child});

  final double side;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderBleed(side);

  @override
  void updateRenderObject(BuildContext context, _RenderBleed renderObject) {
    renderObject.side = side;
  }
}

class _RenderBleed extends RenderShiftedBox {
  _RenderBleed(this._side) : super(null);

  double _side;
  set side(double value) {
    if (value == _side) return;
    _side = value;
    markNeedsLayout();
  }

  BoxConstraints _wider(BoxConstraints c) => c.copyWith(
    minWidth: c.minWidth + 2 * _side,
    maxWidth: c.maxWidth + 2 * _side,
  );

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    final child = this.child;
    if (child == null) return constraints.smallest;
    final s = child.getDryLayout(_wider(constraints));
    return constraints.constrain(Size(s.width - 2 * _side, s.height));
  }

  @override
  void performLayout() {
    final child = this.child;
    if (child == null) {
      size = constraints.smallest;
      return;
    }
    child.layout(_wider(constraints), parentUsesSize: true);
    size = constraints.constrain(
      Size(child.size.width - 2 * _side, child.size.height),
    );
    (child.parentData! as BoxParentData).offset = Offset(-_side, 0);
  }

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    // Inside the wider box, not just the slot.
    final wide = Rect.fromLTRB(-_side, 0, size.width + _side, size.height);
    if (!wide.contains(position)) return false;
    if (hitTestChildren(result, position: position) || hitTestSelf(position)) {
      result.add(BoxHitTestEntry(this, position));
      return true;
    }
    return false;
  }
}

/// Clips top and bottom at the box and [side] past it at the sides.
class _WideClip extends CustomClipper<Rect> {
  const _WideClip(this.side);

  final double side;

  @override
  Rect getClip(Size size) =>
      Rect.fromLTRB(-side, 0, size.width + side, size.height);

  @override
  bool shouldReclip(_WideClip old) => old.side != side;
}

/// Asks the Now Playing page for a change from elsewhere (the palette):
/// each tick shows or hides the meters.
abstract final class NowPlayingRequests {
  static final toggleMeters = ValueNotifier<int>(0);
}
