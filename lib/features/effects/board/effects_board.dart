import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../generated/filter_catalog.dart';
import '../../../shell/status_notes.dart';
import '../../../ui/layout/layout.dart';
import '../../../ui/tokens.dart';
import '../../../ui/undo.dart';
import '../../../ui/widgets/meta_line.dart';
import '../../../ui/widgets/studio_popover.dart';
import '../band_zone.dart';
import '../chain_library.dart';
import '../chain_name.dart';
import '../impulse_stages.dart';
import '../level_match.dart';
import '../rack_catalog.dart';
import '../rack_chain.dart';
import '../rack_controller.dart';
import '../rack_edits.dart';
import '../rack_environment.dart';
import '../stage_curve.dart' show kCurveRate;
import '../stage_memory.dart';
import '../stage_presets.dart';
import '../widgets/chain_panel.dart';
import '../widgets/stage_actions.dart';
import 'board_levels.dart';
import 'board_signal.dart';
import 'empty_rack.dart';
import 'fx_toolbar.dart';
import 'match_toggle.dart';
import 'meter_bridge.dart';
import 'naming_field.dart';
import 'phone_stage_browser.dart';
import 'phone_stage_page.dart';
import 'rack_column.dart';
import 'stage_browser.dart';
import 'stage_inspector.dart';
import 'stage_preset_button.dart';
import 'stage_preview.dart';

