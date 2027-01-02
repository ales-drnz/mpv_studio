import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../shell/sections.dart';
import '../../studio/loudness_normalizer.dart';
import '../../studio/player_scope.dart';
import '../../ui/layout/layout.dart';
import '../../ui/undo.dart';
import '../../util/reactive.dart';
import '../settings/setting_anchor.dart';
import 'board/effects_board.dart';
import 'chain_library.dart';
import 'level_match.dart';
import 'rack_controller.dart';
import 'rack_environment.dart';
import 'rack_history.dart';
import 'stage_presets.dart';
import 'widgets/rack_error_banner.dart';
import 'widgets/stage_actions.dart';

/// The Effects section: the signal chain as a rack of stages, in the
/// order mpv runs them, with their inspectors and the meters.
///
/// The page wires the player in; [SignalChainView] is the rack itself.
class EffectsPage extends StatelessWidget {
  const EffectsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final player = PlayerScope.of(context);
    final rack = PlayerScope.rackOf(context);
    final normalizer = PlayerScope.normalizerOf(context);
    final settings = PlayerScope.settingsOf(context);
    return Live<SpectrumSettings>(
      stream: player.stream.spectrum,
      initial: player.state.settings.spectrum,
      builder: (context, spectrum) => ValueListenableBuilder(
        valueListenable: settings.spectrumView,
        builder: (context, view, child) => RackEnvironment(
          taps: (f, instance, side) =>
              player.stream.tap(f, instance: instance, side: side),
          pcm: player.stream.pcm,
          spectrum: spectrum,
          view: view,
          loudness: player.stream.loudnessMeter,
          child: child!,
        ),
        child: BoardSignalOf(
          player: player,
          normalizer: normalizer,
          onLoudnessSettings: () {
            SettingsFocus.requested.value = 'normalizeTarget';
            StatefulNavigationShell.maybeOf(
              context,
            )?.goBranch(Section.settings.index);
          },
          builder: (context, signal) => SignalChainView(
            rack: rack,
            signal: signal,
            match: PlayerScope.matchOf(context),
            chains: MemoryChainLibrary(
              initial: settings.savedChains,
              onChanged: settings.recordSavedChains,
            ),
          ),
        ),
      ),
    );
  }
}

/// Builds the board's [BoardSignal] from the player as it plays: the
/// rack's ports from the file and the output, the meter bridge's scan
/// and target from the normalizer.
class BoardSignalOf extends StatefulWidget {
  const BoardSignalOf({
    super.key,
    required this.player,
    required this.normalizer,
    required this.builder,
    this.onLoudnessSettings,
  });

  final PlayerApi player;
  final LoudnessNormalizer normalizer;
  final VoidCallback? onLoudnessSettings;
  final Widget Function(BuildContext context, BoardSignal signal) builder;

  @override
  State<BoardSignalOf> createState() => _BoardSignalOfState();
}

class _BoardSignalOfState extends State<BoardSignalOf> {
  final _subs = <StreamSubscription<Object?>>[];
  late RackPorts _ports = rackPortsOf(widget.player.state);
  late final Stream<void> _tracks = widget.player.stream.path;

  @override
  void initState() {
    super.initState();
    final s = widget.player.stream;
    void update(Object? _) {
      final next = rackPortsOf(widget.player.state);
      if (mounted && next != _ports) setState(() => _ports = next);
    }

    _subs
      ..add(s.audioParams.listen(update))
      ..add(s.audioOutParams.listen(update))
      ..add(s.currentAo.listen(update))
      ..add(s.playlist.listen(update));
  }

  @override
  void dispose() {
    for (final sub in _subs) {
      sub.cancel();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.normalizer,
    builder: (context, _) => widget.builder(
      context,
      BoardSignal(
        ports: _ports,
        scan: widget.normalizer.lastScan,
        target: widget.normalizer.targetLufs,
        tracks: _tracks,
        onLoudnessSettings: widget.onLoudnessSettings,
      ),
    ),
  );
}

/// The rack page: a header with the global bypass and "Add stage", the
/// quick editors, then the chain from input to output, reorderable by
/// drag. [footer] goes under the output (the loudness panel).
///
/// Where an open stage is edited depends on the room ([RackMode]): in
/// place on pointer windows, beside the chain on wide ones, and on its
/// own over the chain on phones, touch screens and low windows.
class SignalChainView extends StatefulWidget {
  final RackController rack;

  /// The named chains of the header's Chains menu; none without.
  final ChainLibrary? chains;

  /// The signal around the chain, for the desktop board.
  final BoardSignal signal;

