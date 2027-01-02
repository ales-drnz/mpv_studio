import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../ui/glyphs.dart';
import '../ui/tokens.dart';
import '../ui/widgets/focus_ring.dart';
import 'floating_pill.dart';
import 'section_badge.dart';
import 'sections.dart';

/// The phone's bar: a tab for each section of its own, and More.
class PhoneTabBar extends StatelessWidget {
  final Section section;
  final ValueChanged<Section> onSelect;

  /// More is open.
  final bool more;
  final VoidCallback onMore;
  const PhoneTabBar({
    super.key,
    required this.section,
    required this.onSelect,
    required this.more,
    required this.onMore,
  });

  /// The section tabs and More.
  static final _tabCount = Section.phoneTabs.length + 1;

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewPadding.bottom;
    final inMore = more || Section.phoneMore.contains(section);
    return Padding(
      padding: EdgeInsets.fromLTRB(
        Tokens.s16,
        0,
        Tokens.s16,
        math.max(Tokens.s24, bottomInset),
      ),
      child: FloatingPill(
        padding: Tokens.s4,
        child: Row(
          spacing: Tokens.s4,
          children: [
            for (final (i, s) in Section.phoneTabs.indexed)
              Expanded(
                child: PhoneTab(
                  glyph: s.glyph,
                  label: s.shortLabel,
                  tooltip: s.title,
                  active: !more && s == section,
                  onTap: () => onSelect(s),
                  semanticsValue: 'Tab ${i + 1} of $_tabCount',
                ),
              ),
            Expanded(
              child: PhoneTab(
                glyph: Glyphs.more,
                label: 'More',
                active: inMore,
                badge: Section.console,
                onTap: onMore,
                tooltip: 'More sections',
                semanticsValue: [
                  if (!more && inMore) section.title,
                  'tab $_tabCount of $_tabCount',
                ].join(', '),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A tab of the phone's bar: the icon over its label, in a pill that fills
/// its share of the bar while active.
class PhoneTab extends StatefulWidget {
  const PhoneTab({
    super.key,
    required this.glyph,
    required this.label,
    required this.active,
    required this.onTap,
    this.badge,
    this.tooltip,
    this.semanticsValue,
  });

  /// Said on a long press, when it says more than [label].
  final String? tooltip;

  final Glyph glyph;
  final String label;
  final bool active;
  final VoidCallback onTap;

  /// The section whose error count rides on the icon.
  final Section? badge;
  final String? semanticsValue;

  @override
  State<PhoneTab> createState() => _PhoneTabState();
}

class _PhoneTabState extends State<PhoneTab> {
  bool _hovered = false, _pressed = false;

  @override
  Widget build(BuildContext context) {
    final active = widget.active;
    Widget icon = GlyphIcon(
      widget.glyph,
      size: 20,
      color: active ? Tokens.fg : Tokens.fgDim,
    );
    if (widget.badge != null) {
      icon = SectionBadge(section: widget.badge!, child: icon);
    }
    final layer = active
        ? Tokens.selected
        : _pressed
        ? Tokens.accentWash.withValues(alpha: 0.16)
        : _hovered
        ? Tokens.accentWash
        : Tokens.accent.withValues(alpha: 0);
    final tip = widget.tooltip;
    Widget tab = FocusRing(
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: widget.onTap,
          onHover: (h) => setState(() => _hovered = h),
          onHighlightChanged: (p) => setState(() => _pressed = p),
          customBorder: Tokens.shape(Tokens.rXl - Tokens.s4),
          overlayColor: const WidgetStatePropertyAll(Colors.transparent),
          splashFactory: NoSplash.splashFactory,
          child: AnimatedContainer(
            duration: Tokens.motion(context, Tokens.motionShort),
            curve: Curves.easeOutCubic,
            constraints: const BoxConstraints(minHeight: 56),
            decoration: ShapeDecoration(
              color: layer,
              shape: Tokens.shape(Tokens.rXl - Tokens.s4),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              spacing: Tokens.s4,
              children: [
                icon,
                Text(
                  widget.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textScaler: MediaQuery.textScalerOf(
                    context,
                  ).clamp(maxScaleFactor: 1.3),
                  style: Tokens.label.copyWith(
                    fontSize: 12,
                    fontWeight: active ? FontWeight.w700 : FontWeight.w600,
                    color: active ? Tokens.fg : Tokens.fgDim,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    // The label shows under the pill: a tooltip saying it again would
    // only cover the bar.
    if (tip != null && tip != widget.label) {
      tab = Tooltip(message: tip, excludeFromSemantics: true, child: tab);
    }
    // The label comes from the text, the focus and tap from the ink.
    return Semantics(
      selected: active,
      button: true,
      value: widget.semanticsValue,
      child: tab,
    );
  }
}
