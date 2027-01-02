import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../../shell/file_drop_host.dart' show DropReady;
import '../../ui/glyphs.dart';
import '../../ui/layout/layout.dart';
import '../../ui/tokens.dart';
import '../../ui/widgets/focus_ring.dart';

/// The first run, the same on a window, a tablet and a phone: one large
/// shape that opens files, and three quiet ways in under it. It is
/// the empty state of Now Playing, or of a phone's Library, and goes by
/// itself once the queue has something in it; asked for again from
/// Settings, Escape or [closeLabel] leaves it.
class WelcomeStage extends StatelessWidget {
  const WelcomeStage({
    super.key,
    required this.onOpenFiles,
    required this.onOpenFolder,
    required this.onServer,
    required this.onDemo,
    this.onClose,
    this.closeLabel = 'Back to the player',
  });

  final VoidCallback onOpenFiles;
  final VoidCallback onOpenFolder;

  /// Opens the Library on its servers.
  final VoidCallback onServer;
  final VoidCallback onDemo;

  /// Leaves the welcome; null while there is nothing to go back to (an
  /// empty queue).
  final VoidCallback? onClose;
  final String closeLabel;

  @override
  Widget build(BuildContext context) {
    final platform = Theme.of(context).platform;
    final apple =
        platform == TargetPlatform.macOS || platform == TargetPlatform.iOS;
    final touch = context.layout.isTouch;
    final mod = apple ? 'Cmd' : 'Ctrl';
    final close = onClose;
    final end = PageEnd.padding(context);
    return CallbackShortcuts(
      bindings: {
        SingleActivator(LogicalKeyboardKey.keyO, control: !apple, meta: apple):
            onOpenFiles,
        SingleActivator(
          LogicalKeyboardKey.keyO,
          control: !apple,
          meta: apple,
          shift: true,
        ): onOpenFolder,
        const SingleActivator(LogicalKeyboardKey.escape): ?close,
      },
      child: Focus(
        autofocus: true,
        child: Semantics(
          container: true,
          label: 'Welcome',
          child: LayoutBuilder(
            builder: (context, c) {
              final wide = c.maxWidth >= 560;
              final shape = math
                  .min(c.maxWidth * 0.7, c.maxHeight * 0.42)
                  .clamp(148.0, wide ? 336.0 : 272.0);
              // Half a phone's screen holds it whole.
              final gap = c.maxHeight < 400 ? 16.0 : (wide ? 32.0 : 28.0);
              // Centred in the page; a low one, or large text, scrolls.
              return SingleChildScrollView(
                padding: end,
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minWidth: c.maxWidth,
                    minHeight: math.max(0, c.maxHeight - end.vertical),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        _OpenShape(
                          size: shape,
                          tooltip: touch ? null : 'Open files ($mod+O)',
                          hint: DropReady.of(context)
                              ? 'or drop them here'
                              : null,
                          onTap: onOpenFiles,
                        ),
                        SizedBox(height: gap),
                        Wrap(
                          alignment: WrapAlignment.center,
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            _Way(
                              glyph: Glyphs.folder,
                              label: 'Folder',
                              spoken: 'Open a folder',
                              tooltip: touch
                                  ? null
                                  : 'Open a folder ($mod+Shift+O)',
                              onTap: onOpenFolder,
                            ),
                            _Way(
                              glyph: Glyphs.server,
                              label: 'Server',
                              spoken: 'Connect a server',
                              tooltip: touch ? null : 'Jellyfin, Plex or Samba',
                              onTap: onServer,
                            ),
                            _Way(
                              glyph: Glyphs.radio,
                              label: 'Demo',
                              spoken: 'Play a demo stream',
                              tooltip: touch ? null : 'Play a demo stream',
                              onTap: onDemo,
                            ),
                          ],
                        ),
                        if (close != null) ...[
                          const SizedBox(height: 20),
                          TextButton(onPressed: close, child: Text(closeLabel)),
                        ],
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

/// A button's veil of its own [ink]: light under the pointer, firmer while
/// pressed. The theme's, white, would not show on the filled shape.
WidgetStateProperty<Color> _fade(Color ink) => WidgetStateProperty.resolveWith(
  (states) => ink.withValues(
    alpha: states.contains(WidgetState.pressed)
        ? 0.2
        : states.contains(WidgetState.hovered)
        ? 0.1
        : 0,
  ),
);

/// The way in most people want: the twelve-lobed shape, filled, [size]
/// across.
class _OpenShape extends StatelessWidget {
  const _OpenShape({
    required this.size,
    required this.onTap,
    this.hint,
    this.tooltip,
  });

  final double size;
  final VoidCallback onTap;
  final String? hint;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    const shape = LobedBorder();
    return _MaybeTooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        label: 'Open files',
        excludeSemantics: true,
        onTap: onTap,
        child: FocusRing(
          shape: shape,
          child: Material(
            color: Tokens.accent,
            shape: shape,
            child: InkWell(
              onTap: onTap,
              customBorder: shape,
              overlayColor: _fade(Tokens.onAccent),
              child: SizedBox.square(
                dimension: size,
                // Large text shrinks to the shape.
                child: Padding(
                  padding: EdgeInsets.all(size * 0.13),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        GlyphIcon(
                          Glyphs.audioFile,
                          size: size * 0.13,
                          color: Tokens.onAccent,
                        ),
                        SizedBox(height: size * 0.045),
                        Text(
                          'Open files',
                          style: Tokens.display.copyWith(
                            fontSize: math.max(16, size * 0.092),
                            height: 1.2,
                            fontWeight: FontWeight.w700,
                            color: Tokens.onAccent,
                          ),
                        ),
                        if (hint case final h?) ...[
                          const SizedBox(height: 4),
                          Text(
                            h,
                            style: Tokens.body.copyWith(
                              fontSize: 14.5,
                              color: Tokens.onAccent.withValues(alpha: 0.72),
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
        ),
      ),
    );
  }
}

/// One of the other ways in: a tonal pill, its icon beside one word.
class _Way extends StatelessWidget {
  const _Way({
    required this.glyph,
    required this.label,
    required this.spoken,
    required this.onTap,
    this.tooltip,
  });

  final Glyph glyph;
  final String label;
  final String spoken;
  final String? tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => _MaybeTooltip(
    message: tooltip,
    child: Semantics(
      button: true,
      label: spoken,
      excludeSemantics: true,
      onTap: onTap,
      child: FocusRing(
        child: Material(
          color: Tokens.surface,
          shape: Tokens.pill,
          child: InkWell(
            onTap: onTap,
            customBorder: Tokens.pill,
            overlayColor: _fade(Tokens.fg),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 8, 16, 8),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 8,
                  children: [
                    GlyphIcon(glyph, size: 18, color: Tokens.fgDim),
                    Text(
                      label,
                      style: Tokens.body.copyWith(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class _MaybeTooltip extends StatelessWidget {
  const _MaybeTooltip({required this.message, required this.child});

  final String? message;
  final Widget child;

  @override
  Widget build(BuildContext context) => switch (message) {
    final m? => Tooltip(message: m, excludeFromSemantics: true, child: child),
    null => child,
  };
}

/// A circle with twelve soft lobes, the shape of Material 3 Expressive.
class LobedBorder extends ShapeBorder {
  const LobedBorder();

  static const _lobes = 12, _depth = 0.085, _points = 240;

  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.zero;

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) {
    final r = rect.shortestSide / 2;
    return Path()..addPolygon([
      for (var i = 0; i < _points; i++)
        rect.center +
            Offset.fromDirection(
              2 * math.pi * i / _points,
              r *
                  (1 -
                      _depth / 2 +
                      _depth /
                          2 *
                          math.cos(_lobes * 2 * math.pi * i / _points)),
            ),
    ], true);
  }

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) =>
      getOuterPath(rect, textDirection: textDirection);

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {}

  @override
  ShapeBorder scale(double t) => this;
}
