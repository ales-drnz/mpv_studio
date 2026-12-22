import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/rendering.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import 'package:go_router/go_router.dart';

import '../../shell/sections.dart';
import '../../studio/loudness_normalizer.dart';
import '../../studio/player_scope.dart';
import '../settings/setting_anchor.dart';
import '../../ui/layout/layout.dart';
import '../../ui/undo.dart';
import '../../ui/tokens.dart';
import '../../ui/widgets/reorder_proxy.dart';
import '../../ui/widgets/section_header.dart';
import '../../ui/widgets/section_switcher.dart';
import '../../util/reactive.dart';
import '../../shell/status_notes.dart';
import 'board/effects_board.dart';
import 'rack_catalog.dart';
import 'rack_controller.dart';
import 'rack_environment.dart';
import 'rack_mode.dart';
import 'saved_chains.dart';
import 'stage_presets.dart';
import 'widgets/add_stage_catalog.dart';
import 'widgets/chain_menu.dart';
import 'widgets/loudness_panel.dart';
import 'widgets/quick_editors.dart';
import 'widgets/rack_parts.dart';
import 'widgets/stage_actions.dart';
import 'widgets/stage_detail.dart';
import 'widgets/stage_tile.dart';

/// The Effects section: the signal chain as a rack of stages, in the
/// order mpv runs them, with quick editors for the featured effects and
/// the live loudness meter below.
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
            chains: MemoryChainLibrary(
              initial: settings.savedChains,
              onChanged: settings.recordSavedChains,
            ),
            footer: ListenableBuilder(
              listenable: Listenable.merge([rack, normalizer]),
              builder: (context, _) => LoudnessPanel(
                meterOn: rack.meterOn,
                onMeterChanged: rack.setMeter,
                readings: player.stream.loudnessMeter,
                scan: normalizer.lastScan,
                normalizationOn: normalizer.enabled,
                appliedGainDb: normalizer.appliedGainDb,
                targetLufs: normalizer.targetLufs,
                bypassed: rack.bypass,
              ),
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
  final Widget? footer;

  /// The named chains of the header's Chains menu; none without.
  final ChainLibrary? chains;

  /// The signal around the chain, for the desktop board.
  final BoardSignal signal;

  const SignalChainView({
    super.key,
    required this.rack,
    this.footer,
    this.chains,
    this.signal = const BoardSignal(),
  });

  @override
  State<SignalChainView> createState() => _SignalChainViewState();
}

class _SignalChainViewState extends State<SignalChainView> {
  /// One key per stage tile, to scroll an opened stage into view.
  final _tiles = <int, GlobalKey>{};

  /// The mode of the last build, for the callbacks.
  RackMode _mode = RackMode.inline;

  /// Whether the last build was the desktop board.
  bool _board = false;

  RackController get rack => widget.rack;

  /// The rack's history: every change to the chain, its parameters
  /// included, undoable with Ctrl+Z or the header's arrows. A run of
  /// parameter changes (a slider dragged) is one entry.
  final _history = UndoStack(limit: 200);
  late List<AudioEffect> _last;

  /// The stages' ids as last seen: a move keeps the effects but not
  /// their order of ids, and is a step of its own.
  List<int> _lastIds = const [];
  Timer? _seal;
  bool _replaying = false;

  /// How long the chain rests before a run of edits is one entry.
  static const Duration _editRun = Duration(milliseconds: 600);

  void _onRack() {
    final now = rack.chain.effects;
    final ids = [for (final s in rack.chain.stages) s.id];
    if (listEquals(now, _last)) {
      _lastIds = ids;
      return;
    }
    final before = _last;
    final idsBefore = _lastIds;
    _last = now;
    _lastIds = ids;
    if (_replaying) return;
    // Values changed in the same stages: a run of them is one step. A
    // move, even of two stages alike, is not.
    final sameStages =
        before.length == now.length &&
        listEquals(ids, idsBefore) &&
        [for (var i = 0; i < now.length; i++) before[i].filter == now[i].filter]
            .every((same) => same);
    _history.push(
      UndoEntry(
        label: sameStages ? 'Edit a stage' : 'Change the chain',
        undo: () => _restore(before),
        redo: () => _restore(now),
        coalesceKey: sameStages ? 'params' : null,
      ),
    );
    _seal?.cancel();
    _seal = Timer(_editRun, _history.seal);
  }

