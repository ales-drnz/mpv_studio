import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../ui/layout/layout.dart';
import '../ui/studio_icon.dart';
import '../ui/tokens.dart';
import '../ui/widgets/round_icon_button.dart';
import '../ui/widgets/focus_ring.dart';
import 'section_badge.dart';
import 'sections.dart';
import 'shell_tools.dart';

/// How a [NavDestination] lays out its icon and label.
enum NavItemLayout {
  /// Icon in a pill indicator with the label under it (bottom bar, rail).
  stacked,

  /// A full-width pill row with the icon and the label side by side
  /// (sidebar, More page).
  inline,

  /// The pill indicator alone, the label as tooltip (low rail, collapsed
  /// sidebar).
  iconOnly,
}

/// One navigation destination in every shell: the pill indicator of
/// Material 3, filled with the accent when [active], the icon
/// switching to its filled form. The tap target is the whole item, never
/// less than `context.layout.minTap`.
class NavDestination extends StatefulWidget {
  const NavDestination({
    super.key,
    required this.icon,
    required this.label,
    required this.active,
    required this.onTap,
    this.activeIcon,
    this.badge,
    this.tooltip,
    this.layout = NavItemLayout.stacked,
    this.indicatorWidth = 56,
    this.semanticsValue,
  });

  /// What a screen reader says after the name: the tab's place in the
  /// bar, the section behind More.
  final String? semanticsValue;

  final IconData icon;
  final IconData? activeIcon;
  final String label;
  final bool active;
  final VoidCallback onTap;

  /// The section whose badge (the Console error count) rides on the icon.
  final Section? badge;

  /// Shown on hover; defaults to [label] when the label is not visible.
  final String? tooltip;
  final NavItemLayout layout;

  /// The pill indicator width of the stacked and icon-only layouts.
  final double indicatorWidth;

  static const _duration = Tokens.motionMedium;

  @override
  State<NavDestination> createState() => _NavDestinationState();
}

class _NavDestinationState extends State<NavDestination> {
  /// The pointer on the item: in the stacked and icon-only layouts only
  /// the pill indicator lights, not the whole item with its label.
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final w = widget;
    final icon = w.icon,
        activeIcon = w.activeIcon,
        label = w.label,
        active = w.active,
        onTap = w.onTap,
        badge = w.badge,
        tooltip = w.tooltip,
        layout = w.layout,
        indicatorWidth = w.indicatorWidth,
        semanticsValue = w.semanticsValue;
    const duration = NavDestination._duration;
    final fg = active ? Tokens.onAccent : Tokens.fgDim;
    Widget glyph = StudioIcon(
      active ? activeIcon ?? icon : icon,
      size: 24,
      color: fg,
    );
    if (badge != null) glyph = SectionBadge(section: badge, child: glyph);
    final labelStyle = Tokens.label.copyWith(
      fontSize: layout == NavItemLayout.inline ? 14 : 12,
      fontWeight: active ? FontWeight.w700 : FontWeight.w500,
      color: active
          ? (layout == NavItemLayout.inline ? fg : Tokens.fg)
          : Tokens.fgDim,
    );
    final minTap = context.layout.minTap;

    final Widget item;
    switch (layout) {
      case NavItemLayout.inline:
        item = AnimatedContainer(
          duration: Tokens.motion(context, duration),
          curve: Curves.easeOutCubic,
          height: math.max(48, minTap),
          padding: const EdgeInsets.symmetric(horizontal: Tokens.s16),
          decoration: ShapeDecoration(
            color: active ? Tokens.accent : Colors.transparent,
            shape: Tokens.pill,
          ),
          child: Row(
            children: [
              glyph,
              const SizedBox(width: Tokens.s12),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: labelStyle,
                ),
              ),
            ],
          ),
        );
      case NavItemLayout.stacked:
      case NavItemLayout.iconOnly:
        final pill = AnimatedContainer(
          duration: Tokens.motion(context, duration),
          curve: Curves.easeOutCubic,
          width: active ? indicatorWidth : indicatorWidth - 8,
          height: layout == NavItemLayout.iconOnly ? 40 : 32,
          alignment: Alignment.center,
          decoration: ShapeDecoration(
            color: active
                ? Tokens.accent
                : _hover
                ? Tokens.accentWash
                : Colors.transparent,
            shape: Tokens.pill,
          ),
          child: glyph,
        );
        item = layout == NavItemLayout.iconOnly
            ? SizedBox(
                height: math.max(48, minTap),
                child: Center(child: pill),
              )
            : Padding(
                padding: const EdgeInsets.symmetric(vertical: Tokens.s4),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    pill,
                    const SizedBox(height: Tokens.s4),
                    Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: labelStyle,
                      // A bar of five keeps its labels apart: they grow
                      // up to 1.3 times, the tooltip says the rest.
                      textScaler: MediaQuery.textScalerOf(
                        context,
                      ).clamp(maxScaleFactor: 1.3),
                    ),
                  ],
                ),
              );
    }

    final tip = tooltip ?? (layout == NavItemLayout.iconOnly ? label : null);
    Widget tappable = FocusRing(
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          customBorder: Tokens.pill,
          // Inline, the row is the pill and lights whole; stacked and
          // icon-only, the indicator lights ([_hover]), not the label.
          hoverColor: layout == NavItemLayout.inline
              ? Tokens.accentWash
              : Colors.transparent,
          onHover: layout == NavItemLayout.inline
              ? null
              : (on) => setState(() => _hover = on),
          child: item,
        ),
      ),
    );
    if (tip != null) {
      tappable = Tooltip(
        message: tip,
        excludeFromSemantics: true,
        child: tappable,
      );
    }
    return Semantics(
      selected: active,
      button: true,
      label: layout == NavItemLayout.iconOnly ? label : null,
      value: semanticsValue,
      child: tappable,
    );
  }
}

