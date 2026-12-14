import 'package:flutter/widgets.dart';

import '../tokens.dart';

/// A cover for a track without one, as the design board draws them: flat
/// tonal shapes on a muted ground, one of four compositions and eight
/// tone sets, picked by [seed] (the album, else the title) so a record
/// keeps its look.
class TonalCover extends StatelessWidget {
  const TonalCover({super.key, required this.seed});

  final String seed;

  /// A stable variant of [seed] (not [String.hashCode], which may change
  /// between runs).
  static int variantOf(String seed) {
    var h = 0x811C9DC5;
    for (final c in seed.codeUnits) {
      h = ((h ^ c) * 0x01000193) & 0xFFFFFFFF;
    }
    return h;
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: CustomPaint(
      size: Size.infinite,
      painter: TonalCoverPainter(variantOf(seed)),
    ),
  );
}

class TonalCoverPainter extends CustomPainter {
  TonalCoverPainter(this.variant);

  final int variant;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final tones = Tokens.coverTones;
    final (a, b, c) = tones[variant % tones.length];
    canvas.drawRect(Offset.zero & size, Paint()..color = a);
    final pb = Paint()..color = b;
    final pc = Paint()..color = c;
    switch (variant % 4) {
      case 0:
        canvas.drawCircle(Offset(w * 0.68, h * 0.38), w * 0.30, pb);
        canvas.drawRect(Rect.fromLTWH(0, h * 0.70, w, h * 0.30), pc);
      case 1:
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(w * 0.14, h * 0.14, w * 0.44, h * 0.72),
            Radius.circular(w * 0.22),
          ),
          pb,
        );
        canvas.drawCircle(Offset(w * 0.74, h * 0.70), w * 0.14, pc);
      case 2:
        // A swell: two quadratic arcs, the second the mirror of the first.
        final y = h * 0.62;
        final path = Path()
          ..moveTo(0, y)
          ..quadraticBezierTo(w * 0.25, h * 0.40, w * 0.5, y)
          ..quadraticBezierTo(w * 0.75, y + (y - h * 0.40), w, y)
          ..lineTo(w, h)
          ..lineTo(0, h)
          ..close();
        canvas.drawPath(path, pb);
        canvas.drawCircle(Offset(w * 0.3, h * 0.3), w * 0.12, pc);
      default:
        for (var i = 0; i < 4; i++) {
          final step = 0.1 * ((i * 3) % 4);
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromLTWH(
                w * (0.16 + i * 0.18),
                h * (0.2 + step),
                w * 0.1,
                h * (0.6 - step),
              ),
              Radius.circular(w * 0.05),
            ),
            i.isEven ? pb : pc,
          );
        }
    }
  }

  @override
  bool shouldRepaint(TonalCoverPainter old) => old.variant != variant;
}