  void _restore(List<AudioEffect> effects) {
    // The open stages stay open, by their place in the chain: replacing
    // the chain gives every stage a new id.
    final stages = rack.chain.stages;
    final open = [
      for (var i = 0; i < stages.length; i++)
        if (rack.isExpanded(stages[i].id)) i,
    ];
    final focused = rack.focused == null
        ? null
        : rack.chain.indexOf(rack.focused!);
    _replaying = true;
    try {
      rack.replaceAll(effects);
      final now = rack.chain.stages;
      for (final i in open) {
        if (i < now.length && i != focused) rack.open(now[i].id);
      }
      if (focused != null && focused >= 0 && focused < now.length) {
        rack.open(now[focused].id, only: _mode != RackMode.inline);
      }
    } finally {
      _replaying = false;
    }
    _last = rack.chain.effects;
    _lastIds = [for (final s in rack.chain.stages) s.id];
  }

  @override
  void didUpdateWidget(SignalChainView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.rack != rack) {
      oldWidget.rack.removeListener(_onRack);
      rack.addListener(_onRack);
      _last = rack.chain.effects;
      _lastIds = [for (final s in rack.chain.stages) s.id];
      _history.clear();
    }
  }

  @override
  void dispose() {
    _seal?.cancel();
    rack.removeListener(_onRack);
    _history.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _last = rack.chain.effects;
    _lastIds = [for (final s in rack.chain.stages) s.id];
    rack.addListener(_onRack);
    // Back on the page with a stage left open: show its controls, as when
    // it was opened.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final open = rack.focused;
      if (mounted && open != null && _mode == RackMode.inline) {
        _revealNow(open);
      }
    });
  }

  /// Opens stage [id] the way the current mode shows it.
  void _open(int id) {
    if (_mode == RackMode.inline) {
      rack.open(id);
      _reveal(id);
    } else {
      rack.open(id, only: true);
    }
  }

  void _tap(int id) {
    if (_mode == RackMode.inline && rack.isExpanded(id)) {
      rack.toggleExpanded(id);
    } else {
      _open(id);
    }
  }

  /// A quick editor: the first stage of [filter], added at the end of the
  /// chain when there is none.
  void _openFilter(AudioFilter filter) {
    final first = rack.chain.stages
        .where((s) => s.effect.filter == filter)
        .firstOrNull;
    _open(first?.id ?? rack.add(descriptorOf(filter)!.create()));
  }

  /// Where the catalog adds a stage while it shows: an index, or -1 for
  /// the end of the chain; null while it does not show.
  int? _adding;

  /// Shows the catalog in place: beside the chain on wide windows, over
  /// it elsewhere. The stage picked goes in at [index] (the end without).
  void _add({int? index}) {
    rack.closeAll();
    setState(() => _adding = index ?? -1);
  }

  void _stopAdding() => setState(() => _adding = null);

  void _picked(AudioEffect e) {
    final at = _adding;
    setState(() => _adding = null);
    _open(rack.add(e, index: at == null || at < 0 ? null : at));
  }

  /// The catalog as the page shows it.
  Widget _catalog(EdgeInsets padding) => CallbackShortcuts(
    bindings: {const SingleActivator(LogicalKeyboardKey.escape): _stopAdding},
    child: SingleChildScrollView(
      padding: padding,
      child: Align(
        alignment: AlignmentDirectional.topStart,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: _editorMaxWidth),
          child: AddStageCatalog(
            key: const ValueKey('add-stage'),
            onPick: _picked,
            onError: rack.reportError,
          ),
        ),
      ),
    ),
  );

  void _action(int id, StageAction action) {
    final i = rack.chain.indexOf(id);
    final stage = rack.chain.stage(id);
    if (stage == null) return;
    switch (action) {
      case StageAction.power:
        powerStage(rack, id, !stage.effect.enabled);
      case StageAction.duplicate:
        final copy = rack.duplicate(id);
        if (copy != null && rack.isExpanded(copy)) _open(copy);
      case StageAction.moveUp:
        rack.move(i, i - 1);
      case StageAction.moveDown:
        rack.move(i, i + 1);
      case StageAction.addBefore:
        _add(index: i);
      case StageAction.addAfter:
        _add(index: i + 1);
      case StageAction.remove:
        if (_board) {
          final open = rack.isExpanded(id);
          rack.remove(id);
          final after = rack.chain.effects;
          StatusNotesScope.read(context)?.show(
            'Removed ${stageTitle(stage.effect)}',
            // As removeStage: back only while the chain is as the removal
            // left it, not whatever change came last.
            onUndo: () {
              if (listEquals(rack.chain.effects, after)) {
                rack.putBack(stage.effect, i, open: open);
              }
            },
          );
        } else {
          removeStage(context, rack, id);
        }
    }
  }

  /// Scrolls stage [id] into view once laid out: the whole tile when it
  /// fits, else its top, so the controls of a stage just opened are on
  /// screen instead of under the bottom edge.
  void _reveal(int id) {
    WidgetsBinding.instance.addPostFrameCallback((_) => _revealNow(id));
  }

  void _revealNow(int id) {
    final ctx = _tiles[id]?.currentContext;
    if (ctx == null || !ctx.mounted) return;
    final box = ctx.findRenderObject();
    final scrollable = Scrollable.maybeOf(ctx);
    if (box is! RenderBox || !box.attached || scrollable == null) return;
    final viewport = RenderAbstractViewport.maybeOf(box);
    if (viewport == null) return;
    final position = scrollable.position;
    final atTop = viewport.getOffsetToReveal(box, 0).offset;
    final atBottom = viewport.getOffsetToReveal(box, 1).offset;
    var target = position.pixels;
    if (box.size.height > position.viewportDimension || target > atTop) {
      target = atTop;
    } else if (target < atBottom) {
      target = atBottom;
    }
    target = target.clamp(position.minScrollExtent, position.maxScrollExtent);
    if ((target - position.pixels).abs() < 1) return;
    final duration = Tokens.motion(context, kNavTransition);
    if (duration == Duration.zero) {
      position.jumpTo(target);
    } else {
      position.animateTo(
        target,
        duration: duration,
        curve: Curves.easeOutCubic,
      );
    }
  }

  /// The widest a stage editor runs beside the chain.
  static const double _editorMaxWidth = 880;

  /// [panes] with the loudness panel as a third column, when [three].
  Widget _withLoudness(bool three, Widget panes) {
    final footer = widget.footer;
    if (!three || footer == null) return panes;
    return Builder(
      builder: (context) {
        final gap = context.layout.gap;
        // The panes' scroll bar runs in the gap, the column's in the page's
        // margin (see ScrollRoom).
        final room = math.min(gap, Tokens.scrollGutter);
        final edge = ScrollRoom.of(context);
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: ScrollRoom(right: room, child: panes),
            ),
            SizedBox(width: gap - room),
            SizedBox(
              width: _loudnessWidth + edge,
              child: SingleChildScrollView(
                padding: EdgeInsets.only(
                  top: Tokens.s8,
                  right: edge,
                  bottom: PageEnd.of(context),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const SectionHeader('Loudness'),
                    KeyedSubtree(key: _footerKey, child: footer),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  final _footerKey = GlobalKey();

  /// The loudness column's width.
  static const double _loudnessWidth = 380;

  Widget _chain({
    required bool inline,
    required bool quick,
    double end = 0,
    bool footer = true,
  }) {
    final below = footer ? widget.footer : null;
    final stages = rack.chain.stages;
    final focused = rack.focused;
    // Read where the chain goes: the scroll bar's room, past the end.
    return Builder(
      builder: (context) {
        final right = end + ScrollRoom.of(context);
        return CustomScrollView(
          key: const PageStorageKey('rack-chain'),
          // Chains are short: building every tile lets a stage that opens
          // off screen be found and scrolled to.
          scrollCacheExtent: const ScrollCacheExtent.pixels(4000),
          slivers: [
            SliverPadding(
              padding: EdgeInsets.fromLTRB(0, Tokens.s8, right, 0),
              sliver: SliverList.list(
                children: [
                  if (quick) ...[
                    QuickEditors(rack: rack, onOpen: _openFilter),
                    const SizedBox(height: Tokens.s16),
                  ],
                  const RackNode(label: 'Input', detail: 'Decoded audio'),
                ],
              ),
            ),
            SliverPadding(
              padding: EdgeInsets.only(right: right),
              sliver: stages.isEmpty
                  ? SliverToBoxAdapter(child: EmptyRack(onAdd: _add))
                  : SliverReorderableList(
                      itemCount: stages.length,
                      onReorderItem: rack.move,
                      proxyDecorator: reorderProxy(
                        shape: Tokens.shape(Tokens.rMd),
                        inset: const EdgeInsets.symmetric(vertical: Tokens.s4),
                      ),
                      itemBuilder: (context, i) {
                        final id = stages[i].id;
                        return StageTile(
                          key: _tiles.putIfAbsent(id, GlobalKey.new),
                          rack: rack,
                          id: id,
                          index: i,
                          inline: inline,
                          selected: !inline && focused == id,
                          onTap: () => _tap(id),
                          onAction: (a) => _action(id, a),
                        );
                      },
                    ),
            ),
            SliverPadding(
              padding: EdgeInsets.fromLTRB(0, 0, right, PageEnd.of(context)),
              sliver: SliverList.list(
                children: [
                  RackNode(
                    label: 'Output',
                    detail: 'Then volume and the device',
                    padding: below == null
                        ? const EdgeInsets.only(top: Tokens.s4)
                        : const EdgeInsets.symmetric(vertical: Tokens.s4),
                  ),
                  if (below != null) ...[
                    const SizedBox(height: Tokens.s24),
                    const SectionHeader('Loudness'),
                    // Keyed, so the panel keeps its state across the column
                    // threshold.
                    KeyedSubtree(key: _footerKey, child: below),
                  ],
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: rack,
      builder: (context, _) {
        final layout = context.layout;
        return LayoutBuilder(
          builder: (context, c) {
            final gutter = layout.gutter;
            final width = math.min(c.maxWidth - 2 * gutter, Breakpoints.wide);
            final mode = _mode = RackMode.of(layout, width, c.maxHeight);
            // A phone has the board's page too.
            // The board's three columns (the rack, the inspector, the
            // meters) need 940 of the page, more with larger text: in a
            // narrower window the split stands in for it.
            final room =
                c.maxWidth >= MediaQuery.textScalerOf(context).scale(940);
            final board = _board =
                layout.isCompact ||
                mode == RackMode.split &&
                    room &&
                    layout.isPointer &&
                    TransportPresence.of(context);
            if (board) {
              _tiles.clear();
              return UndoShortcuts(
                stack: _history,
                child: Focus(
                  autofocus: true,
                  debugLabel: 'rack page',
                  child: PopScope(
                    canPop: _adding == null,
                    onPopInvokedWithResult: (didPop, _) {
                      if (!didPop) _stopAdding();
                    },
                    child: EffectsBoard(
                      phone: layout.isCompact,
                      rack: rack,
                      history: _history,
                      chains: widget.chains,
                      signal: widget.signal,
                      addingAt: _adding,
                      onCloseAdd: _stopAdding,
                      onAdd: (i) => _add(index: i),
                      onAction: _action,
                    ),
                  ),
                ),
              );
            }
            // With room for three columns the loudness panel stands beside
            // the editor, where it waited under the chain.
            final three =
                mode == RackMode.split &&
                widget.footer != null &&
                c.maxWidth - 2 * gutter >= Breakpoints.threeColumns;
            _tiles.removeWhere((id, _) => rack.chain.stage(id) == null);
            final focus = mode == RackMode.inline ? null : rack.focused;
            final covering = mode == RackMode.detail && focus != null;
            // The catalog stands beside the chain in a split, over it
            // otherwise.
            final adding = _adding != null;
            final addingOver = adding && mode != RackMode.split;

            final Widget content;
            switch (mode) {
              case _ when addingOver:
                content = Builder(
                  builder: (context) =>
                      _catalog(PageEnd.padding(context, top: Tokens.s8)),
                );
              case RackMode.inline:
                content = _chain(inline: true, quick: true);
              case RackMode.detail:
                content = TwoPane(
                  // Never side by side here, even on a wide low window.
                  minDetailWidth: double.infinity,
                  list: _chain(inline: false, quick: true),
                  detail: focus == null
                      ? null
                      : Builder(
                          builder: (context) => StageDetail(
                            key: ValueKey('detail-$focus'),
                            rack: rack,
                            id: focus,
                            showHeader: false,
                            padding: PageEnd.padding(context, top: Tokens.s4),
                            onClose: rack.closeAll,
                            onAction: (a) => _action(focus, a),
                          ),
                        ),
                  onCloseDetail: rack.closeAll,
                );
              case RackMode.split:
                content = Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ScrollRoom.fixed(
                      child: Padding(
                        padding: const EdgeInsets.only(
                          top: Tokens.s8,
                          bottom: Tokens.s12,
                        ),
                        child: QuickEditors(
                          rack: rack,
                          onOpen: _openFilter,
                          singleRow: true,
                        ),
                      ),
                    ),
                    Expanded(
                      child: _withLoudness(
                        three,
                        TwoPane(
                          // Wider with the page, so a long stage name is
                          // not cut beside a thousand-pixel editor.
                          listWidth: math.max(
                            RackMode.listWidth,
                            TwoPane.listWidthFor(width),
                          ),
                          minDetailWidth: RackMode.minDetailWidth,
                          list: _chain(
                            inline: false,
                            quick: false,
                            end: layout.gap,
                            footer: !three,
                          ),
                          // An editor past ~880 px stretched its sliders
                          // and flattened its curve (6:1 at 2560).
                          detail: adding
                              ? Builder(
                                  builder: (context) => _catalog(
                                    EdgeInsets.fromLTRB(
                                      layout.gap,
                                      Tokens.s8,
                                      ScrollRoom.of(context),
                                      PageEnd.of(context),
                                    ),
                                  ),
                                )
                              : focus == null
                              ? null
                              : Builder(
                                  builder: (context) => Align(
                                    alignment: AlignmentDirectional.topStart,
                                    child: ConstrainedBox(
                                      constraints: BoxConstraints(
                                        maxWidth:
                                            _editorMaxWidth +
                                            ScrollRoom.of(context),
                                      ),
                                      child: StageDetail(
                                        key: ValueKey('detail-$focus'),
                                        rack: rack,
                                        id: focus,
                                        padding: EdgeInsets.fromLTRB(
                                          layout.gap,
                                          Tokens.s8,
                                          ScrollRoom.of(context),
                                          PageEnd.of(context),
                                        ),
                                        onClose: rack.closeAll,
                                        onAction: (a) => _action(focus, a),
                                      ),
                                    ),
                                  ),
                                ),
                          placeholder: const _NoStageOpen(),
                          onCloseDetail: rack.closeAll,
                        ),
                      ),
                    ),
                  ],
                );
            }

            final stage = focus == null ? null : rack.chain.stage(focus);
            // Back closes the catalog first.
            return UndoShortcuts(
              stack: _history,
              // The page holds the focus when no control does, so Ctrl+Z
              // reaches the rack's history; it is no control, so Space
              // still plays and pauses.
              child: Focus(
                autofocus: true,
                debugLabel: 'rack page',
                child: PopScope(
                  canPop: !adding,
                  onPopInvokedWithResult: (didPop, _) {
                    if (!didPop) _stopAdding();
                  },
                  child: PageFrame(
                    title: addingOver
                        ? 'Add stage'
                        : covering && stage != null
                        ? stageTitle(stage.effect)
                        : 'Effects',
                    onBack: addingOver
                        ? _stopAdding
                        : covering
                        ? rack.closeAll
                        : null,
                    actions: addingOver
                        ? const []
                        : covering
                        ? [
                            StagePowerButton(rack: rack, id: focus),
                            StageMenuButton(
                              rack: rack,
                              id: focus,
                              onAction: (a) => _action(focus, a),
                            ),
                          ]
                        : [
                            if (widget.chains case final library?)
                              ChainsButton(
                                rack: rack,
                                library: library,
                                compact: layout.isCompact,
                              ),
                            ListenableBuilder(
                              listenable: _history,
                              builder: (context, _) => Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  RackHeaderButton(
                                    key: const ValueKey('rack-undo'),
                                    icon: Icons.undo_rounded,
                                    label: 'Undo',
                                    tooltip: _history.latest == null
                                        ? 'Undo'
                                        : 'Undo: ${_history.latest!.label}',
                                    compact: true,
                                    onTap: _history.canUndo
                                        ? _history.undo
                                        : null,
                                  ),
                                  const SizedBox(width: Tokens.s4),
                                  RackHeaderButton(
                                    key: const ValueKey('rack-redo'),
                                    icon: Icons.redo_rounded,
                                    label: 'Redo',
                                    tooltip: _history.nextRedo == null
                                        ? 'Redo'
                                        : 'Redo: ${_history.nextRedo!.label}',
                                    compact: true,
                                    onTap: _history.canRedo
                                        ? _history.redo
                                        : null,
                                  ),
                                ],
                              ),
                            ),
                            RackHeaderButton(
                              key: const ValueKey('rack-bypass'),
                              icon: Icons.compare_arrows_rounded,
                              label: rack.bypass ? 'Bypassed' : 'Bypass',
                              tooltip: rack.bypass
                                  ? 'Play the chain again'
                                  : 'Hear the audio without the chain',
                              active: rack.bypass,
                              compact: layout.isCompact,
                              // Off when nothing is on to bypass.
                              onTap: rack.canBypass
                                  ? () => rack.setBypass(!rack.bypass)
                                  : null,
                            ),
                            RackHeaderButton(
                              key: const ValueKey('rack-add'),
                              icon: Icons.add_rounded,
                              label: 'Add stage',
                              tooltip: 'Add a stage to the chain',
                              compact: layout.isCompact,
                              onTap: _add,
                            ),
                          ],
                    // A low window gives the editor every line it can.
                    subtitle: covering && layout.isShort
                        ? null
                        : covering
                        ? stagePlace(rack, focus)
                        : chainSummary(rack, layout),
                    scrollable: false,
                    maxWidth: three
                        ? Breakpoints.full
                        : mode == RackMode.split
                        ? Breakpoints.wide
                        : Breakpoints.readable,
                    // The chain and the editor scroll to the panel edge and end
                    // the gutter above it.
                    padding: layout.pagePadding.copyWith(top: 0),
                    body: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (rack.error != null)
                          ScrollRoom.fixed(
                            child: Padding(
                              padding: const EdgeInsets.only(top: Tokens.s8),
                              child: RackErrorBanner(rack: rack),
                            ),
                          ),
                        Expanded(child: content),
                      ],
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
}

/// The editor side of the split layout with no stage open.
class _NoStageOpen extends StatelessWidget {
  const _NoStageOpen();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(Tokens.s24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.tune_rounded, size: 28, color: Tokens.fgFaint),
            const SizedBox(height: Tokens.s12),
            Text(
              'Pick a stage to edit it here.',
              style: Tokens.body.copyWith(color: Tokens.fgDim),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: Tokens.s4),
            Text(
              'The chain stays in view while you edit.',
              style: Tokens.caption,
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}
