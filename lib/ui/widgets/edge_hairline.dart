import 'package:flutter/painting.dart';

/// A 1 high line of [color] along the [top] edge of a box, or its foot.
class EdgeHairline extends Decoration {
  const EdgeHairline(this.color, {required this.top});

  final Color color;
  final bool top;

  @override
  BoxPainter createBoxPainter([VoidCallback? onChanged]) =>
      _EdgeHairlinePainter(color, top);

  @override
  bool operator ==(Object other) =>
      other is EdgeHairline && other.color == color && other.top == top;

  @override
  int get hashCode => Object.hash(color, top);
}

class _EdgeHairlinePainter extends BoxPainter {
  _EdgeHairlinePainter(this.color, this.top);

  final Color color;
  final bool top;

  @override
  void paint(Canvas canvas, Offset offset, ImageConfiguration configuration) {
    final size = configuration.size;
    if (size == null) return;
    canvas.drawRect(
      Rect.fromLTWH(
        offset.dx,
        top ? offset.dy : offset.dy + size.height - 1,
        size.width,
        1,
      ),
      Paint()..color = color,
    );
  }
}
