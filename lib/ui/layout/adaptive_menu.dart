import '../studio_icon.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../tokens.dart';
import '../widgets/pill_menu_item.dart';
import 'layout_scope.dart';
import '../widgets/meta_line.dart';

/// One entry of [showStudioMenu].
@immutable
class StudioMenuItem<T> {
  const StudioMenuItem({
    required this.value,
    required this.label,
    this.icon,
    this.enabled = true,
    this.destructive = false,
  });

  final T value;
  final String label;
  final IconData? icon;
  final bool enabled;

  /// Marked with a red icon (remove, delete, clear); the label keeps the
  /// menu's text tone, as red text would not reach 4.5:1 on the menu.
  final bool destructive;
}

/// Opens a menu of [items] and returns the picked value (null when
/// dismissed): a popup anchored where it was asked for, never a bottom
/// sheet. [position] is the global position of the click or the long
/// press; without one the menu opens under the widget of [context] (a
/// "more" button, a focused row). [title] heads the menu when the opener
/// does not say what it is about (a long press on a row). Touch gets the
/// full tap target per item.
Future<T?> showStudioMenu<T>(
  BuildContext context, {
  required List<StudioMenuItem<T>> items,
  Offset? position,
  String? title,
}) {
  final layout = context.layout;
  // On the root navigator: its barrier covers the
  // whole window, the mini-player and the tab bar too, so a tap there
  // closes the menu instead of switching section under it.
  final overlay =
      Overlay.of(context, rootOverlay: true).context.findRenderObject()!
          as RenderBox;
  final Rect anchor;
  if (position != null) {
    final at = overlay.globalToLocal(position);
    anchor = Rect.fromLTWH(at.dx, at.dy, 0, 0);
  } else {
    final box = context.findRenderObject() as RenderBox?;
    if (box != null && box.hasSize && box.attached) {
      final topLeft = box.localToGlobal(Offset.zero, ancestor: overlay);
      final bottomLeft = topLeft + Offset(0, box.size.height);
      anchor = Rect.fromLTWH(bottomLeft.dx, bottomLeft.dy, 0, 0);
    } else {
      final centre = overlay.size.center(Offset.zero);
      anchor = Rect.fromLTWH(centre.dx, centre.dy, 0, 0);
    }
  }
  // Taller than the window (less the menu's 8 px margins, and a line
  // for the title), the list scrolls: then its right inset is the scroll
  // bar's gutter.
  final scrolls =
      (items.length + (title == null ? 0 : 1)) * layout.minTap + 2 * Tokens.s4 >
      overlay.size.height - 16 - MediaQuery.paddingOf(context).vertical;
  return showMenu<T>(
    context: context,
    useRootNavigator: true,
    position: RelativeRect.fromRect(anchor, Offset.zero & overlay.size),
    // The tonal step: it stands off the rows and cards under it in both
    // themes, and its own text (onTonal) reads 8.5:1 or more.
    color: Tokens.tonal,
    surfaceTintColor: Colors.transparent,
    elevation: 0,
    shape: Tokens.shape(Tokens.rLg),
    clipBehavior: Clip.antiAlias,
    // The items are pills inset from the menu's edge, as the dropdown's
    // are: their hover never meets the menu's corners.
    menuPadding: EdgeInsets.fromLTRB(
      Tokens.s4,
      Tokens.s4,
      scrolls ? Tokens.scrollGutter : Tokens.s4,
      Tokens.s4,
    ),
    items: [
      if (title != null) _MenuTitle<T>(title),
      for (final item in items)
        PillMenuItem<T>(
          value: item.value,
          enabled: item.enabled,
          height: layout.minTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: Tokens.s12),
            child: _MenuRow(item: item),
          ),
        ),
    ],
  );
}

class _MenuRow<T> extends StatelessWidget {
  const _MenuRow({required this.item});

  final StudioMenuItem<T> item;

  @override
  Widget build(BuildContext context) {
    final color = item.enabled ? Tokens.onTonal : Tokens.fgFaint;
    return Row(
      children: [
        if (item.icon != null) ...[
          StudioIcon(
            item.icon,
            size: 18,
            color: !item.enabled
                ? Tokens.fgFaint
                : item.destructive
                ? Tokens.red
                : Tokens.fgDim,
          ),
          const SizedBox(width: Tokens.s12),
        ],
        Flexible(
          child: Text(
            item.label,
            style: Tokens.body.copyWith(color: color),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }
}

/// Gives [child] a context menu: right-click on pointer devices, long
/// press everywhere, and the Menu key or Shift+F10 on a focused child. [items] is called when the menu opens, and
/// [onSelected] gets the picked value.
class StudioMenuRegion<T> extends StatelessWidget {
  const StudioMenuRegion({
    super.key,
    required this.items,
    required this.onSelected,
    this.title,
    required this.child,
  });

  final List<StudioMenuItem<T>> Function() items;
  final ValueChanged<T> onSelected;

  /// Heads the menu, when the opener does not say what it is about.
  final String? title;

  final Widget child;

  Future<void> _open(BuildContext context, Offset position) async {
    final picked = await showStudioMenu<T>(
      context,
      items: items(),
      position: position,
      title: title,
    );
    if (picked != null) onSelected(picked);
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: (node, event) {
        if (event is! KeyDownEvent) return KeyEventResult.ignored;
        final key = event.logicalKey;
        final menuKey =
            key == LogicalKeyboardKey.contextMenu ||
            (key == LogicalKeyboardKey.f10 &&
                HardwareKeyboard.instance.isShiftPressed);
        if (!menuKey) return KeyEventResult.ignored;
        // Under the region's middle, as a right-click there would.
        final box = context.findRenderObject() as RenderBox?;
        final at = box == null || !box.hasSize
            ? Offset.zero
            : box.localToGlobal(box.size.center(Offset.zero));
        _open(context, at);
        return KeyEventResult.handled;
      },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onSecondaryTapUp: (d) => _open(context, d.globalPosition),
        onLongPressStart: (d) => _open(context, d.globalPosition),
        child: child,
      ),
    );
  }
}

/// The heading of a menu: a label, nothing to tap.
class _MenuTitle<T> extends PopupMenuEntry<T> {
  const _MenuTitle(this.title);

  final String title;

  @override
  double get height => Tokens.s32;

  @override
  bool represents(T? value) => false;

  @override
  State<_MenuTitle<T>> createState() => _MenuTitleState<T>();
}

class _MenuTitleState<T> extends State<_MenuTitle<T>> {
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(
      Tokens.s16,
      Tokens.s8,
      Tokens.s16,
      Tokens.s4,
    ),
    child: Semantics(
      header: true,
      child: MetaLine.text(
        widget.title,
        style: Tokens.labelLg,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    ),
  );
}
