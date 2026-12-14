import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// The icons of the design board: stroked line drawings on a 24 grid,
/// 2 wide with round ends and joins, some parts filled. [GlyphIcon]
/// draws one in the ambient [IconTheme], as [Icon] does.
@immutable
class Glyph {
  const Glyph(this.shapes);

  final List<GlyphShape> shapes;
}

/// One part of a [Glyph], in the 24 grid.
@immutable
sealed class GlyphShape {
  const GlyphShape({this.fill = false});

  /// Filled rather than stroked.
  final bool fill;

  Path build();
}

class GlyphPath extends GlyphShape {
  const GlyphPath(this.d, {super.fill});

  /// SVG path data.
  final String d;

  static final _cache = <String, Path>{};

  @override
  Path build() => _cache[d] ??= parseSvgPath(d);
}

class GlyphCircle extends GlyphShape {
  const GlyphCircle(this.cx, this.cy, this.r, {super.fill});

  final double cx, cy, r;

  @override
  Path build() =>
      Path()..addOval(Rect.fromCircle(center: Offset(cx, cy), radius: r));
}

class GlyphRect extends GlyphShape {
  const GlyphRect(this.x, this.y, this.w, this.h, {this.r = 0, super.fill});

  final double x, y, w, h, r;

  @override
  Path build() => Path()
    ..addRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(x, y, w, h), Radius.circular(r)),
    );
}

/// A [Glyph] drawn at [size] (the ambient icon size when null) in
/// [color] (the ambient icon colour when null).
class GlyphIcon extends StatelessWidget {
  const GlyphIcon(
    this.glyph, {
    super.key,
    this.size,
    this.color,
    this.strokeWidth = 2,
    this.semanticLabel,
  });

  final Glyph glyph;
  final double? size;
  final Color? color;

  /// In the 24 grid.
  final double strokeWidth;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final theme = IconTheme.of(context);
    final s = size ?? theme.size ?? 24;
    final c = color ?? theme.color ?? const Color(0xFF000000);
    final paint = CustomPaint(
      size: Size.square(s),
      painter: _GlyphPainter(glyph, c, strokeWidth),
    );
    return Semantics(
      label: semanticLabel,
      excludeSemantics: semanticLabel == null,
      child: ExcludeSemantics(
        child: SizedBox.square(dimension: s, child: paint),
      ),
    );
  }
}

class _GlyphPainter extends CustomPainter {
  _GlyphPainter(this.glyph, this.color, this.strokeWidth);

  final Glyph glyph;
  final Color color;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 24, size.height / 24);
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..isAntiAlias = true;
    final fill = Paint()
      ..color = color
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;
    for (final s in glyph.shapes) {
      canvas.drawPath(s.build(), s.fill ? fill : stroke);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_GlyphPainter old) =>
      old.glyph != glyph ||
      old.color != color ||
      old.strokeWidth != strokeWidth;
}

