import 'package:material_ui/material_ui.dart';

import '../tokens.dart';

/// Fades its [child] in when it comes to show something else: a section,
/// a tab. What was there is gone at once, so the two never show through
/// each other, and nothing slides: places side by side in a menu lie in no
/// direction from one another.
///
/// The [child] stays the same widget, with its state; [of] says what it
/// shows.
class FadeSwitch extends StatefulWidget {
  const FadeSwitch({super.key, required this.of, required this.child});

  final Object? of;
  final Widget child;

  @override
  State<FadeSwitch> createState() => _FadeSwitchState();
}

class _FadeSwitchState extends State<FadeSwitch>
    with SingleTickerProviderStateMixin {
  late final _in = AnimationController(vsync: this, value: 1);
  late final _opacity = CurvedAnimation(parent: _in, curve: Curves.easeOut);

  @override
  void didUpdateWidget(FadeSwitch old) {
    super.didUpdateWidget(old);
    if (old.of == widget.of) return;
    _in.duration = Tokens.motion(context, Tokens.motionShort);
    if (_in.duration == Duration.zero) {
      _in.value = 1;
    } else {
      _in.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _opacity.dispose();
    _in.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      FadeTransition(opacity: _opacity, child: widget.child);
}
