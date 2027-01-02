import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../../../ui/glyphs.dart';
import '../../../ui/tokens.dart';
import 'fx_parts.dart';

/// The chain's name as a field, with what Enter and Shift+Enter do and
/// whether the name is free, in a panel under it that leaves the page
/// live.
class NamingField extends StatefulWidget {
  const NamingField({
    super.key,
    required this.controller,
    required this.focus,
    required this.current,
    required this.saved,
    required this.onSave,
    required this.onRename,
    required this.onCancel,
  });

  final TextEditingController controller;
  final FocusNode focus;
  final String? current;
  final List<String> saved;
  final ValueChanged<String> onSave, onRename;
  final VoidCallback onCancel;

  @override
  State<NamingField> createState() => _NamingFieldState();
}

class _NamingFieldState extends State<NamingField> {
  final _link = LayerLink();
  final _hint = OverlayPortalController();

  @override
  void initState() {
    super.initState();
    _hint.show();
    widget.controller.addListener(_changed);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_changed);
    super.dispose();
  }

  void _changed() => setState(() {});

  Widget _row(List<Widget> children, {Color? color}) => DefaultTextStyle(
    style: Tokens.body.copyWith(fontSize: 12, color: color ?? Tokens.fgDim),
    child: Row(spacing: 8, children: children),
  );

  Widget _panel() {
    final name = widget.controller.text.trim();
    final taken = widget.saved.contains(name);
    final n = widget.saved.length;
    final Widget check;
    if (name.isEmpty) {
      check = _row([const Text('Type a name')]);
    } else if (taken) {
      check = _row([
        GlyphIcon(Glyphs.warn, size: 14, color: Tokens.amber),
        Flexible(child: Text('Enter replaces the saved "$name"')),
      ], color: Tokens.amber);
    } else {
      check = _row([
        GlyphIcon(Glyphs.check, size: 14, color: Tokens.green),
        Text('Name is free, $n saved ${n == 1 ? 'chain' : 'chains'}'),
      ], color: Tokens.green);
    }
    return Container(
      width: 300,
      padding: const EdgeInsets.all(10),
      decoration: ShapeDecoration(
        color: Tokens.popover,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Tokens.rSm),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 6,
        children: [
          _row([
            const FxKey('Enter'),
            const Text('Save as new chain'),
            const Spacer(),
            const FxKey('Esc'),
            const Text('cancel'),
          ]),
          if (widget.current != null)
            _row([
              const FxKey('⇧ Enter'),
              Flexible(
                child: Text(
                  'Rename "${widget.current}" instead',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ]),
          Semantics(liveRegion: true, child: check),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => CompositedTransformTarget(
    link: _link,
    child: OverlayPortal(
      controller: _hint,
      overlayChildBuilder: (context) => Positioned(
        left: 0,
        top: 0,
        child: CompositedTransformFollower(
          link: _link,
          offset: const Offset(-14, 44),
          child: Material(type: MaterialType.transparency, child: _panel()),
        ),
      ),
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.escape): widget.onCancel,
          const SingleActivator(LogicalKeyboardKey.enter, shift: true): () =>
              widget.onRename(widget.controller.text),
        },
        child: TextField(
          controller: widget.controller,
          focusNode: widget.focus,
          onSubmitted: widget.onSave,
          style: Tokens.body.copyWith(
            fontSize: 14,
            fontWeight: FontWeight.w600,
          ),
          cursorColor: Tokens.accent,
          decoration: fxBareField.copyWith(hintText: 'Name the chain'),
        ),
      ),
    ),
  );
}
