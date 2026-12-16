import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_studio/ui/widgets/meta_line.dart';

/// The button of type [T] that shows [text]. Unlike
/// `find.widgetWithText(T, text)`, it also finds subtypes of [T]: before
/// Flutter 3.41, `FilledButton.icon` and the other `.icon` constructors
/// build private subclasses, which an exact type match misses.
Finder buttonWithText<T extends Widget>(String text) =>
    find.ancestor(of: find.text(text), matching: find.bySubtype<T>());

/// The line of metadata that shows [parts] set apart: a [MetaLine], or a
/// `monoText` of them (a [Text.rich] that says them with commas).
Finder findMeta(List<String> parts) {
  final spoken = parts.join(', ');
  return find.byWidgetPredicate(
    (w) =>
        (w is MetaLine &&
            [
                  for (final p in w.parts)
                    if (p.trim().isNotEmpty) p.trim(),
                ].join(', ') ==
                spoken) ||
        (w is Text && w.textSpan != null && w.semanticsLabel == spoken),
    description: 'metadata "$spoken"',
  );
}
