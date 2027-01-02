import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// The tooltip that says [message], also one left out of the semantics:
/// `find.byTooltip` knows such a one only as the Tooltip of the Flutter
/// SDK, and would call one of material_ui missing.
Finder findTooltip(String message) => find.byWidgetPredicate(
  (w) =>
      w is Tooltip &&
      (w.message ?? w.richMessage?.toPlainText() ?? '') == message,
  description: 'tooltip "$message"',
);
