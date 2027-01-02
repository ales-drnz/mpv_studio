import 'package:material_ui/material_ui.dart';

import '../../../ui/glyphs.dart';
import '../../../ui/layout/layout.dart';
import '../../../ui/tokens.dart';
import '../../../ui/widgets/controls/board_rows.dart' show BoardSwitch;
import '../../../ui/widgets/focus_ring.dart';
import '../../../ui/widgets/mono_text.dart';
import '../stream_catalog.dart';

export 'lab_recent.dart' show LabRecent;
export 'lab_url_field.dart' show LabUrlField;

/// The Lab's small type: the table's mono cells.
TextStyle get labMono => Tokens.numeric.copyWith(
  fontSize: 12.3,
  height: 16 / 12.3,
  fontWeight: FontWeight.w400,
  color: Tokens.fgDim,
);

/// How tall the Lab's small controls are: 32 with a pointer, a finger's
/// 40 on touch.
double labControl(BuildContext context) => context.layout.isTouch ? 40 : 32;

/// A group's or a column's heading: 11.5, semibold, faint.
TextStyle get labHeading => Tokens.body.copyWith(
  fontSize: 11.5,
  height: 16 / 11.5,
  fontWeight: FontWeight.w600,
  color: Tokens.fgFaint,
);

/// A square icon button of the Lab: [size] wide, radius 8 (10 at 32),
/// [accent] filled for a row's Play.
class LabIconButton extends StatelessWidget {
  const LabIconButton({
    super.key,
    required this.glyph,
    required this.tooltip,
    required this.onTap,
    this.size = 32,
    this.accent = false,
  });

  final Glyph glyph;
  final String tooltip;
  final VoidCallback? onTap;
  final double size;
  final bool accent;

