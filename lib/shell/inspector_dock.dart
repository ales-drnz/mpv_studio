import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../features/queue/queue_details.dart';
import '../studio/playback_issues.dart';
import '../ui/glyphs.dart';
import '../ui/layout/adaptive_menu.dart';
import '../ui/tokens.dart';
import '../ui/widgets/focus_ring.dart';
import 'dock_chapters.dart';
import 'dock_controller.dart';
import 'dock_info.dart';
import 'dock_up_next.dart';
import 'status_notes.dart';

export 'dock_controller.dart';

/// The side panel of a wide window, to the right of the page: what plays
/// next, the current track's report and its chapters, in reach from every
/// section. It replaces the Track info dialog and the queue's detail
/// column; the Queue page stays for heavy edits.
class InspectorDock extends StatelessWidget {
  const InspectorDock({
    super.key,
    required this.controller,
    required this.player,
    this.guard = unguarded,
    this.loudnessSeed,
    this.details,
    this.onOpenQueue,
  });

  /// Opens the Queue page (the Up next tab's foot).
  final VoidCallback? onOpenQueue;

  /// What the engine read of each queued entry (its tags), for the rows'
  /// titles; without it they show what the queue was given.
  final ValueListenable<Map<Media, LoadedDetails>>? details;

  final DockController controller;
  final PlayerApi player;
  final CallGuard guard;
  final LoudnessScan? Function()? loudnessSeed;

  static final _infoKey = GlobalKey<DockInfoState>();

  /// The Up next tab's menu.
  Future<void> _more(BuildContext context) async {
    final at = menuAnchor(context);
    final picked = await showStudioMenu<int>(
      context,
      position: at,
      items: const [
        StudioMenuItem(value: 0, label: 'Open Queue', icon: Icons.queue_music),
      ],
    );
    if (picked == 0) onOpenQueue?.call();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final tab = controller.tab;
        return Semantics(
          container: true,
          explicitChildNodes: true,
          label: 'Side panel',
          child: Material(
            color: Tokens.bg,
            shape: Tokens.shape(Tokens.rLg),
            clipBehavior: Clip.antiAlias,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // The head: the tabs in a pill, then close.
                SizedBox(
                  height: 56,
                  child: Padding(
                    padding: const EdgeInsets.only(left: 10, right: 8),
                    child: Row(
                      children: [
                        _PillTabs(selected: tab, onSelect: controller.show),
                        const Spacer(),
                        // A queue selection's summary has its own copy.
                        if (tab == DockTab.info &&
                            (QueueSelectionScope.maybeOf(context)?.value ??
                                    const [])
                                .isEmpty)
                          _HeadIcon(
                            glyph: Glyphs.copy,
                            tooltip: 'Copy the report',
                            onTap: () => _infoKey.currentState?.copy(),
                          )
                        else if (tab == DockTab.upNext && onOpenQueue != null)
                          Builder(
                            builder: (context) => _HeadIcon(
                              glyph: Glyphs.more,
                              tooltip: 'More',
                              onTap: () => _more(context),
                            ),
                          ),
                        _HeadIcon(
                          glyph: Glyphs.close,
                          tooltip: 'Close the side panel',
                          onTap: controller.close,
                        ),
                      ],
                    ),
                  ),
                ),
                Expanded(
                  child: switch (tab) {
                    DockTab.upNext => DockUpNext(
                      player: player,
                      guard: guard,
                      details: details,
                      onOpenQueue: onOpenQueue,
                    ),
                    DockTab.info => DockInfo(
                      key: _infoKey,
                      player: player,
                      loudnessSeed: loudnessSeed,
                      details: details,
                    ),
                    DockTab.chapters => DockChapters(
                      player: player,
                      guard: guard,
                    ),
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// The side panel's tabs: a pill track on the card tone, the selected tab
/// a pill in the accent.
class _PillTabs extends StatelessWidget {
  const _PillTabs({required this.selected, required this.onSelect});

  final DockTab selected;
  final ValueChanged<DockTab> onSelect;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(3),
    decoration: ShapeDecoration(color: Tokens.surface, shape: Tokens.pill),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (i, t) in DockTab.values.indexed) ...[
          if (i > 0) const SizedBox(width: 2),
          Semantics(
            button: true,
            selected: t == selected,
            inMutuallyExclusiveGroup: true,
            label: t.label,
            excludeSemantics: true,
            onTap: () => onSelect(t),
            child: FocusRing(
              child: Material(
                color: t == selected ? Tokens.accent : Colors.transparent,
                shape: Tokens.pill,
                child: InkWell(
                  onTap: () => onSelect(t),
                  customBorder: Tokens.pill,
                  child: SizedBox(
                    height: 30,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Center(
                        widthFactor: 1,
                        child: Text(
                          t.label,
                          style: Tokens.label.copyWith(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: t == selected
                                ? Tokens.onAccent
                                : Tokens.fgDim,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ],
    ),
  );
}

/// A 32 icon button of the panel's head, in the dim tone.
class _HeadIcon extends StatelessWidget {
  const _HeadIcon({
    required this.glyph,
    required this.tooltip,
    required this.onTap,
  });

  final Glyph glyph;
  final String tooltip;
  final VoidCallback onTap;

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
              dimension: 32,
              child: Center(
                child: GlyphIcon(glyph, size: 18, color: Tokens.fgDim),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
