import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../audio/pcm_analysis.dart';
import '../../ui/glyphs.dart';
import '../../ui/layout/layout.dart';
import '../../ui/tokens.dart';
import '../../ui/widgets/focus_ring.dart';
import '../../util/delivery.dart';
import '../../util/media_labels.dart';
import '../effects/board/fx_parts.dart';
import '../effects/board/stage_text.dart';
import '../effects/rack_catalog.dart';
import 'engine_format.dart';
import 'engine_session.dart';
import 'engine_snapshot.dart';
import 'engine_status.dart';
import '../../ui/widgets/meta_line.dart';
import '../../util/network_wait.dart';
import '../../shell/phone_more.dart' show PhoneMoreScope;
import '../../util/track_length.dart';

part 'engine_phone.dart';

/// Where a link of the Engine board leads.
enum EngineLink { library, effects, console }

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

/// What the board draws, taken at one moment (or held by Freeze).
class _Frame {
  _Frame(
    this.state,
    this.session,
    this.phase,
    this.scan,
    this.wave, {
    List<AudioEffect>? chain,
    this.bypassed = false,
  }) : chain = chain == null ? null : List.of(chain),
       samples = List.of(session.samples),
       marks = session.prefetchMarks,
       changes = List.of(session.changes),
       now = session.now,
       prefetchCached = session.prefetchCached,
       stalls = session.stalls,
       underruns = session.underruns,
       stalledFor = session.stalledFor,
       readErrors = session.readErrors,
       tracksPlayed = session.tracksPlayed,
       uptime = session.uptime,
       cpu = session.cpu;

  final PlayerState state;

  /// The user's chain as it was, held with the rest by Freeze.
  final List<AudioEffect>? chain;

  /// Whether the rack bypassed [chain] then.
  final bool bypassed;
  final EngineSession session;
  final MpvPlaybackState phase;
  final LoudnessScan? scan;
  final WaveformData? wave;
  final List<SessionSample> samples;
  final List<PrefetchMark> marks;
  final List<double> changes;
  final double now;
  final Duration prefetchCached;
  final int stalls, underruns, readErrors, tracksPlayed;
  final double stalledFor;
  final Duration uptime;
  final double? cpu;
}

class _EngineBoardState extends State<EngineBoard> {
  final _subs = <StreamSubscription<dynamic>>[];
  MpvPlaybackState _phase = MpvPlaybackState.idle;
  LoudnessScan? _scan;
  WaveformData? _wave;
  _Frame? _frozen;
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

