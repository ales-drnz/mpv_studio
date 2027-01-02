import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_studio/ui/tokens.dart';

/// Every scroll bar on screen that can show (its scrollable has
/// somewhere to go) runs in the [Tokens.scrollGutter] its area leaves
/// free: nothing painted inside the scrollable (a card, a row's fill or
/// hover, a pill, a field, text, an icon) reaches into the last 12 px
/// along the bar's edge, the right one for a vertical bar, the bottom one
/// for a horizontal one.
///
/// Walks the render tree under each bar's viewport the way semantics
/// does (so only what is shown counts: no offstage page, no hidden stack
/// child, no list item outside the viewport) but into what semantics
/// leaves out, clipped by the clips on the way, and stops at the first thing that paints: a decoration, a
/// coloured box, a physical model, a custom painter, an image, the glyphs
/// of a text (not its box), or an ink response (its hover fills it).
///
/// Left out on purpose:
/// - hairlines (a 1 or 2 px line across a list, a divider between
///   groups): a separator running the whole width is meant to, and the
///   thumb crossing it reads as nothing;
/// - another scroll bar's painter (a scrollable inside the content): its
///   own bar is checked on its own;
/// - what is laid out full bleed on purpose, past the content to the
///   page's edges: Now Playing's spectrum (`_Bleed`), a backdrop at the
///   foot of the page that the thumb crosses like a picture.
///
/// Returns one line per offending surface, empty when all is well.
List<String> scrollGutterViolations(WidgetTester tester) {
  final view = tester.view;
  final screen = Offset.zero & (view.physicalSize / view.devicePixelRatio);
  final out = <String>[];
  final seen = <ScrollPosition>{};
  for (final bar
      in find.byWidgetPredicate((w) => w is RawScrollbar).evaluate()) {
    final controller = (bar.widget as RawScrollbar).controller;
    if (controller == null || !controller.hasClients) continue;
    final barBox = bar.findRenderObject();
    if (barBox is! RenderBox || !barBox.attached || !barBox.hasSize) continue;
    // Only the part of the bar's area that shows: inside the screen and
    // every scrollable it scrolls in (a table scrolled across keeps its
    // rows' bar past the edge until it is scrolled to it).
    final whole = _global(barBox);
    var barRect = whole.intersect(screen);
    for (RenderObject? up = barBox.parent; up != null; up = up.parent) {
      if (up is RenderAbstractViewport) {
        barRect = barRect.intersect(_global(up as RenderBox));
      }
    }
    if (barRect.width <= 0 || barRect.height <= 0) continue;
    for (final position in controller.positions) {
      if (!seen.add(position)) continue;
      if (!position.hasContentDimensions || position.maxScrollExtent <= 0) {
        continue;
      }
      final scrollable = (position.context as State).context as Element;
      final viewport = _viewportUnder(scrollable);
      if (viewport == null) continue;
      final vertical = position.axis == Axis.vertical;
      final edge = vertical
          ? whole.right - Tokens.scrollGutter
          : whole.bottom - Tokens.scrollGutter;
      // The gutter the thumb runs in must show, or there is no bar to
      // clash with.
      final gutter = vertical
          ? Rect.fromLTRB(edge, whole.top, whole.right, whole.bottom)
          : Rect.fromLTRB(whole.left, edge, whole.right, whole.bottom);
      final shown = gutter.intersect(barRect);
      if (shown.width <= 0.5 || shown.height <= 0.5) continue;
      final inks = <RenderObject>{};
      void findInks(Element e) {
        if (e.widget is InkResponse) {
          final r = e.findRenderObject();
          if (r != null) inks.add(r);
        }
        e.visitChildren(findInks);
      }

      scrollable.visitChildren(findInks);
      final viewportBox = viewport as RenderBox;
      final clip = _global(viewportBox).intersect(barRect);
      if (clip.width <= 0 || clip.height <= 0) continue;

      var count = 0;
      var worst = edge;
      RenderObject? first;
      void report(RenderObject node, Rect painted) {
        count++;
        first ??= node;
        final past = vertical ? painted.right : painted.bottom;
        if (past > worst) worst = past;
      }

      void walk(RenderObject node, Rect clip) {
        if (_fullBleed(node)) return;
        if (node is RenderBox) {
          if (!node.hasSize) return;
          final rect = _global(node);
          final painted = _painted(node, rect, inks);
          if (painted != null) {
            final shown = painted.intersect(clip);
            if (shown.width > 0 && shown.height > 0) {
              final past = vertical ? shown.right : shown.bottom;
              if (past > edge + 0.5) report(node, shown);
            }
            return;
          }
          if (_clips(node)) clip = clip.intersect(rect);
          if (clip.width <= 0 || clip.height <= 0) return;
        }
        _visitShown(node, (child) => walk(child, clip));
      }

      _visitShown(viewport, (child) => walk(child, clip));
      if (first != null) {
        out.add(
          '${_where(scrollable)}: $count surface(s) reach '
          '${worst.toStringAsFixed(1)}, past the gutter at '
          '${edge.toStringAsFixed(1)}, the first ${_describe(first!)}',
        );
      }
    }
  }
  return out;
}

