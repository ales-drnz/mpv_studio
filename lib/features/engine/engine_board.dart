import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../ui/layout/layout.dart';
import '../../ui/tokens.dart';
import 'board/analysis_card.dart';
import 'board/buffers_card.dart';
import 'board/engine_figures.dart';
import 'board/engine_toolbar.dart';
import 'board/path_card.dart';
import 'engine_column.dart';
import 'engine_diagnostics.dart';
import 'engine_frame.dart';
import 'engine_session.dart';
import 'signal_path.dart';

export 'signal_path.dart';

/// The Engine page on a desktop, as the design board draws it: the
/// state and the builds in the toolbar with Freeze and Copy diagnostics;
/// a row of figures (output rate, output buffer, buffer ahead, stalls,
/// processor); the signal path from the source to the output with what
/// each step does to the sound; the cache, the prefetch and the network
/// on one time axis; and the file's analysis with the session's counts.
/// Where the board does not fit (a phone, a tablet), the same in a column.
class EngineBoard extends StatefulWidget {
  const EngineBoard({
    super.key,
    required this.player,
    required this.session,
    this.chain,
    this.bypassed,
    this.onSetting,
    this.onLink,
    this.onSay,
  });

  final PlayerApi player;
  final EngineSession session;

  /// The user's chain as the rack holds it (the engine plays a muted copy
  /// while the rack bypasses it).
  final List<AudioEffect> Function()? chain;

  /// Whether the rack bypasses [chain]: the engine plays every stage off.
  final bool Function()? bypassed;

  /// Opens a setting by its id.
  final ValueChanged<String>? onSetting;
  final ValueChanged<EngineLink>? onLink;

  /// Says something in the status bar.
  final ValueChanged<String>? onSay;

  /// The least height the board's body (all but its toolbar) takes
  /// whole, at the normal text size: in a lower window it scrolls.
  static const double minBodyHeight = 740;

  /// The narrowest the board lays out, at the normal text size.
  static const double minWidth = 740;

  /// Below this body width, at the normal text size, the figures and the
  /// signal path each take two rows.
  static const double twoRowWidth = 1100;

  /// The height the second rows add: a row of figures and one of steps,
  /// each with its gap.
  static const double secondRows = 88 + 8 + 138 + 8;

  /// Whether the Engine page shows the board in [width]: on a desktop
  /// with a pointer and the transport bar, in a window wide enough for
  /// its columns at the text size; else its parts stand in one column.
  static bool fits(BuildContext context, double width) {
    final layout = context.layout;
    return TransportPresence.of(context) &&
        layout.isPointer &&
        !layout.width.below(WidthClass.expanded) &&
        width >= MediaQuery.textScalerOf(context).scale(minWidth);
  }

  @override
  State<EngineBoard> createState() => _EngineBoardState();
}

class _EngineBoardState extends State<EngineBoard> {
  final _subs = <StreamSubscription<dynamic>>[];
  MpvPlaybackState _phase = MpvPlaybackState.idle;
  LoudnessScan? _scan;
  WaveformData? _wave;
  EngineFrame? _frozen;
  double _window = 120;
  final _focus = FocusNode(debugLabel: 'engine');

  @override
  void initState() {
    super.initState();
    final s = widget.player.stream;
    _subs.addAll([
      s.playbackState.listen((v) => _set(() => _phase = v)),
      s.loudnessScan.listen((v) => _set(() => _scan = v)),
      s.waveform.listen((v) => _set(() => _wave = v)),
    ]);
    widget.session.addListener(_tick);
  }

  void _set(VoidCallback f) {
    if (mounted) setState(f);
  }

