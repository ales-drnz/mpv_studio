import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../shell/status_notes.dart';
import '../../../ui/layout/adaptive_menu.dart';
import '../../../ui/tokens.dart';
import '../../../ui/undo.dart';
import '../../../ui/widgets/studio_popover.dart';
import '../rack_catalog.dart';
import '../rack_controller.dart';
import '../rack_environment.dart';
import '../saved_chains.dart';
import '../stage_presets.dart';
import '../widgets/chain_menu.dart';
import '../widgets/stage_actions.dart';
import 'fx_parts.dart';
import 'fx_toolbar.dart';
import 'inspector.dart';
import 'meter_bridge.dart';
import 'rack_column.dart';
import 'stage_levels.dart';

export 'rack_column.dart' show RackPorts;

/// What the board shows of the signal around the chain: the ports, the
/// file's loudness scan and the normalization target, with what Reset I
/// and the bridge's gear do.
@immutable
class BoardSignal {
  const BoardSignal({
    this.ports = const RackPorts(),
    this.scan,
    this.target = -16,
    this.onResetIntegrated,
    this.onLoudnessSettings,
  });

  final RackPorts ports;
  final LoudnessScan? scan;
  final double target;
  final VoidCallback? onResetIntegrated;
  final VoidCallback? onLoudnessSettings;
}

/// The Effects page on a desktop, as the design board draws it: the
/// toolbar, then the rack (320), the inspector of the stage selected and
/// the meter bridge (216), 8 apart.
class EffectsBoard extends StatefulWidget {
  const EffectsBoard({
    super.key,
    required this.rack,
    required this.history,
    required this.onAdd,
    required this.onAction,
    this.adding,
    this.chains,
    this.signal = const BoardSignal(),
  });

  final RackController rack;
  final UndoStack history;
  final ChainLibrary? chains;
  final BoardSignal signal;

  /// Opens the stage browser to add at an index (the end for null).
  final void Function(int? index) onAdd;

  /// A stage menu's action, the page's to carry out.
  final void Function(int id, StageAction action) onAction;

  /// The stage browser, in the inspector's place while it shows.
  final Widget? adding;

  @override
  State<EffectsBoard> createState() => _EffectsBoardState();
}

class _EffectsBoardState extends State<EffectsBoard> {
  RackController get rack => widget.rack;

  /// The levels of the stages, by id, with what they were made for.
  final _levels = <int, (Object, StageLevels)>{};
  StreamLevels? _out;
  Stream<PcmFrame>? _outOf;
  StageLevels? _in;
  Object? _inKey;

  StreamSubscription<Loudness>? _loudnessSub;
  Stream<Loudness>? _loudnessOf;
  Loudness? _reading;

  /// The chain's name; the dot shows while the chain differs from it.
  String? _name;
  bool _naming = false;
  final _nameField = TextEditingController();
  final _nameFocus = FocusNode(debugLabel: 'chain name');
  final _chains = StudioPopoverController();

  /// A and B of each stage: the other setting, and which one plays.
  final _ab = <int, (int, AudioEffect)>{};

  /// The preset each stage last took.
  final _presetOf = <int, String>{};

  @override
  void initState() {
    super.initState();
    _name = _matching() ?? widget.chains?.chains.keys.lastOrNull;
    widget.chains?.addListener(_onLibrary);
    _nameFocus.addListener(() {
      if (!_nameFocus.hasFocus && _naming) setState(() => _naming = false);
    });
  }

  @override
  void didUpdateWidget(EffectsBoard old) {
    super.didUpdateWidget(old);
    if (old.chains != widget.chains) {
      old.chains?.removeListener(_onLibrary);
      widget.chains?.addListener(_onLibrary);
    }
  }

  void _onLibrary() {
    if (!mounted) return;
    final saved = widget.chains?.chains ?? const {};
    if (_name != null && !saved.containsKey(_name)) _name = _matching();
    setState(() {});
  }

  /// The saved chain the rack plays now, if any.
  String? _matching() {
    final now = rack.chain.effects;
    for (final e in (widget.chains?.chains ?? const {}).entries) {
      if (listEquals(e.value, now)) return e.key;
    }
    return null;
  }