export 'board_signal.dart';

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
    this.match,
  });

  /// Plays the sides of a comparison at one loudness; null without it.
  final LevelMatch? match;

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

  late final BoardLevels _levels;
  late final ChainName _name;
  late final StageMemory _memory;

  bool _naming = false;
  final _nameField = TextEditingController();
  final _nameFocus = FocusNode(debugLabel: 'chain name');
  final _chains = StudioPopoverController();

  /// The phone's inspector shows this stage, on its page.
  int? _open;

  /// The phone's meters show under its bar.
  bool _meters = false;

  @override
  void initState() {
    super.initState();
    _levels = BoardLevels(rack);
    _name = ChainName(rack, widget.chains);
    _memory = StageMemory(rack.chain);
    widget.match?.alternates = _alternates;
    widget.chains?.addListener(_onLibrary);
    rack.addListener(_onRack);
    _followTracks();
    if (widget.addingAt != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(_syncBrowser);
      });
    }
    _nameFocus.addListener(() {
      if (!_nameFocus.hasFocus && _naming) setState(() => _naming = false);
    });
  }

  /// The peaks of a track are not the next one's.
  StreamSubscription<void>? _tracks;
  void _followTracks() {
    _tracks?.cancel();
    _tracks = widget.signal.tracks?.listen((_) => _levels.resetHolds());
  }

  /// The chains A and B of the stages can still turn to.
  List<List<AudioEffect>> _alternates() => [
    for (final (id, other) in _memory.waiting)
      rack.chain.replace(id, other).effects,
  ];

  /// The stage whose band plays alone, while its button is held.
  int? _listening;

  /// The band in hand of each stage, for the phone's head.
  final _items = <int, int>{};

  void _listen(int id, BandZone? zone) {
    if (zone == null && _listening != id) return;
    final now = zone == null ? null : id;
    if (now != _listening) setState(() => _listening = now);
    rack.listenTo(zone?.filter);
  }

  /// All plays again: the stage left the page, or the page the screen.
  void _stopListening() {
    if (_listening == null) return;
    _listening = null;
    // Not in the middle of a build.
    scheduleMicrotask(() {
      if (_listening == null) rack.listenTo(null);
    });
  }

  /// How much A and B of stage [id] are lowered; null while the levels
  /// are not matched, or with no B yet.
  (double?, double?)? _matched(int id) {
    final match = widget.match;
    final other = _memory.waitingOf(id);
    if (match == null || !match.on || other == null) return null;
    final now = match.loweringOf(rack.chain.effects);
    final then = match.loweringOf(rack.chain.replace(id, other).effects);
    return _memory.slotOf(id) == 0 ? (now, then) : (then, now);
  }

  /// What the board keeps beside the rack follows it; the page itself
  /// rebuilds on its own.
  void _onRack() {
    final moved = _memory.follow(rack.chain);
    _open = moved[_open] ?? _open;
    _name.follow();
    _levels.followMeter();
  }

  void _onLibrary() {
    if (!mounted) return;
    setState(_name.followLibrary);
  }

  @override
  void didUpdateWidget(EffectsBoard old) {
    super.didUpdateWidget(old);
    if (old.addingAt != widget.addingAt) _syncBrowser();
    if (old.signal.tracks != widget.signal.tracks) _followTracks();
    if (old.chains != widget.chains) {
      old.chains?.removeListener(_onLibrary);
      widget.chains?.addListener(_onLibrary);
      _name.library = widget.chains;
    }
    if (old.match != widget.match) {
      old.match?.alternates = null;
      widget.match?.alternates = _alternates;
    }
    if (old.rack != widget.rack) {
      old.rack.removeListener(_onRack);
      rack.addListener(_onRack);
      _memory.look(rack.chain);
      _name.rack = rack;
      _levels.rack = rack;
    }
  }

  @override
  void dispose() {
    widget.chains?.removeListener(_onLibrary);
    rack.removeListener(_onRack);
    _tracks?.cancel();
    widget.match?.alternates = null;
    _stopListening();
    _levels.dispose();
    _goneTimer?.cancel();
    _browser?.dispose();
    _nameField.dispose();
    _nameFocus.dispose();
    _chains.dispose();
    super.dispose();
  }

  void _say(String message, {VoidCallback? onUndo}) =>
      StatusNotesScope.read(context)?.show(message, onUndo: onUndo);

  void _sayEdit(RackEdit? edit) {
    if (edit != null) _say(edit.message, onUndo: edit.undo);
  }

  // ---- The browser ----------------------------------------------------

  /// The browser's search and focus, while it shows.
  StageBrowserModel? _browser;

  void _syncBrowser() {
    final open = widget.addingAt != null;
    if (open && _browser == null) {
      final browser = _browser = StageBrowserModel();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          if (_browser == browser) browser.searchFocus.requestFocus();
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
    return at < 0 ? rack.chain.end : at.clamp(0, rack.chain.length);
  }

  void _insert(AudioEffect e, int index, {int? replacing}) {
    final id =
        (replacing == null ? null : rack.swap(replacing, e)) ??
        rack.add(e, index: index);
    widget.onCloseAdd?.call();
    rack.open(id, only: true);
  }

  void _insertNew(FilterDescriptor d, int index, {int? replacing}) {
    noteRecent(d);
    _insert(stageOf(d), index, replacing: replacing);
  }

  void _insertRaw(int index) =>
      _insert(const RawAudioEffect('', enabled: false), index);

  /// Adds an impulse stage of [kind] at [index], once its bundled
  /// response is read.
  Future<void> _insertImpulse(String kind, int index) async {
    final e = await newImpulseStage(kind, rack.reportError);
    if (e == null || !mounted) return;
    _insert(e, index);
  }

  void _replace(FilterDescriptor d, RackStage old) =>
      _insertNew(d, rack.chain.indexOf(old.id), replacing: old.id);

  // ---- Chains ---------------------------------------------------------

  void _save() {
    final library = widget.chains;
    if (library == null) return;
    final name = _name.value;
    if (name == null) {
      _saveAs();
      return;
    }
    library.save(name, rack.chain.effects);
    _say('Saved "$name"');
  }

  void _saveAs() {
    if (widget.chains == null) return;
    _nameField.text = _name.value == null ? '' : '${_name.value} copy';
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
    final name = _name.saveAs(text);
    if (name == null) return;
    setState(() => _naming = false);
    _say('Saved "$name"');
  }

  void _rename(String text) {
    final names = _name.rename(text);
    if (names == null) return;
    setState(() => _naming = false);
    _say('Renamed "${names.from}" to "${names.to}"');
  }

  Future<void> _rackMenu(Rect at) async {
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
          _sayEdit(pasteChain(rack, chain));
        }
      case 'meter':
        rack.setMeter(!rack.meterOn);
    }
  }

  // ---- Stages ---------------------------------------------------------

  /// The stage just removed, held on the wire for a while with its undo.
  RemovedStage? _gone;
  Timer? _goneTimer;

  void _remove(int id) {
    final gone = removeStage(rack, id);
    if (gone == null) return;
    void undo() {
      _goneTimer?.cancel();
      if (mounted) setState(() => _gone = null);
      gone.undo();
    }

    _goneTimer?.cancel();
    setState(() => _gone = (index: gone.index, title: gone.title, undo: undo));
    _goneTimer = Timer(const Duration(seconds: 6), () {
      if (mounted) setState(() => _gone = null);
    });
    _say(
      _name.value == null
          ? 'Removed ${gone.title}'
          : 'Removed ${gone.title} from ${_name.value}',
      onUndo: undo,
    );
  }

  void _select(int id) => rack.open(id, only: true);

  /// Shows stage [id] on the phone's page.
  void _openStage(int id) {
    _select(id);
    setState(() => _open = id);
  }

  void _closeStage() {
    if (_open == null) return;
    setState(() => _open = null);
  }

  Future<void> _menu(int id, Rect at) async {
    final picked = await showStageMenu(context, rack, id, position: at);
    if (picked != null) _act(id, picked);
  }

  void _act(int id, StageAction action) {
    switch (action) {
      case StageAction.remove:
        _remove(id);
      case StageAction.reset:
        _sayEdit(resetStage(rack, id));
      default:
        widget.onAction(id, action);
    }
  }

  void _power(int id) =>
      powerStage(rack, id, !(rack.chain.stage(id)?.effect.enabled ?? true));

  Future<void> _takePreset(RackStage s, StagePreset p) async {
    if (!await setStage(rack, s.id, p.apply) || !mounted) return;
    setState(() => _memory.tookPreset(s.id, p.name));
  }

  /// A or B for stage [id]: the other setting plays, and this one waits.
  void _slot(int id, int slot) {
    final now = rack.chain.stage(id)?.effect;
    if (now == null) return;
    final next = _memory.turnTo(id, slot, now);
    if (next == null) return;
    rack.edit(id, next);
    setState(() {});
  }

  // ---- The page -------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    // Kept alive behind another section: no taps run for a page unseen.
    final env = Visibility.of(context)
        ? RackEnvironment.maybeOf(context)
        : null;
    return ListenableBuilder(
      listenable: Listenable.merge([rack, widget.history, ?widget.match]),
      builder: (context, _) {
        final shown = rack.chain.shown;
        // The stage in the inspector: the one opened last, else the first.
        final selected =
            shown.where((s) => s.id == rack.focused).firstOrNull ??
            shown.firstOrNull;
        _levels.sync(env, selected?.id);
        if (env == null ||
            (widget.phone ? _open : selected?.id) != _listening) {
          _stopListening();
        }
        return widget.phone
            ? _phone(context, shown, env)
            : _desktop(shown, selected, env);
      },
    );
  }

  Widget _desktop(
    List<RackStage> shown,
    RackStage? selected,
    RackEnvironment? env,
  ) {
    final on = shown.where((s) => s.effect.enabled).length;
    final toolbar = EffectsToolbar(
      count:
          '${shown.length} ${shown.length == 1 ? 'stage' : 'stages'}'
          '$metaSeparator$on on',
      chain: _controls(),
      onSave: _save,
      onSaveAs: _saveAs,
    );
    final browser = _browser;
    final slot = _browseSlot();
    final before = rack.chain.stageBefore(slot);
    final place = rack.chain.shownBefore(slot) + 1;
    final Widget middle;
    if (browser != null) {
      middle = ListenableBuilder(
        listenable: browser,
        builder: (context, _) => switch (browser.focused) {
          final d? => StagePreview(
            d: d,
            place: place,
            replacing: before == null ? null : stageTitle(before.effect),
            onInsert: () => _insertNew(d, slot),
            onReplace: before == null ? null : () => _replace(d, before),
          ),
          null => const EmptyRack(onAdd: null),
        },
      );
    } else if (selected == null) {
      middle = EmptyRack(onAdd: () => widget.onAdd(null));
    } else {
      middle = _inspector(selected, shown.indexOf(selected), shown.length, env);
    }
    final bridge = _bridge(thisFile: browser == null);
    return LayoutBuilder(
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
                  _rack(
                    width: box.maxWidth < 1060 ? 272 : 320,
                    selected: selected?.id,
                    onSelect: _select,
                    onDropNew: _insertNew,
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
                              onInsert: (d) => _insertNew(d, slot),
                              onReplace: before == null
                                  ? null
                                  : (d) => _replace(d, before),
                              onRaw: () => _insertRaw(slot),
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
    );
  }

  BandZone? _zoneOf(RackStage s) => bandZone(
    s.effect,
    item: _items[s.id] ?? 0,
    fs: _levels.of(s.id)?.rate ?? kCurveRate,
  );

  Widget _phone(
    BuildContext context,
    List<RackStage> shown,
    RackEnvironment? env,
  ) {
    final browser = _browser;
    // "Add a stage" from the stage's menu: the rack, with its browser.
    if (browser != null) _open = null;
    final open = shown.where((s) => s.id == _open).firstOrNull;
    if (open != null) {
      return PopScope(
        canPop: false,
        onPopInvokedWithResult: (popped, _) {
          if (!popped) _closeStage();
        },
        child: ColoredBox(
          color: Tokens.bg,
          child: PhoneStagePage(
            shown: shown,
            open: open,
            preset: _memory.presetOf(open.id),
            slot: _memory.slotOf(open.id),
            onBack: _closeStage,
            onPage: _openStage,
            onPower: () => _power(open.id),
            onMenu: (at) => _menu(open.id, at),
            onPreset: (p) => _takePreset(open, p),
            onSlot: (s) => _slot(open.id, s),
            matched: _matched(open.id),
            listening: _listening == open.id,
            onListen: _zoneOf(open) == null
                ? null
                : (on) => _listen(open.id, on ? _zoneOf(open) : null),
            inspector: (stage, at, {previous, next}) => _inspector(
              stage,
              at,
              shown.length,
              env,
              previous: previous,
              next: next,
            ),
          ),
        ),
      );
    }
    final slot = _browseSlot();
    return ColoredBox(
      color: Tokens.bg,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PhoneEffectsToolbar(
            chain: _controls(),
            lufs: _levels.shortTerm,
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
                  child: _bridge(thisFile: true),
                ),
              ),
            ),
          Expanded(
            child: _rack(
              selected: null,
              onSelect: _openStage,
              browse: browser == null
                  ? null
                  : (
                      index: slot,
                      after: null,
                      place: 0,
                      model: browser,
                      browser: PhoneStageBrowser(
                        model: browser,
                        onInsert: (d) => _insertNew(d, slot),
                        onRaw: () => _insertRaw(slot),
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

  /// What the toolbar of either layout shows and does.
  ChainControls _controls() {
    final history = widget.history;
    final library = widget.chains;
    final saved = _name.saved;
    void step(int by) => setState(() => _name.step(by));
    return ChainControls(
      name: _name.value ?? 'Untitled chain',
      dirty: _name.modified,
      onPrevious: saved.isEmpty ? null : () => step(-1),
      onNext: saved.isEmpty ? null : () => step(1),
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
          ? NamingField(
              controller: _nameField,
              focus: _nameFocus,
              current: _name.value,
              saved: saved,
              onSave: _named,
              onRename: _rename,
              onCancel: () => setState(() => _naming = false),
            )
          : null,
      onUndo: history.canUndo ? history.undo : null,
      onRedo: history.canRedo ? history.redo : null,
      undoLabel: history.latest == null
          ? 'Undo'
          : 'Undo: ${history.latest!.label}',
      redoLabel: history.nextRedo == null
          ? 'Redo'
          : 'Redo: ${history.nextRedo!.label}',
      bypass: rack.bypass,
      match: switch (widget.match) {
        null => null,
        final m => ({shape, wide = false, brief = false}) => MatchToggle(
          match: m,
          rack: rack,
          shape: shape ?? const StadiumBorder(),
          wide: wide,
          brief: brief,
        ),
      },
      onBypass: rack.canBypass ? () => rack.setBypass(!rack.bypass) : null,
    );
  }

  /// The ports, with the gain that matches the levels before the volume.
  RackPorts _ports(double width) {
    final ports = widget.signal.ports;
    final match = widget.match;
    if (match == null || !match.on) return ports;
    return RackPorts(
      input: ports.input,
      inputDetail: ports.inputDetail,
      // The driver's name gives its room to the gain.
      output: [
        'match ${matchDb(match.lowering)}',
        'volume',
        if (widget.phone || width >= 320) ?ports.outputRate,
      ].join(' → '),
      rate: ports.rate,
    );
  }

  Widget _rack({
    required int? selected,
    required ValueChanged<int> onSelect,
    required RackBrowse? browse,
    double width = 320,
    void Function(FilterDescriptor d, int index)? onDropNew,
  }) => RackColumn(
    phone: widget.phone,
    width: width,
    stages: rack.chain.stages,
    selected: selected,
    levels: _levels.stages,
    ports: _ports(width),
    meterReading: _levels.shortTerm,
    onSelect: onSelect,
    onPower: _power,
    onMenu: _menu,
    onKey: _act,
    onInsert: (i) => widget.onAdd(i),
    onAdd: () => widget.onAdd(null),
    onMove: (from, to) => _sayEdit(moveStage(rack, from, to)),
    gone: switch (_gone) {
      null => null,
      final g => (index: g.index, text: '${g.title} removed', onUndo: g.undo),
    },
    onRackMenu: _rackMenu,
    onDropNew: onDropNew,
    browse: browse,
  );

  /// The inspector of [stage], the one [at] of [count].
  Widget _inspector(
    RackStage stage,
    int at,
    int count,
    RackEnvironment? env, {
    (String, VoidCallback)? previous,
    (String, VoidCallback)? next,
  }) {
    final id = stage.id;
    return StageInspector(
      key: ValueKey(widget.phone ? 'phone-inspector-$id' : 'inspector-$id'),
      phone: widget.phone,
      effect: stage.effect,
      index: at + 1,
      count: count,
      levels: _levels.of(id),
      spectrum: env?.spectrum ?? const SpectrumSettings(),
      loudness: rack.meterOn ? env?.loudness : null,
      tapInstance: rack.chain.tapInstance(id) ?? 0,
      onChange: (next, {live = false}) => rack.edit(id, next, live: live),
      onStart: rack.grip,
      onEnd: rack.flush,
      onError: rack.reportError,
      onPower: () => _power(id),
      onMenu: (at) => _menu(id, at),
      preset: _memory.presetOf(id),
      onPreset: (p) => _takePreset(stage, p),
      slot: _memory.slotOf(id),
      onSlot: (s) => _slot(id, s),
      previous: previous,
      next: next,
      matched: _matched(id),
      listening: _listening == id,
      onListen: (zone) => _listen(id, zone),
      onItem: (i) => setState(() => _items[id] = i),
    );
  }

  void _resetMeters() {
    _levels.resetHolds();
    rack.restartMeter();
  }

  Widget _bridge({required bool thisFile}) => MeterBridge(
    levels: _levels.ends,
    input: _levels.input,
    output: _levels.output,
    reading: _levels.reading,
    tap: rack.meterOn ? meterPlace(rack.chain) : null,
    target: widget.signal.target,
    scan: widget.signal.scan,
    place: _levels.place,
    onReset: _resetMeters,
    onResetPeaks: _levels.resetHolds,
    onSettings: widget.signal.onLoudnessSettings ?? () {},
    onAddMeter: () => rack.setMeter(true),
    thisFile: thisFile,
    phone: widget.phone,
  );
}