/// Fails when [scrollGutterViolations] finds anything.
void expectScrollGutter(WidgetTester tester, {String? reason}) {
  final found = scrollGutterViolations(tester);
  expect(
    found,
    isEmpty,
    reason: [
      ?reason,
      'content under a scroll bar:\n${found.join('\n')}',
    ].join(': '),
  );
}

/// The children of [node] that show: as semantics walks them (no
/// offstage child, no hidden stack child, no list item out of the
/// viewport, nothing transparent), but through the nodes that only leave
/// their children out of the semantics tree, which still paint them.
void _visitShown(RenderObject node, RenderObjectVisitor visitor) {
  if (node is RenderSemanticsAnnotations ||
      node is RenderExcludeSemantics ||
      node is RenderIgnorePointer ||
      node is RenderAbsorbPointer ||
      node is RenderBlockSemantics ||
      node is RenderMergeSemantics) {
    node.visitChildren(visitor);
  } else {
    node.visitChildrenForSemantics(visitor);
  }
}

Rect _global(RenderBox box) =>
    MatrixUtils.transformRect(box.getTransformTo(null), Offset.zero & box.size);

RenderAbstractViewport? _viewportUnder(Element scrollable) {
  RenderAbstractViewport? found;
  void visit(Element e) {
    if (found != null) return;
    if (e is RenderObjectElement && e.renderObject is RenderAbstractViewport) {
      found = e.renderObject as RenderAbstractViewport;
      return;
    }
    e.visitChildren(visit);
  }

  scrollable.visitChildren(visit);
  return found;
}

/// The global rect [node] paints, or null when it paints nothing itself
/// (a layout or semantics wrapper: look at its children).
Rect? _painted(RenderBox node, Rect rect, Set<RenderObject> inks) {
  if (inks.contains(node)) return rect;
  if (node is RenderParagraph) {
    final w = node.textSize.width;
    final rtl = node.textDirection == TextDirection.rtl;
    final align = node.textAlign;
    final atEnd =
        align == TextAlign.right ||
        (align == TextAlign.end && !rtl) ||
        (align == TextAlign.start && rtl);
    if (align == TextAlign.center) {
      return Rect.fromCenter(
        center: rect.center,
        width: w,
        height: rect.height,
      );
    }
    return atEnd
        ? Rect.fromLTRB(rect.right - w, rect.top, rect.right, rect.bottom)
        : Rect.fromLTRB(rect.left, rect.top, rect.left + w, rect.bottom);
  }
  if (_hairline(rect)) return null;
  if (node is RenderImage) return rect;
  if (node is RenderDecoratedBox) {
    return _paints(node.decoration) ? rect : null;
  }
  if (node is RenderPhysicalModel) return node.color.a > 0 ? rect : null;
  if (node is RenderPhysicalShape) return node.color.a > 0 ? rect : null;
  if (node is RenderCustomPaint) {
    final p = node.painter, f = node.foregroundPainter;
    final real = [p, f].where((x) => x != null && x is! ScrollbarPainter);
    return real.isEmpty ? null : rect;
  }
  final creator = node.debugCreator;
  if (creator is DebugCreator) {
    final w = creator.element.widget;
    if (w is ColoredBox && w.color.a > 0) return rect;
  }
  return null;
}