  _Frame _frame() => _Frame(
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
    final text = json ? _json(f) : _markdown(f);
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
    final path = SignalPath.of(f.state, chain: f.chain, bypassed: f.bypassed);
    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.keyF): _freeze},
      child: Focus(
        focusNode: _focus,
        autofocus: true,
        child: LayoutBuilder(
          builder: (context, page) => EngineBoard.fits(context, page.maxWidth)
              ? _wide(f, path)
              : _EngineColumn(
                  frame: f,
                  path: path,
                  builds: _builds(f),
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

  Widget _wide(_Frame f, SignalPath path) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _toolbar(f),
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
                  _Kpis(frame: f, narrow: narrow),
                  const SizedBox(height: 8),
                  _PathCard(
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
                          child: _BuffersCard(
                            frame: f,
                            narrow: narrow,
                            window: _window,
                            onWindow: (w) => _set(() => _window = w),
                            onSetting: widget.onSetting,
                          ),
                        ),
                        SizedBox(
                          width: 372,
                          child: _AnalysisCard(frame: f, onLink: widget.onLink),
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

  /// "mpv 0.41 | ffmpeg 7.1 | up 2 h 14 m".
  String _builds(_Frame f) {
    final v = f.state.versions;
    String short(String s, String name) {
      final m = RegExp(r'(\d+)\.(\d+)').firstMatch(s);
      return m == null ? '' : '$name ${m.group(1)}.${m.group(2)}';
    }

    return [
      short(v.mpvVersion, 'mpv'),
      short(v.ffmpegVersion, 'ffmpeg'),
      'up ${_uptime(f.uptime)}',
    ].where((s) => s.isNotEmpty).join(metaSeparator);
  }

  Widget _toolbar(_Frame f) {
    return SizedBox(
      height: 56,
      child: Padding(
        padding: const EdgeInsets.only(left: 24, right: 16),
        child: Row(
          spacing: 10,
          children: [
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: Semantics(
                header: true,
                child: Text(
                  'Engine',
                  style: Tokens.heading.copyWith(
                    fontSize: 20,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
            Tooltip(
              message: engineStateNote(f.state, f.phase) ?? '',
              child: _StatePill(f.phase),
            ),
            // All the room left, so the buttons stand at the edge.
            Expanded(
              child: MetaLine.text(
                _builds(f),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: fxCap(mono: true),
              ),
            ),
            _FreezeButton(on: _frozen != null, onTap: _freeze),
            _TonalButton(
              glyph: Glyphs.copy,
              label: 'Copy diagnostics',
              onTap: _copy,
            ),
            Builder(
              builder: (context) => FxIconButton(
                glyph: Glyphs.moreV,
                tooltip: 'More',
                onTap: () => _more(menuAnchor(context)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _markdown(_Frame f) {
    final p = SignalPath.of(f.state, chain: f.chain, bypassed: f.bypassed);
    final s = f.state;
    final b = StringBuffer()
      ..writeln('# MPV Studio diagnostics')
      ..writeln()
      ..writeln('- State: ${EngineFormat.playbackState(f.phase)}')
      ..writeln('- mpv: ${s.versions.mpvVersion}')
      ..writeln('- FFmpeg: ${s.versions.ffmpegVersion}')
      ..writeln('- Up: ${_uptime(f.uptime)}')
      ..writeln()
      ..writeln('## Signal path')
      ..writeln()
      ..writeln(p.verdict);
    for (final n in p.nodes) {
      b.writeln(
        '- ${n.name}: ${metaSpoken(n.main)}, '
        '${n.lines.map(metaSpoken).join(', ')} (${metaSpoken(n.quality)})',
      );
    }
    b
      ..writeln()
      ..writeln('## Session')
      ..writeln()
      ..writeln('- Cache ran dry: ${f.underruns}×')
      ..writeln(
        '- Paused for cache: ${f.stalls}×, '
        '${f.stalledFor.toStringAsFixed(1)} s',
      )
      ..writeln('- Read errors: ${f.readErrors}')
      ..writeln('- Tracks played: ${f.tracksPlayed}')
      ..writeln(
        '- Cached ahead: '
        '${secondsOf(s.network.bufferDuration).toStringAsFixed(1)} s',
      );
    return b.toString();
  }

  String _json(_Frame f) {
    final p = SignalPath.of(f.state, chain: f.chain, bypassed: f.bypassed);
    return const JsonEncoder.withIndent('  ').convert({
      'state': EngineFormat.playbackState(f.phase),
      'mpv': f.state.versions.mpvVersion,
      'ffmpeg': f.state.versions.ffmpegVersion,
      'uptimeSeconds': f.uptime.inSeconds,
      'path': [
        for (final n in p.nodes)
          {
            'step': n.name,
            'main': metaSpoken(n.main),
            'details': [for (final l in n.lines) metaSpoken(l)],
            'quality': metaSpoken(n.quality),
          },
      ],
      'underruns': f.underruns,
      'pausedForCache': f.stalls,
      'stalledSeconds': f.stalledFor,
      'readErrors': f.readErrors,
      'tracksPlayed': f.tracksPlayed,
    });
  }
}

String _uptime(Duration d) {
  final h = d.inHours, m = d.inMinutes % 60;
  if (h > 0) return '$h h $m m';
  if (m > 0) return '$m m';
  return '${d.inSeconds} s';
}

/// "48" for 48000, "44.1" for 44100.
String _k(int? hz) {
  if (hz == null || hz <= 0) return Tokens.noValue;
  final k = hz / 1000;
  return k == k.roundToDouble() ? '${k.round()}' : k.toStringAsFixed(1);
}

String _fmt(Format? f) =>
    f == null || f == Format.auto ? Tokens.noValue : f.mpvValue;

/// The engine's state in its colour.
class _StatePill extends StatelessWidget {
  const _StatePill(this.phase);

  final MpvPlaybackState phase;

  @override
  Widget build(BuildContext context) {
    final color = engineStateColor(phase);
    return Semantics(
      container: true,
      liveRegion: true,
      label: 'Engine: ${EngineFormat.playbackState(phase)}',
      excludeSemantics: true,
      child: Container(
        constraints: const BoxConstraints(minHeight: 28),
        padding: const EdgeInsets.only(left: 10, right: 12),
        decoration: ShapeDecoration(
          color: color.withValues(alpha: 0.16),
          shape: Tokens.pill,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 8,
          children: [
            _Dot(color),
            Text(
              EngineFormat.playbackState(phase),
              style: Tokens.label.copyWith(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                letterSpacing: 0,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Dot extends StatelessWidget {
  const _Dot(this.color);

  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    width: 8,
    height: 8,
    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
  );
}

// ---- Signal path ------------------------------------------------------

/// How a step leaves the sound.
enum Quality {
  exact,
  altered,
  lossy;

  Color get color => switch (this) {
    exact => Tokens.green,
    altered => Tokens.amber,
    lossy => Tokens.red,
  };
}

/// One step of the signal path.
@immutable
class PathNode {
  const PathNode({
    required this.name,
    required this.glyph,
    required this.main,
    required this.lines,
    required this.quality,
    required this.grade,
    this.setting,
    this.link,
  });

  final String name;
  final Glyph glyph;
  final String main;
  final List<String> lines;

  /// What the step does to the sound, in words ("Lossless").
  final String quality;
  final Quality grade;

  /// The setting it opens, by id; or the page it leads to.
  final String? setting;
  final EngineLink? link;
}

/// The path the sound takes, in mpv's order: the source, the decoder, the
/// user's filters (at the decoder's rate), the volume, the conversion to
/// the output's rate and format, the output.
class SignalPath {
  const SignalPath(
    this.nodes,
    this.causes, {
    required this.lossy,
    this.exclusive = false,
  });

  final List<PathNode> nodes;

  /// What alters the sound on its way: DSP, speed, gain, resampling...
  final List<String> causes;
  final bool lossy;

  /// Whether the output is the player's alone. Shared, the system's mixer
  /// comes after it and may alter what the player leaves as it was.
  final bool exclusive;

  bool get perfect => causes.isEmpty && !lossy;

  String get verdict => perfect
      ? (exclusive ? 'Bit-perfect' : 'Unaltered by the player')
      : lossy && causes.isEmpty
      ? 'Lossy source'
      : 'Not bit-perfect: ${causes.join(', ')}';

  /// The bits of precision a sample format carries; null when unknown.
  static int? _bits(Format? f) => switch (f) {
    Format.u8 || Format.u8Planar => 8,
    Format.s16 || Format.s16Planar => 16,
    Format.float32 || Format.float32Planar => 24,
    Format.s32 || Format.s32Planar => 32,
    Format.float64 || Format.float64Planar => 53,
    _ => null,
  };

  static bool _isFloat(Format? f) => switch (f) {
    Format.float32 ||
    Format.float32Planar ||
    Format.float64 ||
    Format.float64Planar => true,
    _ => false,
  };

  /// Whether going [from] a format [to] another drops precision. A 32-bit
  /// integer holds 24-bit sources too, which a 32-bit float keeps whole:
  /// that step is not called a loss.
  static bool _narrows(Format? from, Format? to) {
    final a = _bits(from), b = _bits(to);
    if (a == null || b == null || b >= a) return false;
    return !(a == 32 && b == 24 && _isFloat(to));
  }

  /// The path of [s]. [chain] is the user's chain when the engine plays
  /// a muted copy of it, [bypassed] then: its stages count, none plays.
  factory SignalPath.of(
    PlayerState s, {
    List<AudioEffect>? chain,
    bool bypassed = false,
  }) {
    final src = s.file.audioParams;
    final out = s.output.audioOutParams;
    final codec = src.codecName ?? src.codec;
    final lossless = isLossless(codec);
    final playlist = s.playback.playlist;
    final media = playlist.index >= 0 && playlist.index < playlist.items.length
        ? playlist.items[playlist.index]
        : null;
    final origin = media == null ? null : originOf(media);
    final delivery = media == null ? null : deliveryOf(media);
    final bitrate = s.file.audioBitrate;
    final size = s.file.fileSize;
    final effects = chain ?? s.settings.audioEffects;
    final shown = effects.where((e) => !isMeterStage(e)).toList();
    final on = bypassed ? 0 : shown.where((e) => e.enabled).length;
    final (peakHz, peakDb) = chainPeak(
      chainResponse(
        bypassed ? const [] : shown,
        fs: (src.sampleRate ?? 0) > 0 ? src.sampleRate!.toDouble() : kCurveRate,
      ),
    );
    final volume = s.settings.volume;
    final volumeDb = volume <= 0
        ? -120.0
        : 60 * math.log(volume / 100) / math.ln10; // mpv's volume is cubic.
    final rg = s.settings.replayGain.mode;
    final gainDb = s.settings.volumeGain;
    final gain =
        (volumeDb.abs() > 0.05) || rg != ReplayGain.no || gainDb.abs() > 0.05;
    final resampled =
        (src.sampleRate ?? 0) > 0 &&
        (out.sampleRate ?? 0) > 0 &&
        src.sampleRate != out.sampleRate;
    final inCh = src.channelCount ?? 0, outCh = out.channelCount ?? 0;
    final remixed = inCh > 0 && outCh > 0 && inCh != outCh;
    final narrowed = _narrows(src.format, out.format);
    final speed = s.settings.rate, pitch = s.settings.pitch;
    final paced = (speed - 1).abs() > 1e-6, pitched = (pitch - 1).abs() > 1e-6;
    final mute = s.settings.mute;
    final device = s.output.audioDevice;
    final ao = s.output.currentAo;
    final outState = s.output.audioOutputState;
    String mb(int bytes) => '${(bytes / 1e6).toStringAsFixed(1)} MB';
    final nodes = [
      PathNode(
        name: 'Source',
        glyph: origin == MediaOrigin.file ? Glyphs.folder : Glyphs.cloud,
        main: codec == null
            ? Tokens.noValue
            : '${codec.toUpperCase()} ${_k(src.sampleRate)}k',
        lines: [
          [
            ?origin?.label,
            if (delivery != null && origin != MediaOrigin.file)
              delivery.label.toLowerCase(),
          ].join(metaSeparator),
          [
            if (bitrate != null && bitrate > 0)
              '${(bitrate / 1e6).toStringAsFixed(1)} Mb/s',
            if (size > 0) mb(size),
          ].join(metaSeparator),
        ],
        quality: codec == null
            ? 'Nothing playing'
            : lossless
            ? 'Lossless'
            : 'Lossy',
        grade: lossless || codec == null ? Quality.exact : Quality.lossy,
        link: EngineLink.library,
      ),
      PathNode(
        name: 'Decoder',
        glyph: Glyphs.chip,
        main: '${_fmt(src.format)}$metaSeparator${_k(src.sampleRate)} kHz',
        lines: [
          codec ?? Tokens.noValue,
          [
            if (src.channelCount != null) '${src.channelCount} ch',
            ?src.hrChannels,
          ].join(metaSeparator),
        ],
        quality: lossless ? 'Bit-exact' : 'Decoded',
        grade: lossless || codec == null ? Quality.exact : Quality.altered,
        setting: 'audioTrack',
      ),
      PathNode(
        name: 'Filter chain',
        glyph: Glyphs.effects,
        main: '${_fmt(src.format)}$metaSeparator${_k(src.sampleRate)} kHz',
        lines: [
          '${shown.length} ${shown.length == 1 ? 'stage' : 'stages'}$metaSeparator'
              '${bypassed ? 'bypassed' : '$on on'}',
          peakDb.abs() < 0.05
              ? 'flat response'
              : 'net ${signed(peakDb, 1)} dB @ ${hz(peakHz)}',
        ],
        quality: paced || pitched
            ? 'Altered$metaSeparator${paced ? 'speed' : 'pitch'}'
            : on > 0
            ? 'Altered${metaSeparator}DSP'
            : bypassed
            ? 'Bypassed'
            : 'Untouched',
        grade: on > 0 || paced || pitched ? Quality.altered : Quality.exact,
        link: EngineLink.effects,
      ),
      PathNode(
        name: 'Volume',
        glyph: Glyphs.volume,
        main: '${signed(volumeDb.clamp(-99.0, 99.0), 1)} dB',
        lines: [
          gainDb.abs() > 0.05
              ? 'softvol${metaSeparator}gain ${signed(gainDb, 1)} dB'
              : 'softvol',
          rg == ReplayGain.no ? 'ReplayGain off' : 'ReplayGain ${rg.name}',
        ],
        quality: mute
            ? 'Muted'
            : gain
            ? 'Altered${metaSeparator}gain'
            : 'Unity',
        grade: gain || mute ? Quality.altered : Quality.exact,
        setting: 'replayGainMode',
      ),
      PathNode(
        name: 'Conversion',
        glyph: Glyphs.wave,
        main: resampled
            ? '${_k(src.sampleRate)} → ${_k(out.sampleRate)} kHz'
            : '${_k(out.sampleRate)} kHz',
        lines: [
          resampled ? 'swresample' : 'no conversion of rate',
          [
            '${_fmt(src.format)} → ${_fmt(out.format)}',
            if (remixed) '$inCh → $outCh ch',
          ].join(metaSeparator),
        ],
        quality: resampled
            ? 'Resampled'
            : remixed
            ? 'Channels mixed'
            : narrowed
            ? 'Fewer bits'
            : 'Exact',
        grade: resampled || remixed || narrowed
            ? Quality.altered
            : Quality.exact,
        setting: 'sampleRate',
      ),
      PathNode(
        name: 'Output',
        glyph: Glyphs.speaker,
        main: '${_fmt(out.format)}$metaSeparator${_k(out.sampleRate)} kHz',
        lines: [
          [
            if (ao.isNotEmpty) driverLabel(ao),
            if (device.description.isNotEmpty) device.description,
          ].join(metaSeparator),
          s.settings.audioExclusive ? 'exclusive' : 'shared',
        ],
        quality: switch (outState) {
          AudioOutputState.active =>
            s.settings.audioExclusive ? 'Active' : 'Active, system mixer',
          AudioOutputState.initializing => 'Opening',
          AudioOutputState.failed => 'Failed',
          AudioOutputState.closed => 'Closed',
        },
        grade: switch (outState) {
          AudioOutputState.failed => Quality.lossy,
          AudioOutputState.active => Quality.exact,
          _ => Quality.altered,
        },
        setting: 'device',
      ),
    ];
    return SignalPath(
      nodes,
      [
        if (on > 0) 'DSP',
        if (paced) 'speed',
        if (pitched) 'pitch',
        if (mute) 'mute',
        if (gain) 'gain',
        if (resampled) 'resampling',
        if (remixed) 'channel mix',
        if (narrowed) 'fewer bits',
      ],
      lossy: codec != null && !lossless,
      exclusive: s.settings.audioExclusive,
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.child, this.foot = 16});

  /// The padding under [child]; less when it ends with a tall target.
  final double foot;

  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    padding: EdgeInsets.fromLTRB(16, 14, 16, foot),
    decoration: ShapeDecoration(
      color: Tokens.surface,
      shape: Tokens.shape(Tokens.rMd),
    ),
    child: child,
  );
}

class _Tag extends StatelessWidget {
  const _Tag(this.text, this.color);

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(minHeight: 20),
    padding: const EdgeInsets.symmetric(horizontal: 7),
    decoration: ShapeDecoration(
      color: color.withValues(alpha: 0.18),
      shape: Tokens.shape(6),
    ),
    // As wide as its text, whatever the room it is given.
    child: Center(
      widthFactor: 1,
      heightFactor: 1,
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: Tokens.label.copyWith(
          fontSize: 10.5,
          height: 1,
          fontWeight: FontWeight.w600,
          letterSpacing: 0,
          color: color,
        ),
      ),
    ),
  );
}

Widget _heading(String text) => Semantics(
  header: true,
  child: Text(text, style: Tokens.heading.copyWith(fontSize: 14, height: 1.3)),
);

class _PathCard extends StatelessWidget {
  const _PathCard({
    required this.path,
    this.narrow = false,
    this.onSetting,
    this.onLink,
  });

  final SignalPath path;

  /// The space between two steps, the link's.
  static const double gap = 16;

  /// Two rows of steps, three in each.
  final bool narrow;
  final ValueChanged<String>? onSetting;
  final ValueChanged<EngineLink>? onLink;

  @override
  Widget build(BuildContext context) {
    Widget legend(Color c, String t) => Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 6,
      children: [
        _Dot(c),
        Text(
          t,
          style: Tokens.body.copyWith(fontSize: 11.5, color: Tokens.fgDim),
        ),
      ],
    );
    final nodes = path.nodes;
    final half = (nodes.length + 1) ~/ 2;
    final rows = narrow && nodes.length > 3
        ? [nodes.sublist(0, half), nodes.sublist(half)]
        : [nodes];
    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 28,
            child: Row(
              spacing: 10,
              children: [
                _heading('Signal path'),
                Expanded(
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Tooltip(
                      message: path.verdict,
                      child: _Tag(
                        path.verdict,
                        path.perfect ? Tokens.green : Tokens.amber,
                      ),
                    ),
                  ),
                ),
                if (!narrow) ...[
                  legend(Tokens.green, 'lossless / bit-exact'),
                  legend(Tokens.amber, 'altered'),
                  legend(Tokens.red, 'lossy / clipping'),
                ],
              ],
            ),
          ),
          const SizedBox(height: 10),
          for (final (r, row) in rows.indexed) ...[
            if (r > 0) const SizedBox(height: Tokens.s8),
            SizedBox(
              // Taller with larger text, so the lines of a step still fit.
              height: MediaQuery.textScalerOf(context).scale(138),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (i, n) in row.indexed) ...[
                    // A line from the step before, box to box, at the
                    // icons' height.
                    if (i > 0)
                      SizedBox(
                        width: _PathCard.gap,
                        child: CustomPaint(painter: _Link(Tokens.line2)),
                      ),
                    Expanded(
                      child: _Node(
                        node: n,
                        onTap: n.setting != null
                            ? () => onSetting?.call(n.setting!)
                            : n.link != null
                            ? () => onLink?.call(n.link!)
                            : null,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// The link between two steps: a plain line across the gap, box to box,
/// at the height of the icons (the middle of a card's header).
class _Link extends CustomPainter {
  _Link(this.color);

  final Color color;

  /// The middle of a card's header: its top padding and half its row.
  static const double y = 10 + 24 / 2;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(
      Rect.fromLTWH(0, y - 1, size.width, 2),
      Paint()..color = color,
    );
  }

  @override
  bool shouldRebuildSemantics(_Link oldDelegate) => false;

  @override
  bool shouldRepaint(_Link old) => old.color != color;
}

class _Node extends StatelessWidget {
  const _Node({required this.node, this.onTap});

  final PathNode node;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final n = node;
    final qc = n.grade.color;
    final mono = Tokens.numeric.copyWith(
      fontSize: 11,
      height: 1.35,
      color: Tokens.fgFaint,
    );
    final link = n.link != null;
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label:
          '${n.name}: ${metaSpoken(n.main)}, '
          '${n.lines.map(metaSpoken).join(', ')}. ${metaSpoken(n.quality)}.',
      child: Container(
        decoration: ShapeDecoration(
          color: Tokens.inset,
          shape: Tokens.shape(Tokens.rSm),
        ),
        child: Stack(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 10, 8, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    height: 24,
                    child: Row(
                      spacing: 8,
                      children: [
                        GlyphIcon(n.glyph, size: 16, color: Tokens.fgDim),
                        Expanded(
                          child: ExcludeSemantics(
                            child: Text(
                              n.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Tokens.label.copyWith(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                letterSpacing: 0,
                                color: Tokens.fgDim,
                              ),
                            ),
                          ),
                        ),
                        if (onTap != null)
                          FxIconButton(
                            glyph: link ? Glyphs.link : Glyphs.gear,
                            tooltip: link
                                ? 'Open ${n.name == 'Source' ? 'the library' : 'Effects'}'
                                : '${n.name} settings',
                            size: 26,
                            iconSize: 15,
                            color: Tokens.fgDim,
                            onTap: onTap,
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 4),
                  ExcludeSemantics(
                    child: monoText(
                      n.main,
                      maxLines: 1,
                      style: Tokens.numeric.copyWith(
                        fontSize: 15,
                        height: 1.35,
                        color: Tokens.fg,
                      ),
                    ),
                  ),
                  const SizedBox(height: 3),
                  for (final l in n.lines)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 3),
                      child: SizedBox(
                        width: double.infinity,
                        child: ExcludeSemantics(
                          child: ClipRect(
                            child: monoText(
                              l.isEmpty ? ' ' : l,
                              maxLines: 1,
                              style: mono,
                            ),
                          ),
                        ),
                      ),
                    ),
                  const Spacer(),
                  // What the step leaves the sound, as a pill in its
                  // colour: the badge above says it at a glance.
                  ExcludeSemantics(
                    child: Container(
                      height: 22,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      decoration: ShapeDecoration(
                        color: qc.withValues(alpha: Tokens.semanticWash),
                        shape: Tokens.pill,
                      ),
                      child: MetaLine.text(
                        n.quality,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Tokens.label.copyWith(
                          fontSize: 11.5,
                          height: 22 / 11.5,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0,
                          color: qc,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---- Figures ----------------------------------------------------------

class _Kpis extends StatelessWidget {
  const _Kpis({required this.frame, this.narrow = false, this.column = false});

  final _Frame frame;

  /// Two rows of figures, three over two.
  final bool narrow;

  /// The column's: two rows of two. The cache's dry runs stand with the
  /// session's counts there.
  final bool column;

  @override
  Widget build(BuildContext context) {
    final f = frame;
    final s = f.state;
    final out = s.output.audioOutParams;
    final src = s.file.audioParams;
    final buffer = s.settings.audioBuffer;
    final rate = out.sampleRate;
    final smp = rate == null || rate <= 0
        ? null
        : (buffer.inMicroseconds * rate / 1e6).round();
    final ahead = secondsOf(s.network.bufferDuration);
    // The last two minutes, thirty points.
    final window = [
      for (final x in f.samples)
        if (x.t >= f.now - 120) x,
    ];
    final recent = [
      for (var i = 0; i < 30 && window.isNotEmpty; i++)
        window[(i * (window.length - 1) / 29).round()],
    ];
    final cores = f.session.cores;
    final stallColor = f.underruns == 0
        ? Tokens.green
        : f.underruns < 5
        ? Tokens.amber
        : Tokens.red;
    final kpis = <Widget>[
      _Kpi(
        glyph: Glyphs.speaker,
        label: 'Output rate',
        value: _k(rate),
        unit: 'kHz',
        sub: [
          _fmt(out.format),
          if (out.channelCount != null) '${out.channelCount} ch',
          if (src.sampleRate != null && src.sampleRate != rate)
            'from ${_k(src.sampleRate)} kHz',
        ].join(metaSeparator),
      ),
      _Kpi(
        glyph: Glyphs.clock,
        label: 'Requested buffer',
        value: '${buffer.inMilliseconds}',
        unit: 'ms',
        sub: smp == null ? 'audio-buffer' : '$smp samples',
      ),
      _Kpi(
        glyph: Glyphs.buffer,
        label: 'Buffer ahead',
        value: ahead.toStringAsFixed(1),
        unit: 's',
        sub:
            'target ${secondsOf(s.settings.demuxer.readahead).round()} s'
            '${metaSeparator}demuxer',
        spark: [for (final x in recent) x.ahead],
      ),
      _Kpi(
        glyph: Glyphs.pulse,
        label: 'Cache ran dry',
        value: '${f.underruns}',
        valueColor: stallColor,
        dot: stallColor,
        sub: 'session ${_uptime(f.uptime)}',
      ),
      _Kpi(
        glyph: Glyphs.chip,
        label: 'CPU',
        value: f.cpu == null ? Tokens.noValue : f.cpu!.toStringAsFixed(1),
        unit: f.cpu == null ? null : '%',
        sub: cores == null ? 'the app' : 'the app$metaSeparator$cores cores',
        spark: [for (final x in recent) ?x.cpu],
      ),
    ];
    final height = MediaQuery.textScalerOf(context).scale(88);
    Widget row(List<Widget> cards) => SizedBox(
      height: height,
      child: Row(spacing: 8, children: cards),
    );
    if (column) {
      return Column(
        spacing: 8,
        children: [
          row([kpis[0], kpis[1]]),
          row([kpis[2], kpis[4]]),
        ],
      );
    }
    if (!narrow) return row(kpis);
    return Column(
      spacing: 8,
      children: [row(kpis.sublist(0, 3)), row(kpis.sublist(3))],
    );
  }
}

class _Kpi extends StatelessWidget {
  const _Kpi({
    required this.glyph,
    required this.label,
    required this.value,
    required this.sub,
    this.unit,
    this.valueColor,
    this.dot,
    this.spark,
  });

  final Glyph glyph;
  final String label, value, sub;
  final String? unit;
  final Color? valueColor, dot;
  final List<double>? spark;

  @override
  Widget build(BuildContext context) => Expanded(
    child: Semantics(
      container: true,
      label:
          '$label: $value${unit == null ? '' : ' $unit'}, ${metaSpoken(sub)}',
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: ShapeDecoration(
          color: Tokens.surface,
          shape: Tokens.shape(Tokens.rMd),
        ),
        child: Stack(
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  spacing: 6,
                  children: [
                    GlyphIcon(glyph, size: 15, color: Tokens.fgDim),
                    Expanded(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Tokens.label.copyWith(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0,
                          color: Tokens.fgDim,
                        ),
                      ),
                    ),
                    if (dot != null) _Dot(dot!),
                  ],
                ),
                const SizedBox(height: 4),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  spacing: 4,
                  children: [
                    Text(
                      value,
                      style: Tokens.numeric.copyWith(
                        fontSize: 26,
                        height: 1.1,
                        letterSpacing: -0.5,
                        color: valueColor ?? Tokens.fg,
                      ),
                    ),
                    if (unit != null)
                      Text(
                        unit!,
                        style: Tokens.numeric.copyWith(
                          fontSize: 13,
                          color: Tokens.fgFaint,
                        ),
                      ),
                  ],
                ),
                const Spacer(),
                MetaLine.text(
                  sub,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Tokens.numeric.copyWith(
                    fontSize: 11,
                    height: 1.2,
                    color: Tokens.fgFaint,
                  ),
                ),
              ],
            ),
            if (spark case final s? when s.length > 1)
              // Beside the figure, in the room it leaves.
              Positioned(
                right: 0,
                left: 82,
                top: 26,
                height: 26,
                child: Align(
                  alignment: Alignment.centerRight,
                  child: SizedBox(
                    width: 74,
                    height: 26,
                    child: CustomPaint(painter: _Spark(s, Tokens.fgDim)),
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

class _Spark extends CustomPainter {
  _Spark(this.values, this.color);

  final List<double> values;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final mx = values.reduce(math.max), mn = values.reduce(math.min);
    final span = (mx - mn) == 0 ? 1 : mx - mn;
    final p = Path();
    for (final (i, v) in values.indexed) {
      final x = i * size.width / (values.length - 1);
      final y = size.height - 2 - (v - mn) / span * (size.height - 4);
      i == 0 ? p.moveTo(x, y) : p.lineTo(x, y);
    }
    canvas.drawPath(
      p,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
  }

  @override
  bool shouldRebuildSemantics(_Spark oldDelegate) => false;

  @override
  bool shouldRepaint(_Spark old) => true;
}

// ---- Buffers ----------------------------------------------------------

class _BuffersCard extends StatelessWidget {
  const _BuffersCard({
    required this.frame,
    required this.window,
    required this.onWindow,
    this.narrow = false,
    this.chartHeight,
    this.onSetting,
  });

  final _Frame frame;
  final double window;

  /// The chart's own height, in a page that scrolls; null, it takes the
  /// room the card has. With it the lanes are named in the chart's margin.
  final double? chartHeight;

  /// A narrow window: the head's line says only the span shown, which
  /// fits beside the segments, not a cut sentence.
  final bool narrow;
  final ValueChanged<double> onWindow;
  final ValueChanged<String>? onSetting;

  static String _span(double w) => w >= 120 && w % 60 == 0 && w > 120
      ? '${(w / 60).round()} min'
      : '${w.round()} s';

  @override
  Widget build(BuildContext context) {
    final f = frame;
    final s = f.state;
    final cache = s.network.demuxerCacheState;
    final pos = s.playback.position;
    final range = cache.seekableRanges
        .where((r) => r.start <= pos && pos <= r.end)
        .firstOrNull;
    final cached = range != null;
    Widget readout(String label, String value, {Color? color}) => Semantics(
      container: true,
      label: '$label: ${metaSpoken(value)}',
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 2,
        children: [
          Text(label, style: fxCap()),
          MetaLine.text(
            value,
            maxLines: null,
            overflow: TextOverflow.clip,
            style: Tokens.numeric.copyWith(
              fontSize: 14,
              color: color ?? Tokens.fg,
            ),
          ),
        ],
      ),
    );
    final playlist = s.playback.playlist;
    final next = playlist.index + 1 < playlist.items.length
        ? playlist.items[playlist.index + 1]
        : null;
    final lastChange = f.changes.isEmpty ? null : f.now - f.changes.last;
    String ago(double secs) {
      final d = Duration(seconds: secs.round());
      return '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';
    }

    final limit = [
      '${secondsOf(s.settings.cache.secs).round()} s',
      '${(s.settings.demuxer.maxBytes / (1 << 20)).round()} MiB',
    ].join(metaSeparator);
    final chart = Semantics(
      label:
          'Cached ahead, prefetch and network over the last '
          '${_span(window)}',
      child: CustomPaint(
        painter: _BuffersPainter(
          frame: f,
          window: window,
          target: secondsOf(s.settings.demuxer.readahead),
          palette: Tokens.palette,
          named: chartHeight != null,
        ),
      ),
    );
    final spans = FxSegments<double>(
      label: 'Time shown',
      mono: true,
      options: [
        for (final w in const [30.0, 60.0, 120.0, 600.0]) (w, _span(w)),
      ],
      selected: window,
      onSelect: onWindow,
    );
    return _Card(
      foot: chartHeight == null ? 16 : 4,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (chartHeight != null)
            // The spans go under the title when the text is large.
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              runSpacing: 8,
              children: [_heading('Buffers'), spans],
            )
          else
            SizedBox(
              height: 28,
              child: Row(
                spacing: 10,
                children: [
                  _heading('Buffers'),
                  Expanded(
                    child: MetaLine(
                      [
                        if (!narrow) 'cache and prefetch on one time axis',
                        'last ${_span(window)}',
                      ],
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: fxCap(),
                    ),
                  ),
                  spans,
                ],
              ),
            ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 22,
            runSpacing: chartHeight == null ? 0 : 8,
            children: [
              readout(
                'Buffered to',
                cached ? EngineFormat.clock(range.end) : Tokens.noValue,
              ),
              readout(
                'Behind',
                cached
                    ? '${secondsOf(pos - range.start).clamp(0, 1e9).toStringAsFixed(1)} s'
                    : Tokens.noValue,
              ),
              readout('Speed', EngineFormat.rate(s.network.cacheSpeed)),
              if (s.network.wait.phase != NetworkWaitPhase.none)
                readout(
                  'Network',
                  networkWaitBrief(s.network.wait, DateTime.now()),
                  color: Tokens.amber,
                ),
              readout('Cache limit', limit),
              readout(
                'Prefetch',
                '${s.settings.prefetchPlaylist ? _prefetchState(f) : 'off'}'
                    '${f.prefetchCached > Duration.zero ? '$metaSeparator${secondsOf(f.prefetchCached).toStringAsFixed(1)} s' : ''}',
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (chartHeight case final h?)
            SizedBox(height: h, child: chart)
          else
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 10,
                children: [
                  SizedBox(
                    width: 64,
                    child: LayoutBuilder(
                      builder: (context, c) {
                        final g = _ChartGeometry(Size(100, c.maxHeight));
                        Widget lane(String t, double top) => Positioned(
                          top: top,
                          left: 0,
                          right: 0,
                          child: Text(
                            t,
                            style: Tokens.label.copyWith(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              letterSpacing: 0,
                              color: Tokens.fgDim,
                            ),
                          ),
                        );
                        return Stack(
                          children: [
                            lane('Cached ahead', g.aheadTop + 4),
                            lane('Prefetch', g.prefetchTop + 2),
                            lane('Network', g.speedTop + 2),
                          ],
                        );
                      },
                    ),
                  ),
                  Expanded(child: chart),
                ],
              ),
            ),
          const SizedBox(height: 6),
          if (chartHeight != null && next != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: MetaLine(
                ['Next: ${titleOf(next)}', ?stringExtra(next, 'artist')],
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: fxCap(),
              ),
            ),
          Row(
            spacing: 14,
            children: [
              if (lastChange != null)
                Text('track change ${ago(lastChange)} ago', style: fxCap()),
              // The next track takes the room between; without it the
              // link still keeps to the end.
              if (chartHeight == null && next != null)
                Expanded(
                  child: MetaLine(
                    ['Next: ${titleOf(next)}', ?stringExtra(next, 'artist')],
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: fxCap(),
                  ),
                )
              else
                const Spacer(),
              _LinkText(
                label: 'Prefetch settings',
                glyph: Glyphs.gear,
                onTap: onSetting == null ? null : () => onSetting!('prefetch'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  static String _prefetchState(_Frame f) =>
      f.marks.isEmpty ? 'idle' : f.marks.last.state.name;
}

class _LinkText extends StatelessWidget {
  const _LinkText({required this.label, required this.glyph, this.onTap});

  final String label;
  final Glyph glyph;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: label,
    excludeSemantics: true,
    onTap: onTap,
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: _TouchHeight(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 4,
          children: [
            Text(
              label,
              style: Tokens.body.copyWith(fontSize: 11.5, color: Tokens.fgDim),
            ),
            GlyphIcon(glyph, size: 13, color: Tokens.fgDim),
          ],
        ),
      ),
    ),
  );
}

/// As tall as a finger needs under touch, its own height with a pointer.
class _TouchHeight extends StatelessWidget {
  const _TouchHeight({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final layout = context.layout;
    return layout.isTouch
        ? ConstrainedBox(
            constraints: BoxConstraints(minHeight: layout.minTap),
            child: child,
          )
        : child;
  }
}

class _ChartGeometry {
  _ChartGeometry(this.size, {this.named = false});

  final Size size;

  /// Room at the left for the names of the lanes.
  final bool named;

  double get left => named ? 54 : 40;
  static const double right = 10, top = 8, axis = 22;

  double get aheadTop => top;
  double get aheadBottom => size.height - axis - 90;
  double get prefetchTop => aheadBottom + 18;
  double get prefetchBottom => prefetchTop + 20;
  double get speedTop => prefetchBottom + 12;
  double get speedBottom => size.height - axis;
}

class _BuffersPainter extends CustomPainter {
  _BuffersPainter({
    required this.frame,
    required this.window,
    required this.target,
    required this.palette,
    this.named = false,
  });

  final _Frame frame;

  /// Names the lanes in the left margin.
  final bool named;
  final double window, target;
  final Palette palette;

  void _text(
    Canvas canvas,
    String s,
    Offset at, {
    TextAlign align = TextAlign.center,
    Color? color,
    double size = 10,
    bool sans = false,
    FontWeight? weight,
  }) {
    final style = sans
        ? Tokens.label.copyWith(
            fontSize: size,
            fontWeight: weight ?? FontWeight.w400,
            letterSpacing: 0,
            color: color ?? palette.fgFaint,
          )
        : Tokens.numeric.copyWith(
            fontSize: size,
            color: color ?? palette.fgFaint,
          );
    final tp = TextPainter(
      text: TextSpan(text: s, style: style),
      textDirection: TextDirection.ltr,
    )..layout();
    final dx = switch (align) {
      TextAlign.left || TextAlign.start => at.dx,
      TextAlign.right || TextAlign.end => at.dx - tp.width,
      _ => at.dx - tp.width / 2,
    };
    final base = tp.computeDistanceToActualBaseline(TextBaseline.alphabetic);
    tp.paint(canvas, Offset(dx, at.dy - base));
    tp.dispose();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final g = _ChartGeometry(size, named: named);
    final x0 = g.left;
    final x1 = size.width - _ChartGeometry.right;
    if (x1 <= x0) return;
    final now = frame.now;
    double x(double t) => x0 + (x1 - x0) * (t - (now - window)) / window;
    final grid = Paint()..color = palette.line;
    final minor = window / 12, major = window / 4;
    for (var k = 0; k <= 12; k++) {
      final rel = -window + k * minor;
      final px = x0 + (x1 - x0) * k / 12;
      final isMajor = (k % 3) == 0;
      grid.strokeWidth = isMajor ? 1.2 : 0.7;
      canvas.drawLine(Offset(px, g.aheadTop), Offset(px, g.speedBottom), grid);
      if (isMajor) {
        final label = k == 12
            ? 'now'
            : window > 120
            ? '−${(-rel / 60).toStringAsFixed(-rel % 60 == 0 ? 0 : 1)} min'
            : '−${(-rel).round()} s';
        _text(
          canvas,
          label,
          Offset(px, size.height - 6),
          align: k == 12 ? TextAlign.right : TextAlign.center,
        );
      }
    }
    assert(major > 0);
    if (named) {
      for (final (name, at) in [
        ('Ahead', (g.aheadTop * 3 + g.aheadBottom) / 4),
        ('Prefetch', (g.prefetchTop + g.prefetchBottom) / 2),
        ('Network', (g.speedTop + g.speedBottom) / 2),
      ]) {
        _text(
          canvas,
          name,
          Offset(x0 - 6, at + 3.5),
          align: TextAlign.right,
          sans: true,
          weight: FontWeight.w600,
          color: palette.fgDim,
        );
      }
    }
    // Cached ahead, against the target.
    final top = math.max(20.0, (target * 2 / 10).ceil() * 10.0);
    double y(double v) =>
        g.aheadBottom - (g.aheadBottom - g.aheadTop) * (v / top).clamp(0, 1);
    for (final v in [0.0, top / 2, top]) {
      canvas.drawLine(
        Offset(x0, y(v)),
        Offset(x1, y(v)),
        grid..strokeWidth = 1,
      );
      _text(
        canvas,
        '${v.round()} s',
        Offset(x0 - 6, y(v) + 3.5),
        align: TextAlign.right,
      );
    }
    final pts = [
      for (final s in frame.samples)
        if (s.t >= now - window - 1) Offset(x(s.t), y(s.ahead)),
    ];
    canvas.save();
    canvas.clipRect(Rect.fromLTRB(x0, 0, x1, size.height));
    if (pts.length > 1) {
      final line = Path()..moveTo(pts.first.dx, pts.first.dy);
      for (final p in pts.skip(1)) {
        line.lineTo(p.dx, p.dy);
      }
      canvas.drawPath(
        Path.from(line)
          ..lineTo(pts.last.dx, y(0))
          ..lineTo(pts.first.dx, y(0))
          ..close(),
        Paint()..color = palette.fg.withValues(alpha: 0.10),
      );
      canvas.drawPath(
        line,
        Paint()
          ..color = palette.accent
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.8,
      );
    }
    // The target, dashed.
    final ty = y(target);
    final dash = Paint()
      ..color = palette.fgDim.withValues(alpha: 0.7)
      ..strokeWidth = 1;
    for (var px = x0; px < x1; px += 8) {
      canvas.drawLine(Offset(px, ty), Offset(math.min(px + 4, x1), ty), dash);
    }
    _text(
      canvas,
      'target ${target.round()} s',
      Offset(x1 - 4, ty - 5),
      align: TextAlign.right,
      sans: true,
      size: 10.5,
      color: palette.fgDim,
    );
    // Track changes, dotted.
    final dots = Paint()
      ..color = palette.fgDim
      ..strokeWidth = 1;
    for (final c in frame.changes) {
      if (c < now - window) continue;
      final px = x(c);
      for (var py = g.aheadTop; py < g.speedBottom; py += 5) {
        canvas.drawLine(Offset(px, py), Offset(px, py + 2), dots);
      }
    }
    // Waits for the cache, in amber; the last one named.
    double? runStart;
    ({double from, double to})? last;
    void band(double a, double b) {
      canvas.drawRect(
        Rect.fromLTRB(x(a), g.aheadTop, x(b), g.aheadBottom),
        Paint()..color = palette.amber.withValues(alpha: 0.16),
      );
      canvas.drawLine(
        Offset(x(a), g.aheadTop),
        Offset(x(a), g.speedBottom),
        Paint()
          ..color = palette.amber
          ..strokeWidth = 1.2,
      );
      last = (from: a, to: b);
    }

    for (final s in frame.samples) {
      if (s.paused && runStart == null) runStart = s.t;
      if (!s.paused && runStart != null) {
        band(runStart, s.t);
        runStart = null;
      }
    }
    if (runStart != null) band(runStart, now);
    if (last case final l? when l.to >= now - window) {
      final label = 'paused ${(l.to - l.from).toStringAsFixed(1)} s';
      final lx = x(l.from) + 4;
      final r = RRect.fromRectAndRadius(
        Rect.fromLTWH(lx, g.aheadTop + 6, 7 + label.length * 6.2, 20),
        const Radius.circular(6),
      );
      canvas.drawRRect(r, Paint()..color = palette.popover);
      _text(
        canvas,
        label,
        Offset(r.center.dx, g.aheadTop + 20),
        sans: true,
        size: 11,
        color: palette.amber,
      );
    }
    // The prefetch lane: the states as they came, "used" for a ready
    // that a track change took.
    final marks = frame.marks;
    for (var i = 0; i < marks.length; i++) {
      final a = math.max(marks[i].t, now - window);
      final b = i + 1 < marks.length ? marks[i + 1].t : now;
      if (b <= now - window || b <= a) continue;
      var state = marks[i].state.name;
      if (marks[i].state == PrefetchState.ready &&
          frame.changes.any((c) => (c - b).abs() < 2)) {
        state = 'used';
      }
      final (Color c, double op, Color tc) = switch (state) {
        'used' => (palette.green, 1.0, palette.onAccent),
        'ready' => (palette.accent, 1.0, palette.onAccent),
        'loading' => (palette.accent, 0.45, palette.fg),
        _ => (palette.surface4, 1.0, palette.fg),
      };
      final rect = Rect.fromLTRB(
        x(a) + 1,
        g.prefetchTop,
        x(b) - 1,
        g.prefetchBottom,
      );
      if (rect.width <= 0) continue;
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, const Radius.circular(4)),
        Paint()..color = c.withValues(alpha: op),
      );
      if (rect.width > 40) {
        _text(
          canvas,
          state,
          Offset(rect.left + 7, g.prefetchTop + 14),
          align: TextAlign.left,
          sans: true,
          size: 10.5,
          weight: FontWeight.w600,
          color: tc,
        );
      }
    }
    // The network's speed, MB/s.
    final speeds = [
      for (final s in frame.samples)
        if (s.t >= now - window - 1) (s.t, s.speed / 1e6),
    ];
    final peak = math.max(
      6.0,
      speeds.isEmpty ? 0.0 : speeds.map((s) => s.$2).reduce(math.max),
    );
    if (speeds.length > 1) {
      double sy(double v) =>
          g.speedBottom - (g.speedBottom - g.speedTop) * (v / peak).clamp(0, 1);
      final p = Path()..moveTo(x(speeds.first.$1), g.speedBottom);
      for (final (t, v) in speeds) {
        p.lineTo(x(t), sy(v));
      }
      p
        ..lineTo(x(speeds.last.$1), g.speedBottom)
        ..close();
      canvas.drawPath(
        p,
        Paint()..color = palette.fgDim.withValues(alpha: 0.25),
      );
    }
    canvas.restore();
    _text(
      canvas,
      '${peak.round()} MB/s',
      Offset(x0 + 4, g.speedTop + 9),
      align: TextAlign.left,
    );
  }

  @override
  bool shouldRebuildSemantics(_BuffersPainter oldDelegate) => false;

  @override
  bool shouldRepaint(_BuffersPainter old) => true;
}

// ---- Analysis ---------------------------------------------------------

class _AnalysisCard extends StatelessWidget {
  const _AnalysisCard({required this.frame, this.column = false, this.onLink});

  final _Frame frame;

  /// In a page that scrolls: its own height, and the cache's dry runs
  /// with the session's counts.
  final bool column;
  final ValueChanged<EngineLink>? onLink;

  @override
  Widget build(BuildContext context) {
    final f = frame;
    final scan = f.scan;
    final ready = scan?.state == LoudnessScanState.ready;
    final (tag, tagColor) = switch (scan?.state) {
      LoudnessScanState.ready => ('scan done', Tokens.green),
      LoudnessScanState.scanning => (
        scan!.progress == null
            ? 'scanning'
            : 'scanning ${(scan.progress! * 100).round()}%',
        Tokens.amber,
      ),
      LoudnessScanState.failed => ('scan failed', Tokens.red),
      LoudnessScanState.unavailable => ('not scannable', Tokens.fgDim),
      _ => ('waiting', Tokens.fgDim),
    };
    String db(double? v, {bool plus = false}) =>
        v == null || v <= -70 ? Tokens.noValue : signed(v, 1, plus: plus);
    final tp = ready && scan!.truePeak != null
        ? amplitudeToDb(scan.truePeak!)
        : null;
    final sp = ready && scan!.samplePeak != null
        ? amplitudeToDb(scan.samplePeak!)
        : null;
    final dur = f.state.length;
    final pos = f.state.playback.position;
    return _Card(
      foot: column ? 4 : 16,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 28,
            child: Row(
              spacing: 10,
              children: [_heading('Analysis'), _Tag(tag, tagColor)],
            ),
          ),
          const SizedBox(height: 10),
          Container(
            height: 72,
            padding: const EdgeInsets.all(8),
            decoration: ShapeDecoration(
              color: Tokens.inset,
              shape: Tokens.shape(Tokens.rSm),
            ),
            child: Semantics(
              label: 'Waveform of the track',
              child: CustomPaint(
                size: Size.infinite,
                painter: _WavePainter(
                  f.wave,
                  dur.inMicroseconds == 0
                      ? 0
                      : pos.inMicroseconds / dur.inMicroseconds,
                  Tokens.palette,
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          _Row('Integrated', db(ready ? scan!.integrated : null), 'LUFS'),
          _Row(
            'Range',
            ready && scan!.range != null
                ? scan.range!.toStringAsFixed(1)
                : Tokens.noValue,
            'LU',
          ),
          _Row(
            'True peak',
            db(tp, plus: true),
            'dBTP',
            color: tp != null && tp > 0 ? Tokens.red : null,
          ),
          _Row('Sample peak', db(sp, plus: true), 'dBFS'),
          _Row(
            'Duration',
            dur == Duration.zero ? Tokens.noValue : _tenths(dur),
            '',
          ),
          const SizedBox(height: 16),
          Padding(
            padding: const EdgeInsets.only(bottom: 2),
            child: Semantics(
              header: true,
              child: Text('Session', style: fxLabel()),
            ),
          ),
          if (column)
            _Row(
              'Cache ran dry',
              '${f.underruns}',
              '',
              color: f.underruns == 0 ? null : Tokens.amber,
            ),
          _Row(
            'Paused for cache (${f.stalls}×)',
            f.stalledFor.toStringAsFixed(1),
            's',
            color: f.stalledFor > 0 ? Tokens.amber : null,
          ),
          _Row('Read errors', '${f.readErrors}', ''),
          _Row('Tracks played', '${f.tracksPlayed}', ''),
          if (column) const SizedBox(height: 8) else const Spacer(),
          Semantics(
            button: true,
            label: 'Live loudness in Effects, Meters',
            excludeSemantics: true,
            onTap: onLink == null ? null : () => onLink!(EngineLink.effects),
            child: InkWell(
              onTap: onLink == null ? null : () => onLink!(EngineLink.effects),
              borderRadius: BorderRadius.circular(6),
              child: _TouchHeight(
                child: Row(
                  spacing: 6,
                  children: [
                    GlyphIcon(Glyphs.diamond, size: 13, color: Tokens.fgDim),
                    Text(
                      'Live loudness in Effects › Meters',
                      style: Tokens.body.copyWith(
                        fontSize: 12,
                        color: Tokens.fgDim,
                      ),
                    ),
                    const Spacer(),
                    GlyphIcon(Glyphs.link, size: 14, color: Tokens.fgDim),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  static String _tenths(Duration d) {
    final m = d.inMinutes;
    final s = (d.inMilliseconds % 60000) / 1000;
    return '$m:${s.toStringAsFixed(1).padLeft(4, '0')}';
  }
}

class _Row extends StatelessWidget {
  const _Row(this.label, this.value, this.unit, {this.color});

  final String label, value, unit;
  final Color? color;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    label: '$label $value $unit',
    excludeSemantics: true,
    child: Column(
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 25),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Expanded(
                child: Text(
                  label,
                  style: Tokens.body.copyWith(
                    fontSize: 12.5,
                    color: Tokens.fgDim,
                  ),
                ),
              ),
              Text(
                value,
                style: Tokens.numeric.copyWith(
                  fontSize: 13,
                  color: color ?? Tokens.fg,
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                width: 30,
                child: Text(
                  unit,
                  style: Tokens.numeric.copyWith(
                    fontSize: 10.5,
                    color: Tokens.fgFaint,
                  ),
                ),
              ),
            ],
          ),
        ),
        Container(height: 1, color: Tokens.line),
      ],
    ),
  );
}

class _WavePainter extends CustomPainter {
  _WavePainter(this.wave, this.at, this.palette);

  final WaveformData? wave;
  final double at;
  final Palette palette;

  @override
  void paint(Canvas canvas, Size size) {
    final w = wave;
    final mid = size.height / 2;
    if (w == null || w.max.isEmpty) {
      canvas.drawLine(
        Offset(0, mid),
        Offset(size.width, mid),
        Paint()..color = palette.line2,
      );
      return;
    }
    final n = (size.width / 4).floor();
    final head = size.width * at.clamp(0, 1);
    for (var i = 0; i < n; i++) {
      final a = (i * w.max.length / n).floor();
      final b = math.max(a + 1, ((i + 1) * w.max.length / n).floor());
      var v = 0.0;
      for (var k = a; k < b && k < w.max.length; k++) {
        v = math.max(v, math.max(w.max[k].abs(), w.min[k].abs()));
      }
      final h = math.max(2.0, v.clamp(0, 1) * size.height);
      final x = i * 4.0;
      final played = x < head;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x, mid - h / 2, 2.4, h),
          const Radius.circular(1),
        ),
        Paint()
          ..color = (played ? palette.fg : palette.fgFaint).withValues(
            alpha: played ? 0.8 : 0.5,
          ),
      );
    }
    canvas.drawLine(
      Offset(head, 0),
      Offset(head, size.height),
      Paint()
        ..color = palette.accent
        ..strokeWidth = 2,
    );
  }

  @override
  bool shouldRebuildSemantics(_WavePainter oldDelegate) => false;

  @override
  bool shouldRepaint(_WavePainter old) => true;
}

// ---- Buttons ----------------------------------------------------------

class _FreezeButton extends StatelessWidget {
  const _FreezeButton({required this.on, required this.onTap});

  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final shape = StadiumBorder();
    final fg = on ? Tokens.onAccent : Tokens.fg;
    return Semantics(
      button: true,
      toggled: on,
      label: 'Freeze',
      hint: 'F',
      excludeSemantics: true,
      onTap: onTap,
      child: Tooltip(
        message: on ? 'Follow the engine again' : 'Hold the figures to read',
        child: FocusRing(
          shape: shape,
          child: Material(
            color: on ? Tokens.accent : Tokens.tonal,
            shape: shape,
            child: InkWell(
              onTap: onTap,
              customBorder: shape,
              child: Container(
                height: 36,
                padding: const EdgeInsets.only(left: 12, right: 9),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 8,
                  children: [
                    GlyphIcon(Glyphs.freeze, size: 17, color: fg),
                    Text(
                      on ? 'Frozen' : 'Freeze',
                      style: Tokens.label.copyWith(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0,
                        color: fg,
                      ),
                    ),
                    const FxKey('F'),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TonalButton extends StatelessWidget {
  const _TonalButton({
    required this.glyph,
    required this.label,
    required this.onTap,
  });

  final Glyph glyph;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: label,
    excludeSemantics: true,
    onTap: onTap,
    child: FocusRing(
      child: Material(
        color: Tokens.tonal,
        shape: Tokens.pill,
        child: InkWell(
          onTap: onTap,
          customBorder: Tokens.pill,
          child: Container(
            height: 36,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 8,
              children: [
                GlyphIcon(glyph, size: 16, color: Tokens.onTonal),
                Text(
                  label,
                  style: Tokens.label.copyWith(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0,
                    color: Tokens.onTonal,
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
