import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../motion.dart';
import '../tokens.dart';

/// Opens and closes a [StudioPopover]. One controller per popover.
class StudioPopoverController extends ChangeNotifier {
  bool _open = false;

  /// Whether the popover is open (or opening).
  bool get isOpen => _open;

  void open() => _set(true);
  void close() => _set(false);
  void toggle() => _set(!_open);

  void _set(bool open) {
    if (open == _open) return;
    _open = open;
    notifyListeners();
  }
}

/// A non-modal panel anchored to its trigger: the app's replacement for
/// small dialogs (speed and pitch, a chart's options, a chip's choices).
///
/// [child] is the trigger, usually a button whose `onPressed` calls
/// [StudioPopoverController.toggle]. [builder] builds the content, which
/// sits on the chrome surface with a hairline, no shadow, at most
/// [maxWidth] wide, below the trigger, or above it when there is no room
/// below; it scrolls when taller than the window. The rest of the app
/// stays live: there is no barrier.
///
/// It closes on Escape, on a tap outside it and its trigger, and when the
/// controller closes it; focus moves into it as it opens and back to
/// where it was as it closes. It fades and grows in on an effects spring,
/// at once with reduced motion.
class StudioPopover extends StatefulWidget {
  const StudioPopover({
    super.key,
    required this.controller,
    required this.builder,
    required this.child,
    this.maxWidth = 360,
    this.semanticLabel,
    this.preferAbove = false,
    this.padding = const EdgeInsets.all(Tokens.s16),
  });

  final StudioPopoverController controller;
  final WidgetBuilder builder;
  final Widget child;
  final double maxWidth;

  /// What a screen reader calls the panel ("Speed and pitch").
  final String? semanticLabel;

  /// Opens above the trigger when it fits there (a control at the bottom
  /// of the window, like the transport bar's).
  final bool preferAbove;

  final EdgeInsetsGeometry padding;

  /// The space between the trigger and the panel, and the least space
  /// between the panel and the window's edges.
  static const double gap = Tokens.s8;

  @override
  State<StudioPopover> createState() => _StudioPopoverState();
}

