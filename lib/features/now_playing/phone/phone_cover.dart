import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../ui/layout/layout.dart';
import '../playback_scope.dart';
import '../widgets/cover_art_view.dart';
import '../widgets/double_tap_seek.dart';

/// The cover clipped to the nine-lobe cookie of Material 3 Expressive:
/// the one special shape, kept for what is playing.
class CookieCover extends StatelessWidget {
  const CookieCover({super.key, required this.player, required this.size});

  final PlayerApi player;
  final double size;

  @override
  Widget build(BuildContext context) {
    final scope = PlaybackScope.of(context);
    // The gesture of the cover under a finger: a double tap on a half
    // skips 10 s back or on.
    return DoubleTapSeek(
      enabled: context.layout.isTouch,
      onSeek: (by) => scope.guard(() => player.seek(by, relative: true)),
      child: ClipPath(
        clipper: const CookieClipper(),
        child: CoverArtView(player: player, size: size, radius: 0),
      ),
    );
  }
}

/// The board's cookie: [lobes] waves [depth] deep round the circle.
class CookieClipper extends CustomClipper<Path> {
  const CookieClipper({this.lobes = 9, this.depth = 0.05});

  final int lobes;
  final double depth;

  @override
  Path getClip(Size size) {
    final r = math.min(size.width, size.height) / 2;
    final c = size.center(Offset.zero);
    final path = Path();
    const n = 360;
    for (var i = 0; i < n; i++) {
      final t = 2 * math.pi * i / n;
      final rr = r * (1 - depth + depth * math.cos(lobes * t));
      final p =
          c +
          Offset(
            rr * math.cos(t - math.pi / 2),
            rr * math.sin(t - math.pi / 2),
          );
      i == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
    }
    return path..close();
  }

  @override
  bool shouldReclip(CookieClipper old) =>
      old.lobes != lobes || old.depth != depth;
}