  void _tick() => _set(() {});

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    widget.session.removeListener(_tick);
    _focus.dispose();
    super.dispose();
  }

  EngineFrame _frame() => EngineFrame(
    widget.player.state,
    widget.session,
    _phase,
    _scan,
    _wave,
    chain: widget.chain?.call(),
    bypassed: widget.bypassed?.call() ?? false,
  );

  void _freeze() => _set(() => _frozen = _frozen == null ? _frame() : null);

  Future<void> _copy({bool json = false}) async {
    final f = _frozen ?? _frame();
    final text = json ? diagnosticsJson(f) : diagnosticsMarkdown(f);
    await Clipboard.setData(ClipboardData(text: text));
    final kb = utf8.encode(text).length / 1024;
    widget.onSay?.call(
      'Diagnostics copied: ${json ? 'JSON' : 'Markdown'}, '
      '${kb.toStringAsFixed(1)} KB',
    );
  }

  Future<void> _more(Rect at) async {
    final picked = await showStudioMenu<String>(
      context,
      position: at,
      items: const [
        StudioMenuItem(
          value: 'json',
          label: 'Copy diagnostics as JSON',
          icon: Icons.data_object_rounded,
        ),
        StudioMenuItem(
          value: 'console',
          label: 'Open the Console',
          icon: Icons.terminal_rounded,
        ),
      ],
    );
    switch (picked) {
      case 'json':
        await _copy(json: true);
      case 'console':
        widget.onLink?.call(EngineLink.console);
    }
  }

  @override
  Widget build(BuildContext context) {
    final f = _frozen ?? _frame();
    final path = f.path;
    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.keyF): _freeze},
      child: Focus(
        focusNode: _focus,
        autofocus: true,
        child: LayoutBuilder(
          builder: (context, page) => EngineBoard.fits(context, page.maxWidth)
              ? _wide(f, path)
              : EngineColumn(
                  frame: f,
                  path: path,
                  builds: engineBuilds(f),
                  frozen: _frozen != null,
                  window: _window,
                  onWindow: (w) => _set(() => _window = w),
                  onFreeze: _freeze,
                  onCopy: _copy,
                  onMore: _more,
                  onSetting: widget.onSetting,
                  onLink: widget.onLink,
                ),
        ),
      ),
    );
  }

  Widget _wide(EngineFrame f, SignalPath path) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      EngineToolbar(
        frame: f,
        frozen: _frozen != null,
        onFreeze: _freeze,
        onCopy: _copy,
        onMore: _more,
      ),
      Expanded(
        child: LayoutBuilder(
          builder: (context, c) {
            final scale = MediaQuery.textScalerOf(context).scale;
            // A narrow window (about 1000 wide with the sidebar): the
            // figures and the steps of the path take two rows, so
            // their names and values are not cut to a letter.
            final narrow = c.maxWidth < scale(EngineBoard.twoRowWidth);
            final least = scale(
              EngineBoard.minBodyHeight + (narrow ? EngineBoard.secondRows : 0),
            );
            // Scrolling (a low window), the cards keep the scroll
            // bar's gutter on their right.
            final scrolls = c.maxHeight < least;
            final body = Padding(
              padding: EdgeInsets.fromLTRB(
                8,
                0,
                scrolls ? Tokens.scrollGutter : 8,
                8,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  EngineFigures(frame: f, narrow: narrow),
                  const SizedBox(height: 8),
                  PathCard(
                    path: path,
                    narrow: narrow,
                    onSetting: widget.onSetting,
                    onLink: widget.onLink,
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: 8,
                      children: [
                        Expanded(
                          child: BuffersCard(
                            frame: f,
                            narrow: narrow,
                            window: _window,
                            onWindow: (w) => _set(() => _window = w),
                            onSetting: widget.onSetting,
                          ),
                        ),
                        SizedBox(
                          width: 372,
                          child: AnalysisCard(frame: f, onLink: widget.onLink),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
            // A low window: the page scrolls, the cards keep the
            // height they need.
            if (!scrolls) return body;
            return SingleChildScrollView(
              child: SizedBox(height: least, child: body),
            );
          },
        ),
      ),
    ],
  );
}