/// The board's icon set.
abstract final class Glyphs {
  static const search = Glyph([
    GlyphCircle(11.0, 11.0, 7.0),
    GlyphPath('M20 20l-3.5-3.5'),
  ]);
  static const play = Glyph([
    GlyphPath(
      'M7.5 4.8v14.4a.8.8 0 0 0 1.2.7l11.4-7.2a.8.8 0 0 0 0-1.4L8.7 4.1a.8.8 0 0 0-1.2.7z',
      fill: true,
    ),
  ]);
  static const pause = Glyph([
    GlyphRect(6.0, 4.5, 4.2, 15.0, r: 1.2, fill: true),
    GlyphRect(13.8, 4.5, 4.2, 15.0, r: 1.2, fill: true),
  ]);
  static const prev = Glyph([
    GlyphPath(
      'M18 5.6v12.8a.8.8 0 0 1-1.2.7L7.6 12.7a.8.8 0 0 1 0-1.4l9.2-6.4a.8.8 0 0 1 1.2.7z',
      fill: true,
    ),
    GlyphPath('M6 5v14'),
  ]);
  static const next = Glyph([
    GlyphPath(
      'M6 5.6v12.8a.8.8 0 0 0 1.2.7l9.2-6.4a.8.8 0 0 0 0-1.4L7.2 4.9A.8.8 0 0 0 6 5.6z',
      fill: true,
    ),
    GlyphPath('M18 5v14'),
  ]);
  static const shuffle = Glyph([
    GlyphPath('M3 7h3c2.2 0 3.4 1.2 4.5 3l3 4.8c1.1 1.8 2.3 2.2 4.5 2.2h3'),
    GlyphPath('M3 17h3c1.2 0 2-.3 2.8-1'),
    GlyphPath('M15.2 8c.8-.7 1.6-1 2.8-1h3'),
    GlyphPath('M18.5 4.5L21 7l-2.5 2.5M18.5 14.5L21 17l-2.5 2.5'),
  ]);
  static const repeat = Glyph([
    GlyphPath('M17 2.5L20 5.5l-3 3'),
    GlyphPath('M4 11.5v-2a4 4 0 0 1 4-4h12'),
    GlyphPath('M7 21.5l-3-3 3-3'),
    GlyphPath('M20 12.5v2a4 4 0 0 1-4 4H4'),
  ]);
  static const repeatOne = Glyph([
    GlyphPath('M17 2.5L20 5.5l-3 3'),
    GlyphPath('M4 11.5v-2a4 4 0 0 1 4-4h12'),
    GlyphPath('M7 21.5l-3-3 3-3'),
    GlyphPath('M20 12.5v2a4 4 0 0 1-4 4H4'),
    GlyphPath('M11 10.5l1.5-1v5'),
  ]);
  static const queue = Glyph([
    GlyphPath('M3 6h13M3 11h13M3 16h7'),
    GlyphPath('M15 20.5a2 2 0 1 1 0-.1V12l5-1.5'),
  ]);
  static const library = Glyph([
    GlyphRect(3.0, 4.0, 4.0, 16.0, r: 1.0),
    GlyphRect(9.0, 4.0, 4.0, 16.0, r: 1.0),
    GlyphPath('M15.4 5.4l3.7-1 3.5 14.4-3.7 1z'),
  ]);
  static const disc = Glyph([
    GlyphCircle(12.0, 12.0, 9.0),
    GlyphCircle(12.0, 12.0, 2.5),
    GlyphPath('M12 6.5a5.5 5.5 0 0 1 5.5 5.5'),
  ]);
  static const effects = Glyph([
    GlyphPath(
      'M5 21v-6M5 11V3M12 21v-8M12 9V3M19 21v-4M19 13V3M2 15h6M9 9h6M16 17h6',
    ),
  ]);
  static const engine = Glyph([
    GlyphRect(6.0, 6.0, 12.0, 12.0, r: 2.5),
    GlyphRect(9.5, 9.5, 5.0, 5.0, r: 1.0),
    GlyphPath(
      'M9 2.5v3M15 2.5v3M9 18.5v3M15 18.5v3M2.5 9h3M2.5 15h3M18.5 9h3M18.5 15h3',
    ),
  ]);
  static const console = Glyph([
    GlyphRect(3.0, 4.0, 18.0, 16.0, r: 3.0),
    GlyphPath('M7 9.5l3 2.5-3 2.5M12.5 15h4.5'),
  ]);
  static const lab = Glyph([
    GlyphPath(
      'M9 3h6M10 3v6.2l-5.1 8.6A2.1 2.1 0 0 0 6.7 21h10.6a2.1 2.1 0 0 0 1.8-3.2L14 9.2V3',
    ),
    GlyphPath('M7.4 15h9.2'),
  ]);
  static const settings = Glyph([
    GlyphCircle(12.0, 12.0, 3.0),
    GlyphPath(
      'M19.4 15a1.6 1.6 0 0 0 .3 1.8l.1.1a2 2 0 1 1-2.8 2.8l-.1-.1a1.6 1.6 0 0 0-1.8-.3 1.6 1.6 0 0 0-1 1.5v.2a2 2 0 1 1-4 0v-.1a1.6 1.6 0 0 0-1-1.5 1.6 1.6 0 0 0-1.8.3l-.1.1a2 2 0 1 1-2.8-2.8l.1-.1a1.6 1.6 0 0 0 .3-1.8 1.6 1.6 0 0 0-1.5-1H3a2 2 0 1 1 0-4h.1a1.6 1.6 0 0 0 1.5-1 1.6 1.6 0 0 0-.3-1.8l-.1-.1a2 2 0 1 1 2.8-2.8l.1.1a1.6 1.6 0 0 0 1.8.3H9a1.6 1.6 0 0 0 1-1.5V3a2 2 0 1 1 4 0v.1a1.6 1.6 0 0 0 1 1.5 1.6 1.6 0 0 0 1.8-.3l.1-.1a2 2 0 1 1 2.8 2.8l-.1.1a1.6 1.6 0 0 0-.3 1.8V9a1.6 1.6 0 0 0 1.5 1h.2a2 2 0 1 1 0 4h-.1a1.6 1.6 0 0 0-1.5 1z',
    ),
  ]);
  static const chevronLeft = Glyph([GlyphPath('M15 18l-6-6 6-6')]);
  static const chevronRight = Glyph([GlyphPath('M9 18l6-6-6-6')]);
  static const chevronDown = Glyph([GlyphPath('M6 9l6 6 6-6')]);
  static const chevronUp = Glyph([GlyphPath('M6 15l6-6 6 6')]);
  static const collapse = Glyph([GlyphPath('M11 17l-5-5 5-5M18 17l-5-5 5-5')]);

  /// [collapse] mirrored: the sidebar opens.
  static const collapseRight = Glyph([
    GlyphPath('M13 17l5-5-5-5M6 17l5-5-5-5'),
  ]);
  static const volume = Glyph([
    GlyphPath('M11 5L6.5 9H3v6h3.5L11 19z'),
    GlyphPath('M15.5 8.5a5 5 0 0 1 0 7M18.5 5.5a9 9 0 0 1 0 13'),
  ]);

  /// [volume] muted: the speaker and a cross.
  static const volumeOff = Glyph([
    GlyphPath('M11 5L6.5 9H3v6h3.5L11 19z'),
    GlyphPath('M15.5 9.5l5 5M20.5 9.5l-5 5'),
  ]);

  /// A plain arrow to the right, for a chain of steps.
  static const arrowRight = Glyph([GlyphPath('M4 12h16M14 6l6 6-6 6')]);

