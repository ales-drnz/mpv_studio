import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../ui/layout/layout.dart';
import '../ui/tokens.dart';
import '../ui/glyphs.dart';
import '../ui/widgets/focus_ring.dart';
import 'desktop_shell.dart' show SectionTrailing;
import 'phone_more.dart';
import 'section_badge.dart';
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
/// mini-player, and its arrow ([onClose], handed to the page as
/// [CloseNowPlaying]: the page draws it in its own top bar) or Back goes
/// back to the section it came from. [miniPlayer], when given, floats right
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
    this.moreNotes,
    this.moreTrailing,
    this.more,
  });

  /// Lets the shell above close More (its Back and Escape).
  final PhoneMoreHandle? more;

  /// What More's rows say under their titles, where the app knows.
  final SectionTrailing? moreNotes;

  /// What More's rows show before their arrows (the Console's errors).
  final SectionTrailing? moreTrailing;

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

  /// More is open in place of the section's page.
  bool _more = false;

  void _openMore() {
    if (!_fullScreen) setState(() => _more = true);
  }

  /// Leaves More for [s] (or for the page under it, when null). With
  /// More closed a tap on the open tab still reaches [MobileShell.onSelect],
  /// which takes its branch back to its root; with More open the tap only
  /// closes More.
  void _leaveMore([Section? s]) {
    final wasMore = _more;
    if (_more) setState(() => _more = false);
    if (s == null) return;
    if (s != widget.section || !wasMore) widget.onSelect(s);
  }

  bool _closeMore() {
    if (!_more) return false;
    _leaveMore();
    return true;
  }

  GoRouter? _router;

  /// Any navigation leaves More, even to the section under it (a link
  /// to the Console while More lies over it).
  void _routed() {
    if (mounted && _more) setState(() => _more = false);
  }

  @override
  void initState() {
    super.initState();
    widget.more?.closer = _closeMore;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final router = GoRouter.maybeOf(context);
    if (router != _router) {
      _router?.routerDelegate.removeListener(_routed);
      _router = router?..routerDelegate.addListener(_routed);
    }
  }

  @override
  void dispose() {
    _router?.routerDelegate.removeListener(_routed);
    if (widget.more?.closer == _closeMore) widget.more?.closer = null;
    super.dispose();
  }

  @override
  void didUpdateWidget(MobileShell old) {
    super.didUpdateWidget(old);
    if (old.more != widget.more) {
      if (old.more?.closer == _closeMore) old.more?.closer = null;
      widget.more?.closer = _closeMore;
    }
    // Another way to a section (a link, the mini-player) leaves More.
    if (widget.section != old.section) _more = false;
  }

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
    // The board's phone: the whole screen in the chrome tone.
    return ColoredBox(
      color: Tokens.surface2,
      child: SafeArea(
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
                    child: CloseNowPlaying(
                      onClose: widget.onClose,
                      child: FloatingChrome(
                        height: floating,
                        child: Material(
                          type: MaterialType.transparency,
                          // More in place: the page stays under it, as it
                          // was, for Back.
                          child: PopScope(
                            canPop: !_more,
                            onPopInvokedWithResult: (popped, _) {
                              if (!popped) _leaveMore();
                            },
                            child: PhoneMoreScope(
                              open: _openMore,
                              child: Stack(
                                fit: StackFit.expand,
                                children: [
                                  Offstage(
                                    offstage: _more,
                                    child: TickerMode(
                                      enabled: !_more,
                                      // No focus, no keyboard, under More.
                                      child: ExcludeFocus(
                                        excluding: _more,
                                        child: widget.body,
                                      ),
                                    ),
                                  ),
                                  if (_more)
                                    // The focus comes here from the page
                                    // under it: Escape closes More.
                                    Focus(
                                      autofocus: true,
                                      onKeyEvent: (_, e) {
                                        if (e is KeyDownEvent &&
                                            e.logicalKey ==
                                                LogicalKeyboardKey.escape) {
                                          _leaveMore();
                                          return KeyEventResult.handled;
                                        }
                                        return KeyEventResult.ignored;
                                      },
                                      child: ColoredBox(
                                        color: Tokens.surface2,
                                        child: PhoneMore(
                                          current: widget.section,
                                          onSelect: _leaveMore,
                                          notes: widget.moreNotes,
                                          trailing: widget.moreTrailing,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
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
                      // Only its card paints: the page shows around it.
                      if (widget.miniPlayer != null)
                        KeyedSubtree(key: _miniKey, child: widget.miniPlayer!),
                      KeyedSubtree(
                        key: _tabBarKey,
                        child: _TabBar(
                          section: widget.section,
                          more: _more,
                          onSelect: _leaveMore,
                          onMore: _openMore,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _TabBar extends StatelessWidget {
  final Section section;
  final ValueChanged<Section> onSelect;

  /// More is open.
  final bool more;
  final VoidCallback onMore;
  const _TabBar({
    required this.section,
    required this.onSelect,
    required this.more,
    required this.onMore,
  });

  /// The section tabs and More.
  static final _tabCount = Section.phoneTabs.length + 1;

  @override
  Widget build(BuildContext context) {
    // The board's bar: 80 high in the chrome tone under a hairline, its
    // fill running on into the home-indicator inset.
    final bottomInset = MediaQuery.of(context).viewPadding.bottom;
    final inMore = more || Section.phoneMore.contains(section);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(height: 1, child: ColoredBox(color: Tokens.line)),
        ColoredBox(
          color: Tokens.surface2,
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              Tokens.s8,
              11,
              Tokens.s8,
              math.max(Tokens.s16, bottomInset + Tokens.s4),
            ),
            child: Row(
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
        ),
      ],
    );
  }
}

/// A tab of the phone's bar: a 64 by 32 pill (the accent while active)
/// round the icon, the label under it.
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
      color: active ? Tokens.onAccent : Tokens.fgDim,
    );
    if (widget.badge != null) {
      icon = SectionBadge(section: widget.badge!, child: icon);
    }
    // The state layer is the indicator's, as in an M3 navigation bar:
    // the hover and the press tint the 64 by 32 pill, never the column.
    final layer = active
        ? Tokens.accent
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
          customBorder: Tokens.pill,
          overlayColor: const WidgetStatePropertyAll(Colors.transparent),
          splashFactory: NoSplash.splashFactory,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: Tokens.s4,
            children: [
              AnimatedContainer(
                duration: Tokens.motion(context, Tokens.motionMedium),
                curve: Curves.easeOutCubic,
                width: 64,
                height: 32,
                alignment: Alignment.center,
                decoration: ShapeDecoration(color: layer, shape: Tokens.pill),
                child: icon,
              ),
              Text(
                widget.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textScaler: MediaQuery.textScalerOf(
                  context,
                ).clamp(maxScaleFactor: 1.3),
                style: Tokens.label.copyWith(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: active ? Tokens.fg : Tokens.fgDim,
                ),
              ),
            ],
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

/// How the phone's full-screen Now Playing closes: the shell hands it to
/// the page, which draws the arrow in its top bar.
class CloseNowPlaying extends InheritedWidget {
  const CloseNowPlaying({super.key, this.onClose, required super.child});

  final VoidCallback? onClose;

  static VoidCallback? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<CloseNowPlaying>()?.onClose;

  @override
  bool updateShouldNotify(CloseNowPlaying old) => old.onClose != onClose;
}