/// Whether [node] lays its child out full bleed on purpose (see
/// [scrollGutterViolations]).
bool _fullBleed(RenderObject node) {
  final creator = node.debugCreator;
  return creator is DebugCreator &&
      creator.element.widget.runtimeType.toString() == '_Bleed';
}

/// A separator: a line across, at most 2 px thick.
bool _hairline(Rect r) => r.height <= 2 || r.width <= 2;

bool _paints(Decoration d) {
  if (d is BoxDecoration) {
    return (d.color?.a ?? 0) > 0 ||
        d.border != null ||
        d.gradient != null ||
        d.image != null ||
        (d.boxShadow?.isNotEmpty ?? false);
  }
  if (d is ShapeDecoration) {
    final shape = d.shape;
    final side = shape is OutlinedBorder ? shape.side : BorderSide.none;
    return (d.color?.a ?? 0) > 0 ||
        d.gradient != null ||
        d.image != null ||
        (d.shadows?.isNotEmpty ?? false) ||
        side.style != BorderStyle.none;
  }
  return true;
}

bool _clips(RenderBox node) {
  if (node is RenderClipRect ||
      node is RenderClipRRect ||
      node is RenderClipOval ||
      node is RenderClipPath) {
    return true;
  }
  if (node is RenderViewportBase) return node.clipBehavior != Clip.none;
  if (node is RenderAbstractViewport) {
    return (node as dynamic).clipBehavior != Clip.none;
  }
  if (node is RenderStack) return node.clipBehavior != Clip.none;
  return false;
}

String _describe(RenderObject node) {
  final creator = node.debugCreator;
  if (creator is DebugCreator) {
    return creator.element.debugGetCreatorChain(4);
  }
  return node.runtimeType.toString();
}

/// The scrollable, and the widgets above it that are not plain layout,
/// enough to find it in the source.
String _where(Element scrollable) {
  const plain = {
    'Semantics',
    'Focus',
    'Padding',
    'Expanded',
    'Flexible',
    'Column',
    'Row',
    'Flex',
    'Stack',
    'Positioned',
    'KeyedSubtree',
    'TickerMode',
    'Offstage',
    'Builder',
    'LayoutBuilder',
    'ValueListenableBuilder',
    'ListenableBuilder',
    'AnimatedBuilder',
    'StreamBuilder',
    'MediaQuery',
    'ConstrainedBox',
    'SizedBox',
    'Container',
    'DecoratedBox',
    'ClipRRect',
    'ClipRect',
    'Material',
    'Align',
    'Center',
    'PrimaryScrollController',
    'NotificationListener',
    'RepaintBoundary',
    'Listener',
    'MouseRegion',
    'GestureDetector',
    'RawGestureDetector',
    'Actions',
    'Shortcuts',
    'FocusScope',
    'IgnorePointer',
    'AbsorbPointer',
    'Opacity',
    'FadeTransition',
    'AnimatedSwitcher',
    'Visibility',
    'ScrollConfiguration',
    'DefaultTextStyle',
    'IconTheme',
    'Theme',
    'AnimatedSize',
    'ColoredBox',
    'Scrollbar',
    'RawScrollbar',
    'Scrollable',
    'PopScope',
    'IndexedStack',
  };
  final chain = <String>[];
  scrollable.visitAncestorElements((e) {
    final w = e.widget;
    final name = w.runtimeType.toString().split('<').first;
    if (w.key is ValueKey) {
      chain.add('$name(${w.key})');
    } else if (!name.startsWith('_') && !plain.contains(name)) {
      chain.add(name);
    }
    return chain.length < 5;
  });
  return '${scrollable.widget.runtimeType} in ${chain.join(' < ')}';
}
