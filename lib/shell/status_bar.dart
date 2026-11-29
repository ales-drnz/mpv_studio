import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../features/engine/engine_format.dart';
import '../ui/tokens.dart';
import '../ui/widgets/focus_ring.dart';

/// The status bar at the foot of a wide window: the engine's state at a
/// glance, always in view, so nothing a professional user watches hides
/// behind a page or a dialog.
///
/// From the left: a dot for the output (green active, amber opening, red
/// failed, grey closed), the signal path (the decoded format, what the
/// output gets and the audio driver), the network cache ahead of the
/// playhead when a stream is cached, and on the right the count of new
/// errors in the log, which opens the Console ([onShowLog]).
class StudioStatusBar extends StatefulWidget {
  const StudioStatusBar({
    super.key,
    required this.player,
    required this.unseenErrors,
    this.onShowLog,
  });

  final PlayerApi player;
  final ValueListenable<int> unseenErrors;
  final VoidCallback? onShowLog;

  /// The bar's height.
  static const double height = 28;

  @override
  State<StudioStatusBar> createState() => _StudioStatusBarState();
}

class _StudioStatusBarState extends State<StudioStatusBar> {
  final _subs = <StreamSubscription<Object?>>[];

  @override
  void initState() {
    super.initState();
    _listen();
  }

  @override
  void didUpdateWidget(StudioStatusBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.player != widget.player) {
      _cancel();
      _listen();
    }
  }

  @override
  void dispose() {
    _cancel();
    super.dispose();
  }

  void _listen() {
    final s = widget.player.stream;
    void rebuild(Object? _) {
      if (mounted) setState(() {});
    }

    _subs
      ..add(s.audioParams.listen(rebuild))
      ..add(s.audioOutParams.listen(rebuild))
      ..add(s.audioOutputState.listen(rebuild))
      ..add(s.currentAo.listen(rebuild))
      ..add(s.demuxerCacheState.listen(rebuild))
      // The cache ahead moves with the playhead, for a cached stream only.
      ..add(
        s.position.listen((_) {
          final cached =
              widget.player.state.network.demuxerCacheState.rawInputRate !=
              null;
          if (cached && mounted) setState(() {});
        }),
      );
  }

  void _cancel() {
    for (final sub in _subs) {
      sub.cancel();
    }
    _subs.clear();
  }

  /// "flac 44.1 kHz", from a params snapshot; null when nothing decodes.
  static String? _stage(AudioParams p, {bool codec = false}) {
    if (p.sampleRate == null || p.sampleRate! <= 0) return null;
    final f = EngineFormat.params(p);
    final what = codec ? f.codec : f.format;
    return [
      if (what != 'unknown') what,
      f.rate,
      f.channels,
    ].where((s) => s != 'unknown').join(' ');
  }

  /// The cache ahead of the playhead, in seconds, when the stream is
  /// cached from the network; null otherwise.
  String? _cacheAhead(PlayerState state) {
    final cache = state.network.demuxerCacheState;
    if (cache.rawInputRate == null) return null;
    final at = state.playback.position;
    for (final r in cache.seekableRanges) {
      if (r.start <= at && at <= r.end) {
        return cache.eofCached
            ? 'cached to the end'
            : 'cache ${EngineFormat.seconds(r.end - at)}';
      }
    }
    return cache.underrun ? 'cache empty' : null;
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.player.state;
    final output = state.output.audioOutputState;
    final dot = switch (output) {
      AudioOutputState.active => Tokens.green,
      AudioOutputState.initializing => Tokens.amber,
      AudioOutputState.failed => Tokens.red,
      AudioOutputState.closed => Tokens.trackOff,
    };
    final source = _stage(state.file.audioParams, codec: true);
    final out = _stage(state.output.audioOutParams);
    final driver = state.output.currentAo;
    final path = [?source, ?out, if (driver.isNotEmpty) driver];
    final cache = _cacheAhead(state);
    final style = Tokens.numeric.copyWith(fontSize: 11.5);
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: 'Status',
      // At least its height; large text grows it rather than clipping.
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: StudioStatusBar.height),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: Tokens.s16),
          child: Row(
            children: [
              Tooltip(
                message:
                    'Output ${EngineFormat.outputState(output).toLowerCase()}',
                child: Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
                ),
              ),
              const SizedBox(width: Tokens.s8),
              Expanded(
                child: Semantics(
                  label: path.isEmpty
                      ? 'Nothing playing'
                      : 'Signal path: ${path.join(', then ')}',
                  excludeSemantics: true,
                  child: path.isEmpty
                      ? Text('Nothing playing', style: style)
                      : Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            for (final (i, stage) in path.indexed) ...[
                              if (i > 0)
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: Tokens.s8,
                                  ),
                                  child: Icon(
                                    Icons.arrow_forward_rounded,
                                    size: 12,
                                    color: Tokens.fgFaint,
                                  ),
                                ),
                              Flexible(
                                child: Text(
                                  stage,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: style,
                                ),
                              ),
                            ],
                          ],
                        ),
                ),
              ),
              if (cache != null) ...[
                const _Divider(),
                Text(cache, style: style),
              ],
              ValueListenableBuilder<int>(
                valueListenable: widget.unseenErrors,
                builder: (context, errors, _) => errors == 0
                    ? const SizedBox.shrink()
                    : Semantics(
                        liveRegion: true,
                        child: _LogLink(
                          errors: errors,
                          style: style,
                          onTap: widget.onShowLog,
                        ),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Divider extends StatelessWidget {
  const _Divider();

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: Tokens.s12),
    child: SizedBox(
      height: Tokens.s12,
      child: VerticalDivider(width: 1, thickness: 1, color: Tokens.line2),
    ),
  );
}

class _LogLink extends StatelessWidget {
  const _LogLink({required this.errors, required this.style, this.onTap});

  final int errors;
  final TextStyle style;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final label = errors == 1 ? '1 new error' : '$errors new errors';
    return Semantics(
      button: onTap != null,
      label: '$label in the log',
      hint: onTap == null ? null : 'Open the Console',
      excludeSemantics: true,
      onTap: onTap,
      child: FocusRing(
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: onTap,
            customBorder: Tokens.pill,
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: Tokens.s8,
                vertical: 2,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.error_outline_rounded,
                    size: Tokens.iconSm,
                    color: Tokens.red,
                  ),
                  const SizedBox(width: Tokens.s4),
                  Text(
                    '$label  ·  Console',
                    style: style.copyWith(color: Tokens.fg),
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