/// A [NavDestination] for a [Section].
class SectionDestination extends StatelessWidget {
  const SectionDestination({
    super.key,
    required this.section,
    required this.active,
    required this.onTap,
    this.layout = NavItemLayout.stacked,
    this.short = true,
    this.indicatorWidth = 56,
    this.semanticsValue,
  });

  final Section section;

  /// See [NavDestination.semanticsValue].
  final String? semanticsValue;
  final bool active;
  final VoidCallback onTap;
  final NavItemLayout layout;

  /// Uses the short label (bottom bar, rail) rather than the title.
  final bool short;
  final double indicatorWidth;

  @override
  Widget build(BuildContext context) => NavDestination(
    icon: section.icon,
    activeIcon: section.activeIcon,
    label: short ? section.shortLabel : section.title,
    // The name on hover only where the item does not already show it: the
    // icon alone, or a short label that is not the whole name.
    tooltip:
        layout == NavItemLayout.iconOnly ||
            (layout == NavItemLayout.stacked &&
                short &&
                section.shortLabel != section.title)
        ? section.title
        : null,
    active: active,
    onTap: onTap,
    badge: section,
    layout: layout,
    indicatorWidth: indicatorWidth,
    semanticsValue: semanticsValue,
  );
}

/// The labelled head of a group of destinations in the sidebar ("Listen",
/// "Tools"): it says why the groups stand apart.
class NavGroupLabel extends StatelessWidget {
  const NavGroupLabel(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(
      Tokens.s16,
      Tokens.s16,
      Tokens.s16,
      Tokens.s8,
    ),
    child: Semantics(
      header: true,
      child: Text(
        text,
        style: Tokens.label.copyWith(
          fontWeight: FontWeight.w600,
          color: Tokens.fgFaint,
        ),
      ),
    ),
  );
}

/// The quiet separator between the destination groups where no label
/// fits (the rail): a short round pill, centred.
class NavGroupGap extends StatelessWidget {
  const NavGroupGap({super.key});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: Tokens.s8),
    child: Center(
      child: Container(
        width: 24,
        height: 4,
        decoration: ShapeDecoration(color: Tokens.surface4, shape: Tokens.pill),
      ),
    ),
  );
}

/// The app mark, the circular logo in the look of the theme, as the app
/// icon follows the system: a graphite disc with a white play triangle in
/// the dark, the two swapped in the light, and a grey ring cut short of the
/// triangle ([Palette.logoGraphite], [Palette.logoRing], [Palette.logoWhite]).
class StudioMark extends StatelessWidget {
  const StudioMark({super.key, this.size = 32});

  final double size;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: CustomPaint(
      size: Size.square(size),
      painter: _MarkPainter(
        Theme.of(context).brightness,
        MediaQuery.devicePixelRatioOf(context),
      ),
    ),
  );
}

class _MarkPainter extends CustomPainter {
  const _MarkPainter(this.brightness, this.pixelRatio);

  final Brightness brightness;
  final double pixelRatio;

  /// The logo's grid, the one of the layers of ios/Runner/AppIcon.icon.
  static const _grid = 1024.0;

