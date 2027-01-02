import 'package:material_ui/material_ui.dart';

import '../../../shell/command_palette_host.dart' show KeyCap;
import '../../../ui/glyphs.dart';
import '../../../ui/layout/layout.dart';
import '../../../ui/tokens.dart';
import '../../../ui/widgets/meta_line.dart';
import '../console_reference.dart' show ReferenceInfo;
import '../console_runner.dart' show kConsoleHelp;
import 'side_text.dart';

/// The Reference tab: the word under the cursor, the keys, and the help
/// folded at the foot.
class ReferencePane extends StatelessWidget {
  const ReferencePane({
    super.key,
    required this.info,
    required this.onCopy,
    required this.onLink,
    required this.helpOpen,
    required this.onHelp,
  });

  final ReferenceInfo? info;
  final ValueChanged<String> onCopy;
  final VoidCallback onLink;
  final bool helpOpen;
  final VoidCallback onHelp;

  @override
  Widget build(BuildContext context) {
    final i = info;
    final small = Tokens.body.copyWith(fontSize: 12.5, height: 16 / 12.5);
    // The right 18 goes inside the scroll view, where its bar runs.
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 12, 0, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.only(right: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('Under the cursor', style: sideHeading),
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                    decoration: ShapeDecoration(
                      color: Tokens.surface,
                      shape: Tokens.shape(Tokens.rMd),
                    ),
                    child: i == null
                        ? Text(
                            'Type a command or a property: what it takes and '
                            'what it does show here.',
                            style: Tokens.body.copyWith(
                              fontSize: 13,
                              height: 1.5,
                              color: Tokens.fgDim,
                            ),
                          )
                        : _card(i, small),
                  ),
                  const SizedBox(height: 14),
                  if (!context.layout.isTouch) ...[
                    Text('Keys', style: sideHeading),
                    const SizedBox(height: 14),
                    for (final (k, what) in const [
                      ('Enter', 'Run the line'),
                      ('Tab', 'Complete commands, properties, values'),
                      ('↑ ↓', 'Recall earlier lines (History)'),
                      ('Ctrl L', 'Clear the log, with Undo'),
                      ('F3', 'Next search match'),
                    ])
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Row(
                          children: [
                            SizedBox(
                              width: 63,
                              child: Align(
                                alignment: Alignment.centerLeft,
                                child: KeyCap(k),
                              ),
                            ),
                            Expanded(
                              child: Text(
                                what,
                                style: small.copyWith(color: Tokens.fgDim),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                  if (helpOpen) ...[
                    const SizedBox(height: 8),
                    for (final p in kConsoleHelp)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Text(
                          p,
                          style: Tokens.body.copyWith(
                            fontSize: 12.5,
                            height: 1.5,
                            color: Tokens.fgDim,
                          ),
                        ),
                      ),
                  ],
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: Container(height: 1, color: Tokens.line),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: Semantics(
              button: true,
              expanded: helpOpen,
              label: 'Quoting, hooks, Player API routing',
              excludeSemantics: true,
              onTap: onHelp,
              child: Material(
                type: MaterialType.transparency,
                shape: Tokens.shape(Tokens.rXs),
                child: InkWell(
                  onTap: onHelp,
                  customBorder: Tokens.shape(Tokens.rXs),
                  child: Container(
                    height: context.layout.isTouch ? 48 : 36,
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Row(
                      spacing: 8,
                      children: [
                        GlyphIcon(Glyphs.notice, size: 16, color: Tokens.fgDim),
                        Expanded(
                          child: Text(
                            'Quoting, hooks, Player API routing',
                            style: Tokens.body.copyWith(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: Tokens.fgDim,
                            ),
                          ),
                        ),
                        GlyphIcon(
                          helpOpen ? Glyphs.chevronUp : Glyphs.chevronDown,
                          size: 16,
                          color: Tokens.fgDim,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _card(ReferenceInfo i, TextStyle small) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(
        i.name,
        style: sideMono.copyWith(fontSize: 14, fontWeight: FontWeight.w600),
      ),
      const SizedBox(height: 2),
      MetaLine.text(
        i.kind,
        style: sideMono.copyWith(color: Tokens.fgDim),
        maxLines: null,
        overflow: TextOverflow.clip,
      ),
      if (i.doc != null) ...[
        const SizedBox(height: 8),
        Text(
          i.doc!,
          style: Tokens.body.copyWith(
            fontSize: 13,
            height: 1.5,
            color: Tokens.fgDim,
          ),
        ),
      ],
      if (i.facts.isNotEmpty) ...[
        const SizedBox(height: 10),
        for (final (k, v) in i.facts)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 82,
                  child: Text(k, style: small.copyWith(color: Tokens.fgFaint)),
                ),
                Expanded(
                  child: _arrowed(v, sideMono.copyWith(height: 16 / 12.5)),
                ),
              ],
            ),
          ),
      ],
      if (i.example != null) ...[
        const SizedBox(height: 6),
        Semantics(
          button: true,
          label: 'Copy ${i.example}',
          excludeSemantics: true,
          onTap: () => onCopy(i.example!),
          child: Material(
            color: Tokens.inset,
            shape: Tokens.shape(Tokens.rXs),
            child: InkWell(
              onTap: () => onCopy(i.example!),
              customBorder: Tokens.shape(Tokens.rXs),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 7,
                ),
                child: Row(
                  children: [
                    Expanded(child: Text(i.example!, style: sideMono)),
                    GlyphIcon(Glyphs.copySys, size: 14, color: Tokens.fgDim),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
      if (i.link != null) ...[
        const SizedBox(height: 12),
        Semantics(
          link: true,
          label: 'Open ${i.link} in Settings',
          excludeSemantics: true,
          onTap: onLink,
          child: Material(
            type: MaterialType.transparency,
            shape: Tokens.shape(Tokens.rXs),
            child: InkWell(
              onTap: onLink,
              customBorder: Tokens.shape(Tokens.rXs),
              child: Row(
                spacing: 8,
                children: [
                  GlyphIcon(Glyphs.settings, size: 16, color: Tokens.fg),
                  Text(
                    i.link!,
                    style: Tokens.body.copyWith(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  GlyphIcon(Glyphs.chevronRight, size: 16, color: Tokens.fg),
                ],
              ),
            ),
          ),
        ),
      ],
    ],
  );
}

/// [text] with its arrows drawn: Roboto Mono has no →.
Widget _arrowed(String text, TextStyle style) {
  final parts = text.split(' → ');
  return Text.rich(
    TextSpan(
      style: style,
      children: [
        for (final (i, p) in parts.indexed) ...[
          if (i > 0) ...[
            const TextSpan(text: ' '),
            WidgetSpan(
              alignment: PlaceholderAlignment.middle,
              child: GlyphIcon(
                Glyphs.arrowRight,
                size: 11,
                strokeWidth: 2,
                color: style.color,
              ),
            ),
            const TextSpan(text: ' '),
          ],
          TextSpan(text: p),
        ],
      ],
    ),
  );
}
