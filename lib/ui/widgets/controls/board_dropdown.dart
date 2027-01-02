import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../../glyphs.dart';
import '../../tokens.dart';
import '../focus_ring.dart';
import 'board_scope.dart';

/// One choice of a [BoardDropdown]: its label, a line under it, and its
/// value as mpv names it.
typedef BoardChoice<T> = ({T value, String label, String? detail, String? raw});

/// A dropdown as the board draws it: a 36 high field, and a menu anchored
/// to it, as wide, with two-line choices and mpv's value on the right; it
/// opens above when there is no room below.
class BoardDropdown<T> extends StatefulWidget {
  const BoardDropdown({
    super.key,
    required this.label,
    required this.value,
    required this.choices,
    required this.onPick,
    this.heading,
    this.hint,
    this.enabled = true,
  });

  final String label;
  final T? value;
  final List<BoardChoice<T>> choices;
  final ValueChanged<T> onPick;

  /// Over the choices ("Pick a rendition by bitrate").
  final String? heading;
  final String? hint;
  final bool enabled;

  @override
  State<BoardDropdown<T>> createState() => _BoardDropdownState<T>();
}

class _BoardDropdownState<T> extends State<BoardDropdown<T>> {
  final _menu = OverlayPortalController();
  final _link = LayerLink();
  int? _hover;

  void _toggle() =>
      setState(() => _menu.isShowing ? _menu.hide() : _menu.show());

  void _pick(T v) {
    _menu.hide();
    setState(() {});
    widget.onPick(v);
  }

  @override
  Widget build(BuildContext context) {
    final open = _menu.isShowing;
    final current = widget.choices
        .where((c) => c.value == widget.value)
        .firstOrNull;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(Tokens.rSm),
    );
    final field = Semantics(
      container: true,
      button: true,
      expanded: open,
      label: '${widget.label}: ${current?.label ?? widget.hint ?? ''}',
      excludeSemantics: true,
      onTap: widget.enabled ? _toggle : null,
      child: FocusRing(
        shape: shape,
        child: Material(
          color: open ? Tokens.selected : Tokens.surface3,
          shape: shape,
          child: InkWell(
            onTap: widget.enabled ? _toggle : null,
            customBorder: shape,
            child: Container(
              height: 36,
              padding: const EdgeInsets.only(left: 12, right: 10),
              child: Row(
                spacing: 8,
                children: [
                  Flexible(
                    child: Text(
                      current?.label ?? widget.hint ?? '',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Tokens.body.copyWith(
                        fontSize: 13.5,
                        color: current == null ? Tokens.fgFaint : Tokens.fg,
                      ),
                    ),
                  ),
                  GlyphIcon(
                    open ? Glyphs.chevronUp : Glyphs.chevronDown,
                    size: 18,
                    color: open ? Tokens.fg : Tokens.fgDim,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    return CompositedTransformTarget(
      link: _link,
      child: OverlayPortal(
        controller: _menu,
        overlayChildBuilder: (context) => _overlay(context),
        child: SizedBox(width: 320, child: field),
      ),
    );
  }

  Widget _overlay(BuildContext context) {
    final box = this.context.findRenderObject() as RenderBox?;
    // The floor: the bottom of the scrolling page, less what covers it.
    var floor = MediaQuery.sizeOf(context).height;
    final view = Scrollable.maybeOf(this.context)?.context.findRenderObject();
    if (view is RenderBox && view.hasSize) {
      floor = view.localToGlobal(Offset(0, view.size.height)).dy;
    }
    floor -= SettingsBoardRows.maybeOf(this.context)?.reservedBottom ?? 0;
    final below = box == null
        ? true
        : box.localToGlobal(Offset.zero).dy + 36 + 8 + _height < floor;
    return Stack(
      children: [
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTap: () => setState(_menu.hide),
          ),
        ),
        CompositedTransformFollower(
          link: _link,
          targetAnchor: below ? Alignment.bottomLeft : Alignment.topLeft,
          followerAnchor: below ? Alignment.topLeft : Alignment.bottomLeft,
          offset: Offset(0, below ? 4 : -4),
          child: CallbackShortcuts(
            bindings: {
              const SingleActivator(LogicalKeyboardKey.escape): () =>
                  setState(_menu.hide),
            },
            child: Focus(
              autofocus: true,
              child: Material(
                type: MaterialType.transparency,
                child: Container(
                  width: 320,
                  padding: const EdgeInsets.all(6),
                  decoration: ShapeDecoration(
                    color: Tokens.popover,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(Tokens.rMd),
                    ),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (widget.heading != null)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(10, 8, 10, 4),
                          child: Text(
                            widget.heading!,
                            style: Tokens.label.copyWith(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              letterSpacing: 0,
                              color: Tokens.fgFaint,
                            ),
                          ),
                        ),
                      for (final (i, c) in widget.choices.indexed) _item(i, c),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  double get _height =>
      12 +
      (widget.heading == null ? 0 : 28) +
      widget.choices.fold<double>(
        0,
        (h, c) => h + (c.detail == null ? 40 : 52),
      );

  Widget _item(int i, BoardChoice<T> c) {
    final selected = c.value == widget.value;
    return Semantics(
      container: true,
      button: true,
      selected: selected,
      label: c.label,
      excludeSemantics: true,
      onTap: () => _pick(c.value),
      child: MouseRegion(
        onEnter: (_) => setState(() => _hover = i),
        onExit: (_) => setState(() => _hover = null),
        child: GestureDetector(
          onTap: () => _pick(c.value),
          child: Container(
            constraints: const BoxConstraints(minHeight: 40),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: ShapeDecoration(
              color: selected
                  ? Tokens.accentWash
                  : _hover == i
                  ? Tokens.surface3
                  : Colors.transparent,
              shape: Tokens.shape(10),
            ),
            child: Row(
              spacing: 10,
              children: [
                SizedBox(
                  width: 24,
                  child: selected
                      ? GlyphIcon(Glyphs.check, size: 18, color: Tokens.fg)
                      : null,
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        c.label,
                        style: Tokens.body.copyWith(
                          fontSize: 13.5,
                          fontWeight: selected
                              ? FontWeight.w600
                              : FontWeight.w400,
                        ),
                      ),
                      if (c.detail != null)
                        Text(
                          c.detail!,
                          style: Tokens.body.copyWith(
                            fontSize: 12,
                            color: Tokens.fgFaint,
                          ),
                        ),
                    ],
                  ),
                ),
                if (c.raw != null)
                  Text(
                    c.raw!,
                    style: Tokens.numeric.copyWith(
                      fontSize: 11.5,
                      color: Tokens.fgFaint,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
