import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../../shell/command_palette_host.dart' show KeyCap;
import '../../../ui/glyphs.dart';
import '../../../ui/tokens.dart';
import '../../../ui/widgets/focus_ring.dart';
import 'lab_parts.dart';

/// The Lab's URL field (`urlf`): 44 high, the link glyph, the URL in mono,
/// then [trailing] (the HTTP options chip), Add to queue and Play. Enter
/// plays. [shortcut] shows the key that comes here (Ctrl+U), which the
/// Library handles with a new [focusRequest].
class LabUrlField extends StatefulWidget {
  const LabUrlField({
    super.key,
    required this.onPlay,
    required this.onQueue,
    this.hint = 'Paste a URL: http, https, HLS, a playlist',
    this.trailing,
    this.shortcut = false,
    this.focusRequest,
    this.stacked = false,
  });

  /// A narrow page's: the URL on a line of its own, the buttons under it.
  final bool stacked;

  final ValueChanged<String> onPlay, onQueue;
  final String hint;
  final Widget? trailing;
  final bool shortcut;

  /// A new one puts the focus here.
  final Object? focusRequest;

  @override
  State<LabUrlField> createState() => _LabUrlFieldState();
}

class _LabUrlFieldState extends State<LabUrlField> {
  final _text = TextEditingController();
  final _focus = FocusNode(debugLabel: 'lab url');

  @override
  void initState() {
    super.initState();
    _text.addListener(() => setState(() {}));
    _focus.addListener(() => setState(() {}));
    if (widget.focusRequest != null) _takeFocus();
  }

  @override
  void didUpdateWidget(LabUrlField old) {
    super.didUpdateWidget(old);
    final request = widget.focusRequest;
    if (request != null && !identical(request, old.focusRequest)) _takeFocus();
  }

  /// After the frame that brings the field on screen.
  void _takeFocus() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted) _focus.requestFocus();
  });

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _submit(ValueChanged<String> action) {
    final url = _text.text.trim();
    if (url.isNotEmpty) action(url);
  }

  @override
  Widget build(BuildContext context) {
    final focused = _focus.hasFocus;
    final empty = _text.text.isEmpty;
    final apple =
        defaultTargetPlatform == TargetPlatform.macOS ||
        defaultTargetPlatform == TargetPlatform.iOS;
    final url = TextField(
      controller: _text,
      focusNode: _focus,
      keyboardType: TextInputType.url,
      autocorrect: false,
      enableSuggestions: false,
      textInputAction: TextInputAction.go,
      onSubmitted: (_) => _submit(widget.onPlay),
      style: Tokens.numeric.copyWith(
        fontSize: 13.5,
        fontWeight: FontWeight.w400,
        color: Tokens.fg,
      ),
      decoration:
          InputDecoration.collapsed(
            hintText: widget.hint,
            hintStyle: Tokens.numeric.copyWith(
              fontSize: 13.5,
              fontWeight: FontWeight.w400,
              color: Tokens.fgFaint,
            ),
          ).copyWith(
            // Not the theme's focus ring: the box is the field.
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
          ),
    );
    final fill = focused || !Tokens.palette.isDark
        ? Tokens.surface2
        : Tokens.surface3;
    final ring = focused
        ? BorderSide(
            color: Tokens.accent,
            width: 2,
            strokeAlign: BorderSide.strokeAlignInside,
          )
        : BorderSide.none;
    final control = labControl(context);
    final add = LabIconButton(
      glyph: Glyphs.addToQueue,
      tooltip: 'Add to queue',
      size: control,
      onTap: () => _submit(widget.onQueue),
    );
    final play = LabPlayButton(onTap: () => _submit(widget.onPlay));
    if (widget.stacked) {
      return Container(
        padding: const EdgeInsets.all(8),
        decoration: ShapeDecoration(
          color: fill,
          shape: Tokens.shape(Tokens.rLg, side: ring),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 4,
          children: [
            SizedBox(
              height: 44,
              child: Row(
                spacing: 8,
                children: [
                  const SizedBox.shrink(),
                  GlyphIcon(Glyphs.link, size: 18, color: Tokens.fgDim),
                  Expanded(child: url),
                  if (!empty)
                    LabIconButton(
                      glyph: Glyphs.close,
                      tooltip: 'Clear the address',
                      size: control,
                      onTap: _text.clear,
                    ),
                ],
              ),
            ),
            Row(
              spacing: 4,
              children: [
                Expanded(
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: widget.trailing ?? const SizedBox.shrink(),
                    ),
                  ),
                ),
                add,
                play,
              ],
            ),
          ],
        ),
      );
    }
    return Container(
      height: 44,
      padding: const EdgeInsets.only(left: 14, right: 6),
      decoration: ShapeDecoration(
        color: fill,
        shape: Tokens.shape(14, side: ring),
      ),
      child: Row(
        spacing: 8,
        children: [
          GlyphIcon(Glyphs.link, size: 18, color: Tokens.fgDim),
          Expanded(child: url),
          if (empty && widget.shortcut && !focused)
            ExcludeSemantics(child: KeyCap(apple ? '⌘ U' : 'Ctrl U')),
          ?widget.trailing,
          add,
          play,
        ],
      ),
    );
  }
}