  /// [heart], filled: a favourite.
  static const heartFilled = Glyph([
    GlyphPath(
      'M12 20s-7.5-4.4-7.5-10A4.2 4.2 0 0 1 12 7.3 4.2 4.2 0 0 1 19.5 10c0 5.6-7.5 10-7.5 10z',
      fill: true,
    ),
    GlyphPath(
      'M12 20s-7.5-4.4-7.5-10A4.2 4.2 0 0 1 12 7.3 4.2 4.2 0 0 1 19.5 10c0 5.6-7.5 10-7.5 10z',
    ),
  ]);

  /// The keys of a key cap: up, down, Enter.
  static const arrowUpKey = Glyph([GlyphPath('M12 20V4M5 11l7-7 7 7')]);
  static const arrowDownKey = Glyph([GlyphPath('M12 4v16M5 13l7 7 7-7')]);
  static const enterKey = Glyph([
    GlyphPath('M20 5v6a4 4 0 0 1-4 4H5M10 10l-5 5 5 5'),
  ]);
  static const dock = Glyph([
    GlyphRect(3.0, 4.0, 18.0, 16.0, r: 3.0),
    GlyphPath('M15 4v16'),
  ]);
  static const info = Glyph([
    GlyphCircle(12.0, 12.0, 9.0),
    GlyphPath('M12 11v5.5M12 7.6v.1'),
  ]);
  static const chapters = Glyph([
    GlyphPath('M4 6h3M4 12h3M4 18h3M10 6h10M10 12h10M10 18h10'),
  ]);
  static const close = Glyph([GlyphPath('M6 6l12 12M18 6L6 18')]);
  static const plus = Glyph([GlyphPath('M12 5v14M5 12h14')]);
  static const minus = Glyph([GlyphPath('M5 12h14')]);
  static const more = Glyph([
    GlyphCircle(12.0, 5.5, 1.6, fill: true),
    GlyphCircle(12.0, 12.0, 1.6, fill: true),
    GlyphCircle(12.0, 18.5, 1.6, fill: true),
  ]);
  static const grid = Glyph([
    GlyphRect(4.0, 4.0, 7.0, 7.0, r: 2.0),
    GlyphRect(13.0, 4.0, 7.0, 7.0, r: 2.0),
    GlyphRect(4.0, 13.0, 7.0, 7.0, r: 2.0),
    GlyphRect(13.0, 13.0, 7.0, 7.0, r: 2.0),
  ]);
  static const rows = Glyph([GlyphPath('M4 6h16M4 12h16M4 18h16')]);
  static const sort = Glyph([
    GlyphPath('M7 4v16M4 17l3 3 3-3M13 6h8M13 12h6M13 18h3'),
  ]);
  static const heart = Glyph([
    GlyphPath(
      'M12 20s-7.5-4.4-7.5-10A4.2 4.2 0 0 1 12 7.3 4.2 4.2 0 0 1 19.5 10c0 5.6-7.5 10-7.5 10z',
    ),
  ]);
  static const folder = Glyph([
    GlyphPath(
      'M3 7.5A2.5 2.5 0 0 1 5.5 5H9l2 2h7.5A2.5 2.5 0 0 1 21 9.5v7a2.5 2.5 0 0 1-2.5 2.5h-13A2.5 2.5 0 0 1 3 16.5z',
    ),
  ]);
  static const server = Glyph([
    GlyphRect(3.0, 4.0, 18.0, 7.0, r: 2.0),
    GlyphRect(3.0, 13.0, 18.0, 7.0, r: 2.0),
    GlyphPath('M7 7.5h.01M7 16.5h.01'),
  ]);
  static const link = Glyph([
    GlyphPath('M10 14a4.5 4.5 0 0 0 6.4 0l3-3a4.5 4.5 0 0 0-6.4-6.4l-1 1'),
    GlyphPath('M14 10a4.5 4.5 0 0 0-6.4 0l-3 3a4.5 4.5 0 0 0 6.4 6.4l1-1'),
  ]);
  static const check = Glyph([GlyphPath('M5 12.5l4.5 4.5L19 7.5')]);
  static const undo = Glyph([
    GlyphPath('M9 14L4 9l5-5'),
    GlyphPath('M4 9h11a5 5 0 0 1 0 10h-3'),
  ]);
  static const zoomIn = Glyph([
    GlyphCircle(11.0, 11.0, 7.0),
    GlyphPath('M20 20l-3.5-3.5M8 11h6M11 8v6'),
  ]);
  static const zoomOut = Glyph([
    GlyphCircle(11.0, 11.0, 7.0),
    GlyphPath('M20 20l-3.5-3.5M8 11h6'),
  ]);
  static const fit = Glyph([
    GlyphPath(
      'M4 9V5a1 1 0 0 1 1-1h4M20 9V5a1 1 0 0 0-1-1h-4M4 15v4a1 1 0 0 0 1 1h4M20 15v4a1 1 0 0 1-1 1h-4',
    ),
  ]);
  static const follow = Glyph([
    GlyphPath('M12 7v14'),
    GlyphPath('M8 3h8l-4 4z'),
  ]);
  static const drag = Glyph([
    GlyphCircle(9.0, 6.0, 1.4, fill: true),
    GlyphCircle(15.0, 6.0, 1.4, fill: true),
    GlyphCircle(9.0, 12.0, 1.4, fill: true),
    GlyphCircle(15.0, 12.0, 1.4, fill: true),
    GlyphCircle(9.0, 18.0, 1.4, fill: true),
    GlyphCircle(15.0, 18.0, 1.4, fill: true),
  ]);
  static const playnext = Glyph([
    GlyphPath('M3 6h11M3 12h11M3 18h7'),
    GlyphPath(
      'M15 14.5v6.2a.6.6 0 0 0 .9.5l4.9-3.1a.6.6 0 0 0 0-1l-4.9-3.1a.6.6 0 0 0-.9.5z',
      fill: true,
    ),
  ]);
  static const move = Glyph([GlyphPath('M12 3v18M8 7l4-4 4 4M8 17l4 4 4-4')]);
  static const playlistSave = Glyph([
    GlyphPath('M3 6h12M3 12h12M3 18h7M18 14v7M14.5 17.5h7'),
  ]);
  static const trash = Glyph([
    GlyphPath(
      'M4 7h16M9.5 7V4.5h5V7M6.2 7l.9 12.2A2 2 0 0 0 9.1 21h5.8a2 2 0 0 0 2-1.8L17.8 7M10 11v6M14 11v6',
    ),
  ]);
  static const keyboard = Glyph([
    GlyphRect(2.5, 6.0, 19.0, 12.0, r: 2.5),
    GlyphPath('M6.5 10h.01M10 10h.01M14 10h.01M17.5 10h.01M7.5 14h9'),
  ]);
  static const back = Glyph([GlyphPath('M20 12H5M11 18l-6-6 6-6')]);
  static const copy = Glyph([
    GlyphRect(8.5, 8.5, 12.0, 12.0, r: 2.5),
    GlyphPath(
      'M15.5 8.5V6a2.5 2.5 0 0 0-2.5-2.5H6A2.5 2.5 0 0 0 3.5 6v7A2.5 2.5 0 0 0 6 15.5h2.5',
    ),
  ]);
  static const warn = Glyph([
    GlyphPath(
      'M10.3 4.1L2.6 17.5A2 2 0 0 0 4.3 20.5h15.4a2 2 0 0 0 1.7-3L13.7 4.1a2 2 0 0 0-3.4 0z',
    ),
    GlyphPath('M12 9.5v4.5M12 17.2v.1'),
  ]);
  static const signout = Glyph([
    GlyphPath(
      'M9 20.5H6A2.5 2.5 0 0 1 3.5 18V6A2.5 2.5 0 0 1 6 3.5h3M15.5 16.5L20 12l-4.5-4.5M20 12H9',
    ),
  ]);
  static const arrowUpRight = Glyph([GlyphPath('M7 17L17 7M8.5 7H17v8.5')]);
  static const globe = Glyph([
    GlyphCircle(12.0, 12.0, 9.0),
    GlyphPath('M3 12h18M12 3a13.5 13.5 0 0 1 0 18M12 3a13.5 13.5 0 0 0 0 18'),
  ]);
  static const wave = Glyph([
    GlyphPath('M3 12h1.5M7 8v8M10.5 4.5v15M14 9v6M17.5 6.5v11M21 11v2'),
  ]);
  static const note = Glyph([
    GlyphPath('M9 18V5.5l11-2V16'),
    GlyphCircle(6.5, 18.0, 2.5),
    GlyphCircle(17.5, 16.0, 2.5),
  ]);
  static const speed = Glyph([
    GlyphPath('M12 14.5l4.5-4.5'),
    GlyphPath('M3.5 18a9 9 0 1 1 17 0'),
  ]);
  static const sun = Glyph([
    GlyphCircle(12.0, 12.0, 4.0),
    GlyphPath(
      'M12 2.5v2M12 19.5v2M2.5 12h2M19.5 12h2M5.3 5.3l1.4 1.4M17.3 17.3l1.4 1.4M5.3 18.7l1.4-1.4M17.3 6.7l1.4-1.4',
    ),
  ]);
  static const moon = Glyph([
    GlyphPath('M20 14.5A8 8 0 1 1 9.5 4a6.5 6.5 0 0 0 10.5 10.5z'),
  ]);

