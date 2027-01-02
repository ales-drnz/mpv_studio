import 'package:material_ui/material_ui.dart';

import '../ui/tokens.dart';

/// The count of a sidebar item (the queue's length): mono, faint.
class SidebarCount extends StatelessWidget {
  const SidebarCount(this.count, {super.key});

  final int count;

  @override
  Widget build(BuildContext context) => Text(
    '$count',
    style: Tokens.numeric.copyWith(fontSize: 11.5, color: Tokens.fgFaint),
  );
}

/// The dot of a sidebar item that is changed from its default (Effects
/// with stages on): amber, 6 wide.
class SidebarDot extends StatelessWidget {
  const SidebarDot({super.key, this.tooltip});

  final String? tooltip;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: tooltip ?? '',
    child: Container(
      width: 6,
      height: 6,
      decoration: BoxDecoration(color: Tokens.amber, shape: BoxShape.circle),
    ),
  );
}

/// The badge of a sidebar item that has news (new errors in the Console):
/// an amber pill with the number.
class SidebarBadge extends StatelessWidget {
  const SidebarBadge(this.count, {super.key});

  final int count;

  @override
  Widget build(BuildContext context) {
    final large = LargeBadges.of(context);
    return Container(
      constraints: BoxConstraints(minWidth: large ? 22 : 20),
      height: large ? 22 : 18,
      padding: EdgeInsets.symmetric(horizontal: large ? 8 : 6),
      decoration: ShapeDecoration(color: Tokens.amber, shape: Tokens.pill),
      alignment: Alignment.center,
      child: Text(
        '$count',
        style: Tokens.numeric.copyWith(
          fontSize: large ? 12 : 11,
          fontWeight: FontWeight.w600,
          color: Tokens.onAccent,
        ),
      ),
    );
  }
}

/// Draws the [SidebarBadge]s under it at the phone's More size: 22 high,
/// 12 figures.
class LargeBadges extends InheritedWidget {
  const LargeBadges({super.key, required super.child});

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<LargeBadges>() != null;

  @override
  bool updateShouldNotify(LargeBadges old) => false;
}
