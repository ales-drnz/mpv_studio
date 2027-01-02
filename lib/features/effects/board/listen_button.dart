import 'package:flutter/gestures.dart' show kSecondaryButton;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../../../ui/glyphs.dart';
import '../../../ui/tokens.dart';
import '../../../ui/widgets/focus_ring.dart';

/// "Hold to listen": the band in hand plays alone for as long as the
/// button is held, with the pointer or with Space or Enter. A screen
/// reader's tap turns it on, and off again.
class ListenButton extends StatefulWidget {
  const ListenButton({
    super.key,
    required this.on,
    required this.onListen,
    this.height = 28,
    this.brief = false,
  });

  /// The icon alone, where the row is short of room.
  final bool brief;

  final bool on;
  final ValueChanged<bool> onListen;
  final double height;

  static const hint = 'You hear the zone this band works on';

  @override
  State<ListenButton> createState() => _ListenButtonState();
}

class _ListenButtonState extends State<ListenButton> {
  late final _life = AppLifecycleListener(onInactive: _stop);
  final _focus = FocusNode(debugLabel: 'hold to listen');

  /// The pointer that holds it.
  int? _held;

  @override
  void initState() {
    super.initState();
    _life;
    _focus.addListener(() {
      if (!_focus.hasFocus && _held == null) _stop();
    });
  }

  @override
  void dispose() {
    _life.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _stop() {
    _held = null;
    if (widget.on) widget.onListen(false);
  }

  KeyEventResult _key(FocusNode _, KeyEvent event) {
    final holds =
        event.logicalKey == LogicalKeyboardKey.space ||
        event.logicalKey == LogicalKeyboardKey.enter;
    if (!holds) {
      if (event.logicalKey == LogicalKeyboardKey.escape && widget.on) {
        _stop();
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }
    if (event is KeyDownEvent) widget.onListen(true);
    if (event is KeyUpEvent) _stop();
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final on = widget.on;
    final fg = on ? Tokens.bg : Tokens.onTonal;
    return Semantics(
      button: true,
      toggled: on,
      label: 'Listen to this band',
      hint: on ? ListenButton.hint : null,
      excludeSemantics: true,
      onTap: () => widget.onListen(!on),
      child: Tooltip(
        message: 'Hold to hear only the zone this band works on',
        child: FocusRing(
          shape: Tokens.pill,
          child: Focus(
            focusNode: _focus,
            onKeyEvent: _key,
            child: Listener(
              onPointerDown: (e) {
                if (_held != null || e.buttons & kSecondaryButton != 0) return;
                _held = e.pointer;
                widget.onListen(true);
              },
              onPointerUp: (e) {
                if (e.pointer == _held) _stop();
              },
              onPointerCancel: (e) {
                if (e.pointer == _held) _stop();
              },
              child: GestureDetector(
                // The press is the button's, not the page's under it.
                behavior: HitTestBehavior.opaque,
                onTap: () {},
                onLongPress: () {},
                child: MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: Container(
                    height: widget.height,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    decoration: ShapeDecoration(
                      color: on ? Tokens.amber : Tokens.tonal,
                      shape: Tokens.pill,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      spacing: 6,
                      children: [
                        GlyphIcon(Glyphs.headphones, size: 16, color: fg),
                        if (!widget.brief)
                          Flexible(
                            child: Text(
                              on ? 'Listening' : 'Hold to listen',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Tokens.label.copyWith(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                letterSpacing: 0,
                                color: fg,
                              ),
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
      ),
    );
  }
}