  /// The board's System theme: a disc half filled.
  static const themeSystem = Glyph([
    GlyphCircle(12.0, 12.0, 8.5),
    GlyphPath('M12 3.5a8.5 8.5 0 0 1 0 17z', fill: true),
  ]);
  static const command = Glyph([
    GlyphPath(
      'M9 6.5A2.5 2.5 0 1 0 6.5 9H17.5A2.5 2.5 0 1 0 15 6.5v11A2.5 2.5 0 1 0 17.5 15h-11A2.5 2.5 0 1 0 9 17.5z',
    ),
  ]);
  static const prompt = Glyph([GlyphPath('M5 7l5 5-5 5M12 18h7')]);
  static const clock = Glyph([
    GlyphCircle(12.0, 12.0, 9.0),
    GlyphPath('M12 7v5l3 2'),
  ]);
  static const user = Glyph([
    GlyphCircle(12.0, 8.0, 4.0),
    GlyphPath('M4.5 20.5a7.5 7.5 0 0 1 15 0'),
  ]);
  static const star = Glyph([
    GlyphPath(
      'M12 3.5l2.6 5.3 5.9.9-4.3 4.1 1 5.8L12 16.9l-5.2 2.7 1-5.8L3.5 9.7l5.9-.9z',
    ),
  ]);
  static const filter = Glyph([GlyphPath('M3.5 5h17l-6.5 7.5V19l-4 2v-8.5z')]);
  static const loop = Glyph([
    GlyphPath('M17 2.5L20 5.5l-3 3'),
    GlyphPath('M4 11.5v-2a4 4 0 0 1 4-4h12'),
    GlyphPath('M7 21.5l-3-3 3-3'),
    GlyphPath('M20 12.5v2a4 4 0 0 1-4 4H4'),
  ]);
  static const abLoop = Glyph([
    GlyphPath('M3 18l3.2-11h1.6L11 18M4.2 14h5.6'),
    GlyphPath('M14 7h4a2.5 2.5 0 0 1 0 5h-4zM14 12h4.5a3 3 0 0 1 0 6H14z'),
  ]);
  static const eq = Glyph([
    GlyphRect(4.0, 10.0, 3.2, 10.0, r: 1.0, fill: true),
    GlyphRect(10.4, 4.0, 3.2, 16.0, r: 1.0, fill: true),
    GlyphRect(16.8, 13.0, 3.2, 7.0, r: 1.0, fill: true),
  ]);
  static const bell = Glyph([
    GlyphPath('M6 16V11a6 6 0 0 1 12 0v5l1.5 2h-15z'),
    GlyphPath('M10 20.5a2 2 0 0 0 4 0'),
  ]);
  static const pin = Glyph([
    GlyphPath('M12 21s-6.5-6.2-6.5-11a6.5 6.5 0 0 1 13 0c0 4.8-6.5 11-6.5 11z'),
    GlyphCircle(12.0, 10.0, 2.3),
  ]);
  static const battery = Glyph([
    GlyphRect(2.5, 7.0, 17.0, 10.0, r: 2.5),
    GlyphRect(4.5, 9.0, 11.0, 6.0, r: 1.0, fill: true),
    GlyphPath('M21.5 10.5v3'),
  ]);
  static const signal = Glyph([
    GlyphPath(
      'M3 19h3v-4H3zM8.5 19h3v-8h-3zM14 19h3V7h-3zM19.5 19h2.5V3h-2.5z',
      fill: true,
    ),
  ]);
  static const wifi = Glyph([
    GlyphPath(
      'M2.5 9a14 14 0 0 1 19 0M5.5 12.5a9.5 9.5 0 0 1 13 0M8.5 16a5 5 0 0 1 7 0',
    ),
    GlyphCircle(12.0, 19.2, 1.3, fill: true),
  ]);
  static const tune = Glyph([
    GlyphPath('M4 6h9M17 6h3M4 12h3M11 12h9M4 18h11M19 18h1'),
    GlyphCircle(15.0, 6.0, 2.0),
    GlyphCircle(9.0, 12.0, 2.0),
    GlyphCircle(17.0, 18.0, 2.0),
  ]);
  static const expand = Glyph([GlyphPath('M6 9l6 6 6-6')]);
  static const hd = Glyph([
    GlyphRect(3.0, 5.5, 18.0, 13.0, r: 3.0),
    GlyphPath('M7 9.5v5M7 12h3.2M10.2 9.5v5M13.8 9.5v5h1.4a2.5 2.5 0 0 0 0-5z'),
  ]);
  static const auto = Glyph([
    GlyphCircle(12.0, 12.0, 8.5),
    GlyphPath('M12 3.5a8.5 8.5 0 0 1 0 17z', fill: true),
  ]);
  static const range = Glyph([
    GlyphPath('M8 4H5v16h3M16 4h3v16h-3'),
    GlyphPath('M9.5 12h5'),
  ]);
  static const addToQueue = Glyph([
    GlyphPath('M3 6h12M3 12h12M3 18h7M18 14v7M14.5 17.5h7'),
  ]);

