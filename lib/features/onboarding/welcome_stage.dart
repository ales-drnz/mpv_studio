import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../shell/command_palette.dart' show KeyCap;
import '../../shell/nav_parts.dart' show StudioMark;
import '../../ui/glyphs.dart';
import '../../ui/layout/layout.dart';
import '../../ui/tokens.dart';
import '../../ui/widgets/focus_ring.dart';
import 'onboarding.dart';
import '../../ui/widgets/meta_line.dart';

part 'phone_welcome.dart';

/// The first run as the design board draws it: the empty state of Now
/// Playing inside the shell, in the Stage register. A display title, the
/// Material 3 Expressive shapes, four ways in (one filled), the drop zone
/// and a line on what is kept. It goes by itself once the queue has
/// something in it; asked for again from Settings, Escape or "Back to the
/// player" leaves it.
class WelcomeStage extends StatelessWidget {
  const WelcomeStage({
    super.key,
    required this.onOpenFiles,
    required this.onOpenFolder,
    required this.onServer,
    required this.onDemo,
    this.onClose,
  });

  final VoidCallback onOpenFiles;
  final VoidCallback onOpenFolder;

  /// Opens the Library, on a server's page when one is named.
  final ValueChanged<ServerChoice?> onServer;
  final VoidCallback onDemo;

  /// Leaves the welcome for the player; null while there is nothing to go
  /// back to (an empty queue).
  final VoidCallback? onClose;

  /// The narrowest page that shows the shapes beside the title.
  static const double heroWidth = 1000;

  /// The narrowest page whose drop zone lists the formats beside its
  /// text.
  static const double formatsWidth = 920;

  /// The narrowest page that sets the four ways in on one row; a
  /// narrower one sets them two by two, so no title or key is cut.
  static const double waysRowWidth = 1000;

  static const formats = [
    'FLAC',
    'ALAC',
    'WAV',
    'AIFF',
    'MP3',
    'AAC',
    'Opus',
    'Vorbis',
    'DSD',
    'M3U',
    'CUE',
    'URL',
  ];

