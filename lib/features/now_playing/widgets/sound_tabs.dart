import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../../../audio/output_view.dart';
import '../../../ui/tokens.dart';
import '../../../ui/widgets/button_group.dart' show connectedSegmentShape;
import '../../../ui/widgets/focus_ring.dart';

/// Which picture of the sound the card shows. Left and Right move the
/// pick while it has the focus.
class SoundTabs extends StatelessWidget {
  const SoundTabs({
    super.key,
    required this.selected,
    required this.onSelect,
    this.height = 26,
    this.fill = false,
  });

  final SoundView selected;
  final ValueChanged<SoundView> onSelect;
  final double height;

  /// Across the width it is given, the longer names wider.
  final bool fill;

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final step = switch (event.logicalKey) {
      LogicalKeyboardKey.arrowLeft => -1,
      LogicalKeyboardKey.arrowRight => 1,
      _ => 0,
    };
    if (step == 0) return KeyEventResult.ignored;
    final focused = FocusManager.instance.primaryFocus?.context
        ?.findAncestorWidgetOfExactType<_Tab>();
    final next = (focused?.view ?? selected).index + step;
    if (next >= 0 && next < SoundView.values.length) {
      onSelect(SoundView.values[next]);
      FocusManager.instance.primaryFocus?.focusInDirection(
        step < 0 ? TraversalDirection.left : TraversalDirection.right,
      );
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final last = SoundView.values.length - 1;
    return Semantics(
      container: true,
      label: 'What the meter shows',
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onKeyEvent: _onKey,
        child: Row(
          mainAxisSize: fill ? MainAxisSize.max : MainAxisSize.min,
          spacing: 2,
          children: [
            for (final (i, v) in SoundView.values.indexed)
              if (fill)
                Expanded(flex: v.label.length + 5, child: _tab(v, i, last))
              else
                _tab(v, i, last),
          ],
        ),
      ),
    );
  }

  Widget _tab(SoundView v, int i, int last) => _Tab(
    view: v,
    on: v == selected,
    first: i == 0,
    last: i == last,
    height: height,
    fill: fill,
    onTap: () => onSelect(v),
  );
}

class _Tab extends StatelessWidget {
  const _Tab({
    required this.view,
    required this.on,
    required this.first,
    required this.last,
    required this.height,
    required this.fill,
    required this.onTap,
  });

  final SoundView view;
  final bool on, first, last, fill;
  final double height;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final shape = connectedSegmentShape(
      first: first,
      last: last,
      outer: height / 2,
      inner: on ? 9 : 6,
    );
    return Semantics(
      button: true,
      selected: on,
      label: view.label,
      excludeSemantics: true,
      onTap: onTap,
      child: FocusRing(
        shape: shape,
        child: Material(
          color: on
              ? Tokens.accent
              : Tokens.palette.isDark
              ? Tokens.surface4
              : Tokens.surface3,
          shape: shape,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            customBorder: shape,
            child: SizedBox(
              height: height,
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: fill ? 3 : 11),
                child: Center(
                  widthFactor: 1,
                  // A large text scales down to its tab.
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      view.label,
                      maxLines: 1,
                      softWrap: false,
                      style: Tokens.label.copyWith(
                        fontSize: 12,
                        height: 1.2,
                        letterSpacing: 0,
                        fontWeight: FontWeight.w600,
                        color: on ? Tokens.onAccent : Tokens.fgDim,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