  @override
  Widget build(BuildContext context) {
    final shape = Tokens.shape(size >= 32 ? 10 : 8);
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        label: tooltip,
        excludeSemantics: true,
        onTap: onTap,
        child: FocusRing(
          child: Material(
            color: accent ? Tokens.accent : Colors.transparent,
            shape: shape,
            child: InkWell(
              onTap: onTap,
              customBorder: shape,
              child: SizedBox.square(
                dimension: size,
                child: Center(
                  child: GlyphIcon(
                    glyph,
                    size: size >= 32 ? 18 : 16,
                    color: accent ? Tokens.onAccent : Tokens.fgDim,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A filter chip of the Lab (`chip`): 30 high, radius 8, tonal, the
/// count in mono; picked, the accent container.
class LabChip extends StatelessWidget {
  const LabChip({
    super.key,
    required this.label,
    required this.on,
    required this.onTap,
    this.count,
    this.glyph,
  });

  final String label;
  final bool on;
  final VoidCallback onTap;
  final int? count;
  final Glyph? glyph;

  @override
  Widget build(BuildContext context) {
    final shape = Tokens.shape(8);
    final fg = on ? Tokens.onAccentContainer : Tokens.onTonal;
    return Semantics(
      button: true,
      selected: on,
      label: count == null ? label : '$label, $count',
      excludeSemantics: true,
      onTap: onTap,
      child: FocusRing(
        child: Material(
          color: on ? Tokens.accentContainer : Tokens.tonal,
          shape: shape,
          child: InkWell(
            onTap: onTap,
            customBorder: shape,
            child: Container(
              height: context.layout.isTouch ? 40 : 30,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 6,
                children: [
                  if (glyph != null) GlyphIcon(glyph!, size: 15, color: fg),
                  Text(
                    label,
                    style: Tokens.body.copyWith(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: fg,
                    ),
                  ),
                  if (count != null)
                    Text(
                      '$count',
                      style: Tokens.numeric.copyWith(
                        fontSize: 11.5,
                        color: on
                            ? Tokens.onAccentContainer.withValues(alpha: 0.75)
                            : Tokens.fgFaint,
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

/// What a stream is, as a 20 high tag on a fill: Live with its red dot,
/// Lossless in green, File in a quieter ink.
class KindTag extends StatelessWidget {
  const KindTag(this.kind, {super.key});

  final StreamKind kind;

  @override
  Widget build(BuildContext context) {
    final (fg, fill) = switch (kind) {
      StreamKind.live || StreamKind.hls => (Tokens.fg, Tokens.surface3),
      StreamKind.lossless => (
        Tokens.green,
        Tokens.green.withValues(alpha: 0.16),
      ),
      StreamKind.file => (Tokens.fgDim, Tokens.surface3),
    };
    // A narrow cell, larger text: the tag shrinks to it.
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: Align(
        alignment: Alignment.centerLeft,
        child: Container(
          height: 20,
          padding: const EdgeInsets.symmetric(horizontal: 6),
          decoration: ShapeDecoration(color: fill, shape: Tokens.shape(6)),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 5,
            children: [
              if (kind == StreamKind.live)
                Container(
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(
                    color: Tokens.red,
                    shape: BoxShape.circle,
                  ),
                ),
              Text(
                kind.label,
                style: Tokens.numeric.copyWith(fontSize: 11, color: fg),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A tab of a Lab side panel (`stab`): the glyph, the name and a count,
/// the one on screen in the accent container.
class LabPanelTab extends StatelessWidget {
  const LabPanelTab({
    super.key,
    required this.glyph,
    required this.label,
    required this.on,
    required this.onTap,
    this.count,
  });

  final Glyph glyph;
  final String label;
  final bool on;
  final VoidCallback onTap;
  final String? count;

  @override
  Widget build(BuildContext context) {
    // Under a finger the picked tab alone keeps its icon.
    final touch = context.layout.isTouch;
    final fg = on ? Tokens.onAccentContainer : Tokens.fgDim;
    return Semantics(
      button: true,
      selected: on,
      label: count == null ? label : '$label, $count',
      excludeSemantics: true,
      onTap: onTap,
      child: FocusRing(
        child: Material(
          color: on ? Tokens.accentContainer : Colors.transparent,
          shape: Tokens.pill,
          child: InkWell(
            onTap: onTap,
            customBorder: Tokens.pill,
            child: Container(
              height: labControl(context),
              padding: EdgeInsets.symmetric(horizontal: touch ? 12 : 9),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 7,
                children: [
                  if (!touch || on) GlyphIcon(glyph, size: 16, color: fg),
                  Text(
                    label,
                    style: Tokens.body.copyWith(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: fg,
                    ),
                  ),
                  if (count != null)
                    Text(
                      count!,
                      style: Tokens.numeric.copyWith(
                        fontSize: 11,
                        color: on ? Tokens.onAccentContainer : Tokens.fgFaint,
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

/// A rounded card of the side panel (`card`): the surface, radius 16.
class LabCard extends StatelessWidget {
  const LabCard({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
    decoration: ShapeDecoration(color: Tokens.surface, shape: Tokens.shape(16)),
    child: child,
  );
}

/// Names and values in two columns (`kv`): the name faint, the value mono.
class LabFacts extends StatelessWidget {
  const LabFacts(this.facts, {super.key, this.nameWidth = 80});

  final List<(String, String)> facts;
  final double nameWidth;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 5,
    children: [
      for (final (name, value) in facts)
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: nameWidth,
              child: Text(
                name,
                style: Tokens.body.copyWith(
                  fontSize: 12.5,
                  color: Tokens.fgFaint,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              // monoText: Roboto Mono has no arrow ("floatp → float").
              child: monoText(
                value,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Tokens.numeric.copyWith(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w400,
                  color: Tokens.fg,
                ),
              ),
            ),
          ],
        ),
    ],
  );
}

/// A 4 high bar of [fraction] in green (`bar`).
class LabBar extends StatelessWidget {
  const LabBar(this.fraction, {super.key});

  final double fraction;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 4,
    child: DecoratedBox(
      decoration: ShapeDecoration(color: Tokens.surface4, shape: Tokens.pill),
      child: FractionallySizedBox(
        alignment: Alignment.centerLeft,
        widthFactor: fraction.clamp(0, 1).toDouble(),
        child: DecoratedBox(
          decoration: ShapeDecoration(color: Tokens.green, shape: Tokens.pill),
        ),
      ),
    ),
  );
}

/// A switch with its label after it, inline in a row of the Lab: the
/// whole of it takes the click.
class LabToggle extends StatelessWidget {
  const LabToggle({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.enabled = true,
  });

  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final shape = Tokens.shape(10);
    void flip() => onChanged(!value);
    return Semantics(
      toggled: value,
      enabled: enabled,
      label: label,
      excludeSemantics: true,
      onTap: enabled ? flip : null,
      child: FocusRing(
        child: Material(
          type: MaterialType.transparency,
          shape: shape,
          child: InkWell(
            onTap: enabled ? flip : null,
            customBorder: shape,
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: 4,
                vertical: context.layout.isTouch ? 10 : 4,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 8,
                children: [
                  BoardSwitch(value: value, enabled: enabled),
                  Text(
                    label,
                    style: Tokens.body.copyWith(
                      fontSize: 13,
                      color: enabled ? Tokens.fgDim : Tokens.fgFaint,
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