  // The Effects board's own set.
  static const power = Glyph([GlyphPath('M18.4 6.6a9 9 0 1 1-12.8 0M12 2v10')]);
  static const redo = Glyph([
    GlyphPath('M15 14l5-5-5-5'),
    GlyphPath('M20 9H9.5a5.5 5.5 0 0 0 0 11H13'),
  ]);
  static const undoFx = Glyph([
    GlyphPath('M9 14L4 9l5-5'),
    GlyphPath('M4 9h10.5a5.5 5.5 0 0 1 0 11H11'),
  ]);
  static const save = Glyph([
    GlyphPath(
      'M19 21H5a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h11l5 5v11a2 2 0 0 1-2 2z',
    ),
    GlyphPath('M17 21v-7H7v7M7 3v4h8'),
  ]);

  /// Around the chain: the dashes of the board's dashed line, drawn.
  static const bypass = Glyph([
    GlyphPath('M2 15h5l3-6h4l3 6h5'),
    GlyphPath('M7 15h2M12 15h2'),
  ]);
  static const edit = Glyph([
    GlyphPath('M12 20h9M16.5 3.5a2.1 2.1 0 0 1 3 3L7 19l-4 1 1-4z'),
  ]);
  static const reset = Glyph([
    GlyphPath('M3 12a9 9 0 1 0 3-6.7L3 8'),
    GlyphPath('M3 3v5h5'),
  ]);
  static const bass = Glyph([
    GlyphPath('M4 10v4M8 6v12M12 9v6M16 11v2M20 11.5v1'),
  ]);
  static const treble = Glyph([
    GlyphPath('M4 11.5v1M8 11v2M12 9v6M16 6v12M20 10v4'),
  ]);
  static const compressor = Glyph([
    GlyphPath('M12 2v7M9 6l3 3 3-3M12 22v-7M9 18l3-3 3 3M4 12h16'),
  ]);
  static const headphones = Glyph([
    GlyphPath('M3 18v-6a9 9 0 0 1 18 0v6'),
    GlyphPath('M21 19a2 2 0 0 1-2 2h-1v-6h3zM3 19a2 2 0 0 0 2 2h1v-6H3z'),
  ]);
  static const sub = Glyph([
    GlyphRect(5.0, 3.0, 14.0, 18.0, r: 3.0),
    GlyphCircle(12.0, 14.0, 3.5),
    GlyphCircle(12.0, 7.0, 1.0),
  ]);
  static const stereoWidth = Glyph([
    GlyphPath('M3 12h18M7 8l-4 4 4 4M17 8l4 4-4 4M12 5v14'),
  ]);
  static const sparkle = Glyph([
    GlyphPath(
      'M12 3v4M12 17v4M3 12h4M17 12h4M6 6l2.5 2.5M15.5 15.5L18 18M6 18l2.5-2.5M15.5 8.5L18 6',
    ),
  ]);

