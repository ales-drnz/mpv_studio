import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../../../shell/command_palette_host.dart' show KeyCap;
import '../../../ui/glyphs.dart';
import '../../../ui/layout/layout.dart';
import '../../../ui/tokens.dart';
import '../property_watches.dart' show WatchItem;
import 'side_text.dart';

/// The Watches tab: properties and their values as they change, and a
/// field to watch one more.
class WatchesPane extends StatefulWidget {
  const WatchesPane({
    super.key,
    required this.items,
    required this.onAdd,
    required this.onMenu,
  });

  final List<WatchItem> items;
  final ValueChanged<String> onAdd;

  /// A right-click on a watch, or a tap under touch, at a global
  /// position.
  final void Function(String name, Rect at) onMenu;

  @override
  State<WatchesPane> createState() => _WatchesPaneState();
}

class _WatchesPaneState extends State<WatchesPane> {
  bool _adding = false;
  final _field = TextEditingController();
  final _focus = FocusNode();

  @override
  void dispose() {
    _field.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _start() {
    setState(() => _adding = true);
    WidgetsBinding.instance.addPostFrameCallback((_) => _focus.requestFocus());
  }

  void _done([String? name]) {
    final n = (name ?? '').trim();
    if (n.isNotEmpty) widget.onAdd(n);
    _field.clear();
    setState(() => _adding = false);
  }

  @override
  Widget build(BuildContext context) {
    final touch = context.layout.isTouch;
    return CallbackShortcuts(
      // Not while the name is typed: a W in it is a letter.
      bindings: {
        if (!_adding) const SingleActivator(LogicalKeyboardKey.keyW): _start,
      },
      child: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          for (final w in widget.items)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: GestureDetector(
                onSecondaryTapUp: (d) =>
                    widget.onMenu(w.name, d.globalPosition & Size.zero),
                onTapUp: touch
                    ? (d) => widget.onMenu(w.name, d.globalPosition & Size.zero)
                    : null,
                onLongPressStart: (d) =>
                    widget.onMenu(w.name, d.globalPosition & Size.zero),
                child: Semantics(
                  label: '${w.name}, ${w.value}',
                  child: Container(
                    padding: EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: touch ? 14 : 9,
                    ),
                    decoration: ShapeDecoration(
                      color: Tokens.surface,
                      shape: Tokens.shape(Tokens.rSm),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                w.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Tokens.numeric.copyWith(
                                  fontSize: 12.5,
                                  color: Tokens.fgDim,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              padding: EdgeInsets.symmetric(
                                horizontal: w.changed ? 6 : 0,
                              ),
                              decoration: ShapeDecoration(
                                color: w.changed
                                    ? Tokens.green.withValues(alpha: 0.18)
                                    : Colors.transparent,
                                shape: Tokens.shape(6),
                              ),
                              child: Text(
                                w.value,
                                style: Tokens.numeric.copyWith(
                                  fontSize: 13.5,
                                  color: Tokens.fg,
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (w.fraction != null) ...[
                          const SizedBox(height: 6),
                          SizedBox(
                            height: 4,
                            child: CustomPaint(
                              painter: _BarPainter(
                                w.fraction!,
                                Tokens.surface4,
                                Tokens.green,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          if (_adding)
            Container(
              height: touch ? 48 : 40,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              decoration: ShapeDecoration(
                color: Tokens.surface2,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(Tokens.rSm),
                  side: BorderSide(
                    color: Tokens.accent,
                    width: 2,
                    strokeAlign: BorderSide.strokeAlignInside,
                  ),
                ),
              ),
              alignment: Alignment.centerLeft,
              child: CallbackShortcuts(
                bindings: {
                  const SingleActivator(LogicalKeyboardKey.escape): _done,
                },
                child: TextField(
                  controller: _field,
                  focusNode: _focus,
                  onSubmitted: _done,
                  style: sideMono,
                  cursorColor: Tokens.accent,
                  autocorrect: false,
                  decoration: InputDecoration(
                    isCollapsed: true,
                    filled: false,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    contentPadding: EdgeInsets.zero,
                    hintText: 'Property name, Enter to watch',
                    hintStyle: sideMono.copyWith(color: Tokens.fgFaint),
                  ),
                ),
              ),
            )
          else
            Semantics(
              button: true,
              label: 'Watch a property',
              excludeSemantics: true,
              onTap: _start,
              child: Material(
                color: Tokens.inset,
                shape: Tokens.shape(Tokens.rSm),
                child: InkWell(
                  onTap: _start,
                  customBorder: Tokens.shape(Tokens.rSm),
                  child: Container(
                    height: touch ? 48 : 40,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Row(
                      spacing: 8,
                      children: [
                        GlyphIcon(Glyphs.plus, size: 16, color: Tokens.fgFaint),
                        Expanded(
                          child: Text(
                            'Watch a property…',
                            style: Tokens.body.copyWith(
                              fontSize: 13,
                              color: Tokens.fgFaint,
                            ),
                          ),
                        ),
                        if (!touch) const KeyCap('W'),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 12, 4, 0),
            child: Text(
              touch
                  ? 'Tap a value to copy or set it.'
                  : 'Right-click a value to copy or set it.',
              style: Tokens.body.copyWith(
                fontSize: 12,
                height: 1.5,
                color: Tokens.fgFaint,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _BarPainter extends CustomPainter {
  const _BarPainter(this.fraction, this.track, this.fill);

  final double fraction;
  final Color track, fill;

  @override
  void paint(Canvas canvas, Size size) {
    final r = Radius.circular(size.height / 2);
    canvas.drawRRect(
      RRect.fromRectAndRadius(Offset.zero & size, r),
      Paint()..color = track,
    );
    final w = size.width * fraction.clamp(0, 1);
    if (w <= 0) return;
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(0, 0, w, size.height), r),
      Paint()..color = fill,
    );
  }

  @override
  bool shouldRepaint(_BarPainter old) =>
      old.fraction != fraction || old.track != track || old.fill != fill;
}
