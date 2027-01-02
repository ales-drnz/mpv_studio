import 'package:material_ui/material_ui.dart';

import '../glyphs.dart';
import '../tokens.dart';

/// A key or a chord as the keyboard shows it: mono text in a small
/// rounded cap. In the palette, the sidebar's search field and tooltips.
class KeyCap extends StatelessWidget {
  const KeyCap(
    this.label, {
    super.key,
    this.fontSize = 11,
    this.fill,
    this.ink,
  });

  final String label;
  final double fontSize;

  /// The cap and its text, when it sits on a fill of its own (the first
  /// run's accent card).
  final Color? fill, ink;

  /// Keys whose sign Roboto Mono lacks: drawn instead.
  static final _drawn = {
    '↑': Glyphs.arrowUpKey,
    '↓': Glyphs.arrowDownKey,
    '↵': Glyphs.enterKey,
  };

  @override
  Widget build(BuildContext context) {
    final ink = this.ink ?? Tokens.fgDim;
    final style = Tokens.numeric.copyWith(fontSize: fontSize, color: ink);
    final drawn = _drawn[label];
    // Two drawn keys in one cap: "↑ ↓".
    final pair = label.split(' ');
    final drawnPair =
        drawn == null && pair.length > 1 && pair.every(_drawn.containsKey);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: ShapeDecoration(
        color: fill ?? Tokens.surface4,
        shape: Tokens.shape(6),
      ),
      child: drawnPair
          ? SizedBox(
              height: fontSize * 1.3,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 3,
                children: [
                  for (final k in pair)
                    GlyphIcon(
                      _drawn[k]!,
                      size: fontSize,
                      strokeWidth: 2.4,
                      color: ink,
                    ),
                ],
              ),
            )
          : drawn == null
          ? Text(label, style: style)
          : SizedBox(
              height: fontSize * 1.3,
              child: Center(
                widthFactor: 1,
                child: GlyphIcon(
                  drawn,
                  size: fontSize,
                  strokeWidth: 2.4,
                  color: ink,
                ),
              ),
            ),
    );
  }
}