  /// The ring, cut where the triangle passes so the two never touch.
  static final _ring = Path()
    ..moveTo(829.7, 608.9)
    ..cubicTo(804.5, 692.2, 747.6, 762.3, 671.2, 804.1)
    ..cubicTo(594.8, 845.9, 505.1, 856.1, 421.3, 832.5)
    ..lineTo(493.7, 792.9)
    ..cubicTo(546.8, 796.3, 599.8, 784.5, 646.5, 759)
    ..cubicTo(693.2, 733.4, 731.6, 695.1, 757.4, 648.5)
    ..close()
    ..moveTo(254, 722.9)
    ..cubicTo(205.5, 663.5, 179, 589.2, 179, 512.5)
    ..cubicTo(179, 435.8, 205.5, 361.5, 254, 302.1)
    ..lineTo(254, 400)
    ..cubicTo(238.5, 435.5, 230.5, 473.8, 230.5, 512.5)
    ..cubicTo(230.5, 551.2, 238.5, 589.5, 254, 625)
    ..close()
    ..moveTo(422.6, 192.1)
    ..cubicTo(506, 168.9, 595.2, 179.3, 671.2, 220.9)
    ..cubicTo(747.2, 262.5, 803.9, 332.1, 829.3, 414.9)
    ..lineTo(756.6, 375)
    ..cubicTo(730.8, 329.1, 692.7, 291.3, 646.5, 266)
    ..cubicTo(600.3, 240.7, 547.9, 228.9, 495.3, 232)
    ..close();

  static final _play = Path()
    ..moveTo(369.1, 197.0)
    ..cubicTo(351.3, 187.3, 329.7, 187.7, 312.2, 198.0)
    ..cubicTo(294.6, 208.4, 284, 227.2, 284, 247.5)
    ..lineTo(284, 776.5)
    ..cubicTo(284, 796.8, 294.8, 815.6, 312.2, 825.9)
    ..cubicTo(329.6, 836.3, 351.3, 836.7, 369.1, 827.0)
    ..lineTo(852.1, 562.5)
    ..cubicTo(870.5, 552.4, 882, 533.0, 882, 512.0)
    ..cubicTo(882, 491.0, 870.5, 471.6, 852.1, 461.5)
    ..close();

  @override
  void paint(Canvas canvas, Size size) {
    final (disc, play) = switch (brightness) {
      Brightness.dark => (Palette.logoGraphite, Palette.logoWhite),
      Brightness.light => (Palette.logoWhite, Palette.logoGraphite),
    };
    // At its real size: Impeller on OpenGL ES draws a circle of 256 or more
    // as a square, even when the canvas scales it down.
    canvas.drawCircle(
      size.center(Offset.zero),
      size.width / 2,
      Paint()..color = disc,
    );

    // Impeller smooths the edge of a path in few steps, which shows on the
    // long sides of the triangle: drawn at twice the pixels and halved, the
    // marks come out as clean as the icon's.
    final scale = pixelRatio * 2;
    final recorder = ui.PictureRecorder();
    Canvas(recorder)
      ..scale(size.width * scale / _grid)
      ..drawPath(_ring, Paint()..color = Palette.logoRing)
      ..drawPath(_play, Paint()..color = play);
    final picture = recorder.endRecording();
    final side = (size.width * scale).ceil();
    final marks = picture.toImageSync(side, side);
    canvas.drawImageRect(
      marks,
      Offset.zero & Size.square(side.toDouble()),
      Offset.zero & Size.square(side / scale),
      Paint()..filterQuality = FilterQuality.low,
    );
    marks.dispose();
    picture.dispose();
  }

  @override
  bool shouldRepaint(_MarkPainter old) =>
      old.brightness != brightness || old.pixelRatio != pixelRatio;
}

/// The rounded panel the section body sits in on the rail and sidebar
/// shells: the page background, inset from the chrome by [Tokens.s8] and
/// rounded at [Tokens.rLg], so the chrome and the stage read as two tonal
/// layers without a hairline.
class StagePanel extends StatelessWidget {
  const StagePanel({super.key, required this.child, this.bottom = Tokens.s8});

  final Widget child;

  /// The gap under it: none when the transport bar sits right below.
  final double bottom;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(0, Tokens.s8, Tokens.s8, bottom),
    child: ClipRRect(
      borderRadius: BorderRadius.circular(Tokens.rLg),
      child: ColoredBox(
        color: Tokens.bg,
        child: Material(type: MaterialType.transparency, child: child),
      ),
    ),
  );
}

