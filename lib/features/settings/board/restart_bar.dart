import 'package:material_ui/material_ui.dart';

import '../../../ui/glyphs.dart';
import '../../../ui/tokens.dart';
import '../../../ui/widgets/controls/board_rows.dart';
import '../../../ui/widgets/focus_ring.dart';
import '../settings_catalog.dart';

/// The titles of the settings [pending], as the bar names them.
List<String> _titles(List<String> pending) => [
  for (final id in pending) SettingsCatalog.byId(id)!.title,
];

/// What waits for the player to start again, at the foot of the panel.
class SettingsRestartBar extends StatelessWidget {
  const SettingsRestartBar({
    super.key,
    required this.pending,
    required this.onReview,
    required this.onRestart,
  });

  /// By id.
  final List<String> pending;
  final VoidCallback onReview;
  final Future<void> Function()? onRestart;

  @override
  Widget build(BuildContext context) {
    final n = pending.length;
    return Semantics(
      container: true,
      liveRegion: true,
      child: Container(
        height: 60,
        padding: const EdgeInsets.only(left: 12, right: 14),
        decoration: ShapeDecoration(
          color: Tokens.surface3,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
        ),
        child: Row(
          spacing: 12,
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: ShapeDecoration(
                color: Tokens.amber.withValues(alpha: 0.16),
                shape: Tokens.shape(Tokens.rSm),
              ),
              alignment: Alignment.center,
              child: GlyphIcon(Glyphs.restart, size: 20, color: Tokens.amber),
            ),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    n == 1
                        ? '1 change applies after a player restart'
                        : '$n changes apply after a player restart',
                    style: Tokens.body.copyWith(fontWeight: FontWeight.w600),
                  ),
                  Text(
                    '${_titles(pending).join(', ')}: the queue and position are kept',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Tokens.body.copyWith(
                      fontSize: 12.5,
                      color: Tokens.fgDim,
                    ),
                  ),
                ],
              ),
            ),
            BoardTextButton(label: 'Review', onTap: onReview),
            RestartButton(
              label: 'Restart player',
              onTap: onRestart == null ? null : () => onRestart!(),
            ),
          ],
        ),
      ),
    );
  }
}

/// The restart bar of a phone: one line of action over the mini player.
class PhoneRestartBar extends StatelessWidget {
  const PhoneRestartBar({
    super.key,
    required this.pending,
    required this.onRestart,
  });

  /// By id.
  final List<String> pending;
  final Future<void> Function()? onRestart;

  @override
  Widget build(BuildContext context) {
    final n = pending.length;
    return Semantics(
      container: true,
      liveRegion: true,
      child: Container(
        height: 56,
        padding: const EdgeInsets.only(left: 10, right: 12),
        decoration: ShapeDecoration(
          color: Tokens.surface3,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
          ),
        ),
        child: Row(
          spacing: 10,
          children: [
            Container(
              width: 36,
              height: 36,
              alignment: Alignment.center,
              decoration: ShapeDecoration(
                color: Tokens.amber.withValues(alpha: 0.16),
                shape: Tokens.shape(Tokens.rSm),
              ),
              child: GlyphIcon(Glyphs.restart, size: 18, color: Tokens.amber),
            ),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    n == 1
                        ? '1 change needs a restart'
                        : '$n changes need a restart',
                    style: Tokens.body.copyWith(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    _titles(pending).join(', '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Tokens.body.copyWith(
                      fontSize: 12,
                      color: Tokens.fgDim,
                    ),
                  ),
                ],
              ),
            ),
            RestartButton(
              label: 'Restart',
              icon: false,
              onTap: onRestart == null ? null : () => onRestart!(),
            ),
          ],
        ),
      ),
    );
  }
}

class RestartButton extends StatelessWidget {
  const RestartButton({
    super.key,
    required this.label,
    required this.onTap,
    this.icon = true,
  });

  final String label;
  final VoidCallback? onTap;

  /// The restart arrow before the label.
  final bool icon;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    button: true,
    enabled: onTap != null,
    label: label,
    excludeSemantics: true,
    onTap: onTap,
    child: FocusRing(
      child: Material(
        color: Tokens.accent,
        shape: Tokens.pill,
        child: InkWell(
          onTap: onTap,
          customBorder: Tokens.pill,
          child: Container(
            height: 32,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 8,
              children: [
                if (icon)
                  GlyphIcon(Glyphs.restart, size: 16, color: Tokens.onAccent),
                Text(
                  label,
                  style: Tokens.body.copyWith(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: Tokens.onAccent,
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

/// The page fading into the panel under the restart bar.
class PanelFade extends CustomPainter {
  PanelFade(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [color.withValues(alpha: 0), color],
          stops: const [0, 0.7],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(PanelFade old) => old.color != color;
}
