import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../glyphs.dart';
import '../tokens.dart';
import 'layout_scope.dart';
import 'window_class.dart';

/// Centres [child] and caps its width at [maxWidth], so content reads at a
/// comfortable line length on wide windows and fills narrow ones.
class ReadableWidth extends StatelessWidget {
  const ReadableWidth({
    super.key,
    this.maxWidth = Breakpoints.readable,
    this.fillHeight = false,
    required this.child,
  });

  final double maxWidth;

  /// Gives [child] the full available height (for bodies that scroll
  /// themselves) instead of its own.
  final bool fillHeight;

  final Widget child;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth),
      child: SizedBox(
        width: double.infinity,
        height: fillHeight ? double.infinity : null,
        child: child,
      ),
    ),
  );
}

/// The standard page: a header (optional back button, title, actions and
/// a [bottom] row such as tabs) above a body, all centred at [maxWidth]
/// with the padding of the window class.
///
/// With [scrollable] (the default) the body scrolls as one column, so the
/// page never overflows; pass `scrollable: false` when the body brings its
/// own scrolling (a `ListView`, a `TabBarView`) and it then fills the
/// remaining height. The frame applies the safe area and lifts the body
/// above the soft keyboard; inside the shell both are already consumed,
/// so they cost nothing there.
///
/// The body always reaches the bottom edge of the page (the stage panel
/// edge, or the mini-player or tab bar on a phone), so nothing is cut by
/// an invisible line above it, and the last item ends the bottom of
/// [padding] (the gutter) above that edge. A scrolling frame puts that
/// gap at the end of its scroll view; with `scrollable: false` the body
/// places it itself, reading it with [PageEnd.of]: a scroll view at the
/// foot of the body ends with [PageEnd.padding], fixed content at the
/// foot sits on [PageEnd.inset].
///
/// ```dart
/// PageFrame(
///   title: 'Queue',
///   actions: [IconButton(...)],
///   body: Column(children: [...]),
/// )
/// ```
class PageFrame extends StatelessWidget {
  const PageFrame({
    super.key,
    this.title,
    this.subtitle,
    this.onBack,
    this.actions = const [],
    this.bottom,
    required this.body,
    this.scrollable = true,
    this.maxWidth = Breakpoints.readable,
    this.padding,
    this.controller,
  });

  /// The page title; null for no title row (unless [onBack] or [actions]
  /// are given).
  final String? title;

  /// A one line caption under the title, lined up with it (past the back
  /// chevron on a pushed page).
  final String? subtitle;

  /// Shows a back chevron that calls this (a pushed detail page).
  final VoidCallback? onBack;

  /// Trailing header buttons.
  final List<Widget> actions;

  /// A row under the title, such as a `TabBar` or a filter bar. Stays put
  /// while the body scrolls.
  final Widget? bottom;

  final Widget body;

  /// Whether the frame scrolls [body]; see the class docs.
  final bool scrollable;

  /// The content width cap; `double.infinity` for full-bleed pages.
  final double maxWidth;

  /// The body padding; defaults to `context.layout.pagePadding`.
  final EdgeInsets? padding;

  /// The scroll controller of the body when [scrollable].
  final ScrollController? controller;

