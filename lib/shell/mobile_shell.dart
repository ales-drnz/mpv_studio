import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../ui/layout/layout.dart';
import '../ui/motion.dart';
import '../ui/tokens.dart';
import '../ui/glyphs.dart';
import '../ui/widgets/fade_switch.dart';
import '../ui/widgets/focus_ring.dart';
import 'desktop_shell.dart' show SectionTrailing;
import 'floating_pill.dart';
import 'phone_more.dart';
import 'player_sheet.dart';
import 'section_badge.dart';
import 'sections.dart';
import 'snack_clearance.dart';

/// The bottom bar chrome (compact windows): the section body with a bottom
/// tab bar, a pill that floats over it and stays **pinned** near the screen
/// edge. The soft keyboard overlays the bar instead of pushing it up: only the body content lifts
/// above the keyboard, so a focused text field (such as the Console input)
/// stays visible. The root [Scaffold] sets
/// `resizeToAvoidBottomInset: false`, so this widget owns the keyboard inset.
///
/// The bar has a tab per [Section.phoneTabs] and a More tab that opens a
/// page with the [Section.phoneMore] sections. Now Playing has no tab: it
/// opens full screen from the mini-player, with neither the bar nor the
/// mini-player, and its arrow ([onClose], handed to the page as
/// [CloseNowPlaying]: the page draws it in its own top bar) or Back goes
/// back to the section it came from. The
/// mini-player grows into it ([PlayerSheet]), and it goes back into the
/// mini-player, on its own or under the finger, while the bar fades. [miniPlayer], when given, floats right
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

