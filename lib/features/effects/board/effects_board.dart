import 'dart:math' as math;
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../shell/status_notes.dart';
import '../../../ui/glyphs.dart';
import '../../../ui/layout/layout.dart';
import '../../../ui/tokens.dart';
import '../../../ui/undo.dart';
import '../../../ui/widgets/meta_line.dart';
import '../../../ui/widgets/studio_popover.dart';
import '../../../util/media_labels.dart' show driverLabel;
import '../../../generated/filter_catalog.dart';
import '../impulse_stages.dart';
import '../rack_catalog.dart';
import '../rack_chain.dart';
import '../rack_controller.dart';
import '../../../audio/spectrum.dart' show SpectrumView;
import '../rack_environment.dart';
import '../stage_curve.dart';
import '../saved_chains.dart';
import '../stage_presets.dart';
import '../widgets/chain_menu.dart';
import '../widgets/stage_actions.dart';
import 'fx_parts.dart';
import 'fx_toolbar.dart';
import 'inspector.dart';
import 'meter_bridge.dart';
import 'rack_column.dart';
import 'stage_browser.dart';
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

/// The rack's ports for [s]: the source as the Input chip writes it
/// ("FLAC 44.1k/16", "2 ch" and "float"), the output after the volume
/// ("→ volume → PipeWire 48k") and the rate the filters run at.
RackPorts rackPortsOf(PlayerState s) {
  String k(int hz) {
    final v = hz / 1000;
    return v == v.roundToDouble() ? '${v.round()}' : v.toStringAsFixed(1);
  }

  final playing = s.playback.playlist.current != null;
  final src = s.file.audioParams;
  final codec = src.codecName ?? src.codec;
  final rate = src.sampleRate ?? 0;
  final bits = switch (src.format) {
    Format.u8 || Format.u8Planar => 8,
    Format.s16 || Format.s16Planar => 16,
    Format.s32 || Format.s32Planar => 32,
    _ => null,
  };
  final float = switch (src.format) {
    Format.float32 ||
    Format.float32Planar ||
    Format.float64 ||
    Format.float64Planar => true,
    _ => false,
  };
  final detail = [
    if (src.channelCount case final n? when n > 0) '$n ch',
    if (float) 'float',
  ].join(metaSeparator);
  final ao = s.output.currentAo;
  final outRate = s.output.audioOutParams.sampleRate ?? 0;
  return RackPorts(
    input: !playing || codec == null || codec.isEmpty
        ? null
        : [
            codec.toUpperCase(),
            if (rate > 0) '${k(rate)}k${bits == null ? '' : '/$bits'}',
          ].join(' '),
    inputDetail: !playing || detail.isEmpty ? null : detail,
    output: ao.isEmpty
        ? null
        : [
            '→ volume → ${driverLabel(ao)}',
            if (outRate > 0) '${k(outRate)}k',
          ].join(' '),
    rate: playing && rate > 0 ? rate : null,
  );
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
    this.addingAt,
    this.onCloseAdd,
    this.chains,
    this.signal = const BoardSignal(),
    this.phone = false,
  });

  /// The phone's page, as the design board draws it: the bars, the rack
  /// the width with the browser in place, a stage's inspector on a page
  /// of its own that swipes to the next.
  final bool phone;

  final RackController rack;
  final UndoStack history;
  final ChainLibrary? chains;
  final BoardSignal signal;

  /// Opens the stage browser to add at an index (the end for null).
  final void Function(int? index) onAdd;

  /// A stage menu's action, the page's to carry out.
  final void Function(int id, StageAction action) onAction;

  /// Where the stage browser adds, while it shows: an index of the
  /// chain, or -1 for its end.
  final int? addingAt;

  /// Closes the browser.
  final VoidCallback? onCloseAdd;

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

  /// The loudness reading, about ten a second: a notifier, so only what
  /// shows it rebuilds, not the board.
  final _readingOf = ValueNotifier<Loudness?>(null);

  /// The reading while the meter is on.
  late final _shown = _ShownReading(_readingOf, () => rack.meterOn);
  late final _shortTerm = _ShortTerm(_shown);

  /// The chain's name; the dot shows while the chain differs from it.
  String? _name;

  /// The chain as last seen, and its stages' ids, for [_followName].
  List<AudioEffect> _was = const [];
  Set<int> _wasIds = const {};

  /// Chains shown before, with the name each had then, the latest last:
  /// an undo that brings one back brings its name back.
  final _namesOf = <(List<AudioEffect>, String?)>[];

  /// Keeps [_name] on what the rack plays. An edit keeps it. A chain
  /// replaced whole (loaded, pasted, an undo) takes the name of the
  /// saved chain it is, else the name it had when last shown, else
  /// keeps it when only values changed, else is untitled.
  void _followName() {
    final now = rack.chain.effects;
    if (listEquals(now, _was)) return;
    final ids = {for (final s in rack.chain.stages) s.id};
    final was = _was;
    final replaced =
        ids.isNotEmpty && _wasIds.isNotEmpty && !ids.any(_wasIds.contains);
    final reshaped = !_sameFilters(was, now);
    if (replaced || reshaped) {
      _namesOf.add((was, _name));
      if (_namesOf.length > 64) _namesOf.removeAt(0);
    }
    _was = now;
    _wasIds = ids;
    final match = _matching();
    // Stages into an empty rack: a saved chain loaded, or the first added.
    if (was.isEmpty && match != null) {
      _name = match;
      return;
    }
    if (!replaced) return;
    if (match != null) {
      _name = match;
      return;
    }
    final saved = widget.chains?.chains ?? const {};
    for (final (fx, name) in _namesOf.reversed) {
      if (listEquals(fx, now)) {
        _name = name != null && saved.containsKey(name) ? name : null;
        return;
      }
    }
    if (reshaped) _name = null;
  }

  static bool _sameFilters(List<AudioEffect> a, List<AudioEffect> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].filter != b[i].filter) return false;
    }
    return true;
  }

  bool _naming = false;
  final _nameField = TextEditingController();
  final _nameFocus = FocusNode(debugLabel: 'chain name');
  final _chains = StudioPopoverController();

  /// A and B of each stage: the other setting, and which one plays.
  final _ab = <int, (int, AudioEffect)>{};

  /// The preset each stage last took.
  final _presetOf = <int, String>{};

  /// The stages as last seen, to follow them when the chain is
  /// replaced whole (an undo gives every stage a new id).
  List<(int, AudioFilter?)> _seen = const [];

  void _followIds() {
    final now = [for (final s in rack.chain.stages) (s.id, s.effect.filter)];
    final ids = {for (final (id, _) in now) id};
    final gone = [
      for (final (id, filter) in _seen)
        if (!ids.contains(id)) (id, filter),
    ];
    final old = {for (final (id, _) in _seen) id};
    final fresh = [
      for (final (id, filter) in now)
        if (!old.contains(id)) (id, filter),
    ];
    _seen = now;
    if (gone.isEmpty || fresh.isEmpty) return;
    // In order, the same filter: the same stage under a new id.
    var j = 0;
    final moved = <int, int>{};
    for (final (id, filter) in gone) {
      final k = fresh.indexWhere((f) => f.$2 == filter, j);
      if (k < 0) continue;
      moved[id] = fresh[k].$1;
      j = k + 1;
    }
    for (final MapEntry(key: from, value: to) in moved.entries) {
      if (_ab.remove(from) case final v?) _ab[to] = v;
      if (_presetOf.remove(from) case final v?) _presetOf[to] = v;
    }
    if (_open case final o? when moved.containsKey(o)) _open = moved[o];
  }

  /// The phone's inspector shows this stage, on its page.
  int? _open;
  PageController? _pager;

  /// The phone's meters show under its bar.
  bool _meters = false;

  void _openStage(int id, List<RackStage> shown) {
    _select(id);
    final i = shown.indexWhere((s) => s.id == id);
    _pager?.dispose();
    _pager = PageController(initialPage: math.max(0, i));
    setState(() => _open = id);
  }

  void _closeStage() {
    if (_open == null) return;
    setState(() => _open = null);
  }

  @override
  void initState() {
    super.initState();
    _was = rack.chain.effects;
    _wasIds = {for (final s in rack.chain.stages) s.id};
    // A chain that is none of the saved ones is untitled.
    _name = _matching();
    widget.chains?.addListener(_onLibrary);
    _seen = [for (final s in rack.chain.stages) (s.id, s.effect.filter)];
    rack.addListener(_followIds);
    rack.addListener(_followName);
    rack.addListener(_shown.follow);
    if (widget.addingAt != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(_syncBrowser);
      });
    }
    _nameFocus.addListener(() {
      if (!_nameFocus.hasFocus && _naming) setState(() => _naming = false);
    });
  }

  /// The browser's search and focus, while it shows.
  StageBrowserModel? _browser;

  void _syncBrowser() {
    final open = widget.addingAt != null;
    if (open && _browser == null) {
      _browser = StageBrowserModel();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _say(
            'Browsing ${StageBrowserModel.total} stages: '
            '/ to search, Esc to close',
          );
        }
      });
    } else if (!open && _browser != null) {
      final b = _browser!;
      _browser = null;
      // Its keys go with it: the note on them too, not its 8 seconds on.
      final notes = StatusNotesScope.read(context);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (notes?.note?.message.startsWith('Browsing ') ?? false) {
          notes!.clear();
        }
      });
      WidgetsBinding.instance.addPostFrameCallback((_) => b.dispose());
    }
  }

  /// The browser's slot: the index it adds at.
  int _browseSlot() {
    final at = widget.addingAt ?? -1;
    final stages = rack.chain.stages;
    if (at >= 0) return at.clamp(0, stages.length);
    final endsWithMeter = stages.isNotEmpty && isMeterStage(stages.last.effect);
    return endsWithMeter ? stages.length - 1 : stages.length;
  }

  /// The last stage before the slot, the one Replace swaps.
  RackStage? _beforeSlot(int index) => rack.chain.stages
      .take(index)
      .where((s) => !isMeterStage(s.effect))
      .lastOrNull;

  void _insert(AudioEffect e, int index, {String? recent, int? replacing}) {
    final id = replacing == null
        ? rack.add(e, index: index)
        : rack.swap(replacing, e) ?? rack.add(e, index: index);
    if (recent != null) {
      final d = descriptorNamed(recent);
      if (d != null) noteRecent(d);
    }
    widget.onCloseAdd?.call();
    rack.open(id, only: true);
  }

  /// Adds an impulse stage of [kind] at [index], once its bundled
  /// response is read.
  Future<void> _insertImpulse(String kind, int index) async {
    final e = await newImpulseStage(kind, rack.reportError);
    if (e == null || !mounted) return;
    _insert(e, index);
  }

  void _replace(FilterDescriptor d, RackStage old) {
    final index = rack.chain.indexOf(old.id);
    _insert(stageOf(d), index, recent: d.name, replacing: old.id);
  }

  @override
  void didUpdateWidget(EffectsBoard old) {
    super.didUpdateWidget(old);
    if (old.addingAt != widget.addingAt) _syncBrowser();
    if (old.chains != widget.chains) {
      old.chains?.removeListener(_onLibrary);
      widget.chains?.addListener(_onLibrary);
    }
    if (old.rack != widget.rack) {
      old.rack.removeListener(_followIds);
      old.rack.removeListener(_followName);
      old.rack.removeListener(_shown.follow);
      _seen = [for (final s in rack.chain.stages) (s.id, s.effect.filter)];
      _was = rack.chain.effects;
      _wasIds = {for (final s in rack.chain.stages) s.id};
      _namesOf.clear();
      _name = _matching();
      widget.rack.addListener(_followIds);
      widget.rack.addListener(_followName);
      widget.rack.addListener(_shown.follow);
      _shown.follow();
    }
  }

  void _onLibrary() {
    if (!mounted) return;
    final saved = widget.chains?.chains ?? const {};
    if (_name != null && !saved.containsKey(_name)) _name = _matching();
    setState(() {});
  }

  /// The saved chain the rack plays now, if any: the one named now
  /// first.
  String? _matching() {
    final now = rack.chain.effects;
    final saved = widget.chains?.chains ?? const {};
    if (_name case final n? when listEquals(saved[n], now)) return n;
    for (final e in saved.entries) {
      if (listEquals(e.value, now)) return e.key;
    }
    return null;
  }

  @override
  void dispose() {
    widget.chains?.removeListener(_onLibrary);
    rack.removeListener(_followIds);
    rack.removeListener(_followName);
    rack.removeListener(_shown.follow);
    for (final (_, l) in _levels.values) {
      l.dispose();
    }
    _in?.dispose();
    _out?.dispose();
    _shown.dispose();
    _readingOf.dispose();
    _loudnessSub?.cancel();
    _goneTimer?.cancel();
    _browser?.dispose();
    _pager?.dispose();
    _nameField.dispose();
    _nameFocus.dispose();
    _chains.dispose();
    super.dispose();
  }

  // ---- Levels ---------------------------------------------------------

  void _syncLevels(RackEnvironment? env, int? selected) {
    final stages = rack.chain.stages;
    if (env == null) {
      // Hidden, or no player: no tap, no meter, no loudness runs.
      for (final (_, l) in _levels.values) {
        l.dispose();
      }
      _levels.clear();
      _in?.dispose();
      _in = null;
      _inKey = null;
      _out?.dispose();
      _out = null;
      _outOf = null;
      _loudnessSub?.cancel();
      _loudnessSub = null;
      _loudnessOf = null;
      return;
    }
    final wanted = <int, Object>{};
    bool tappable(RackStage s) =>
        s.effect.filter != null && s.effect.enabled && !isMeterStage(s.effect);
    // The stage selected gets its meters first, wherever it is; the
    // others in chain order while taps are left.
    final picked = rack.bypass
        ? const <RackStage>[]
        : [
            ...stages.where((s) => s.id == selected && tappable(s)),
            ...stages.where((s) => s.id != selected && tappable(s)),
          ].take(rack.maxTappedStages);
    for (final s in picked) {
      final f = s.effect.filter!;
      final both =
          s.id == selected || (stageTransfer(s.effect)?.reduces ?? false);
      wanted[s.id] = (
        f,
        rack.chain.tapInstance(s.id) ?? 0,
        both,
        s.id == selected,
        env.taps,
        env.spectrum,
        env.view,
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
      final (f, instance, both, spectrum, taps, settings, view) =
          key
              as (
                AudioFilter,
                int,
                bool,
                bool,
                TapSource,
                SpectrumSettings,
                SpectrumView,
              );
      _levels[id] = (
        key,
        StageLevels(
          taps: taps,
          filter: f,
          instance: instance,
          spectrum: spectrum ? settings : null,
          view: view,
          sides: both
              ? const {TapSide.pre, TapSide.post}
              : const {TapSide.post},
        ),
      );
    }
    for (final s in picked) {
      _levels[s.id]?.$2.effect = s.effect;
    }
    // The chain's input: before its first stage that plays (a stage
    // switched off emits nothing). With none, bypassed or not, the
    // output is the input, and the bridge reads it there.
    final playing = rack.engineChain;
    final at = playing.indexWhere((e) => e.enabled && e.filter != null);
    final first = at < 0
        ? null
        : (
            playing[at].filter!,
            rack.chain.tapInstance(stages[at].id) ?? 0,
            env.taps,
          );
    if (first != _inKey) {
      _in?.dispose();
      _in = first == null
          ? null
          : StageLevels(
              taps: env.taps,
              filter: first.$1,
              instance: first.$2,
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
        if (mounted) _readingOf.value = l;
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

  /// Gives the saved chain [_name] the name typed, keeping what it holds.
  void _rename(String text) {
    final library = widget.chains;
    final old = _name;
    final name = text.trim();
    if (library == null || old == null || name.isEmpty || name == old) {
      return;
    }
    final saved = library.chains[old];
    if (saved == null) return;
    library
      ..delete(old)
      ..save(name, saved);
    for (var i = 0; i < _namesOf.length; i++) {
      if (_namesOf[i].$2 == old) _namesOf[i] = (_namesOf[i].$1, name);
    }
    setState(() {
      _name = name;
      _naming = false;
    });
    _say('Renamed "$old" to "$name"');
  }

  /// The stage just removed, held on the wire for a while with its undo.
  ({int index, String title, VoidCallback undo})? _gone;
  Timer? _goneTimer;

  void _remove(int id) {
    final stage = rack.chain.stage(id);
    if (stage == null) return;
    final index = rack.chain.indexOf(id);
    final title = stageTitle(stage.effect);
    final before = rack.chain.effects;
    final open = rack.isExpanded(id);
    rack.remove(id);
    void undo() {
      _goneTimer?.cancel();
      if (mounted) setState(() => _gone = null);
      // Already back (the history's undo): not twice. Else back in its
      // place, whatever changed since.
      if (listEquals(rack.chain.effects, before)) return;
      rack.putBack(stage.effect, index, open: open);
    }

    _goneTimer?.cancel();
    setState(() => _gone = (index: index, title: title, undo: undo));
    _goneTimer = Timer(const Duration(seconds: 6), () {
      if (mounted) setState(() => _gone = null);
    });
    _say(
      _name == null ? 'Removed $title' : 'Removed $title from $_name',
      onUndo: undo,
    );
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
          final before = rack.chain.effects;
          rack.replaceAll(chain);
          final after = rack.chain.effects;
          _say(
            'Pasted a chain of ${chain.length}',
            // Only while the paste is still what plays: Ctrl+Z may have
            // taken it back, or later changes are not the toast's.
            onUndo: () {
              if (listEquals(rack.chain.effects, after)) {
                rack.replaceAll(before);
              }
            },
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
    if (picked != null) _act(id, picked);
  }

  void _act(int id, StageAction action) {
    switch (action) {
      case StageAction.remove:
        _remove(id);
      case StageAction.reset:
        _reset(id);
      default:
        widget.onAction(id, action);
    }
  }

  /// Every setting of stage [id] back to the filter's own, on or off as
  /// it is.
  void _reset(int id) {
    final before = rack.chain.stage(id)?.effect;
    final d = before == null ? null : descriptorOf(before.filter);
    if (before == null || d == null) return;
    rack.edit(id, d.setEnabled(d.create(), before.enabled));
    final after = rack.chain.stage(id)?.effect;
    _say(
      '${stageTitle(before)} reset',
      onUndo: () {
        if (rack.chain.stage(id)?.effect == after) rack.edit(id, before);
      },
    );
  }

  void _move(int from, int to) {
    final s = rack.chain.stages[from];
    rack.move(from, to);
    final after = rack.chain.effects;
    final shown = rack.chain.stages
        .where((x) => !isMeterStage(x.effect))
        .toList();
    final place = shown.indexWhere((x) => x.id == s.id) + 1;
    _say(
      isMeterStage(s.effect)
          ? 'Moved the meter tap'
          : 'Moved ${stageTitle(s.effect)} to ${place.toString().padLeft(2, '0')}',
      // Back where it was, only while the chain is as the move left it.
      onUndo: () {
        final at = rack.chain.indexOf(s.id);
        if (at >= 0 && listEquals(rack.chain.effects, after)) {
          rack.move(at, from);
        }
      },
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
    // Kept alive behind another section: no taps run for a page unseen.
    final env = Visibility.of(context)
        ? RackEnvironment.maybeOf(context)
        : null;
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
              '${shown.length} ${shown.length == 1 ? 'stage' : 'stages'}'
              '$metaSeparator$on on',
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
              ? _NamingField(
                  controller: _nameField,
                  focus: _nameFocus,
                  current: _name,
                  saved: library?.chains.keys.toList() ?? const [],
                  onSave: _named,
                  onRename: _rename,
                  onCancel: () => setState(() => _naming = false),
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
        final browser = _browser;
        final slot = _browseSlot();
        final before = _beforeSlot(slot);
        final place =
            stages.take(slot).where((s) => !isMeterStage(s.effect)).length + 1;
        if (browser != null) {
          middle = ListenableBuilder(
            listenable: browser,
            builder: (context, _) => switch (browser.focused) {
              final d? => StagePreview(
                d: d,
                place: place,
                replacing: before == null ? null : stageTitle(before.effect),
                onInsert: () => _insert(stageOf(d), slot, recent: d.name),
                onReplace: before == null ? null : () => _replace(d, before),
              ),
              null => const _Empty(onAdd: null),
            },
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
            onStart: rack.grip,
            onEnd: rack.flush,
            onError: rack.reportError,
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
        if (widget.phone) {
          return _phoneBoard(
            shown: shown,
            stages: stages,
            env: env,
            browser: browser,
            slot: slot,
            dirty: dirty || (_name == null && stages.isNotEmpty),
            bridge: () => MeterBridge(
              levels: Listenable.merge([?out, ?input]),
              input: input?.pre ?? out?.side,
              output: out?.side,
              reading: _shown,
              tap: rack.meterOn ? _tap() : null,
              target: widget.signal.target,
              scan: widget.signal.scan,
              onReset: widget.signal.onResetIntegrated,
              onSettings: widget.signal.onLoudnessSettings ?? () {},
              onAddMeter: () => rack.setMeter(true),
              thisFile: true,
              phone: true,
            ),
          );
        }
        final bridge = MeterBridge(
          levels: Listenable.merge([?out, ?input]),
          input: input?.pre ?? out?.side,
          output: out?.side,
          reading: _shown,
          tap: rack.meterOn ? _tap() : null,
          target: widget.signal.target,
          scan: widget.signal.scan,
          onReset: widget.signal.onResetIntegrated,
          onSettings: widget.signal.onLoudnessSettings ?? () {},
          onAddMeter: () => rack.setMeter(true),
          thisFile: browser == null,
        );
        return CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.slash): () =>
                widget.onAdd(null),
          },
          child: LayoutBuilder(
            builder: (context, box) => Column(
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
                          width: box.maxWidth < 1060 ? 272 : 320,
                          stages: stages,
                          selected: selected,
                          levels: {
                            for (final MapEntry(:key, :value)
                                in _levels.entries)
                              key: value.$2,
                          },
                          ports: widget.signal.ports,
                          meterReading: _shortTerm,
                          onSelect: _select,
                          onPower: (id) => powerStage(
                            rack,
                            id,
                            !(rack.chain.stage(id)?.effect.enabled ?? true),
                          ),
                          onMenu: _menu,
                          onKey: _act,
                          onInsert: (i) => widget.onAdd(i),
                          onAdd: () => widget.onAdd(null),
                          onMove: _move,
                          gone: _gone == null
                              ? null
                              : (
                                  index: _gone!.index,
                                  text: '${_gone!.title} removed',
                                  onUndo: _gone!.undo,
                                ),
                          onRackMenu: _rackMenu,
                          onDropNew: (d, i) =>
                              _insert(stageOf(d), i, recent: d.name),
                          browse: browser == null
                              ? null
                              : (
                                  index: slot,
                                  after: before == null
                                      ? null
                                      : stageTitle(before.effect),
                                  place: place,
                                  model: browser,
                                  browser: StageBrowser(
                                    model: browser,
                                    onInsert: (d) => _insert(
                                      stageOf(d),
                                      slot,
                                      recent: d.name,
                                    ),
                                    onReplace: before == null
                                        ? null
                                        : (d) => _replace(d, before),
                                    onRaw: () => _insert(
                                      const RawAudioEffect('', enabled: false),
                                      slot,
                                    ),
                                    onImpulse: (k) => _insertImpulse(k, slot),
                                    onClose: () => widget.onCloseAdd?.call(),
                                  ),
                                  onClose: () => widget.onCloseAdd?.call(),
                                ),
                        ),
                        Expanded(child: middle),
                        bridge,
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _phoneBoard({
    required List<RackStage> shown,
    required List<RackStage> stages,
    required RackEnvironment? env,
    required StageBrowserModel? browser,
    required int slot,
    required bool dirty,
    required Widget Function() bridge,
  }) {
    // "Add a stage" from the stage's menu: the rack, with its browser.
    if (browser != null) _open = null;
    final open = _open == null ? null : rack.chain.stage(_open!);
    if (open != null && !isMeterStage(open.effect)) {
      return PopScope(
        canPop: false,
        onPopInvokedWithResult: (popped, _) {
          if (!popped) _closeStage();
        },
        child: ColoredBox(
          color: Tokens.bg,
          child: _phoneStage(shown, open, env),
        ),
      );
    }
    final history = widget.history;
    final library = widget.chains;
    return ColoredBox(
      color: Tokens.bg,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PhoneEffectsToolbar(
            name: _name ?? 'Untitled chain',
            dirty: dirty,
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
                ? _NamingField(
                    controller: _nameField,
                    focus: _nameFocus,
                    current: _name,
                    saved: library?.chains.keys.toList() ?? const [],
                    onSave: _named,
                    onRename: _rename,
                    onCancel: () => setState(() => _naming = false),
                  )
                : null,
            onUndo: history.canUndo ? history.undo : null,
            undoLabel: history.latest == null
                ? 'Undo'
                : 'Undo: ${history.latest!.label}',
            onRedo: history.canRedo ? history.redo : null,
            redoLabel: history.nextRedo == null
                ? 'Redo'
                : 'Redo: ${history.nextRedo!.label}',
            bypass: rack.bypass,
            onBypass: rack.canBypass
                ? () => rack.setBypass(!rack.bypass)
                : null,
            lufs: _shortTerm,
            lufsOpen: _meters,
            onLufs: () => setState(() => _meters = !_meters),
          ),
          if (_meters)
            Padding(
              // The right 12 is the scroll view's, for its bar.
              padding: const EdgeInsets.fromLTRB(12, 0, 0, 8),
              // At most half the page: the rack stays under it.
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.sizeOf(context).height / 2,
                ),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.only(right: Tokens.scrollGutter),
                  child: bridge(),
                ),
              ),
            ),
          Expanded(
            child: RackColumn(
              phone: true,
              stages: stages,
              selected: null,
              levels: {
                for (final MapEntry(:key, :value) in _levels.entries)
                  key: value.$2,
              },
              ports: widget.signal.ports,
              meterReading: _shortTerm,
              onSelect: (id) => _openStage(id, shown),
              onPower: (id) => powerStage(
                rack,
                id,
                !(rack.chain.stage(id)?.effect.enabled ?? true),
              ),
              onMenu: _menu,
              onKey: _act,
              onInsert: (i) => widget.onAdd(i),
              onAdd: () => widget.onAdd(null),
              onMove: _move,
              gone: _gone == null
                  ? null
                  : (
                      index: _gone!.index,
                      text: '${_gone!.title} removed',
                      onUndo: _gone!.undo,
                    ),
              onRackMenu: _rackMenu,
              browse: browser == null
                  ? null
                  : (
                      index: slot,
                      after: null,
                      place: 0,
                      model: browser,
                      browser: PhoneStageBrowser(
                        model: browser,
                        onInsert: (d) =>
                            _insert(stageOf(d), slot, recent: d.name),
                        onRaw: () => _insert(
                          const RawAudioEffect('', enabled: false),
                          slot,
                        ),
                        onImpulse: (k) => _insertImpulse(k, slot),
                        onClose: () => widget.onCloseAdd?.call(),
                      ),
                      onClose: () => widget.onCloseAdd?.call(),
                    ),
            ),
          ),
        ],
      ),
    );
  }

  /// A stage's inspector on the phone: the header and the preset row
  /// stay, the stages swipe under them.
  Widget _phoneStage(
    List<RackStage> shown,
    RackStage open,
    RackEnvironment? env,
  ) {
    final e = open.effect;
    final id = open.id;
    final i = shown.indexWhere((s) => s.id == id);
    // The chain moved under the page (Move up, an undo): the page
    // follows its stage, so the head and the controls are one stage's.
    final pager = _pager;
    if (pager != null && pager.hasClients && i >= 0) {
      final page = pager.page;
      final still = !pager.position.isScrollingNotifier.value;
      if (still && page != null && page.round() != i) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && pager.hasClients) pager.jumpToPage(i);
        });
      }
    }
    final d = descriptorOf(e.filter);
    final title = stageTitle(e);
    final on = e.enabled;
    final presets = stagePresetsOf(e);
    String n(int v) => v.toString().padLeft(2, '0');
    String name(int at) => '${n(at + 1)} ${stageTitle(shown[at].effect)}';
    void go(int at) => _pager?.animateToPage(
      at,
      duration: Tokens.motion(context, Tokens.motionMedium),
      curve: Curves.easeOutCubic,
    );
    // The preset and A/B: a row of their own, in the head of a low window.
    final tools = Row(
      spacing: 8,
      children: [
        if (presets.isNotEmpty)
          Flexible(
            child: StagePresetButton(
              presets: presets,
              effect: e,
              from: _presetOf[id],
              height: 34,
              onPick: (p) {
                _presetOf[id] = p.name;
                rack.edit(id, p.apply(e));
              },
            ),
          ),
        AbSwitch(
          slot: _ab[id]?.$1 ?? 0,
          onSlot: (s) => _slot(id, s),
          height: 34,
        ),
      ],
    );
    final low = context.layout.isShort;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 60,
          child: Padding(
            padding: const EdgeInsets.only(left: 4, right: 8),
            child: Row(
              spacing: 4,
              children: [
                FxIconButton(
                  glyph: Glyphs.back,
                  tooltip: 'Back to the chain',
                  size: 40,
                  iconSize: 24,
                  onTap: _closeStage,
                ),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Semantics(
                        header: true,
                        child: Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Tokens.heading.copyWith(
                            fontSize: 20,
                            fontWeight: FontWeight.w700,
                            height: 1.3,
                          ),
                        ),
                      ),
                      MetaLine(
                        [
                          '${n(i + 1)} / ${n(shown.length)}',
                          d?.wire ?? e.filterName,
                        ],
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Tokens.numeric.copyWith(
                          fontSize: 11.5,
                          color: Tokens.fgFaint,
                        ),
                      ),
                    ],
                  ),
                ),
                if (low) Flexible(child: tools),
                FxIconButton(
                  glyph: Glyphs.power,
                  tooltip: on ? 'Switch $title off' : 'Switch $title on',
                  selected: on,
                  size: 40,
                  iconSize: 22,
                  fill: on ? Tokens.accent : Tokens.tonal,
                  color: on ? Tokens.onAccent : Tokens.onTonal,
                  onTap: () => powerStage(rack, id, !on),
                ),
                Builder(
                  builder: (context) => FxIconButton(
                    glyph: Glyphs.moreV,
                    tooltip: 'More for $title',
                    size: 40,
                    iconSize: 22,
                    onTap: () {
                      final box = context.findRenderObject() as RenderBox?;
                      _menu(
                        id,
                        box?.localToGlobal(box.size.center(Offset.zero)) ??
                            Offset.zero,
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
        if (!low)
          Container(
            height: 47,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              spacing: 8,
              children: [
                // The preset's name gives way first; the dots keep theirs.
                Expanded(child: tools),
                // One stage has no pages to show: no lone dot at the edge.
                if (shown.length > 1) _PageDots(count: shown.length, at: i),
              ],
            ),
          ),
        // The line under the row: a rule of its own, no one-sided border.
        Container(height: 1, color: Tokens.line),
        Expanded(
          child: PageView.builder(
            controller: _pager,
            itemCount: shown.length,
            onPageChanged: (at) {
              final next = shown[at].id;
              _select(next);
              setState(() => _open = next);
            },
            itemBuilder: (context, at) {
              final s = shown[at];
              return StageInspector(
                key: ValueKey('phone-inspector-${s.id}'),
                phone: true,
                effect: s.effect,
                index: at + 1,
                count: shown.length,
                levels: _levels[s.id]?.$2,
                spectrum: env?.spectrum ?? const SpectrumSettings(),
                loudness: rack.meterOn ? env?.loudness : null,
                tapInstance: rack.chain.tapInstance(s.id) ?? 0,
                onChange: (next, {live = false}) =>
                    rack.edit(s.id, next, live: live),
                onStart: rack.grip,
                onEnd: rack.flush,
                onError: rack.reportError,
                onPower: () => powerStage(rack, s.id, !s.effect.enabled),
                onMenu: (at) => _menu(s.id, at),
                preset: _presetOf[s.id],
                onPreset: (p) {
                  _presetOf[s.id] = p.name;
                  rack.edit(s.id, p.apply(s.effect));
                },
                slot: _ab[s.id]?.$1 ?? 0,
                onSlot: (v) => _slot(s.id, v),
                previous: at == 0 ? null : (name(at - 1), () => go(at - 1)),
                next: at == shown.length - 1
                    ? null
                    : (name(at + 1), () => go(at + 1)),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.onAdd});

  final VoidCallback? onAdd;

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
        if (onAdd != null) ...[
          Container(
            width: 72,
            height: 72,
            decoration: ShapeDecoration(
              color: Tokens.surface3,
              shape: Tokens.shape(24),
            ),
            alignment: Alignment.center,
            child: GlyphIcon(Glyphs.effects, size: 30, color: Tokens.fgDim),
          ),
          Semantics(
            header: true,
            child: Text(
              'No effects yet',
              style: Tokens.title.copyWith(fontSize: 22),
            ),
          ),
        ],
        Text(
          onAdd == null
              ? 'No stage matches the search.'
              : 'The audio plays as it is. Add a stage, or open a saved chain.',
          textAlign: TextAlign.center,
          style: Tokens.body.copyWith(color: Tokens.fgDim),
        ),
        if (onAdd != null)
          FilledButton(onPressed: onAdd, child: const Text('Add stage…')),
      ],
    ),
  );
}

/// The chain's name as a field, with what Enter and Shift+Enter do and
/// whether the name is free, in a panel under it that leaves the page
/// live.
class _NamingField extends StatefulWidget {
  const _NamingField({
    required this.controller,
    required this.focus,
    required this.current,
    required this.saved,
    required this.onSave,
    required this.onRename,
    required this.onCancel,
  });

  final TextEditingController controller;
  final FocusNode focus;
  final String? current;
  final List<String> saved;
  final ValueChanged<String> onSave, onRename;
  final VoidCallback onCancel;

  @override
  State<_NamingField> createState() => _NamingFieldState();
}

class _NamingFieldState extends State<_NamingField> {
  final _link = LayerLink();
  final _hint = OverlayPortalController();

  @override
  void initState() {
    super.initState();
    _hint.show();
    widget.controller.addListener(_changed);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_changed);
    super.dispose();
  }

  void _changed() => setState(() {});

  Widget _row(List<Widget> children, {Color? color}) => DefaultTextStyle(
    style: Tokens.body.copyWith(fontSize: 12, color: color ?? Tokens.fgDim),
    child: Row(spacing: 8, children: children),
  );

  Widget _panel() {
    final name = widget.controller.text.trim();
    final taken = widget.saved.contains(name);
    final n = widget.saved.length;
    final Widget check;
    if (name.isEmpty) {
      check = _row([const Text('Type a name')]);
    } else if (taken) {
      check = _row([
        GlyphIcon(Glyphs.warn, size: 14, color: Tokens.amber),
        Flexible(child: Text('Enter replaces the saved "$name"')),
      ], color: Tokens.amber);
    } else {
      check = _row([
        GlyphIcon(Glyphs.check, size: 14, color: Tokens.green),
        Text('Name is free, $n saved ${n == 1 ? 'chain' : 'chains'}'),
      ], color: Tokens.green);
    }
    return Container(
      width: 300,
      padding: const EdgeInsets.all(10),
      decoration: ShapeDecoration(
        color: Tokens.popover,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Tokens.rSm),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 6,
        children: [
          _row([
            const FxKey('Enter'),
            const Text('Save as new chain'),
            const Spacer(),
            const FxKey('Esc'),
            const Text('cancel'),
          ]),
          if (widget.current != null)
            _row([
              const FxKey('⇧ Enter'),
              Flexible(
                child: Text(
                  'Rename "${widget.current}" instead',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ]),
          Semantics(liveRegion: true, child: check),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => CompositedTransformTarget(
    link: _link,
    child: OverlayPortal(
      controller: _hint,
      overlayChildBuilder: (context) => Positioned(
        left: 0,
        top: 0,
        child: CompositedTransformFollower(
          link: _link,
          offset: const Offset(-14, 44),
          child: Material(type: MaterialType.transparency, child: _panel()),
        ),
      ),
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.escape): widget.onCancel,
          const SingleActivator(LogicalKeyboardKey.enter, shift: true): () =>
              widget.onRename(widget.controller.text),
        },
        child: TextField(
          controller: widget.controller,
          focusNode: widget.focus,
          onSubmitted: widget.onSave,
          style: Tokens.body.copyWith(
            fontSize: 14,
            fontWeight: FontWeight.w600,
          ),
          cursorColor: Tokens.accent,
          decoration: fxBareField.copyWith(hintText: 'Name the chain'),
        ),
      ),
    ),
  );
}

/// Where the phone's inspector is among the stages: a dot for each, the
/// one on show long in the accent.
class _PageDots extends StatelessWidget {
  const _PageDots({required this.count, required this.at});

  final int count, at;

  /// The most dots shown: a long chain shows those around the stage.
  static const most = 7;

  @override
  Widget build(BuildContext context) {
    final first = (at - most ~/ 2).clamp(0, count > most ? count - most : 0);
    final end = count < first + most ? count : first + most;
    return Semantics(
      label: 'Stage ${at + 1} of $count',
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 6,
        children: [
          for (var i = first; i < end; i++)
            AnimatedContainer(
              duration: Tokens.motion(context, Tokens.motionMedium),
              width: i == at ? 18 : 6,
              height: 6,
              decoration: ShapeDecoration(
                color: i == at ? Tokens.accent : Tokens.surface4,
                shape: Tokens.shape(3),
              ),
            ),
        ],
      ),
    );
  }
}

/// The board's loudness reading while the meter is on, null while off.
class _ShownReading extends ChangeNotifier
    implements ValueListenable<Loudness?> {
  _ShownReading(this._of, this._on) : _was = _on() {
    _of.addListener(notifyListeners);
  }

  final ValueNotifier<Loudness?> _of;
  final bool Function() _on;
  bool _was;

  /// Tells the readings when the meter went on or off.
  void follow() {
    final on = _on();
    if (on != _was) notifyListeners();
    _was = on;
  }

  @override
  Loudness? get value => _on() ? _of.value : null;

  @override
  void dispose() {
    _of.removeListener(notifyListeners);
    super.dispose();
  }
}

/// The short-term figure of [_ShownReading].
class _ShortTerm implements ValueListenable<double?> {
  _ShortTerm(this._of);

  final ValueListenable<Loudness?> _of;

  @override
  double? get value => _of.value?.shortTerm;

  @override
  void addListener(VoidCallback l) => _of.addListener(l);

  @override
  void removeListener(VoidCallback l) => _of.removeListener(l);
}
