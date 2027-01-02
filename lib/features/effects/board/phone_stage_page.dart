import 'package:material_ui/material_ui.dart';

import '../../../ui/glyphs.dart';
import '../../../ui/layout/layout.dart';
import '../../../ui/tokens.dart';
import '../../../ui/widgets/meta_line.dart';
import '../rack_catalog.dart';
import '../rack_chain.dart';
import '../rack_edits.dart' show placeText;
import 'ab_switch.dart';
import 'fx_parts.dart';
import 'listen_button.dart';
import 'match_toggle.dart' show matchDb;
import 'stage_preset_button.dart';

/// A stage on the phone, on a page of its own: the header and the preset
/// row stay, the stages' inspectors swipe under them.
class PhoneStagePage extends StatefulWidget {
  const PhoneStagePage({
    super.key,
    required this.shown,
    required this.open,
    required this.preset,
    required this.slot,
    required this.onBack,
    required this.onPage,
    required this.onPower,
    required this.onMenu,
    required this.onPreset,
    required this.onSlot,
    required this.inspector,
    this.matched,
    this.listening = false,
    this.onListen,
  });

  /// How much A and B are lowered to play at one level.
  final (double?, double?)? matched;

  /// The band in hand plays alone; null for a stage with no bands.
  final bool listening;
  final ValueChanged<bool>? onListen;

  /// The stages to swipe through, and the one on show.
  final List<RackStage> shown;
  final RackStage open;

  /// The preset [open] came from, if any, and which of A and B it plays.
  final String? preset;
  final int slot;

  final VoidCallback onBack;

  /// Another stage came on show, by its id.
  final ValueChanged<int> onPage;
  final VoidCallback onPower;
  final void Function(Rect at) onMenu;
  final ValueChanged<StagePreset> onPreset;
  final ValueChanged<int> onSlot;

  /// The inspector of the stage at a place, with its neighbours' names
  /// and the way to them.
  final Widget Function(
    RackStage stage,
    int at, {
    (String, VoidCallback)? previous,
    (String, VoidCallback)? next,
  })
  inspector;

  @override
  State<PhoneStagePage> createState() => _PhoneStagePageState();
}

class _PhoneStagePageState extends State<PhoneStagePage> {
  late final PageController _pager = PageController(initialPage: _place);

  int get _place => widget.shown.indexWhere((s) => s.id == widget.open.id);

  @override
  void dispose() {
    _pager.dispose();
    super.dispose();
  }

  /// The chain moved under the page (Move up, an undo): the page follows
  /// its stage, so the head and the controls are one stage's.
  void _keepOn(int place) {
    if (!_pager.hasClients) return;
    final page = _pager.page;
    final still = !_pager.position.isScrollingNotifier.value;
    if (still && page != null && page.round() != place) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _pager.hasClients) _pager.jumpToPage(place);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final PhoneStagePage(:shown, :open) = widget;
    final i = _place;
    _keepOn(i);
    final e = open.effect;
    final d = descriptorOf(e.filter);
    final title = stageTitle(e);
    final on = e.enabled;
    final presets = stagePresetsOf(e);
    String name(int at) =>
        '${placeText(at + 1)} ${stageTitle(shown[at].effect)}';
    void go(int at) => _pager.animateToPage(
      at,
      duration: Tokens.motion(context, Tokens.motionMedium),
      curve: Curves.easeOutCubic,
    );
    // The preset and A/B: a row of their own, in the head of a low window.
    final tools = LayoutBuilder(
      builder: (context, box) {
        final brief =
            box.maxWidth <
            MediaQuery.textScalerOf(context).scale(presets.isEmpty ? 240 : 330);
        return Row(
          spacing: 8,
          children: [
            if (presets.isNotEmpty)
              Flexible(
                child: StagePresetButton(
                  presets: presets,
                  effect: e,
                  from: widget.preset,
                  height: 34,
                  onPick: widget.onPreset,
                ),
              ),
            AbSwitch(slot: widget.slot, onSlot: widget.onSlot, height: 34),
            if (widget.matched case (final a, final b))
              Flexible(
                child: Text(
                  widget.slot == 0 ? 'A ${matchDb(a)}' : 'B ${matchDb(b)}',
                  maxLines: 1,
                  overflow: TextOverflow.clip,
                  softWrap: false,
                  style: Tokens.numeric.copyWith(
                    fontSize: 11.5,
                    color: Tokens.fgDim,
                  ),
                ),
              ),
            if (widget.onListen case final listen?) ...[
              if (presets.isEmpty) const Spacer(),
              Flexible(
                flex: 0,
                child: ListenButton(
                  key: ValueKey('listen-${open.id}'),
                  on: widget.listening,
                  onListen: listen,
                  height: 34,
                  brief: brief,
                ),
              ),
            ],
          ],
        );
      },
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
                  onTap: widget.onBack,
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
                          '${placeText(i + 1)} / ${placeText(shown.length)}',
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
                  onTap: widget.onPower,
                ),
                Builder(
                  builder: (context) => FxIconButton(
                    glyph: Glyphs.moreV,
                    tooltip: 'More for $title',
                    size: 40,
                    iconSize: 22,
                    onTap: () => widget.onMenu(menuAnchor(context)),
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
            onPageChanged: (at) => widget.onPage(shown[at].id),
            itemBuilder: (context, at) => widget.inspector(
              shown[at],
              at,
              previous: at == 0 ? null : (name(at - 1), () => go(at - 1)),
              next: at == shown.length - 1
                  ? null
                  : (name(at + 1), () => go(at + 1)),
            ),
          ),
        ),
      ],
    );
  }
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