  @override
  Widget build(BuildContext context) {
    final layout = context.layout;
    final pad = padding ?? layout.pagePadding;
    final room = math.min(pad.right, Tokens.scrollGutter);
    // Chrome floating over the foot of the page (the phone mini-player):
    // the body runs on under it, and its end clears it by the gutter.
    final floating = FloatingChrome.of(context);
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final hasHeader =
        title != null ||
        subtitle != null ||
        onBack != null ||
        actions.isNotEmpty;

    // Header, tabs and body share the same padding and width cap, so the
    // title lines up with the content at every width.
    final header = hasHeader
        ? Padding(
            padding: EdgeInsets.fromLTRB(
              pad.left,
              layout.isShort || layout.isCompact ? Tokens.s8 : Tokens.s16,
              pad.right,
              Tokens.s8,
            ),
            child: ReadableWidth(
              maxWidth: maxWidth,
              child: PageHeader(
                title: title,
                subtitle: subtitle,
                onBack: onBack,
                actions: actions,
              ),
            ),
          )
        : null;
    final tabs = bottom == null
        ? null
        : Padding(
            padding: EdgeInsets.only(left: pad.left, right: pad.right),
            child: ReadableWidth(maxWidth: maxWidth, child: bottom!),
          );

    final Widget content = scrollable
        ? SingleChildScrollView(
            controller: controller,
            padding: pad.copyWith(bottom: pad.bottom + floating),
            // The frame already ends the scroll with the gap.
            child: ReadableWidth(
              maxWidth: maxWidth,
              child: PageEnd(inset: 0, floating: floating, child: body),
            ),
          )
        // The body takes [ScrollRoom.width] of the right margin: what
        // scrolls in it runs to the margin and keeps the room in its own
        // padding, so its bar falls in the margin; the rest keeps it with
        // [ScrollRoom.fixed]. The content stays where it was.
        : Padding(
            padding: pad.copyWith(bottom: 0, right: pad.right - room),
            child: ReadableWidth(
              maxWidth: maxWidth + room,
              fillHeight: true,
              child: ScrollRoom(
                right: room,
                child: PageEnd(
                  inset: pad.bottom + floating,
                  floating: floating,
                  child: body,
                ),
              ),
            ),
          );

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(bottom: keyboard),
        // Read below the SafeArea, so its insets stay consumed.
        child: Builder(
          builder: (inner) => MediaQuery.removeViewInsets(
            context: inner,
            removeBottom: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ?header,
                ?tabs,
                Expanded(child: content),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// How far the last item of a page body ends above the bottom edge of the
/// page: the gutter, set by the [PageFrame] around the body, plus any
/// [FloatingChrome] over the foot of the page. Scroll views at the foot of
/// a body end with [padding], so at the end of the scroll the last card or
/// row sits the gutter above the stage panel edge (or the mini-player on a
/// phone) instead of against it or under it, and the view itself still
/// runs to the edge, under the floating chrome.
///
/// ```dart
/// ListView(padding: PageEnd.padding(context), children: rows)
/// ```
class PageEnd extends InheritedWidget {
  const PageEnd({
    super.key,
    required this.inset,
    this.floating = 0,
    required super.child,
  });

  /// The gap under the last item, the [floating] chrome included.
  final double inset;

  /// How much of [inset] is chrome floating over the foot of the page,
  /// which hides what scrolls under it.
  final double floating;

  /// The gap under the last item of the body around [context]: the one
  /// its [PageFrame] sets, else the gutter of the window plus the
  /// [FloatingChrome].
  static double of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PageEnd>()?.inset ??
      context.layout.gutter + FloatingChrome.of(context);

  /// The height of the chrome floating over the foot of the body around
  /// [context], which [of] already clears.
  static double floatingOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PageEnd>()?.floating ??
      FloatingChrome.of(context);

  /// The padding of a scroll view at the foot of a page body: [of] at the
  /// bottom, plus [top] above the first item.
  static EdgeInsets padding(BuildContext context, {double top = 0}) =>
      EdgeInsets.only(
        top: top,
        right: ScrollRoom.of(context),
        bottom: of(context),
      );

  /// The padding of content centred in a page body: the gap of [of] at
  /// both ends, the bottom one clear of the floating chrome, so the
  /// content centres in the part of the page left visible.
  static EdgeInsets centred(BuildContext context) => EdgeInsets.only(
    top: of(context) - floatingOf(context),
    right: ScrollRoom.of(context),
    bottom: of(context),
  );

  @override
  bool updateShouldNotify(PageEnd old) =>
      old.inset != inset || old.floating != floating;
}

/// The height of chrome that floats over the foot of the pages below
/// (the phone mini-player): the page content runs on under it, and a
/// [PageFrame] ends its body that far higher, so nothing stays hidden
/// behind it at the end of a scroll. Zero without one.
class FloatingChrome extends InheritedWidget {
  const FloatingChrome({super.key, required this.height, required super.child});

  final double height;

  static double of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<FloatingChrome>()?.height ?? 0;

  @override
  bool updateShouldNotify(FloatingChrome old) => old.height != height;
}

/// The header row of a [PageFrame]: back chevron, title and actions, at
/// least one tap target tall, and an optional [subtitle] under the title,
/// starting where the title starts. Usable on its own above custom bodies.
class PageHeader extends StatelessWidget {
  const PageHeader({
    super.key,
    this.title,
    this.subtitle,
    this.onBack,
    this.actions = const [],
  });

  final String? title;
  final String? subtitle;
  final VoidCallback? onBack;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final layout = context.layout;
    // Large, bold titles: 28 on wide windows, 24 on phones, 22 on low
    // windows.
    final style = layout.isShort
        ? Tokens.title.copyWith(fontSize: 22, height: 28 / 22)
        : layout.isCompact
        ? Tokens.title.copyWith(fontSize: 24, height: 32 / 24)
        : Tokens.title;
    final row = ConstrainedBox(
      constraints: BoxConstraints(minHeight: layout.minTap),
      child: Row(
        children: [
          if (onBack != null) ...[
            IconButton(
              onPressed: onBack,
              tooltip: 'Back',
              icon: GlyphIcon(Glyphs.back, size: 20, color: Tokens.fg),
            ),
            const SizedBox(width: Tokens.s8),
          ],
          if (title != null)
            Expanded(
              child: Semantics(
                header: true,
                child: Text(
                  title!,
                  style: style,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            )
          else
            const Spacer(),
          ...actions,
        ],
      ),
    );
    final subtitle = this.subtitle;
    if (subtitle == null) return row;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        row,
        Padding(
          // The back chevron is one tap target wide (the theme's button
          // size); the caption starts under the title, past it.
          padding: EdgeInsetsDirectional.only(
            start: onBack != null ? layout.minTap + Tokens.s8 : 0,
            bottom: Tokens.s4,
          ),
          child: Text(
            subtitle,
            style: Tokens.caption,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }
}

/// The strip at the right of an area that belongs to the scroll bars of
/// what scrolls in it ([Tokens.scrollGutter] at most): a [PageFrame] body,
/// the list side of a [TwoPane]. The area is that much wider than its
/// content: a scroll view in it runs to its right edge and keeps [right]
/// in its own padding ([PageEnd.padding] adds it), so its bar runs in the
/// margin beside the content and never over it; anything that does not
/// scroll keeps the strip with [ScrollRoom.fixed]. Zero outside one.
class ScrollRoom extends InheritedWidget {
  const ScrollRoom({super.key, required this.right, required super.child});

  /// The width of the strip.
  final double right;

  /// The strip at the right of the area around [context].
  static double of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ScrollRoom>()?.right ?? 0;

  /// [child], content that does not scroll, kept off the strip; inside
  /// it the strip is spent.
  static Widget fixed({Key? key, required Widget child}) =>
      _ScrollRoomFixed(key: key, child: child);

  @override
  bool updateShouldNotify(ScrollRoom old) => old.right != right;
}

class _ScrollRoomFixed extends StatelessWidget {
  const _ScrollRoomFixed({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final right = ScrollRoom.of(context);
    if (right == 0) return child;
    return Padding(
      padding: EdgeInsets.only(right: right),
      child: ScrollRoom(right: 0, child: child),
    );
  }
}
