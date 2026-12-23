part of 'welcome_stage.dart';

/// The first run on a touch screen, as the design board draws it in the
/// phone's Library tab: the shapes, a display title, the four ways in as
/// 76 high rows (the first filled), and a note on what the Library
/// will hold. Each way opens in place: the picker, the server's sign in,
/// the demo playing; nothing slides up over it.
class PhoneWelcome extends StatelessWidget {
  const PhoneWelcome({
    super.key,
    required this.onOpenFiles,
    required this.onOpenFolder,
    required this.onServer,
    required this.onDemo,
    this.onClose,
    this.libraryNote = true,
  });

  /// The widest it gets, centred on a tablet.
  static const double maxWidth = 480;

  /// Whether the foot says the Library is empty (the phone's Library tab).
  final bool libraryNote;

  final VoidCallback onOpenFiles;
  final VoidCallback onOpenFolder;

  /// Opens the Library on the server picked.
  final ValueChanged<ServerChoice> onServer;
  final VoidCallback onDemo;

  /// Leaves the welcome (asked for again from Settings); null on the first
  /// run, which ends when something is queued.
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    final close = onClose;
    return Semantics(
      container: true,
      label: 'Welcome',
      child: LayoutBuilder(
        builder: (context, c) => SingleChildScrollView(
          padding: PageEnd.padding(context),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: math.max(
                0,
                c.maxHeight - PageEnd.padding(context).vertical,
              ),
            ),
            child: IntrinsicHeight(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Without the Library's note at its foot (a tablet's
                  // Now Playing), the welcome sits in the middle of the
                  // page, not at its top.
                  if (!libraryNote) const Spacer(),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Padding(
                          padding: EdgeInsets.only(top: 4, bottom: 6),
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: ExcludeSemantics(
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: PhoneWelcomeHero(),
                              ),
                            ),
                          ),
                        ),
                        Text(
                          _Words.greeting,
                          style: Tokens.body.copyWith(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: Tokens.fgDim,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Semantics(
                          header: true,
                          child: Text(
                            _Words.title,
                            style: Tokens.display.copyWith(
                              fontSize: 38,
                              fontWeight: FontWeight.w700,
                              height: 1.02,
                              letterSpacing: -0.6,
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          '${_Words.intro} Pick a way in below.',
                          style: Tokens.body.copyWith(
                            fontSize: 14.5,
                            height: 1.5,
                            color: Tokens.fgDim,
                          ),
                        ),
                        const SizedBox(height: 20),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          spacing: 8,
                          children: [
                            _PhoneWay(
                              primary: true,
                              glyph: Glyphs.audioFile,
                              title: _Words.files,
                              // A tablet is not a phone.
                              line: context.layout.isCompact
                                  ? 'From this phone'
                                  : 'From this device',
                              onTap: onOpenFiles,
                            ),
                            _PhoneWay(
                              glyph: Glyphs.folder,
                              title: _Words.folder,
                              line: _Words.folderLine,
                              onTap: onOpenFolder,
                            ),
                            _PhoneServers(onServer: onServer),
                            _PhoneWay(
                              glyph: Glyphs.radio,
                              title: _Words.demo,
                              line: _Words.demoLine,
                              onTap: onDemo,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const Spacer(),
                  const SizedBox(height: 16),
                  if (close != null || libraryNote)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      child: close == null
                          ? const _EmptyLibraryNote()
                          : Align(
                              alignment: Alignment.centerLeft,
                              child: TextButton(
                                onPressed: close,
                                child: Text(
                                  libraryNote
                                      ? 'Back to the library'
                                      : 'Back to the player',
                                ),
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

/// A way in on a phone: a 76 high row in its 24 corner, the icon on a 44
/// tile, the title over a line, a chevron at the end.
class _PhoneWay extends StatelessWidget {
  const _PhoneWay({
    required this.glyph,
    required this.title,
    required this.line,
    required this.onTap,
    this.primary = false,
  });

  final Glyph glyph;
  final String title;
  final String line;
  final VoidCallback onTap;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    final shape = Tokens.shape(Tokens.rLg);
    final ink = primary ? Tokens.onAccent : Tokens.fg;
    return Semantics(
      button: true,
      label: '$title, ${metaSpoken(line)}',
      excludeSemantics: true,
      onTap: onTap,
      child: FocusRing(
        shape: shape,
        child: Material(
          color: primary ? Tokens.accent : Tokens.surface,
          shape: shape,
          child: InkWell(
            onTap: onTap,
            customBorder: shape,
            child: Container(
              constraints: const BoxConstraints(minHeight: 76),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Row(
                spacing: 14,
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    alignment: Alignment.center,
                    decoration: ShapeDecoration(
                      color: primary
                          ? Tokens.onAccent.withValues(alpha: 0.1)
                          : Tokens.tonal,
                      shape: primary ? const CircleBorder() : Tokens.shape(14),
                    ),
                    child: GlyphIcon(glyph, size: 20, color: ink),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      spacing: 1,
                      children: [
                        Text(
                          title,
                          style: Tokens.body.copyWith(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w600,
                            color: ink,
                          ),
                        ),
                        MetaLine.text(
                          line,
                          maxLines: null,
                          overflow: TextOverflow.clip,
                          style: Tokens.body.copyWith(
                            fontSize: 12.5,
                            color: primary
                                ? Tokens.onAccent.withValues(alpha: 0.72)
                                : Tokens.fgDim,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Opacity(
                    opacity: 0.6,
                    child: GlyphIcon(Glyphs.chevronRight, size: 18, color: ink),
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

/// The servers on a phone: the row's title over a button for each, as the
/// window's card has them.
class _PhoneServers extends StatelessWidget {
  const _PhoneServers({required this.onServer});

  final ValueChanged<ServerChoice> onServer;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(16),
    decoration: ShapeDecoration(
      color: Tokens.surface,
      shape: Tokens.shape(Tokens.rLg),
    ),
    child: Row(
      spacing: 14,
      children: [
        Container(
          width: 44,
          height: 44,
          alignment: Alignment.center,
          decoration: ShapeDecoration(
            color: Tokens.tonal,
            shape: Tokens.shape(14),
          ),
          child: GlyphIcon(Glyphs.server, size: 20, color: Tokens.fg),
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 8,
            children: [
              Text(
                _Words.server,
                style: Tokens.body.copyWith(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final s in ServerChoice.values)
                    _ServerChip(label: s.label, onTap: () => onServer(s)),
                ],
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

/// The note at the foot of the first run: the Library is empty, and what
/// will fill it.
class _EmptyLibraryNote extends StatelessWidget {
  const _EmptyLibraryNote();

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: ShapeDecoration(color: Tokens.surface, shape: Tokens.shape(20)),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Row(
        spacing: 10,
        children: [
          GlyphIcon(Glyphs.library, size: 18, color: Tokens.fgFaint),
          Expanded(
            child: Text(
              'Your library is empty. Servers you connect and folders you '
              'open show up here.',
              style: Tokens.body.copyWith(
                fontSize: 12.5,
                color: Tokens.fgFaint,
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

/// The phone's shapes, 372 by 170: the window's, closer together: the
/// twelve-lobed cookie with the app's mark in it, a sunny, a tilted pill,
/// a ring, and the seek line's wave with its rail.
class PhoneWelcomeHero extends StatelessWidget {
  const PhoneWelcomeHero({super.key});

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 372,
    height: 170,
    child: Stack(
      children: [
        Positioned.fill(
          child: CustomPaint(painter: _PhoneHeroPainter(Tokens.palette)),
        ),
        // The cookie is the desktop's at 80 / 150: so is the mark.
        const Positioned(left: 133, top: 29, child: StudioMark(size: 106)),
      ],
    ),
  );
}

class _PhoneHeroPainter extends CustomPainter {
  _PhoneHeroPainter(this.palette);

  final Palette palette;

  @override
  void paint(Canvas canvas, Size size) {
    Paint fill(Color c) => Paint()..color = c;
    canvas.drawPath(lobedShape(186, 82, 80, 12, 0.09), fill(palette.surface));
    canvas.drawPath(
      lobedShape(322, 32, 24, 8, 0.16, rot: 0.2),
      fill(palette.surface4),
    );
    canvas
      ..save()
      ..translate(68, 137)
      ..rotate(-18 * math.pi / 180)
      ..translate(-68, -137)
      ..drawRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTWH(20, 118, 96, 38),
          const Radius.circular(19),
        ),
        fill(palette.tonal),
      )
      ..restore()
      ..drawCircle(
        const Offset(64, 44),
        12,
        Paint()
          ..color = palette.line2
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
    // The window's wave, four periods.
    const x0 = 216.0, w = 112.0;
    final wave = Path();
    for (var i = 0; i <= 100; i++) {
      final x = x0 + i * w / 100;
      final y = 146 + 4.5 * math.sin(i / 100 * 8 * math.pi);
      i == 0 ? wave.moveTo(x, y) : wave.lineTo(x, y);
    }
    canvas
      ..drawPath(
        wave,
        Paint()
          ..color = palette.accent
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      )
      ..drawRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTWH(334, 144, 28, 4),
          const Radius.circular(2),
        ),
        fill(palette.trackOff),
      );
  }

  @override
  bool shouldRepaint(_PhoneHeroPainter old) => old.palette != palette;
}