/// The More destination of the bottom bar and the low rail: it opens the
/// sections without a tab ([sections]) on a page of their own. The
/// Console lives there, so its error count rides on it; on a More
/// section it carries that section's icon, so the bar still says where
/// you are.
class MoreDestination extends StatelessWidget {
  const MoreDestination({
    super.key,
    required this.section,
    required this.onSelect,
    this.layout = NavItemLayout.stacked,
    this.indicatorWidth = 56,
    this.semanticsValue,
    List<Section>? sections,
  }) : _sections = sections;

  final Section section;
  final ValueChanged<Section> onSelect;

  /// The sections More lists: [Section.more] unless given.
  final List<Section>? _sections;
  List<Section> get sections => _sections ?? Section.more;

  /// See [NavDestination.semanticsValue]; the section on show, when it is
  /// one of More's, goes before it.
  final String? semanticsValue;
  final NavItemLayout layout;
  final double indicatorWidth;

  Future<void> _open(BuildContext context) async {
    final picked = await openMorePage(
      context,
      current: section,
      sections: sections,
    );
    if (picked != null) onSelect(picked);
  }

  @override
  Widget build(BuildContext context) => NavDestination(
    badge: Section.console,
    icon: sections.contains(section) ? section.icon : Icons.more_horiz_rounded,
    activeIcon: section.activeIcon,
    label: 'More',
    tooltip: 'More sections',
    active: sections.contains(section),
    onTap: () => _open(context),
    layout: layout,
    indicatorWidth: indicatorWidth,
    semanticsValue: sections.contains(section)
        ? [section.title, ?semanticsValue].join(', ')
        : semanticsValue,
  );
}

/// The More page: the sections without a tab of their own, as pill rows
/// under a group label, then the shell tools. Back, or the arrow, closes
/// it; a section closes it and opens there.
class MorePage extends StatelessWidget {
  final Section current;
  final List<Section> sections;
  const MorePage({super.key, required this.current, required this.sections});

  @override
  Widget build(BuildContext context) {
    // A window grown wide enough for the sidebar lists every section
    // there: the page has nothing left to do.
    if (context.layout.navigation == ShellNavigation.sidebar) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final route = ModalRoute.of(context);
        if (context.mounted && route != null && route.isCurrent) {
          Navigator.of(context).pop();
        }
      });
    }
    final tools = shellTools(context);
    return Scaffold(
      backgroundColor: Tokens.bg,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(Tokens.s16),
          children: [
            Row(
              children: [
                RoundIconButton(
                  icon: Icons.arrow_back_rounded,
                  tooltip: 'Back',
                  onTap: () => Navigator.of(context).pop(),
                ),
                const SizedBox(width: Tokens.s8),
                Semantics(
                  header: true,
                  namesRoute: true,
                  child: Text('More', style: Tokens.title),
                ),
              ],
            ),
            const SizedBox(height: Tokens.s16),
            _MoreList(current: current, sections: sections, tools: tools),
          ],
        ),
      ),
    );
  }
}

class _MoreList extends StatelessWidget {
  final Section current;
  final List<Section> sections;
  final List<Widget> tools;
  const _MoreList({
    required this.current,
    required this.sections,
    required this.tools,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const NavGroupLabel('Tools'),
        for (final s in sections)
          Padding(
            padding: const EdgeInsets.only(bottom: Tokens.s4),
            child: SectionDestination(
              section: s,
              active: s == current,
              onTap: () => Navigator.of(context).pop(s),
              layout: NavItemLayout.inline,
              short: false,
            ),
          ),
        if (tools.isNotEmpty) ...[const NavGroupGap(), ...tools],
      ],
    );
  }
}

/// Opens the [MorePage] of [sections] over the app, [current] marked; it
/// gives the section picked there, or null when closed.
Future<Section?> openMorePage(
  BuildContext context, {
  required Section current,
  required List<Section> sections,
}) => Navigator.of(context, rootNavigator: true).push(
  PageRouteBuilder<Section>(
    settings: const RouteSettings(name: 'more'),
    transitionDuration: Tokens.motion(context, Tokens.motionLong),
    reverseTransitionDuration: Tokens.motion(context, Tokens.motionMedium),
    pageBuilder: (context, _, _) =>
        MorePage(current: current, sections: sections),
    transitionsBuilder: (context, animation, _, child) => FadeTransition(
      opacity: animation,
      child: SlideTransition(
        position: Tween(
          begin: const Offset(0.08, 0),
          end: Offset.zero,
        ).chain(CurveTween(curve: Curves.easeOutCubic)).animate(animation),
        child: child,
      ),
    ),
  ),
);
