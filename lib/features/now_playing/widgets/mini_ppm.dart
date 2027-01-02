import 'package:material_ui/material_ui.dart';

import '../../../audio/level_follower.dart';
import '../../../ui/meter_scale.dart';
import '../../../ui/tokens.dart';
import 'meter_figures.dart';
import 'stereo_levels.dart';

/// The transport bar's meter: two 4 wide bars, 2 apart, in the dim tone,
/// rising from the foot of its box.
class MiniPpm extends StatefulWidget {
  const MiniPpm({super.key});

  @override
  State<MiniPpm> createState() => _MiniPpmState();
}

class _MiniPpmState extends State<MiniPpm>
    with SingleTickerProviderStateMixin, StereoLevels {
  @override
  bool get truePeak => false;

  @override
  String get spoken =>
      'left ${levelInWords(left.db)}, right ${levelInWords(right.db)}';

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Output level',
    value: spoken,
    excludeSemantics: true,
    child: CustomPaint(
      size: Size.infinite,
      painter: _MiniPainter(left, right, Tokens.fgDim, moved),
    ),
  );
}

class _MiniPainter extends CustomPainter {
  _MiniPainter(this.l, this.r, this.color, Listenable moved)
    : super(repaint: moved);

  final LevelFollower l, r;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..color = color;
    final x0 = (size.width - 10) / 2;
    for (final (i, db) in [l.db, r.db].indexed) {
      if (db <= kMeterFloor) continue;
      final h = (1 - ppmShareFromTop(db)) * size.height;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x0 + i * 6, size.height - h, 4, h),
          const Radius.circular(1),
        ),
        p,
      );
    }
  }

  @override
  bool shouldRebuildSemantics(_MiniPainter oldDelegate) => false;

  @override
  bool shouldRepaint(_MiniPainter old) =>
      old.l != l || old.r != r || old.color != color;
}
