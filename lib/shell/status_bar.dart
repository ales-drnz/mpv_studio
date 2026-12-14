import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../features/engine/engine_format.dart';
import '../ui/glyphs.dart';
import '../ui/tokens.dart';
import '../ui/widgets/mono_text.dart';
import '../shell/command_palette.dart' show KeyCap;
import 'status_notes.dart';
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
/// The engine in a line, as the phone's More says it: mpv's version,
/// the output with its rate, the filters on ("mpv 0.40 · AAudio 48 kHz
/// · 3 filters").
String engineLine(PlayerState state, int filters) {
  final mpv = RegExp(
    r'\d+\.\d+',
  ).firstMatch(state.versions.mpvVersion)?.group(0);
  final ao = state.output.currentAo;
  final hz = state.output.audioOutParams.sampleRate;
  return [
    if (mpv != null) 'mpv $mpv',
    if (ao.isNotEmpty)
      [
        _StudioStatusBarState._driver(ao),
        if (hz != null && hz > 0)
          '${_StudioStatusBarState._rateK(hz).replaceAll('k', '')} kHz',
      ].join(' '),
    if (filters > 0) filters == 1 ? '1 filter' : '$filters filters',
  ].join(' · ');
}

class StudioStatusBar extends StatefulWidget {
  const StudioStatusBar({
    super.key,
    required this.player,
    required this.unseenErrors,
    this.onShowLog,
    this.activeFilters,
    this.message,
    this.memoryBytes,
    this.firstRun = false,
  });

  /// The first run, until something is queued: the right end says that
  /// nothing is kept yet.
  final bool firstRun;

  /// The memory the app holds, in bytes, read every 2 s and shown at the
  /// right end when there is no message; null for none (the web).
  final int Function()? memoryBytes;

  /// How many effect stages are on, for the signal path ("3 filters").
  final int Function()? activeFilters;

  /// A message at the right end (an undo offer), when there is one.
  final Widget? message;

  final PlayerApi player;
  final ValueListenable<int> unseenErrors;
  final VoidCallback? onShowLog;

  /// The bar's height.
  static const double height = 23;

  @override
  State<StudioStatusBar> createState() => _StudioStatusBarState();
}

class _StudioStatusBarState extends State<StudioStatusBar> {
  final _subs = <StreamSubscription<Object?>>[];

  Timer? _memoryTimer;