  @override
  void dispose() {
    widget.chains?.removeListener(_onLibrary);
    for (final (_, l) in _levels.values) {
      l.dispose();
    }
    _in?.dispose();
    _out?.dispose();
    _loudnessSub?.cancel();
    _nameField.dispose();
    _nameFocus.dispose();
    _chains.dispose();
    super.dispose();
  }

  // ---- Levels ---------------------------------------------------------

  void _syncLevels(RackEnvironment? env, int? selected) {
    final stages = rack.chain.stages;
    if (env == null) {
      for (final (_, l) in _levels.values) {
        l.dispose();
      }
      _levels.clear();
      return;
    }
    final wanted = <int, Object>{};
    var budget = rack.maxTappedStages;
    for (final s in stages) {
      final f = s.effect.filter;
      if (f == null || !s.effect.enabled || isMeterStage(s.effect)) continue;
      if (rack.bypass || budget <= 0) break;
      budget--;
      final both = s.id == selected || s.effect is AcompressorEffect;
      wanted[s.id] = (
        f,
        rack.chain.tapInstance(s.id) ?? 0,
        both,
        s.id == selected,
        env.taps,
        env.spectrum,
      );
    }
    for (final id in _levels.keys.toList()) {
      final (key, l) = _levels[id]!;
      if (wanted[id] != key) {
        l.dispose();
        _levels.remove(id);
      }
    }
    for (final MapEntry(key: id, value: key) in wanted.entries) {
      if (_levels.containsKey(id)) continue;
      final (f, instance, both, spectrum, taps, settings) =
          key as (AudioFilter, int, bool, bool, TapSource, SpectrumSettings);
      _levels[id] = (
        key,
        StageLevels(
          taps: taps,
          filter: f,
          instance: instance,
          spectrum: spectrum ? settings : null,
          sides: both
              ? const {TapSide.pre, TapSide.post}
              : const {TapSide.post},
        ),
      );
    }
    // The chain's input: before its first stage.
    final first = stages
        .where((s) => s.effect.filter != null)
        .map((s) => (s.effect.filter!, env.taps))
        .firstOrNull;
    if (first != _inKey) {
      _in?.dispose();
      _in = first == null
          ? null
          : StageLevels(
              taps: env.taps,
              filter: first.$1,
              instance: 0,
              sides: const {TapSide.pre},
            );
      _inKey = first;
    }
    if (_outOf != env.pcm) {
      _out?.dispose();
      _out = StreamLevels(env.pcm);
      _outOf = env.pcm;
    }
    if (_loudnessOf != env.loudness) {
      _loudnessSub?.cancel();
      _loudnessOf = env.loudness;
      _loudnessSub = env.loudness.listen((l) {
        if (mounted) setState(() => _reading = l);
      });
    }
  }

  // ---- Chains ---------------------------------------------------------

  List<String> get _saved => widget.chains?.chains.keys.toList() ?? const [];

  void _step(int by) {
    final names = _saved;
    if (names.isEmpty) return;
    final at = _name == null ? -1 : names.indexOf(_name!);
    final next = names[(at + by) % names.length];
    _load(next);
  }

  void _load(String name) {
    final chain = widget.chains?.chains[name];
    if (chain == null) return;
    rack.replaceAll(chain);
    setState(() => _name = name);
  }

  void _save() {
    final library = widget.chains;
    if (library == null) return;
    final name = _name;
    if (name == null) {
      _saveAs();
      return;
    }
    library.save(name, rack.chain.effects);
    _say('Saved "$name"');
  }