/// The URL field's Play (`go`): 32 high, the accent, radius 10.
class LabPlayButton extends StatelessWidget {
  const LabPlayButton({super.key, required this.onTap, this.label = 'Play'});

  final VoidCallback onTap;
  final String label;

  @override
  Widget build(BuildContext context) {
    final shape = Tokens.shape(10);
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: FocusRing(
        child: Material(
          color: Tokens.accent,
          shape: shape,
          child: InkWell(
            onTap: onTap,
            customBorder: shape,
            child: Container(
              height: labControl(context),
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 6,
                children: [
                  GlyphIcon(Glyphs.play, size: 15, color: Tokens.onAccent),
                  Text(
                    label,
                    style: Tokens.body.copyWith(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: Tokens.onAccent,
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

/// The URL field's HTTP options chip: the wrench, the label and, with
/// options set, their number in amber. Open, it takes the accent
/// container.
class HttpOptionsChip extends StatelessWidget {
  const HttpOptionsChip({
    super.key,
    required this.count,
    required this.open,
    required this.onTap,
  });

  final int count;
  final bool open;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final shape = Tokens.shape(10);
    final fg = open ? Tokens.onAccentContainer : Tokens.fg;
    return Semantics(
      button: true,
      toggled: open,
      label: count > 0 ? 'HTTP options, $count set' : 'HTTP options',
      excludeSemantics: true,
      onTap: onTap,
      child: FocusRing(
        child: Material(
          color: open ? Tokens.accentContainer : Tokens.tonal,
          shape: shape,
          child: InkWell(
            onTap: onTap,
            customBorder: shape,
            child: Container(
              height: labControl(context),
              padding: const EdgeInsets.only(left: 10, right: 7),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 6,
                children: [
                  GlyphIcon(Glyphs.wrench, size: 15, color: fg),
                  Text(
                    'HTTP options',
                    style: Tokens.body.copyWith(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: fg,
                    ),
                  ),
                  if (count > 0)
                    Container(
                      constraints: const BoxConstraints(minWidth: 18),
                      height: 18,
                      alignment: Alignment.center,
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      // Amber tinted while closed; open, the button is the
                      // accent's own and the tag its reverse.
                      decoration: ShapeDecoration(
                        color: open ? fg : Tokens.amber.withValues(alpha: 0.22),
                        shape: Tokens.pill,
                      ),
                      child: Text(
                        '$count',
                        style: Tokens.numeric.copyWith(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: open ? Tokens.accentContainer : Tokens.amber,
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
