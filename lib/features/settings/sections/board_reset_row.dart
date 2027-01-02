import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../../../ui/glyphs.dart';
import '../../../ui/tokens.dart';
import '../../../ui/widgets/controls/board_rows.dart';
import '../../../ui/widgets/focus_ring.dart';
import '../setting_anchor.dart';
import '../settings_catalog.dart';

/// "Reset all settings" as the design board draws it: no dialog. The
/// first press arms the row (a red ground, Cancel, and a red "Click again
/// to reset" with the seconds left and a bar running out); a second
/// press within [window] resets. Running out, Escape, Cancel or the focus
/// leaving disarms it. While armed the row says the settings are kept
/// first, to restore.
class BoardResetRow extends StatefulWidget {
  const BoardResetRow({
    super.key,
    required this.onConfirmed,
    this.window = const Duration(seconds: 6),
  });

  final VoidCallback? onConfirmed;
  final Duration window;

  @override
  State<BoardResetRow> createState() => _BoardResetRowState();
}

class _BoardResetRowState extends State<BoardResetRow>
    with SingleTickerProviderStateMixin {
  late final _clock = AnimationController(vsync: this, duration: widget.window)
    ..addListener(_tick)
    ..addStatusListener((s) {
      if (s == AnimationStatus.completed) _disarm();
    });
  final _focus = FocusNode(debugLabel: 'reset all settings');
  bool _armed = false;

  /// How long the armed button waits before it takes the confirming
  /// click, in milliseconds.
  static const _settle = 400;

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (!_focus.hasFocus) _disarm();
    });
  }

  @override
  void dispose() {
    _clock.dispose();
    _focus.dispose();
    super.dispose();
  }

  int get _secondsLeft =>
      ((1 - _clock.value) * widget.window.inMilliseconds / 1000).ceil();

  int _shown = 0;

  void _tick() {
    if (_secondsLeft != _shown) setState(() => _shown = _secondsLeft);
  }

  void _press() {
    final run = widget.onConfirmed;
    if (run == null) return;
    if (_armed) {
      // The second click of a double click is not a confirmation.
      if (_clock.value * widget.window.inMilliseconds < _settle) return;
      _disarm();
      run();
      return;
    }
    setState(() {
      _armed = true;
      _shown = widget.window.inSeconds;
    });
    // The armed button takes the focus: leaving it disarms.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_armed) _focus.requestFocus();
    });
    _clock.forward(from: 0);
  }

  void _disarm() {
    if (!_armed || !mounted) return;
    _clock.stop();
    setState(() => _armed = false);
  }

  @override
  Widget build(BuildContext context) {
    final entry = SettingsCatalog.reset;
    final enabled = widget.onConfirmed != null;
    return SettingAnchor(
      entry: entry,
      child: CallbackShortcuts(
        bindings: {
          if (_armed) const SingleActivator(LogicalKeyboardKey.escape): _disarm,
        },
        child: BoardSettingRow(
          title: entry.title,
          description: entry.description,
          enabled: enabled,
          wash: _armed ? Tokens.red.withValues(alpha: 0.06) : null,
          titleColor: _armed ? Tokens.red : null,
          controls: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 8,
            children: [
              if (_armed) BoardTextButton(label: 'Cancel', onTap: _disarm),
              _armed
                  ? _ArmedButton(
                      focus: _focus,
                      seconds: _shown,
                      left: 1 - _clock.value,
                      onTap: _press,
                    )
                  : BoardTextButton(
                      label: 'Reset',
                      glyph: Glyphs.resetAll,
                      onTap: enabled ? _press : null,
                    ),
            ],
          ),
          footer: _armed ? const _SnapshotNotice() : null,
        ),
      ),
    );
  }
}

class _ArmedButton extends StatelessWidget {
  const _ArmedButton({
    required this.focus,
    required this.seconds,
    required this.left,
    required this.onTap,
  });

  final FocusNode focus;
  final int seconds;

  /// How much of the time is left, 1 to 0: the bar's length.
  final double left;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final fg = Tokens.palette.isDark ? Tokens.onAccent : Tokens.surface;
    final shape = Tokens.shape(Tokens.rSm);
    return Semantics(
      container: true,
      button: true,
      liveRegion: true,
      label: 'Click again to reset',
      excludeSemantics: true,
      onTap: onTap,
      child: FocusRing(
        child: Material(
          color: Tokens.red,
          shape: shape,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            focusNode: focus,
            onTap: onTap,
            customBorder: shape,
            child: SizedBox(
              height: 36,
              child: Stack(
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      spacing: 8,
                      children: [
                        GlyphIcon(Glyphs.resetAll, size: 16, color: fg),
                        Text(
                          'Click again to reset',
                          style: Tokens.body.copyWith(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            color: fg,
                          ),
                        ),
                        Text(
                          '$seconds s',
                          style: Tokens.numeric.copyWith(
                            fontSize: 12.5,
                            color: fg.withValues(alpha: 0.9),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Positioned(
                    left: 0,
                    bottom: 0,
                    height: 3,
                    right: 0,
                    child: FractionallySizedBox(
                      alignment: Alignment.centerLeft,
                      widthFactor: left.clamp(0, 1),
                      child: ColoredBox(color: fg.withValues(alpha: 0.75)),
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

class _SnapshotNotice extends StatelessWidget {
  const _SnapshotNotice();

  @override
  Widget build(BuildContext context) {
    final style = Tokens.body.copyWith(
      fontSize: 12.5,
      height: 1.45,
      color: Tokens.fgDim,
    );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 10,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 1),
          child: GlyphIcon(Glyphs.notice, size: 16, color: Tokens.fgDim),
        ),
        Expanded(
          child: Text.rich(
            TextSpan(
              children: [
                const TextSpan(
                  text:
                      'A snapshot of the current settings is saved first. '
                      'After the player restarts, the status bar offers ',
                ),
                TextSpan(
                  text: 'Restore previous settings',
                  style: TextStyle(
                    color: Tokens.fg,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const TextSpan(text: ' for this session.'),
              ],
            ),
            style: style,
          ),
        ),
      ],
    );
  }
}