  void _saveAs() {
    if (widget.chains == null) return;
    _nameField.text = _name == null ? '' : '$_name copy';
    _nameField.selection = TextSelection(
      baseOffset: 0,
      extentOffset: _nameField.text.length,
    );
    setState(() => _naming = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _nameFocus.requestFocus();
    });
  }

  void _named(String text) {
    final name = text.trim();
    if (name.isEmpty) return;
    widget.chains?.save(name, rack.chain.effects);
    setState(() {
      _name = name;
      _naming = false;
    });
    _say('Saved "$name"');
  }

  void _say(String message, {VoidCallback? onUndo}) {
    final notes = StatusNotesScope.read(context);
    notes?.show(message, onUndo: onUndo);
  }

  Future<void> _rackMenu(Offset at) async {
    final picked = await showStudioMenu<String>(
      context,
      position: at,
      items: [
        const StudioMenuItem(
          value: 'copy',
          label: 'Copy as text',
          icon: Icons.copy_rounded,
        ),
        const StudioMenuItem(
          value: 'paste',
          label: 'Paste from clipboard',
          icon: Icons.content_paste_rounded,
        ),
        StudioMenuItem(
          value: 'meter',
          label: rack.meterOn ? 'Remove the meter tap' : 'Add a meter tap',
          icon: Icons.speed_rounded,
        ),
      ],
    );
    switch (picked) {
      case 'copy':
        await Clipboard.setData(
          ClipboardData(text: chainToText(rack.chain.effects)),
        );
        _say('Copied the chain');
      case 'paste':
        final text = (await Clipboard.getData('text/plain'))?.text ?? '';
        final chain = chainFromText(text);
        if (chain == null) {
          _say('The clipboard holds no chain');
        } else {
          rack.replaceAll(chain);
          _say(
            'Pasted a chain of ${chain.length}',
            onUndo: widget.history.undo,
          );
        }
      case 'meter':
        rack.setMeter(!rack.meterOn);
    }
  }

  // ---- Stages ---------------------------------------------------------

  void _select(int id) => rack.open(id, only: true);

  Future<void> _menu(int id, Offset at) async {
    final picked = await showStageMenu(context, rack, id, position: at);
    if (picked != null) widget.onAction(id, picked);
  }

  void _move(int from, int to) {
    final s = rack.chain.stages[from];
    rack.move(from, to);
    final shown = rack.chain.stages
        .where((x) => !isMeterStage(x.effect))
        .toList();
    final place = shown.indexWhere((x) => x.id == s.id) + 1;
    _say(
      isMeterStage(s.effect)
          ? 'Moved the meter tap'
          : 'Moved ${stageTitle(s.effect)} to ${place.toString().padLeft(2, '0')}',
      onUndo: widget.history.undo,
    );
  }

  /// A or B for stage [id]: the other setting plays, and this one waits.
  void _slot(int id, int slot) {
    final now = rack.chain.stage(id)?.effect;
    if (now == null) return;
    final (current, other) = _ab[id] ?? (0, now);
    if (slot == current) return;
    _ab[id] = (slot, now);
    rack.edit(id, other);
    setState(() {});
  }

  String _tap() {
    final stages = rack.chain.stages;
    final i = stages.indexWhere((s) => isMeterStage(s.effect));
    if (i < 0) return '';
    final before = stages.take(i).where((s) => !isMeterStage(s.effect)).length;
    return before == 0
        ? 'at input'
        : 'after ${before.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final env = RackEnvironment.maybeOf(context);
    return ListenableBuilder(
      listenable: Listenable.merge([rack, widget.history]),
      builder: (context, _) {
        final stages = rack.chain.stages;
        final shown = stages.where((s) => !isMeterStage(s.effect)).toList();
        final on = shown.where((s) => s.effect.enabled).length;
        var selected = rack.focused;
        if (selected == null ||
            rack.chain.stage(selected) == null ||
            isMeterStage(rack.chain.stage(selected)!.effect)) {
          selected = shown.firstOrNull?.id;
        }
        _syncLevels(env, selected);
        final saved = _name == null ? null : widget.chains?.chains[_name];
        final dirty = saved != null && !listEquals(saved, rack.chain.effects);
        final history = widget.history;
        final library = widget.chains;
        final toolbar = EffectsToolbar(
          count:
              '${shown.length} ${shown.length == 1 ? 'stage' : 'stages'} · $on on',
          name: _name ?? 'Untitled chain',
          dirty: dirty || (_name == null && stages.isNotEmpty),
          onPrevious: _saved.isEmpty ? null : () => _step(-1),
          onNext: _saved.isEmpty ? null : () => _step(1),
          onChains: _chains.toggle,
          wrapChains: library == null
              ? null
              : (bar) => StudioPopover(
                  controller: _chains,
                  maxWidth: 360,
                  semanticLabel: 'Chains',
                  builder: (_) => ChainPanel(
                    rack: rack,
                    library: library,
                    messenger: context,
                    onDone: _chains.close,
                  ),
                  child: bar,
                ),
          naming: _naming
              ? CallbackShortcuts(
                  bindings: {
                    const SingleActivator(LogicalKeyboardKey.escape): () =>
                        setState(() => _naming = false),
                  },
                  child: TextField(
                    controller: _nameField,
                    focusNode: _nameFocus,
                    onSubmitted: _named,
                    style: Tokens.body.copyWith(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                    cursorColor: Tokens.accent,
                    decoration: fxBareField.copyWith(
                      hintText: 'Name the chain',
                    ),
                  ),
                )
              : null,
          onSave: _save,
          onSaveAs: _saveAs,
          onUndo: history.canUndo ? history.undo : null,
          onRedo: history.canRedo ? history.redo : null,
          undoLabel: history.latest == null
              ? 'Undo'
              : 'Undo: ${history.latest!.label}',
          redoLabel: history.nextRedo == null
              ? 'Redo'
              : 'Redo: ${history.nextRedo!.label}',
          bypass: rack.bypass,
          onBypass: rack.canBypass ? () => rack.setBypass(!rack.bypass) : null,
        );
        final stage = selected == null ? null : rack.chain.stage(selected);
        final Widget middle;
        if (widget.adding case final adding?) {
          middle = Container(
            decoration: ShapeDecoration(
              color: Tokens.surface,
              shape: Tokens.shape(Tokens.rMd),
            ),
            child: adding,
          );
        } else if (stage == null) {
          middle = _Empty(onAdd: () => widget.onAdd(null));
        } else {
          final id = stage.id;
          middle = StageInspector(
            key: ValueKey('inspector-$id'),
            effect: stage.effect,
            index: shown.indexWhere((s) => s.id == id) + 1,
            count: shown.length,
            levels: _levels[id]?.$2,
            spectrum: env?.spectrum ?? const SpectrumSettings(),
            loudness: rack.meterOn ? env?.loudness : null,
            tapInstance: rack.chain.tapInstance(id) ?? 0,
            onChange: (next, {live = false}) => rack.edit(id, next, live: live),
            onEnd: rack.flush,
            onPower: () => powerStage(rack, id, !stage.effect.enabled),
            onMenu: (at) => _menu(id, at),
            preset: _presetOf[id],
            onPreset: (p) {
              _presetOf[id] = p.name;
              rack.edit(id, p.apply(stage.effect));
            },
            slot: _ab[id]?.$1 ?? 0,
            onSlot: (s) => _slot(id, s),
          );
        }
        final out = _out;
        final input = _in;
        final bridge = ListenableBuilder(
          listenable: Listenable.merge([?out, ?input]),
          builder: (context, _) => MeterBridge(
            input: input?.pre,
            output: out?.side,
            reading: rack.meterOn ? _reading : null,
            tap: rack.meterOn ? _tap() : null,
            target: widget.signal.target,
            scan: widget.signal.scan,
            onReset: widget.signal.onResetIntegrated,
            onSettings: widget.signal.onLoudnessSettings ?? () {},
            onAddMeter: () => rack.setMeter(true),
          ),
        );
        return CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.slash): () =>
                widget.onAdd(null),
          },
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              toolbar,
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 8,
                    children: [
                      RackColumn(
                        stages: stages,
                        selected: selected,
                        levels: {
                          for (final MapEntry(:key, :value) in _levels.entries)
                            key: value.$2,
                        },
                        ports: widget.signal.ports,
                        meterReading: rack.meterOn ? _reading?.shortTerm : null,
                        onSelect: _select,
                        onPower: (id) => powerStage(
                          rack,
                          id,
                          !(rack.chain.stage(id)?.effect.enabled ?? true),
                        ),
                        onMenu: _menu,
                        onInsert: (i) => widget.onAdd(i),
                        onAdd: () => widget.onAdd(null),
                        onMove: _move,
                        onRackMenu: _rackMenu,
                      ),
                      Expanded(child: middle),
                      bridge,
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.onAdd});

  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) => Container(
    decoration: ShapeDecoration(
      color: Tokens.surface,
      shape: Tokens.shape(Tokens.rMd),
    ),
    alignment: Alignment.center,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      spacing: 12,
      children: [
        Text(
          'The chain is empty: the audio plays as it is.',
          style: Tokens.body.copyWith(color: Tokens.fgDim),
        ),
        FilledButton(onPressed: onAdd, child: const Text('Add stage…')),
      ],
    ),
  );
}