  /// The first run's eyebrow: a four-point star and a small one.
  static const twinkle = Glyph([
    GlyphPath('M12 3l1.9 5.1L19 10l-5.1 1.9L12 17l-1.9-5.1L5 10l5.1-1.9z'),
    GlyphPath('M19 15.5l.8 1.7 1.7.8-1.7.8-.8 1.7-.8-1.7-1.7-.8 1.7-.8z'),
  ]);
  static const loud = Glyph([
    GlyphPath('M3 12h2M7 8v8M11 5v14M15 8v8M19 10v4'),
  ]);
  static const diamond = Glyph([GlyphPath('M12 3L21 12 12 21 3 12z')]);
  static const gear = Glyph([
    GlyphCircle(12.0, 12.0, 3.0),
    GlyphPath(
      'M19.4 15a1.6 1.6 0 0 0 .3 1.8l.1.1a2 2 0 1 1-2.8 2.8l-.1-.1a1.6 1.6 0 0 0-1.8-.3 1.6 1.6 0 0 0-1 1.5V21a2 2 0 1 1-4 0v-.1a1.6 1.6 0 0 0-1-1.5 1.6 1.6 0 0 0-1.8.3l-.1.1a2 2 0 1 1-2.8-2.8l.1-.1a1.6 1.6 0 0 0 .3-1.8 1.6 1.6 0 0 0-1.5-1H3a2 2 0 1 1 0-4h.1a1.6 1.6 0 0 0 1.5-1 1.6 1.6 0 0 0-.3-1.8l-.1-.1a2 2 0 1 1 2.8-2.8l.1.1a1.6 1.6 0 0 0 1.8.3H9a1.6 1.6 0 0 0 1-1.5V3a2 2 0 1 1 4 0v.1a1.6 1.6 0 0 0 1 1.5 1.6 1.6 0 0 0 1.8-.3l.1-.1a2 2 0 1 1 2.8 2.8l-.1.1a1.6 1.6 0 0 0-.3 1.8V9a1.6 1.6 0 0 0 1.5 1H21a2 2 0 1 1 0 4h-.1a1.6 1.6 0 0 0-1.5 1z',
    ),
  ]);
  static const moreH = Glyph([
    GlyphCircle(5.0, 12.0, 1.4, fill: true),
    GlyphCircle(12.0, 12.0, 1.4, fill: true),
    GlyphCircle(19.0, 12.0, 1.4, fill: true),
  ]);
  static const moreV = Glyph([
    GlyphCircle(12.0, 5.0, 1.4, fill: true),
    GlyphCircle(12.0, 12.0, 1.4, fill: true),
    GlyphCircle(12.0, 19.0, 1.4, fill: true),
  ]);
  static const dragDots = Glyph([
    GlyphCircle(9.0, 6.0, 1.3, fill: true),
    GlyphCircle(15.0, 6.0, 1.3, fill: true),
    GlyphCircle(9.0, 12.0, 1.3, fill: true),
    GlyphCircle(15.0, 12.0, 1.3, fill: true),
    GlyphCircle(9.0, 18.0, 1.3, fill: true),
    GlyphCircle(15.0, 18.0, 1.3, fill: true),
  ]);
  static const starFx = Glyph([
    GlyphPath(
      'M12 3l2.7 5.6 6.1.9-4.4 4.3 1 6.1L12 17l-5.4 2.9 1-6.1L3.2 9.5l6.1-.9z',
    ),
  ]);
  static const fxLeft = Glyph([GlyphPath('M15 18l-6-6 6-6')]);
  static const fxRight = Glyph([GlyphPath('M9 18l6-6-6-6')]);
  static const fxDown = Glyph([GlyphPath('M6 9l6 6 6-6')]);
  static const fxSearch = Glyph([
    GlyphCircle(11.0, 11.0, 7.0),
    GlyphPath('M16.5 16.5L21 21'),
  ]);
  static const fxPlus = Glyph([GlyphPath('M12 5v14M5 12h14')]);
  static const swipe = Glyph([GlyphPath('M8 12h12M16 8l4 4-4 4M4 8v8')]);
  static const cloud = Glyph([
    GlyphPath('M7 18a5 5 0 1 1 .9-9.9A6 6 0 0 1 19.5 10 4 4 0 0 1 18 18z'),
  ]);
  static const chip = Glyph([
    GlyphRect(6.0, 6.0, 12.0, 12.0, r: 2.0),
    GlyphPath('M9 2v4M15 2v4M9 18v4M15 18v4M2 9h4M2 15h4M18 9h4M18 15h4'),
  ]);
  static const speaker = Glyph([
    GlyphRect(5.0, 2.0, 14.0, 20.0, r: 3.0),
    GlyphCircle(12.0, 14.0, 4.0),
    GlyphPath('M12 6v.5'),
  ]);
  static const buffer = Glyph([
    GlyphRect(3.0, 7.0, 18.0, 10.0, r: 3.0),
    GlyphPath('M7 7v10M11 7v10'),
  ]);
  static const pulse = Glyph([GlyphPath('M2 12h4l3-8 4 16 3-8h6')]);
  static const freeze = Glyph([
    GlyphPath('M12 2v20M4.2 7l15.6 10M4.2 17L19.8 7M9 4l3 2 3-2M9 20l3-2 3 2'),
  ]);
  static const restart = Glyph([
    GlyphPath('M20.5 12a8.5 8.5 0 1 1-2.6-6.1l2.6 2.6'),
    GlyphPath('M20.5 3.5v5h-5'),
  ]);
  static const scroll = Glyph([
    GlyphPath('M12 4v16M8.5 7.5L12 4l3.5 3.5M8.5 16.5L12 20l3.5-3.5'),
  ]);
  static const toggle = Glyph([
    GlyphRect(2.5, 7.0, 19.0, 10.0, r: 5.0),
    GlyphCircle(16.5, 12.0, 2.5),
  ]);
  static const playCircle = Glyph([
    GlyphCircle(12.0, 12.0, 9.0),
    GlyphPath('M10 8.5l5.5 3.5-5.5 3.5z'),
  ]);
  static const loudBars = Glyph([
    GlyphPath('M3 10v4M7 6v12M11 3v18M15 8v8M19 5v14'),
  ]);
  static const visuals = Glyph([
    GlyphPath('M4 20V11M9.3 20V5M14.6 20v-8M20 20V8M3 20h18'),
  ]);
  static const wrench = Glyph([
    GlyphPath(
      'M14.7 6.3a1 1 0 0 0 0 1.4l1.6 1.6a1 1 0 0 0 1.4 0l3.4-3.4a6 6 0 0 1-7.9 7.9l-6.9 6.9a2.1 2.1 0 0 1-3-3l6.9-6.9a6 6 0 0 1 7.9-7.9z',
    ),
  ]);
  static const lock = Glyph([
    GlyphRect(5, 11, 14, 10, r: 2.5),
    GlyphPath('M8 11V8a4 4 0 0 1 8 0v3'),
  ]);
  static const stack = Glyph([
    GlyphPath('M12 3l9 5-9 5-9-5z'),
    GlyphPath('M3 13l9 5 9-5'),
  ]);
  static const book = Glyph([
    GlyphPath('M5 19.5A2.5 2.5 0 0 1 7.5 17H19V3H7.5A2.5 2.5 0 0 0 5 5.5z'),
    GlyphPath('M5 19.5A2.5 2.5 0 0 0 7.5 22H19v-5'),
  ]);
  static const shiftKey = Glyph([GlyphPath('M12 4l8 8h-4v7H8v-7H4z')]);