class _StudioPopoverState extends State<StudioPopover>
    with SingleTickerProviderStateMixin {
  final _portal = OverlayPortalController();
  final _scope = FocusScopeNode(debugLabel: 'StudioPopover');
  late final AnimationController _anim = AnimationController(vsync: this);
  FocusNode? _returnFocus;
  ScrollPosition? _scroll;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_sync);
    if (widget.controller.isOpen) {
      SchedulerBinding.instance.addPostFrameCallback((_) => _sync());
    }
  }

  @override
  void didUpdateWidget(StudioPopover oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_sync);
      widget.controller.addListener(_sync);
      _sync();
    }
  }

  @override
  void dispose() {
    _scroll?.removeListener(_onScroll);
    widget.controller.removeListener(_sync);
    _anim.dispose();
    _scope.dispose();
    super.dispose();
  }

  void _sync() {
    if (!mounted) return;
    if (widget.controller.isOpen) {
      _show();
    } else {
      _hide();
    }
  }

  void _show() {
    if (!_portal.isShowing) _portal.show();
    // Also when reopened during the close: the panel is still showing
    // then, but the focus has already gone back.
    if (!_scope.hasFocus) {
      _returnFocus ??= FocusManager.instance.primaryFocus;
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !widget.controller.isOpen || _scope.hasFocus) return;
        // Into the panel: the control that had focus there last time,
        // else its first control, else the panel itself.
        if (_scope.focusedChild != null || !_scope.nextFocus()) {
          _scope.requestFocus();
        }
      });
    }
    // The panel stays where it opened: when its trigger scrolls, it
    // closes rather than float away from it.
    if (_scroll == null) {
      _scroll = Scrollable.maybeOf(context)?.position;
      _scroll?.addListener(_onScroll);
    }
    StudioSprings.animate(
      context,
      _anim,
      1,
      StudioSprings.effects(SpringSpeed.fast),
    );
  }

  void _onScroll() => widget.controller.close();

  void _hide() {
    _scroll?.removeListener(_onScroll);
    _scroll = null;
    if (!_portal.isShowing) return;
    final hadFocus = _scope.hasFocus;
    StudioSprings.animate(
      context,
      _anim,
      0,
      StudioSprings.effects(SpringSpeed.fast),
    ).whenCompleteOrCancel(() {
      if (!mounted || widget.controller.isOpen) return;
      _portal.hide();
    });
    if (hadFocus) {
      final back = _returnFocus;
      // A scope (the page itself had focus) would hand the focus straight
      // back to its last child, the closing panel: step out instead.
      if (back != null &&
          back is! FocusScopeNode &&
          back.context != null &&
          back.canRequestFocus) {
        back.requestFocus();
      } else {
        _scope.unfocus(disposition: UnfocusDisposition.previouslyFocusedChild);
      }
    }
    _returnFocus = null;
  }

  Widget _overlay(BuildContext context, OverlayChildLayoutInfo info) {
    if (info.childPaintTransform.determinant() == 0) {
      return const SizedBox.shrink();
    }
    final anchor = MatrixUtils.transformRect(
      info.childPaintTransform,
      Offset.zero & info.childSize,
    );
    final panel = TapRegion(
      groupId: this,
      onTapOutside: (_) => widget.controller.close(),
      // Escape is bound here, in the panel: the app's own binding sits
      // at the root, after whatever the page does with the key.
      child: Shortcuts(
        shortcuts: const {
          SingleActivator(LogicalKeyboardKey.escape): DismissIntent(),
        },
        child: Actions(
          actions: {
            DismissIntent: CallbackAction<DismissIntent>(
              onInvoke: (_) {
                widget.controller.close();
                return null;
              },
            ),
          },
          child: FocusScope(
            node: _scope,
            child: Semantics(
              container: true,
              explicitChildNodes: true,
              label: widget.semanticLabel,
              child: FadeTransition(
                opacity: _anim,
                child: ScaleTransition(
                  scale: Tween<double>(begin: 0.94, end: 1).animate(_anim),
                  child: Material(
                    color: Tokens.surface2,
                    shape: Tokens.shape(
                      Tokens.rMd,
                      side: BorderSide(color: Tokens.line2),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: SingleChildScrollView(
                      padding: widget.padding,
                      child: widget.builder(context),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    return Positioned.fill(
      bottom: MediaQuery.maybeViewInsetsOf(context)?.bottom ?? 0,
      child: CustomSingleChildLayout(
        delegate: PopoverLayout(
          anchor: anchor,
          maxWidth: widget.maxWidth,
          preferAbove: widget.preferAbove,
        ),
        child: panel,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return OverlayPortal.overlayChildLayoutBuilder(
      controller: _portal,
      overlayChildBuilder: _overlay,
      child: TapRegion(groupId: this, child: widget.child),
    );
  }
}

/// Places a popover next to [anchor] (in the overlay's coordinates):
/// below it, or above when it fits only there (or [preferAbove] and it
/// fits there), centred on it and kept [StudioPopover.gap] inside the
/// overlay.
@visibleForTesting
class PopoverLayout extends SingleChildLayoutDelegate {
  PopoverLayout({
    required this.anchor,
    required this.maxWidth,
    this.preferAbove = false,
  });

  final Rect anchor;
  final double maxWidth;
  final bool preferAbove;

  static const double _gap = StudioPopover.gap;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    return BoxConstraints(
      maxWidth: math.max(
        0,
        math.min(maxWidth, constraints.maxWidth - 2 * _gap),
      ),
      maxHeight: math.max(
        0,
        math.max(
              anchor.top - _gap,
              constraints.maxHeight - anchor.bottom - _gap,
            ) -
            _gap,
      ),
    );
  }

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final below = anchor.bottom + _gap;
    final above = anchor.top - _gap - childSize.height;
    final fitsBelow = below + childSize.height <= size.height - _gap;
    final fitsAbove = above >= _gap;
    final useAbove = preferAbove
        ? fitsAbove || !fitsBelow && anchor.top > size.height - anchor.bottom
        : !fitsBelow && (fitsAbove || anchor.top > size.height - anchor.bottom);
    final y = (useAbove ? above : below).clamp(
      _gap,
      math.max<double>(_gap, size.height - _gap - childSize.height),
    );
    final x = (anchor.center.dx - childSize.width / 2).clamp(
      _gap,
      math.max<double>(_gap, size.width - _gap - childSize.width),
    );
    return Offset(x, y);
  }

  @override
  bool shouldRelayout(PopoverLayout oldDelegate) =>
      anchor != oldDelegate.anchor ||
      maxWidth != oldDelegate.maxWidth ||
      preferAbove != oldDelegate.preferAbove;
}