  @override
  Widget build(BuildContext context) {
    final apple =
        Theme.of(context).platform == TargetPlatform.macOS ||
        Theme.of(context).platform == TargetPlatform.iOS;
    final mod = apple ? 'Cmd' : 'Ctrl';
    final close = onClose;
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
          // At the board's size it fills the page; a shorter window
          // scrolls it, the drop zone kept at 120, and a narrower one
          // leaves the shapes out rather than put them over the title.
          child: LayoutBuilder(
            builder: (context, c) => SingleChildScrollView(
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: c.maxHeight),
                child: IntrinsicHeight(
                  child: Stack(
                    children: [
                      if (c.maxWidth >= WelcomeStage.heroWidth)
                        const Positioned(
                          right: 40,
                          top: 28,
                          child: ExcludeSemantics(child: WelcomeHero()),
                        ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(64, 56, 56, 40),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              'Welcome to MPV Studio',
                              style: Tokens.body.copyWith(
                                fontWeight: FontWeight.w600,
                                color: Tokens.fgDim,
                              ),
                            ),
                            const SizedBox(height: 14),
                            Semantics(
                              header: true,
                              child: Text(
                                'Start with\nsome music.',
                                style: Tokens.display.copyWith(
                                  fontSize: 64,
                                  height: 1.02,
                                  letterSpacing: -1.2,
                                ),
                              ),
                            ),
                            const SizedBox(height: 18),
                            Align(
                              alignment: Alignment.centerLeft,
                              child: ConstrainedBox(
                                // The board breaks this text after "or" at 560;
                                // Flutter sets the line about 4% wider, so the
                                // same break needs 600.
                                constraints: const BoxConstraints(
                                  maxWidth: 600,
                                ),
                                child: Text(
                                  'A player and a lab for the mpv engine. Drop files '
                                  'anywhere in this window, or pick a way in below.',
                                  style: Tokens.body.copyWith(
                                    fontSize: 16.5,
                                    height: 1.5,
                                    color: Tokens.fgDim,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 44),
                            _WayRows(
                              twoRows: c.maxWidth < WelcomeStage.waysRowWidth,
                              ways: [
                                Expanded(
                                  flex: 115,
                                  child: _Way(
                                    primary: true,
                                    glyph: Glyphs.audioFile,
                                    title: 'Open audio files',
                                    line: 'Fill the queue from this computer',
                                    keys: '$mod O',
                                    onTap: onOpenFiles,
                                  ),
                                ),
                                Expanded(
                                  flex: 100,
                                  child: _Way(
                                    glyph: Glyphs.folder,
                                    title: 'Open a folder',
                                    line: 'Albums and playlists inside',
                                    keys: '$mod Shift O',
                                    onTap: onOpenFolder,
                                  ),
                                ),
                                Expanded(
                                  flex: 115,
                                  child: _Way(
                                    glyph: Glyphs.server,
                                    title: 'Connect a server',
                                    onTap: () => onServer(null),
                                    below: FittedBox(
                                      // One line: a narrow card shrinks the chips.
                                      fit: BoxFit.scaleDown,
                                      alignment: Alignment.centerLeft,
                                      child: Row(
                                        spacing: 6,
                                        children: [
                                          for (final s in ServerChoice.values)
                                            _ServerChip(
                                              label: s.label,
                                              onTap: () => onServer(s),
                                            ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                                Expanded(
                                  flex: 100,
                                  child: _Way(
                                    glyph: Glyphs.radio,
                                    title: 'Try a demo stream',
                                    line:
                                        'Radiomast reference${metaSeparator}MP3 128k',
                                    onTap: onDemo,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 16),
                            // The drop zone takes the height left, 120 to 196, and
                            // the foot follows it.
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Flexible(
                                    child: ConstrainedBox(
                                      constraints: const BoxConstraints(
                                        minHeight: 120,
                                        maxHeight: 196,
                                      ),
                                      child: _DropZone(
                                        formats:
                                            c.maxWidth >=
                                            WelcomeStage.formatsWidth,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 18),
                                  _Foot(onClose: close),
                                ],
                              ),
                            ),
                          ],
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
}

/// The four ways in: on one row 148 high, or two by two on a narrow
/// page, 12 apart either way.
class _WayRows extends StatelessWidget {
  const _WayRows({required this.ways, required this.twoRows});

  final List<Widget> ways;
  final bool twoRows;

  @override
  Widget build(BuildContext context) {
    Widget row(List<Widget> items) => SizedBox(
      height: 148,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: items,
      ),
    );
    if (!twoRows) return row(ways);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [row(ways.sublist(0, 2)), row(ways.sublist(2))],
    );
  }
}

/// One way in: a 148 card, corner 28, its icon in a 48 tile, the title
/// and a line at its foot, the key that does the same at the top right.
class _Way extends StatelessWidget {
  const _Way({
    required this.glyph,
    required this.title,
    required this.onTap,
    this.line,
    this.keys,
    this.below,
    this.primary = false,
  });

  final Glyph glyph;
  final String title;
  final String? line;
  final String? keys;
  final Widget? below;
  final bool primary;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final shape = Tokens.shape(28);
    final ink = primary ? Tokens.onAccent : Tokens.fg;
    final shade = Tokens.onAccent.withValues(alpha: 0.1);
    return Semantics(
      button: true,
      label: [title, if (line case final l?) metaSpoken(l)].join(', '),
      onTap: onTap,
      child: FocusRing(
        shape: shape,
        child: Material(
          color: primary ? Tokens.accent : Tokens.surface,
          shape: shape,
          child: InkWell(
            onTap: onTap,
            customBorder: shape,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 18),
              child: Stack(
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 48,
                        height: 48,
                        alignment: Alignment.center,
                        decoration: ShapeDecoration(
                          color: primary ? shade : Tokens.tonal,
                          shape: primary
                              ? const CircleBorder()
                              : Tokens.shape(Tokens.rMd),
                        ),
                        child: GlyphIcon(glyph, size: 22, color: ink),
                      ),
                      const Spacer(),
                      ExcludeSemantics(
                        child: Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Tokens.body.copyWith(
                            fontSize: 17,
                            height: 22 / 17,
                            fontWeight: FontWeight.w600,
                            color: ink,
                          ),
                        ),
                      ),
                      if (line != null) ...[
                        const SizedBox(height: 3),
                        ExcludeSemantics(
                          child: MetaLine.text(
                            line!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Tokens.body.copyWith(
                              fontSize: 13,
                              height: 18 / 13,
                              color: primary
                                  ? Tokens.onAccent.withValues(alpha: 0.72)
                                  : Tokens.fgDim,
                            ),
                          ),
                        ),
                      ],
                      if (below != null) ...[const SizedBox(height: 8), below!],
                    ],
                  ),
                  if (keys != null)
                    Positioned(
                      right: -2,
                      top: 0,
                      child: ExcludeSemantics(
                        child: KeyCap(
                          keys!,
                          fill: primary ? shade : null,
                          ink: primary ? Tokens.onAccent : null,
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
}

class _ServerChip extends StatelessWidget {
  const _ServerChip({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final shape = Tokens.shape(Tokens.rXs);
    return Semantics(
      button: true,
      label: 'Connect $label',
      excludeSemantics: true,
      onTap: onTap,
      child: FocusRing(
        shape: shape,
        child: Material(
          color: Tokens.surface3,
          shape: shape,
          child: InkWell(
            onTap: onTap,
            customBorder: shape,
            child: Container(
              height: 28,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              alignment: Alignment.center,
              child: Text(
                label,
                style: Tokens.body.copyWith(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The drop zone: the hint that the whole window takes a drop, with the
/// formats it reads.
class _DropZone extends StatelessWidget {
  const _DropZone({required this.formats});

  /// Room for the formats beside the text.
  final bool formats;

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _DashedRoundRect(Tokens.line2, radius: 32, width: 2),
    // Fills the height it is given, its content in the middle.
    child: Align(
      alignment: Alignment.centerLeft,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 36),
        child: Row(
          spacing: 24,
          children: [
            Container(
              width: 72,
              height: 72,
              alignment: Alignment.center,
              decoration: ShapeDecoration(
                color: Tokens.surface,
                shape: Tokens.shape(Tokens.rLg),
              ),
              child: GlyphIcon(Glyphs.upload, size: 30, color: Tokens.fg),
            ),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Drop music here',
                    style: Tokens.body.copyWith(
                      fontSize: 18,
                      height: 24 / 18,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Files, folders, playlists and cue sheets. Dropping on the '
                    'queue later works the same way.',
                    style: Tokens.body.copyWith(
                      fontSize: 13.5,
                      height: 20 / 13.5,
                      color: Tokens.fgDim,
                    ),
                  ),
                ],
              ),
            ),
            if (formats)
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 330),
                child: Wrap(
                  alignment: WrapAlignment.end,
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final f in WelcomeStage.formats)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: ShapeDecoration(
                          color: Tokens.surface,
                          shape: Tokens.shape(6),
                        ),
                        child: Text(
                          f,
                          style: Tokens.numeric.copyWith(
                            fontSize: 11.5,
                            height: 16 / 11.5,
                            color: Tokens.fgDim,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

class _Foot extends StatelessWidget {
  const _Foot({this.onClose});

  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    final style = Tokens.body.copyWith(fontSize: 13, color: Tokens.fgFaint);
    final strong = TextStyle(color: Tokens.fgDim, fontWeight: FontWeight.w600);
    final close = onClose;
    return Row(
      spacing: 12,
      children: [
        GlyphIcon(Glyphs.notice, size: 16, color: Tokens.fgFaint),
        Expanded(
          child: Text.rich(
            TextSpan(
              style: style,
              children: [
                const TextSpan(
                  text: 'Nothing is saved until you play something. ',
                ),
                TextSpan(text: 'Library', style: strong),
                const TextSpan(text: ', '),
                TextSpan(text: 'Effects', style: strong),
                const TextSpan(text: ' and '),
                TextSpan(text: 'Console', style: strong),
                const TextSpan(text: ' are already open in the sidebar.'),
              ],
            ),
          ),
        ),
        if (close != null)
          Semantics(
            button: true,
            label: 'Back to the player',
            excludeSemantics: true,
            onTap: close,
            child: FocusRing(
              child: InkWell(
                onTap: close,
                customBorder: Tokens.shape(Tokens.rXs),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 8,
                  children: [
                    Text(
                      'Back to the player',
                      style: style.copyWith(
                        color: Tokens.fg,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const KeyCap('Esc'),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// The board's shapes, 440 by 330: a twelve-lobed cookie holding the
/// rounded-square play, a sunny, a tilted pill, a ring, and the seek
/// line's wave beside a rail, flat in the tokens' tones, with the app's
/// mark in the cookie.
class WelcomeHero extends StatelessWidget {
  const WelcomeHero({super.key});

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 440,
    height: 330,
    child: Stack(
      children: [
        Positioned.fill(
          child: CustomPaint(painter: _HeroPainter(Tokens.palette)),
        ),
        // The app's own mark, large, in the middle of the cookie, where
        // the board drew a play square.
        const Positioned(left: 150, top: 60, child: StudioMark(size: 200)),
      ],
    ),
  );
}

/// A shape of [lobes] lobes round ([cx], [cy]), as the board's
/// shape_path draws it.
Path lobedShape(
  double cx,
  double cy,
  double r,
  int lobes,
  double depth, {
  double rot = 0,
  int n = 240,
}) {
  final path = Path();
  for (var i = 0; i < n; i++) {
    final t = 2 * math.pi * i / n;
    final rr =
        r * (1 - depth + depth * (0.5 + 0.5 * math.cos(lobes * (t + rot))));
    final p = Offset(cx + rr * math.cos(t), cy + rr * math.sin(t));
    i == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
  }
  return path..close();
}

class _HeroPainter extends CustomPainter {
  _HeroPainter(this.palette);

  final Palette palette;

  @override
  void paint(Canvas canvas, Size size) {
    Paint fill(Color c) => Paint()..color = c;
    canvas.drawPath(
      lobedShape(250, 160, 150, 12, 0.085),
      fill(palette.surface),
    );
    canvas.drawPath(
      lobedShape(388, 52, 40, 8, 0.16, rot: 0.2),
      fill(palette.surface4),
    );
    canvas
      ..save()
      ..translate(93, 255)
      ..rotate(-18 * math.pi / 180)
      ..translate(-93, -255)
      ..drawRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTWH(18, 226, 150, 58),
          const Radius.circular(29),
        ),
        fill(palette.tonal),
      )
      ..restore();
    canvas.drawCircle(
      const Offset(88, 70),
      20,
      Paint()
        ..color = palette.line2
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
    // The wave: 200 wide, 7 deep, four periods, as the board's WAVE.
    const w = 200.0, amp = 7.0, per = 4.0, y0 = 10.0;
    const n = 100;
    final wave = Path();
    for (var i = 0; i <= n; i++) {
      final x = 150 + i * w / n;
      final y = 268 + y0 + amp * math.sin(i / n * 2 * math.pi * per);
      i == 0 ? wave.moveTo(x, y) : wave.lineTo(x, y);
    }
    canvas.drawPath(
      wave,
      Paint()
        ..color = palette.accent
        ..style = PaintingStyle.stroke
        ..strokeWidth = 5
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(356, 273, 40, 5),
        const Radius.circular(2.5),
      ),
      fill(palette.trackOff),
    );
  }

  @override
  bool shouldRepaint(_HeroPainter old) => old.palette != palette;
}

class _DashedRoundRect extends CustomPainter {
  const _DashedRoundRect(
    this.color, {
    required this.radius,
    required this.width,
  });

  final Color color;
  final double radius, width;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = (Offset.zero & size).deflate(width / 2);
    final path = Path()
      ..addRRect(RRect.fromRectAndRadius(rect, Radius.circular(radius)));
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = width;
    for (final metric in path.computeMetrics()) {
      for (var d = 0.0; d < metric.length; d += 10) {
        canvas.drawPath(
          metric.extractPath(d, math.min(d + 6, metric.length)),
          paint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_DashedRoundRect old) =>
      old.color != color || old.radius != radius || old.width != width;
}