  // The tools-sys boards (Settings, Console, first launch).
  static const lineError = Glyph([
    GlyphCircle(12.0, 12.0, 9.0),
    GlyphPath('M12 7.5v5.5M12 16.5v.01'),
  ]);
  static const lineWarn = Glyph([
    GlyphPath('M12 3.5L2.5 20h19z'),
    GlyphPath('M12 10v4.5M12 17.5v.01'),
  ]);
  static const notice = Glyph([
    GlyphCircle(12.0, 12.0, 9.0),
    GlyphPath('M12 16v-4.5M12 8v.01'),
  ]);
  static const resetAll = Glyph([
    GlyphPath('M3.5 12a8.5 8.5 0 1 0 2.6-6.1L3.5 8.5'),
    GlyphPath('M3.5 3.5v5h5'),
  ]);
  static const backSys = Glyph([GlyphPath('M19 12H5M11 6l-6 6 6 6')]);
  static const copySys = Glyph([
    GlyphRect(9.0, 9.0, 11.0, 11.0, r: 2.0),
    GlyphPath('M5 15V6a2 2 0 0 1 2-2h8'),
  ]);
  // The first run.
  static const audioFile = Glyph([
    GlyphPath('M14 3H7a2 2 0 0 0-2 2v14a2 2 0 0 0 2 2h10a2 2 0 0 0 2-2V8z'),
    GlyphPath('M14 3v5h5'),
    GlyphCircle(10.5, 16.0, 1.8),
    GlyphPath('M12.3 16v-5l2.7.8'),
  ]);
  static const radio = Glyph([
    GlyphCircle(12.0, 12.0, 2.0),
    GlyphPath(
      'M16.2 7.8a6 6 0 0 1 0 8.4M7.8 16.2a6 6 0 0 1 0-8.4M19.1 4.9a10 10 0 0 1 0 14.2M4.9 19.1a10 10 0 0 1 0-14.2',
    ),
  ]);
  static const upload = Glyph([GlyphPath('M12 15V4M7 9l5-5 5 5M5 20h14')]);
  static const discPlain = Glyph([
    GlyphCircle(12.0, 12.0, 9.0),
    GlyphCircle(12.0, 12.0, 2.5),
  ]);
  static const pushpin = Glyph([
    GlyphPath('M12 16v5M8.5 3h7l-1 6 3.5 4h-12L9.5 9z'),
  ]);
  static const followLog = Glyph([GlyphPath('M12 4v11M7 10l5 5 5-5M5 20h14')]);
  static const history = Glyph([
    GlyphPath('M3.5 12a8.5 8.5 0 1 0 2.6-6.1L3.5 8.5'),
    GlyphPath('M3.5 3.5v5h5M12 7.5V12l3 2'),
  ]);
  static const eye = Glyph([
    GlyphPath(
      'M2.5 12S6 5.5 12 5.5 21.5 12 21.5 12 18 18.5 12 18.5 2.5 12 2.5 12z',
    ),
    GlyphCircle(12.0, 12.0, 3.0),
  ]);
  static const wrapLines = Glyph([
    GlyphPath('M4 6h16M4 12h13a3 3 0 0 1 0 6h-4M15 16l-2 2 2 2M4 18h5'),
  ]);
  static const external = Glyph([
    GlyphPath(
      'M14 4h6v6M10 14L20 4M19 14v4a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2V7a2 2 0 0 1 2-2h4',
    ),
  ]);
}

