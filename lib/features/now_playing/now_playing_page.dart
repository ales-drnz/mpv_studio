import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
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
import '../../util/media_import.dart';
import '../../util/reactive.dart';
import '../../studio/player_scope.dart';
import '../stream/favorites_controller.dart';
import 'phone/phone_now_playing.dart';
import 'playback_scope.dart';
import 'transport_actions.dart';
import 'widgets/board_parts.dart';
import 'widgets/playback_states.dart';
import 'widgets/position_bar.dart';
import 'widgets/waveform/waveform_meter.dart';

/// The Now Playing page: the current track's cover and title, the
/// transport, the waveform meter with the chapters and the A-B loop, the
/// volume, the level meter and the spectrum. Laid out for the shell
/// around it:
///
/// * a desktop window (the sidebar, the transport bar under the page):
///   the design board's hero over the waveform card and the meter card;
/// * a phone: its own full-screen page ([PhoneNowPlaying]);
/// * in the rail's windows, side by side on a low window (a phone in
///   landscape): the deck on the left, the waveform on the right;
/// * a column on tall rail windows (a tablet standing up), scrolling
///   when the text is large;
/// * a stage on the other rail windows: the waveform on top, the deck in
///   a row, the spectrum under it.
///
/// In the rail's layouts the spectrum is the one part that leaves the
/// gutters: it runs full bleed to the sides and the bottom edge of the
/// page, while the rest keeps to the page padding.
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
  /// window): the page then shows the design board's layout, and the
  /// controls stay in the bar, the same on every section.
  bool get _transportBar => TransportPresence.of(context);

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
      await queue.enqueue(paths, picked: true);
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

  /// The welcome in the rail's windows: the phone's, without the
  /// Library's note.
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
          // The rail's windows (a tablet, a low window): the touch
          // welcome, its ways in stacked, centred. A phone has it in the
          // Library.
          if (!_transportBar &&
              !context.layout.isCompact &&
              (pl.items.isEmpty || asked)) {
            return _touchWelcome(context, pl);
          }
          // A desktop window: the design board's layout, under the shell's
          // transport bar.
          if (_transportBar && pl.current != null) return _boardLayout(context);
          final close = CloseNowPlaying.of(context);
          if (pl.current != null) {
            return PhoneNowPlaying(
              onClose: close,
              favorites: widget.favorites,
              waveformKey: _waveformKey,
            );
          }
          final empty = EmptyPlayback(
            onOpenFiles: _openFiles,
            onOpenStream: _openStream,
            onPlayQueue: pl.items.isEmpty
                ? null
                : () => scope.guard(() => player.jump(0)),
          );
          if (_transportBar || !context.layout.isCompact) {
            return PageFrame(
              title: context.layout.isShort ? null : 'Now Playing',
              scrollable: false,
              maxWidth: Breakpoints.wide,
              body: empty,
            );
          }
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
              Expanded(child: empty),
            ],
          );
        },
      ),
    );
  }

  /// What the board shows, as the user left it.
  late bool _showWave = UiMemory.recall<bool>(context, 'boardWave') ?? true;
  late bool _showMeters = UiMemory.recall<bool>(context, 'boardMeters') ?? true;

  void _onToggleMeters() {
    if (NowPlayingRequests._take()) {
      _flip('boardMeters', !_showMeters, (v) => _showMeters = v);
    }
  }

  @override
  void initState() {
    super.initState();
    NowPlayingRequests.toggleMeters.addListener(_onToggleMeters);
    // An ask made before the page was first built (Ctrl+M from another
    // section, the branch not built yet) is not lost.
    if (NowPlayingRequests._take()) {
      _showMeters = !_showMeters;
      UiMemory.keep(context, 'boardMeters', _showMeters);
    }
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
              lane: _showChapters ? const ChapterLane(gapBelow: 0) : null,
            ),
          ),
        ),
      if (_showMeters) const Expanded(flex: 238, child: MeterCard()),
    ];
    return LayoutBuilder(
      builder: (context, box) => Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const PlaybackBanners(),
            BoardHero(
              low:
                  box.maxHeight < 680 &&
                  cards.isNotEmpty &&
                  // Larger text needs the whole height.
                  MediaQuery.textScalerOf(context).scale(10) <= 11,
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
      ),
    );
  }
}

/// Asks the Now Playing page for a change from elsewhere (the palette):
/// each tick shows or hides the meters. A page built after the ask
/// catches up when it starts.
abstract final class NowPlayingRequests {
  static final toggleMeters = ValueNotifier<int>(0);

  /// The tick the page last acted on.
  static int _seen = 0;

  /// Whether the asks since the last call flip the meters (an odd number
  /// of them); marks them seen.
  static bool _take() {
    final asks = toggleMeters.value - _seen;
    _seen = toggleMeters.value;
    return asks.isOdd;
  }
}
