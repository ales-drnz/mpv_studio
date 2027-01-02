import 'package:material_ui/material_ui.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../ui/glyphs.dart';
import '../../../ui/layout/layout.dart';
import '../../../ui/tokens.dart';
import '../engine_format.dart';
import '../engine_status.dart';

/// The engine's state in its colour.
class EngineStatePill extends StatelessWidget {
  const EngineStatePill(this.phase, {super.key});

  final MpvPlaybackState phase;

  @override
  Widget build(BuildContext context) {
    final color = engineStateColor(phase);
    return Semantics(
      container: true,
      liveRegion: true,
      label: 'Engine: ${EngineFormat.playbackState(phase)}',
      excludeSemantics: true,
      child: Container(
        constraints: const BoxConstraints(minHeight: 28),
        padding: const EdgeInsets.only(left: 10, right: 12),
        decoration: ShapeDecoration(
          color: color.withValues(alpha: 0.16),
          shape: Tokens.pill,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 8,
          children: [
            EngineDot(color),
            Text(
              EngineFormat.playbackState(phase),
              style: Tokens.label.copyWith(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                letterSpacing: 0,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class EngineDot extends StatelessWidget {
  const EngineDot(this.color, {super.key});

  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    width: 8,
    height: 8,
    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
  );
}

class EngineCard extends StatelessWidget {
  const EngineCard({super.key, required this.child, this.foot = 16});

  /// The padding under [child]; less when it ends with a tall target.
  final double foot;

  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    padding: EdgeInsets.fromLTRB(16, 14, 16, foot),
    decoration: ShapeDecoration(
      color: Tokens.surface,
      shape: Tokens.shape(Tokens.rMd),
    ),
    child: child,
  );
}

class EngineTag extends StatelessWidget {
  const EngineTag(this.text, this.color, {super.key});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(minHeight: 20),
    padding: const EdgeInsets.symmetric(horizontal: 7),
    decoration: ShapeDecoration(
      color: color.withValues(alpha: 0.18),
      shape: Tokens.shape(6),
    ),
    // As wide as its text, whatever the room it is given.
    child: Center(
      widthFactor: 1,
      heightFactor: 1,
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: Tokens.label.copyWith(
          fontSize: 10.5,
          height: 1,
          fontWeight: FontWeight.w600,
          letterSpacing: 0,
          color: color,
        ),
      ),
    ),
  );
}

Widget engineHeading(String text) => Semantics(
  header: true,
  child: Text(text, style: Tokens.heading.copyWith(fontSize: 14, height: 1.3)),
);

class EngineLinkText extends StatelessWidget {
  const EngineLinkText({
    super.key,
    required this.label,
    required this.glyph,
    this.onTap,
  });

  final String label;
  final Glyph glyph;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: label,
    excludeSemantics: true,
    onTap: onTap,
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: TouchHeight(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 4,
          children: [
            Text(
              label,
              style: Tokens.body.copyWith(fontSize: 11.5, color: Tokens.fgDim),
            ),
            GlyphIcon(glyph, size: 13, color: Tokens.fgDim),
          ],
        ),
      ),
    ),
  );
}

/// As tall as a finger needs under touch, its own height with a pointer.
class TouchHeight extends StatelessWidget {
  const TouchHeight({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final layout = context.layout;
    return layout.isTouch
        ? ConstrainedBox(
            constraints: BoxConstraints(minHeight: layout.minTap),
            child: child,
          )
        : child;
  }
}