/// Parses SVG path data (M L H V C S Q T A Z, absolute and relative).
Path parseSvgPath(String d) {
  final path = Path();
  final tokens = RegExp(
    r'[MmLlHhVvCcSsQqTtAaZz]|[-+]?(?:\d+\.?\d*|\.\d+)(?:[eE][-+]?\d+)?',
  ).allMatches(d).map((m) => m.group(0)!).toList();
  var i = 0;
  var cmd = 'M';
  var x = 0.0, y = 0.0, sx = 0.0, sy = 0.0;
  var cx = 0.0, cy = 0.0; // last control point
  var prev = '';
  bool isCmd(String t) => RegExp(r'^[A-Za-z]$').hasMatch(t);
  double n() => double.parse(tokens[i++]);
  // Arc flags may run together ("0 01.5"): read one digit.
  double flag() {
    final t = tokens[i];
    if (t.length > 1 && (t[0] == '0' || t[0] == '1')) {
      tokens[i] = t.substring(1);
      return double.parse(t[0]);
    }
    i++;
    return double.parse(t);
  }

  while (i < tokens.length) {
    if (isCmd(tokens[i])) cmd = tokens[i++];
    final rel = cmd == cmd.toLowerCase();
    final ox = rel ? x : 0.0, oy = rel ? y : 0.0;
    switch (cmd.toUpperCase()) {
      case 'M':
        x = ox + n();
        y = oy + n();
        path.moveTo(x, y);
        sx = x;
        sy = y;
        cmd = rel ? 'l' : 'L';
      case 'L':
        x = ox + n();
        y = oy + n();
        path.lineTo(x, y);
      case 'H':
        x = ox + n();
        path.lineTo(x, y);
      case 'V':
        y = (rel ? y : 0.0) + n();
        path.lineTo(x, y);
      case 'C':
        final x1 = ox + n(), y1 = oy + n();
        cx = ox + n();
        cy = oy + n();
        x = ox + n();
        y = oy + n();
        path.cubicTo(x1, y1, cx, cy, x, y);
      case 'S':
        final c = 'CS'.contains(prev);
        final x1 = c ? 2 * x - cx : x, y1 = c ? 2 * y - cy : y;
        cx = ox + n();
        cy = oy + n();
        x = ox + n();
        y = oy + n();
        path.cubicTo(x1, y1, cx, cy, x, y);
      case 'Q':
        cx = ox + n();
        cy = oy + n();
        x = ox + n();
        y = oy + n();
        path.quadraticBezierTo(cx, cy, x, y);
      case 'T':
        final c = 'QT'.contains(prev);
        cx = c ? 2 * x - cx : x;
        cy = c ? 2 * y - cy : y;
        x = ox + n();
        y = oy + n();
        path.quadraticBezierTo(cx, cy, x, y);
      case 'A':
        final rx = n(), ry = n(), rot = n();
        final large = flag() != 0, sweep = flag() != 0;
        x = ox + n();
        y = oy + n();
        path.arcToPoint(
          Offset(x, y),
          radius: Radius.elliptical(rx, ry),
          rotation: rot * math.pi / 180,
          largeArc: large,
          clockwise: sweep,
        );
      case 'Z':
        path.close();
        x = sx;
        y = sy;
    }
    prev = cmd.toUpperCase();
  }
  return path;
}
