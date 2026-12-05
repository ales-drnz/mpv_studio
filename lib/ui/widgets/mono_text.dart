import 'package:flutter/widgets.dart';

import '../glyphs.dart';

/// [text] in a mono style, with the arrows Roboto Mono lacks (→ ↵)
/// drawn as glyphs.
Widget monoText(
  String text, {
  required TextStyle style,
  int? maxLines,
  TextAlign? textAlign,
  TextOverflow? overflow,
}) {
  const drawn = {
    '→': Glyphs.arrowRight,
    '↵': Glyphs.enterKey,
    '⇧': Glyphs.shiftKey,
  };
  if (!text.contains(RegExp('[→↵⇧]'))) {
    return Text(
      text,
      style: style,
      maxLines: maxLines,
      textAlign: textAlign,
      overflow: overflow,
    );
  }
  final size = style.fontSize ?? 12;
  final spans = <InlineSpan>[];
  var run = StringBuffer();
  for (final ch in text.characters) {
    final g = drawn[ch];
    if (g == null) {
      run.write(ch);
      continue;
    }
    if (run.isNotEmpty) spans.add(TextSpan(text: run.toString()));
    run = StringBuffer();
    spans.add(
      WidgetSpan(
        alignment: PlaceholderAlignment.middle,
        child: GlyphIcon(g, size: size, color: style.color),
      ),
    );
  }
  if (run.isNotEmpty) spans.add(TextSpan(text: run.toString()));
  return Text.rich(
    TextSpan(children: spans),
    style: style,
    maxLines: maxLines,
    textAlign: textAlign,
    overflow: overflow,
    semanticsLabel: text,
  );
}