  @override
  void initState() {
    super.initState();
    _listen();
    if (widget.memoryBytes != null) {
      _memoryTimer = Timer.periodic(const Duration(seconds: 2), (_) {
        if (mounted) setState(() {});
      });
    }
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
    _memoryTimer?.cancel();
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
      ..add(s.audioEffects.listen(rebuild))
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

  static String _rateK(int? hz) {
    if (hz == null || hz <= 0) return '';
    final k = hz / 1000;
    return k == k.roundToDouble() ? '${k.round()}k' : '${k}k';
  }

  /// The driver as people name it: PipeWire, PulseAudio, WASAPI...
  static String _driver(String ao) => switch (ao.toLowerCase()) {
    'pipewire' => 'PipeWire',
    'pulse' => 'PulseAudio',
    'alsa' => 'ALSA',
    'jack' => 'JACK',
    'wasapi' => 'WASAPI',
    'coreaudio' => 'Core Audio',
    'audiotrack' => 'AudioTrack',
    'aaudio' => 'AAudio',
    'opensles' => 'OpenSL ES',
    'avfoundation' => 'AVFoundation',
    'webaudio' => 'Web Audio',
    final other => other,
  };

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
    final src = state.file.audioParams;
    final out = state.output.audioOutParams;
    final codec = (src.codecName ?? src.codec)?.toUpperCase();
    final filters = widget.activeFilters?.call() ?? 0;
    final driver = state.output.currentAo;
    final path = <String>[
      if (codec != null || (src.sampleRate ?? 0) > 0)
        [?codec, _rateK(src.sampleRate)].where((e) => e.isNotEmpty).join(' '),
      // The decoded samples, as the filters get them, then the device
      // with the rate it runs at.
      if (src.format case final f? when f != Format.auto)
        [
          f.mpvValue,
          _rateK(src.sampleRate),
        ].where((e) => e.isNotEmpty).join(' '),
      if (filters > 0) filters == 1 ? '1 filter' : '$filters filters',
      if (driver.isNotEmpty)
        [
          _driver(driver),
          _rateK(out.sampleRate),
        ].where((e) => e.isNotEmpty).join(' '),
    ];
    // No file: the engine's own state instead of a signal path.
    final noFile = codec == null && (src.sampleRate ?? 0) <= 0;
    final mpv = state.versions.mpvVersion;
    final cache = _cacheAhead(state);
    final style = Tokens.numeric.copyWith(fontSize: 11.5, color: Tokens.fgDim);
    // Segments split by hairlines, as the board draws them.
    Widget seg(Widget child, {bool first = false}) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (!first)
          Container(
            width: 1,
            height: StudioStatusBar.height,
            color: Tokens.line,
          ),
        Flexible(
          child: Padding(
            padding: EdgeInsets.only(left: first ? 4 : 10, right: 10),
            child: child,
          ),
        ),
      ],
    );
    Widget dotOf(Color c, String tip) => Tooltip(
      message: tip,
      child: Container(
        width: 7,
        height: 7,
        decoration: BoxDecoration(color: c, shape: BoxShape.circle),
      ),
    );
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: 'Status',
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(height: 1, color: Tokens.line),
          ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: StudioStatusBar.height,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: Tokens.s12),
              child: DefaultTextStyle(
                style: style,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                child: Row(
                  children: [
                    // The engine's segments from the left; what is left
                    // of the width goes before the right end.
                    Expanded(
                      child: Row(
                        children: [
                          if (noFile) ...[
                            seg(const Text('No file'), first: true),
                            seg(
                              Text(
                                [
                                  'Engine ready',
                                  if (mpv.isNotEmpty) mpv,
                                ].join(' · '),
                              ),
                            ),
                            if (driver.isNotEmpty)
                              seg(
                                Text(
                                  [
                                    _driver(driver),
                                    _rateK(out.sampleRate),
                                    if (out.format case final f?
                                        when f != Format.auto)
                                      f.mpvValue,
                                  ].where((e) => e.isNotEmpty).join(' '),
                                ),
                              ),
                          ] else
                            Flexible(
                              child: seg(
                                Semantics(
                                  label: path.isEmpty
                                      ? 'Nothing playing'
                                      : 'Signal path: ${path.join(', then ')}',
                                  excludeSemantics: true,
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      dotOf(
                                        dot,
                                        'Output ${EngineFormat.outputState(output).toLowerCase()}',
                                      ),
                                      const SizedBox(width: 6),
                                      if (path.isEmpty)
                                        const Text('Nothing playing')
                                      else
                                        for (final (i, stage)
                                            in path.indexed) ...[
                                          if (i > 0)
                                            Padding(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 6,
                                                  ),
                                              child: GlyphIcon(
                                                Glyphs.arrowRight,
                                                size: 12,
                                                strokeWidth: 1.6,
                                                color: Tokens.fgFaint,
                                              ),
                                            ),
                                          Flexible(child: Text(stage)),
                                        ],
                                    ],
                                  ),
                                ),
                                first: true,
                              ),
                            ),
                          if (cache != null) seg(Text(cache)),
                          ValueListenableBuilder<int>(
                            valueListenable: widget.unseenErrors,
                            builder: (context, errors, _) => errors == 0
                                ? const SizedBox.shrink()
                                : seg(
                                    Semantics(
                                      liveRegion: true,
                                      child: _LogLink(
                                        errors: errors,
                                        style: style,
                                        onTap: widget.onShowLog,
                                      ),
                                    ),
                                  ),
                          ),
                        ],
                      ),
                    ),
                    if (StatusNotesScope.maybeOf(context)?.note case final n?)
                      seg(_NoteView(note: n, style: style))
                    else if (widget.message case final m?)
                      seg(m)
                    else if (widget.firstRun)
                      seg(const Text('First run · nothing is saved yet'))
                    else if (widget.memoryBytes case final mem?)
                      seg(
                        Tooltip(
                          message: 'Memory in use',
                          child: Text('${(mem() / (1 << 20)).round()} MB'),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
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
            customBorder: Tokens.shape(Tokens.rXs),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 6,
              children: [
                GlyphIcon(Glyphs.warn, size: 13, color: Tokens.amber),
                Text('$errors', style: style.copyWith(color: Tokens.amber)),
                GlyphIcon(
                  Glyphs.arrowRight,
                  size: 12,
                  strokeWidth: 1.6,
                  color: Tokens.amber,
                ),
                Text('Console', style: style.copyWith(color: Tokens.amber)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The status bar's note: the message, then Undo and its key when the
/// change can be taken back.
class _NoteView extends StatelessWidget {
  const _NoteView({required this.note, required this.style});

  final StatusNote note;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    final undo = note.onUndo;
    final apple =
        defaultTargetPlatform == TargetPlatform.macOS ||
        defaultTargetPlatform == TargetPlatform.iOS;
    return Semantics(
      liveRegion: true,
      container: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 6,
        children: [
          Flexible(
            // "60 → 30 s": the arrow drawn, Roboto Mono has none.
            child: monoText(
              note.message,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: style.copyWith(color: Tokens.fg),
            ),
          ),
          if (undo != null) ...[
            Semantics(
              button: true,
              label: note.undoLabel ?? 'Undo',
              excludeSemantics: true,
              onTap: () => StatusNotesScope.read(context)?.undo(),
              child: FocusRing(
                child: InkWell(
                  onTap: () => StatusNotesScope.read(context)?.undo(),
                  customBorder: Tokens.shape(Tokens.rXs),
                  child: Text(
                    note.undoLabel ?? 'Undo',
                    style: style.copyWith(
                      color: Tokens.fg,
                      fontWeight: FontWeight.w600,
                      decoration: TextDecoration.underline,
                      decorationColor: Tokens.fg,
                    ),
                  ),
                ),
              ),
            ),
            ExcludeSemantics(
              child: KeyCap(apple ? 'Cmd Z' : 'Ctrl Z', fontSize: 10.5),
            ),
          ],
        ],
      ),
    );
  }
}