class _MobileShellState extends State<MobileShell>
    with SingleTickerProviderStateMixin
    implements PlayerDrag {
  /// How far up Now Playing is.
  late final AnimationController _rise = AnimationController(
    vsync: this,
    value: _fullScreen ? 1 : 0,
  )..addStatusListener(_risen);

  /// A finger holds it.
  bool _dragged = false;

  /// The pixels Now Playing goes through, from the mini-player to the top.
  double _travel = 1;

  /// The mini-player, kept while Now Playing rises out of it or goes back.
  Widget? _mini;

  /// Let go faster than this (openings a second), it goes where the finger
  /// was going.
  static const double _flick = 0.3;

  /// Moved past a tap's jitter, in pixels, it goes on to the other end.
  static const double _commit = 4;

  /// Where it was when the finger took it.
  double _heldAt = 0;

  bool get _moving => _rise.value > 0 && _rise.value < 1;

  void _settle([double velocity = 0]) {
    StudioSprings.animate(
      context,
      _rise,
      _fullScreen ? 1 : 0,
      StudioSprings.surface,
      velocity: velocity,
    );
    setState(() {});
  }

  // The bar and the room the body has change at the ends of the move.
  void _risen(AnimationStatus status) {
    if (mounted && !_rise.isAnimating) setState(() {});
  }

  @override
  void dragBy(double dy) {
    if (!_dragged) {
      _dragged = true;
      _heldAt = _rise.value;
      // It is open from the first pixel: the page has to be there to rise.
      if (!_fullScreen) widget.onSelect(Section.nowPlaying);
    }
    final before = _moving;
    _rise.value -= dy / _travel;
    if (before != _moving) setState(() {});
  }

  @override
  void release(double velocity) {
    if (!_dragged) return;
    _dragged = false;
    final close = widget.onClose;
    _velocity = -velocity / _travel;
    final moved = _rise.value - _heldAt;
    final down = _velocity.abs() > _flick
        ? _velocity < 0
        : moved.abs() * _travel > _commit
        ? moved < 0
        : _heldAt < 0.5;
    if (down && close != null) {
      // The section it goes back to brings it down.
      close();
    } else {
      _settle(_velocity);
      _velocity = 0;
    }
  }

  /// The finger's, for the way down.
  double _velocity = 0;

  final GlobalKey _tabBarKey = GlobalKey();
  final GlobalKey _miniKey = GlobalKey();
  // Measured heights of the tab bar (includes the home-indicator inset)
  // and of the mini-player floating above it.
  double _tabBarHeight = 0;
  double _miniHeight = 0;

  void _measure() {
    if (!mounted) return;
    // Full screen neither is there: they come back as they were.
    final bar = _tabBarKey.currentContext?.size?.height ?? _tabBarHeight;
    final mini = _mini == null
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

  /// The section under Now Playing: its tab stays lit while the bar goes.
  late Section _tab = _fullScreen ? Section.phoneTabs.first : widget.section;

  /// More is open in place of the section's page.
  bool _more = false;

  /// Counts the times More came or went over the same page.
  int _moreTurns = 0;

  void _openMore() {
    if (_fullScreen || _more) return;
    setState(() {
      _more = true;
      _moreTurns++;
    });
  }

  /// Leaves More for [s] (or for the page under it, when null). With
  /// More closed a tap on the open tab still reaches [MobileShell.onSelect],
  /// which takes its branch back to its root; with More open the tap only
  /// closes More.
  void _leaveMore([Section? s]) {
    final wasMore = _more;
    if (_more) {
      setState(() {
        _more = false;
        // Another section fades in by itself.
        if (s == null || s == widget.section) _moreTurns++;
      });
    }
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
    _mini = widget.miniPlayer;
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
    _rise.dispose();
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
    if (!_fullScreen) _tab = widget.section;
    if (widget.miniPlayer != null || !_fullScreen) _mini = widget.miniPlayer;
    if (_fullScreen != (old.section == Section.nowPlaying) && !_dragged) {
      _settle(_velocity);
      _velocity = 0;
    }
  }

  /// The tone of the page shown: the rack's is the ground of the panels.
  Color get _ground {
    final covered = _more || (_fullScreen && _rise.value == 1);
    return _tab == Section.effects && !covered ? Tokens.bg : Tokens.surface2;
  }

  @override
  Widget build(BuildContext context) {
    // The heights are stable after layout; re-measure post-frame (guarded
    // so it only commits on a real change, such as an orientation or inset
    // change, or the mini-player coming or going).
    WidgetsBinding.instance.addPostFrameCallback((_) => _measure());

    final keyboard = MediaQuery.of(context).viewInsets.bottom;
    final above = MediaQuery.paddingOf(context).top;
    // Only the keyboard takes room from the body. The bar and the
    // mini-player float: the page runs on under them, and ends its content
    // above whatever part of them the keyboard leaves showing.
    final chrome = !_fullScreen || _rise.value < 1;
    final mini = _mini == null ? 0.0 : _miniHeight;
    final floating = math.max(0.0, _tabBarHeight + mini - keyboard);

    // The top and sides are inset, but not the bottom: the page runs on to
    // the screen's edge, under the pills.
    final ground = _ground;
    return ColoredBox(
      color: ground,
      child: SafeArea(
        bottom: false,
        child: LayoutBuilder(
          builder: (context, c) {
            final top = c.maxHeight - _tabBarHeight - mini;
            _travel = math.max(1, top);
            return PlayerSheet(
              progress: _rise,
              drag: this,
              // With no mini-player it grows out of the bar.
              from: Rect.fromLTWH(
                Tokens.s16,
                top,
                math.max(0, c.maxWidth - 2 * Tokens.s16),
                FloatingPill.height,
              ),
              ground: ground,
              above: above,
              inset: keyboard > 0
                  ? 0
                  : MediaQuery.viewPaddingOf(context).bottom,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  // The body lifts above the keyboard, so an input at its
                  // foot stays in sight.
                  Positioned.fill(
                    child: Padding(
                      padding: EdgeInsets.only(bottom: keyboard),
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
                                    child: FadeSwitch(
                                      of: _moreTurns,
                                      child: Stack(
                                        fit: StackFit.expand,
                                        clipBehavior: Clip.none,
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
                                                        LogicalKeyboardKey
                                                            .escape) {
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
                  ),
                  // Tab bar pinned to the screen bottom: the keyboard overlays it
                  // instead of pushing it up.
                  if (chrome)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      // Toasts float above the bar and the mini-player.
                      child: SnackObstacle(
                        edge: SnackEdge.bottom,
                        child: IgnorePointer(
                          ignoring: _fullScreen,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              // Only its card paints: the page shows around it. It
                              // goes up with Now Playing, which takes its place.
                              if (_mini != null)
                                _Leaving(
                                  rise: _rise,
                                  by: () => -_travel,
                                  child: KeyedSubtree(
                                    key: _miniKey,
                                    child: _mini!,
                                  ),
                                ),
                              _Leaving(
                                rise: _rise,
                                child: KeyedSubtree(
                                  key: _tabBarKey,
                                  child: _TabBar(
                                    section: _fullScreen
                                        ? _tab
                                        : widget.section,
                                    more: _more,
                                    onSelect: _leaveMore,
                                    onMore: _openMore,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

/// A pill at the foot of the screen on its way out as Now Playing opens: it
/// fades in the first third of the way, and the mini-player goes [by] pixels
/// meanwhile, with the top of the page that grows out of it.
class _Leaving extends StatelessWidget {
  const _Leaving({required this.rise, this.by, required this.child});

  final Animation<double> rise;
  final ValueGetter<double>? by;
  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: rise,
    builder: (context, child) => Transform.translate(
      offset: Offset(0, (by?.call() ?? 0) * rise.value),
      child: Opacity(opacity: math.max(0, 1 - rise.value * 3), child: child),
    ),
    child: RepaintBoundary(child: child),
  );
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
