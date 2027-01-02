import 'package:material_ui/material_ui.dart';

import '../tokens.dart';

/// The separator the app's metadata strings used to join their parts
/// with. [MetaLine] and [metaSpan] split on it, so a string built with
/// `parts.join(metaSeparator)` reads as parts wherever it is drawn.
const String metaSeparator = ' · ';

/// [text] with its [metaSeparator]s said as commas: for a screen
/// reader's label, the clipboard, an export.
String metaSpoken(String text) => text.split(metaSeparator).join(', ');

/// Parts of one line of metadata ("ALAC", "44.1 kHz", "2 ch") set apart
/// by a short vertical hairline in the space between them, not by a dot:
/// the parts read as fields, as in a pro tool's info bar, and the line
/// keeps the text's own colour, at a lower contrast.
///
/// The text keeps its own flow: it wraps, clips or fades like a [Text] of
/// the same [style], [maxLines] and [overflow]. Screen readers hear the
/// parts joined with commas.
class MetaLine extends StatelessWidget {
  const MetaLine(
    this.parts, {
    super.key,
    this.style,
    this.maxLines = 1,
    this.overflow = TextOverflow.ellipsis,
    this.textAlign,
  });

  /// [text] split on [metaSeparator].
  MetaLine.text(
    String text, {
    Key? key,
    TextStyle? style,
    int? maxLines = 1,
    TextOverflow overflow = TextOverflow.ellipsis,
    TextAlign? textAlign,
  }) : this(
         text.split(metaSeparator),
         key: key,
         style: style,
         maxLines: maxLines,
         overflow: overflow,
         textAlign: textAlign,
       );

  final List<String> parts;
  final TextStyle? style;
  final int? maxLines;
  final TextOverflow overflow;
  final TextAlign? textAlign;

  @override
  Widget build(BuildContext context) {
    final shown = [
      for (final p in parts)
        if (p.trim().isNotEmpty) p.trim(),
    ];
    final style = DefaultTextStyle.of(context).style.merge(this.style);
    return Semantics(
      label: shown.join(', '),
      excludeSemantics: true,
      child: Text.rich(
        metaSpan(shown, style: style),
        maxLines: maxLines,
        overflow: overflow,
        textAlign: textAlign,
        style: style,
      ),
    );
  }
}

/// [parts] as one span, a [MetaRule] between each two. [style] sizes and
/// colours the rule (the text's own).
InlineSpan metaSpan(List<String> parts, {TextStyle? style}) {
  final children = <InlineSpan>[];
  for (final (i, p) in parts.indexed) {
    if (i > 0) {
      children.add(
        WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: MetaRule(style: style),
        ),
      );
    }
    children.add(TextSpan(text: p));
  }
  return TextSpan(style: style, children: children);
}

/// The hairline between two parts of a [MetaLine]: 1 wide, two thirds of
/// the type's size tall, the text's colour at a third, with
/// [Tokens.s8] on each side.
class MetaRule extends StatelessWidget {
  const MetaRule({super.key, this.style});

  final TextStyle? style;

  /// The room on each side of the rule.
  static const double space = Tokens.s8;

  @override
  Widget build(BuildContext context) {
    final s = DefaultTextStyle.of(context).style.merge(style);
    final size = (s.fontSize ?? 14) * MediaQuery.textScalerOf(context).scale(1);
    final color = (s.color ?? Tokens.fgDim).withValues(alpha: 0.35);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: space),
      child: SizedBox(
        width: 1,
        height: (size * 0.75).roundToDouble(),
        child: ColoredBox(color: color),
      ),
    );
  }
}
