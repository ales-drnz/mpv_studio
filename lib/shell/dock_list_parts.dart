import 'package:material_ui/material_ui.dart';

import '../ui/tokens.dart';
import '../ui/widgets/focus_ring.dart';
import '../ui/widgets/meta_line.dart';

/// A caption over a part of a list ("Now playing", "Up next"), with an
/// optional note on its right in mono ("from road-trip.m3u").
class DockListCaption extends StatelessWidget {
  const DockListCaption(this.text, {super.key, this.note});

  final String text;
  final String? note;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(8, 12, 8, 6),
    child: Row(
      children: [
        Semantics(
          header: true,
          child: Text(
            text,
            style: Tokens.label.copyWith(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: Tokens.fgFaint,
            ),
          ),
        ),
        const SizedBox(width: 8),
        if (note != null)
          Expanded(
            child: Text(
              note!,
              textAlign: TextAlign.end,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Tokens.numeric.copyWith(
                fontSize: 11,
                color: Tokens.fgFaint,
              ),
            ),
          ),
      ],
    ),
  );
}

/// A row of the panel's lists, 48 high: a number or the playing glyph,
/// a cover, two lines, a time; the row playing on the card tone.
class DockRow extends StatelessWidget {
  const DockRow({
    super.key,
    required this.title,
    required this.onTap,
    this.subtitle,
    this.lead,
    this.cover,
    this.trailing,
    this.current = false,
  });

  final String title;
  final String? subtitle;
  final Widget? lead;
  final Widget? cover;
  final String? trailing;
  final bool current;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final shape = Tokens.shape(Tokens.rSm);
    return Semantics(
      button: onTap != null,
      selected: current,
      label: [
        title,
        if (subtitle case final s?) metaSpoken(s),
        ?trailing,
      ].join(', '),
      excludeSemantics: true,
      onTap: onTap,
      child: FocusRing(
        shape: shape,
        inside: true,
        child: Material(
          color: current ? Tokens.surface : Colors.transparent,
          shape: shape,
          child: InkWell(
            onTap: onTap,
            customBorder: shape,
            child: SizedBox(
              height: 48,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Row(
                  children: [
                    SizedBox(
                      width: 20,
                      child: Align(
                        alignment: AlignmentDirectional.centerEnd,
                        child: lead,
                      ),
                    ),
                    const SizedBox(width: 10),
                    ?cover,
                    if (cover != null) const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Tokens.body.copyWith(
                              fontSize: 13.5,
                              fontWeight: current
                                  ? FontWeight.w600
                                  : FontWeight.w500,
                            ),
                          ),
                          if (subtitle != null) ...[
                            const SizedBox(height: 1),
                            MetaLine.text(
                              subtitle!,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Tokens.body.copyWith(
                                fontSize: 12,
                                color: Tokens.fgDim,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    if (trailing != null) ...[
                      const SizedBox(width: 10),
                      Text(
                        trailing!,
                        style: Tokens.numeric.copyWith(
                          fontSize: 12,
                          color: Tokens.fgDim,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// What a list says with nothing in it.
class DockEmpty extends StatelessWidget {
  const DockEmpty(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(Tokens.s24),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: Tokens.body.copyWith(color: Tokens.fgDim),
      ),
    ),
  );
}

/// [row] with the space under it that every list of the app keeps
/// between two rows, as the sidebar does.
Widget dockRowGap(Widget row) => Padding(
  padding: const EdgeInsets.only(bottom: Tokens.s4),
  child: row,
);
