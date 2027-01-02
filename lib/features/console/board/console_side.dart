import 'package:material_ui/material_ui.dart';

import '../../../ui/glyphs.dart';
import '../../../ui/layout/layout.dart';
import '../../../ui/tokens.dart';
import '../../../ui/widgets/focus_ring.dart';
import '../console_controller.dart' show ConsoleSideTab;

export '../console_controller.dart' show ConsoleSideTab;

/// The side panel's width.
const double kConsoleSideWidth = 340;

/// The side panel: its tabs, then the tab's page.
class ConsoleSide extends StatelessWidget {
  const ConsoleSide({
    super.key,
    required this.tab,
    required this.onTab,
    required this.history,
    required this.watches,
    required this.child,
  });

  final ConsoleSideTab tab;
  final ValueChanged<ConsoleSideTab> onTab;
  final int history, watches;
  final Widget child;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: Tokens.bg,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          height: 48,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: FittedBox(
            // With larger text the tabs shrink to the panel rather than overflow it.
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: ConsoleTabs(
              tab: tab,
              onTab: (t) => onTab(t!),
              history: history,
              watches: watches,
            ),
          ),
        ),
        Container(height: 1, color: Tokens.line),
        Expanded(child: child),
      ],
    ),
  );
}

/// The Console's tabs in a row, each with its count. On a phone the log is
/// the first of them ([withLog]), picked when [tab] is null.
class ConsoleTabs extends StatelessWidget {
  const ConsoleTabs({
    super.key,
    required this.tab,
    required this.onTab,
    required this.history,
    required this.watches,
    this.withLog = false,
  });

  final ConsoleSideTab? tab;

  /// Null for the log.
  final ValueChanged<ConsoleSideTab?> onTab;
  final int history, watches;
  final bool withLog;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    spacing: 2,
    children: [
      if (withLog)
        _Tab(
          glyph: Glyphs.console,
          label: 'Log',
          on: tab == null,
          onTap: () => onTab(null),
        ),
      _Tab(
        glyph: Glyphs.book,
        label: 'Reference',
        on: tab == ConsoleSideTab.reference,
        onTap: () => onTab(ConsoleSideTab.reference),
      ),
      _Tab(
        glyph: Glyphs.history,
        label: 'History',
        count: history,
        on: tab == ConsoleSideTab.history,
        onTap: () => onTab(ConsoleSideTab.history),
      ),
      _Tab(
        glyph: Glyphs.eye,
        label: 'Watches',
        count: watches,
        on: tab == ConsoleSideTab.watches,
        onTap: () => onTab(ConsoleSideTab.watches),
      ),
    ],
  );
}

class _Tab extends StatelessWidget {
  const _Tab({
    required this.glyph,
    required this.label,
    required this.on,
    required this.onTap,
    this.count,
  });

  final Glyph glyph;
  final String label;
  final bool on;
  final int? count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    // Under a finger the picked tab alone keeps its icon: the four names
    // fit a phone's width.
    final touch = context.layout.isTouch;
    final shape = Tokens.shape(touch ? 20 : 16);
    final ink = on ? Tokens.onAccentContainer : Tokens.fgDim;
    return Semantics(
      button: true,
      selected: on,
      label: count == null ? label : '$label, $count',
      excludeSemantics: true,
      onTap: onTap,
      child: FocusRing(
        shape: shape,
        child: Material(
          color: on ? Tokens.accentContainer : Colors.transparent,
          shape: shape,
          child: InkWell(
            onTap: onTap,
            customBorder: shape,
            child: Container(
              height: touch ? 40 : 32,
              padding: EdgeInsets.symmetric(horizontal: touch ? 12 : 9),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 7,
                children: [
                  if (!touch || on) GlyphIcon(glyph, size: 16, color: ink),
                  Text(
                    label,
                    style: Tokens.body.copyWith(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: ink,
                    ),
                  ),
                  if (count != null)
                    Text(
                      '$count',
                      style: Tokens.numeric.copyWith(
                        fontSize: 11,
                        color: on ? Tokens.onAccentContainer : Tokens.fgFaint,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
