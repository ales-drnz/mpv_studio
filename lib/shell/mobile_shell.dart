import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../ui/layout/layout.dart';
import '../ui/tokens.dart';
import '../ui/widgets/round_icon_button.dart';
import '../ui/widgets/scroll_fade.dart';
import 'nav_parts.dart';
import 'sections.dart';
import 'snack_clearance.dart';

/// The bottom bar chrome (compact windows): the section body with a bottom
/// tab bar that stays **pinned** to the screen edge. The soft keyboard
/// overlays the bar instead of pushing it up: only the body content lifts
/// above the keyboard, so a focused text field (such as the Console input)
/// stays visible. The root [Scaffold] sets
/// `resizeToAvoidBottomInset: false`, so this widget owns the keyboard inset.
///
/// The bar has a tab per [Section.phoneTabs] and a More tab that opens a
/// page with the [Section.phoneMore] sections. Now Playing has no tab: it
/// opens full screen from the mini-player, with neither the bar nor the
/// mini-player, and its arrow ([onClose]) or Back goes back to the
/// section it came from. [miniPlayer], when given, floats right
/// above the bar and moves with it: the body runs on under it, so the page
/// shows around and behind its card, and the shell hands its height to the
/// pages as [FloatingChrome], so they end their content above it.
class MobileShell extends StatefulWidget {
  final Section section;
  final ValueChanged<Section> onSelect;
  final Widget body;
  final Widget? miniPlayer;

  /// Closes the full-screen Now Playing.
  final VoidCallback? onClose;

  const MobileShell({
    super.key,
    required this.section,
    required this.onSelect,
    required this.body,
    this.miniPlayer,
    this.onClose,
  });

  @override
  State<MobileShell> createState() => _MobileShellState();
}

class _MobileShellState extends State<MobileShell> {
  final GlobalKey _tabBarKey = GlobalKey();
  final GlobalKey _miniKey = GlobalKey();
  // Measured heights of the tab bar (includes the home-indicator inset)
  // and of the mini-player floating above it.
  double _tabBarHeight = 0;
  double _miniHeight = 0;

  void _measure() {
    if (!mounted) return;
    final bar = _fullScreen
        ? 0.0
        : _tabBarKey.currentContext?.size?.height ?? _tabBarHeight;
    final mini = widget.miniPlayer == null
        ? 0.0
        : _miniKey.currentContext?.size?.height ?? _miniHeight;
    if (bar != _tabBarHeight || mini != _miniHeight) {
      setState(() {
        _tabBarHeight = bar;
        _miniHeight = mini;
      });
    }
  }

  bool get _fullScreen => widget.section == Section.nowPlaying;

  @override
  Widget build(BuildContext context) {
    // The heights are stable after layout; re-measure post-frame (guarded
    // so it only commits on a real change, such as an orientation or inset
    // change, or the mini-player coming or going).
    WidgetsBinding.instance.addPostFrameCallback((_) => _measure());

    final keyboard = MediaQuery.of(context).viewInsets.bottom;
    // Reserve the keyboard (when up) or the tab bar (when down) at the
    // bottom, whichever is taller, so the body is never hidden behind
    // either. The mini-player is not reserved: the body runs on under it,
    // and the pages end their content above whatever part of it the
    // keyboard leaves showing.
    // Full screen, the page keeps clear of the home indicator itself.
    final bar = _fullScreen
        ? MediaQuery.viewPaddingOf(context).bottom
        : _tabBarHeight;
    final bottomReserve = math.max(keyboard, bar);
    final mini = widget.miniPlayer == null ? 0.0 : _miniHeight;
    final floating = math.max(0.0, bar + mini - bottomReserve);

    // The top and sides are inset normally, but NOT the bottom: the tab bar itself
    // fills the bottom inset (home indicator) with its own surface so it reads
    // as continuous to the screen edge.
    return SafeArea(
      bottom: false,
      child: Stack(
        children: [
          // Body fills the whole area, reserving the bottom for the keyboard
          // or the tab bar so a bottom-anchored input lifts above the
          // keyboard while the bar below stays put.
          Positioned.fill(
            child: Padding(
              padding: EdgeInsets.only(bottom: bottomReserve),
              // Read below the SafeArea, so the consumed top and side
              // insets stay consumed; the bottom inset belongs to the tab
              // bar and the keyboard to this shell, so the body sees neither.
              child: Builder(
                builder: (inner) => MediaQuery(
                  data: MediaQuery.of(inner)
                      .removePadding(removeBottom: true)
                      .removeViewInsets(removeBottom: true),
                  child: FloatingChrome(
                    height: floating,
                    child: Material(
                      type: MaterialType.transparency,
                      child: widget.body,
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (_fullScreen)
            Positioned(
              top: Tokens.s8,
              left: Tokens.s8,
              child: RoundIconButton(
                icon: Icons.keyboard_arrow_down_rounded,
                tooltip: 'Close Now Playing',
                onTap: widget.onClose,
              ),
            ),
          // Tab bar pinned to the screen bottom: the keyboard overlays it
          // instead of pushing it up.
          if (!_fullScreen)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              // Toasts float above the bar and the mini-player.
              child: SnackObstacle(
                edge: SnackEdge.bottom,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Only its card paints: the page shows around it,
                    // fading into the page background towards the tab bar
                    // so rows passing behind the margins stay quiet.
                    if (widget.miniPlayer != null)
                      KeyedSubtree(
                        key: _miniKey,
                        child: Stack(
                          children: [
                            const Positioned.fill(child: BackgroundFade()),
                            widget.miniPlayer!,
                          ],
                        ),
                      ),
                    KeyedSubtree(
                      key: _tabBarKey,
                      child: _TabBar(
                        section: widget.section,
                        onSelect: widget.onSelect,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _TabBar extends StatelessWidget {
  final Section section;
  final ValueChanged<Section> onSelect;
  const _TabBar({required this.section, required this.onSelect});

  /// The section tabs and More.
  static final _tabCount = Section.phoneTabs.length + 1;

  @override
  Widget build(BuildContext context) {
    // A tonal bar, no hairline: its fill runs on into the home-indicator
    // inset so it reads as continuous to the screen edge.
    final bottomInset = MediaQuery.of(context).viewPadding.bottom;
    return Container(
      color: Tokens.surface2,
      padding: EdgeInsets.only(top: Tokens.s8, bottom: Tokens.s8 + bottomInset),
      child: Row(
        children: [
          for (final (i, s) in Section.phoneTabs.indexed)
            Expanded(
              child: SectionDestination(
                section: s,
                active: s == section,
                onTap: () => onSelect(s),
                indicatorWidth: 64,
                semanticsValue: 'Tab ${i + 1} of $_tabCount',
              ),
            ),
          Expanded(
            child: MoreDestination(
              section: section,
              onSelect: onSelect,
              sections: Section.phoneMore,
              indicatorWidth: 64,
              semanticsValue: 'tab $_tabCount of $_tabCount',
            ),
          ),
        ],
      ),
    );
  }
}
