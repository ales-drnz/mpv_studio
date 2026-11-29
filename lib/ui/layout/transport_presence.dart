import 'package:flutter/widgets.dart';

/// Says whether the shell shows its transport bar under the page: a page
/// with its own transport (Now Playing) then keeps only what the bar
/// lacks, so the controls stay in one place on every section. False where
/// none is set (a page on its own, in a test).
class TransportPresence extends InheritedWidget {
  const TransportPresence({
    super.key,
    required this.barShown,
    required super.child,
  });

  final bool barShown;

  static bool of(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<TransportPresence>()
          ?.barShown ??
      false;

  @override
  bool updateShouldNotify(TransportPresence oldWidget) =>
      barShown != oldWidget.barShown;
}
