import 'package:flutter/material.dart';

import '../../../ui/glyphs.dart';
import '../../../ui/tokens.dart';
import '../../../ui/widgets/focus_ring.dart';

/// The parts of the Library on a phone, as the design board draws it: the
/// search pill with the server in it, the row of sources, the row of
/// views, the head over the grid.

/// Whether the tiles below are a phone's: two columns of covers in their
/// 20 corner, touch only.
class PhoneTiles extends InheritedWidget {
  const PhoneTiles({super.key, required super.child});

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PhoneTiles>() != null;

  @override
  bool updateShouldNotify(PhoneTiles old) => false;
}

/// The search: a 56 high pill on the card tone, the glyph and the field,
/// [trailing] (the server's pill) at its end.
class PhoneSearchBar extends StatelessWidget {
  const PhoneSearchBar({
    super.key,
    required this.controller,
    required this.onChanged,
    this.hint = 'Search library',
    this.trailing,
  });

  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final String hint;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Container(
    height: 56,
    padding: const EdgeInsets.only(left: 20, right: 8),
    decoration: ShapeDecoration(color: Tokens.surface3, shape: Tokens.pill),
    child: Row(
      spacing: 12,
      children: [
        GlyphIcon(Glyphs.search, size: 20, color: Tokens.fgFaint),
        Expanded(
          child: TextField(
            controller: controller,
            onChanged: onChanged,
            style: Tokens.body.copyWith(fontSize: 15),
            decoration:
                InputDecoration.collapsed(
                  hintText: hint,
                  hintStyle: Tokens.body.copyWith(
                    fontSize: 15,
                    color: Tokens.fgFaint,
                  ),
                ).copyWith(
                  // Not the theme's focus ring: the box is the field.
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                ),
          ),
        ),
        ?trailing,
      ],
    ),
  );
}

/// The server in the search pill: its connection's dot and its name on a
/// 40 high pill in the chrome tone; the accent while [open].
class PhoneServerPill extends StatelessWidget {
  const PhoneServerPill({
    super.key,
    required this.name,
    required this.dot,
    required this.open,
    required this.onTap,
  });

  final String name;
  final Color dot;
  final bool open;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    expanded: open,
    label: '$name account',
    excludeSemantics: true,
    onTap: onTap,
    child: FocusRing(
      shape: Tokens.pill,
      child: Material(
        color: open ? Tokens.accent : Tokens.surface2,
        shape: Tokens.pill,
        child: InkWell(
          onTap: onTap,
          customBorder: Tokens.pill,
          child: Container(
            height: 40,
            constraints: const BoxConstraints(maxWidth: 160),
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 6,
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: ShapeDecoration(
                    color: dot,
                    shape: const CircleBorder(),
                  ),
                ),
                Flexible(
                  child: Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Tokens.label.copyWith(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: open ? Tokens.onAccent : Tokens.fg,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

/// A source in the row of sources: 36 high in its 12 corner, outlined,
/// the accent while open; its glyph, or a dot when it asks for attention
/// (amber to sign in, red offline).
class PhoneSourceChip extends StatelessWidget {
  const PhoneSourceChip({
    super.key,
    required this.label,
    required this.on,
    required this.onTap,
    this.glyph,
    this.dot,
    this.semantics,
  });

  final String label;
  final bool on;
  final VoidCallback onTap;
  final Glyph? glyph;
  final Color? dot;
  final String? semantics;

  @override
  Widget build(BuildContext context) {
    final fg = on ? Tokens.onAccent : Tokens.fgDim;
    final shape = Tokens.shape(
      Tokens.rSm,
      side: BorderSide(color: on ? Tokens.accent : Tokens.line2),
    );
    return Semantics(
      button: true,
      selected: on,
      label: semantics ?? label,
      excludeSemantics: true,
      onTap: onTap,
      child: FocusRing(
        shape: Tokens.shape(Tokens.rSm),
        child: Material(
          color: on ? Tokens.accent : Colors.transparent,
          shape: shape,
          child: InkWell(
            onTap: onTap,
            customBorder: shape,
            child: Container(
              height: 36,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 6,
                children: [
                  if (dot case final c?)
                    Container(
                      width: 8,
                      height: 8,
                      decoration: ShapeDecoration(
                        color: c,
                        shape: const CircleBorder(),
                      ),
                    )
                  else if (glyph case final g?)
                    GlyphIcon(g, size: 16, color: fg),
                  Text(
                    label,
                    style: Tokens.label.copyWith(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: fg,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A view of the library in the row of views: 36 high, the accent's wash
/// while shown.
class PhoneViewTab extends StatelessWidget {
  const PhoneViewTab({
    super.key,
    required this.label,
    required this.on,
    required this.onTap,
  });

  final String label;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: on,
    inMutuallyExclusiveGroup: true,
    label: label,
    excludeSemantics: true,
    onTap: onTap,
    child: FocusRing(
      shape: Tokens.pill,
      child: Material(
        color: on ? Tokens.accentWash : Colors.transparent,
        shape: Tokens.pill,
        child: InkWell(
          onTap: onTap,
          customBorder: Tokens.pill,
          child: Container(
            height: 36,
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Text(
              label,
              style: Tokens.label.copyWith(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: on ? Tokens.fg : Tokens.fgDim,
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// A row that scrolls sideways when it does not fit: the sources, the
/// views.
class PhoneChipRow extends StatelessWidget {
  const PhoneChipRow({
    super.key,
    required this.children,
    required this.spacing,
    required this.padding,
  });

  final List<Widget> children;
  final double spacing;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    padding: padding,
    child: Row(spacing: spacing, children: children),
  );
}

/// The head over the grid: where it is and how many, [actions] at the
/// end; [onBack] goes up a level.
class PhoneLibraryHead extends StatelessWidget {
  const PhoneLibraryHead({
    super.key,
    required this.title,
    required this.count,
    required this.actions,
    this.back,
  });

  final String title;
  final int? count;
  final List<Widget> actions;

  /// The arrow up a level, before the title.
  final Widget? back;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(back == null ? 20 : 8, 10, 12, 0),
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 40),
      child: Row(
        spacing: 4,
        children: [
          ?back,
          Expanded(
            child: Row(
              children: [
                Flexible(
                  child: Semantics(
                    header: true,
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Tokens.heading.copyWith(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
                if (count != null)
                  Padding(
                    padding: const EdgeInsets.only(left: 6),
                    child: Text(
                      '$count',
                      style: Tokens.numeric.copyWith(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: Tokens.fgFaint,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          ...actions,
        ],
      ),
    ),
  );
}