  const SignalChainView({
    super.key,
    required this.rack,
    this.chains,
    this.signal = const BoardSignal(),
    this.match,
  });

  /// Plays the sides of a comparison at one loudness; null without it.
  final LevelMatch? match;

  @override
  State<SignalChainView> createState() => _SignalChainViewState();
}

class _SignalChainViewState extends State<SignalChainView> {
  RackController get rack => widget.rack;

  late final RackHistory _history;

  @override
  void initState() {
    super.initState();
    _history = RackHistory(rack);
  }

  @override
  void didUpdateWidget(SignalChainView oldWidget) {
    super.didUpdateWidget(oldWidget);
    _history.rack = rack;
  }

  @override
  void dispose() {
    _history.dispose();
    super.dispose();
  }

  /// Where the catalog adds a stage while it shows: an index, or -1 for
  /// the end of the chain; null while it does not show.
  int? _adding;

  /// Shows the catalog in place, in the chain. The stage picked goes in
  /// at [index] (the end without).
  void _add({int? index}) {
    rack.closeAll();
    setState(() => _adding = index ?? -1);
  }

  /// "/" searches the stages to add, from anywhere on the board but a
  /// field being typed in. By its character: on many keyboards it is the
  /// shift of another key.
  KeyEventResult _onKey(FocusNode _, KeyEvent event) {
    final at = FocusManager.instance.primaryFocus?.context;
    if (event is! KeyDownEvent ||
        event.character != '/' ||
        at?.widget is EditableText ||
        at?.findAncestorWidgetOfExactType<EditableText>() != null) {
      return KeyEventResult.ignored;
    }
    if (_adding == null) _add();
    return KeyEventResult.handled;
  }

  void _stopAdding() => setState(() => _adding = null);

  void _action(int id, StageAction action) {
    final i = rack.chain.indexOf(id);
    final stage = rack.chain.stage(id);
    if (stage == null) return;
    switch (action) {
      case StageAction.power:
        powerStage(rack, id, !stage.effect.enabled);
      case StageAction.duplicate:
        final copy = rack.duplicate(id);
        if (copy != null && rack.isExpanded(copy)) {
          rack.open(copy, only: true);
        }
      case StageAction.moveUp:
        rack.move(i, i - 1);
      case StageAction.moveDown:
        rack.move(i, i + 1);
      case StageAction.addBefore:
        _add(index: i);
      case StageAction.addAfter:
        _add(index: i + 1);
      case StageAction.reset || StageAction.remove:
        break; // The board's own: they come with an undo.
    }
  }

  /// The lowest page the board's three columns take.
  static const double _boardHeight = 600;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: rack,
    builder: (context, _) => LayoutBuilder(
      builder: (context, c) {
        final layout = context.layout;
        // The board's three columns (the rack, the inspector, the meters)
        // need 940 of the page, more with larger text, and a pointer. A
        // phone, a tablet and a narrower window have the page in one
        // column.
        final board =
            layout.isPointer &&
            TransportPresence.of(context) &&
            !layout.isShort &&
            c.maxHeight >= _boardHeight &&
            c.maxWidth >= MediaQuery.textScalerOf(context).scale(940);
        final page = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // What the player refused, over the rack as it still plays.
            if (rack.error != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
                child: RackErrorBanner(rack: rack),
              ),
            Expanded(
              child: EffectsBoard(
                phone: !board,
                rack: rack,
                history: _history.stack,
                chains: widget.chains,
                signal: widget.signal,
                match: widget.match,
                addingAt: _adding,
                onCloseAdd: _stopAdding,
                onAdd: (i) => _add(index: i),
                onAction: _action,
              ),
            ),
          ],
        );
        return UndoShortcuts(
          stack: _history.stack,
          child: CallbackShortcuts(
            bindings: {
              // The board has its own way out of the catalog.
              if (_adding != null && !board)
                const SingleActivator(LogicalKeyboardKey.escape): _stopAdding,
            },
            // The page holds the focus when no control does, so Ctrl+Z
            // reaches the rack's history; it is no control, so Space still
            // plays and pauses.
            child: Focus(
              autofocus: true,
              debugLabel: 'rack page',
              onKeyEvent: board ? _onKey : null,
              child: PopScope(
                // Back closes the catalog first.
                canPop: _adding == null,
                onPopInvokedWithResult: (didPop, _) {
                  if (!didPop) _stopAdding();
                },
                child: board
                    ? page
                    : Align(
                        alignment: Alignment.topCenter,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(
                            maxWidth: Breakpoints.expanded,
                          ),
                          child: page,
                        ),
                      ),
              ),
            ),
          ),
        );
      },
    ),
  );
}
