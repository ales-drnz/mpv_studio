import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../audio/tone_generator.dart';
import '../../ui/tokens.dart';
import '../../ui/widgets/controls.dart';
import '../../ui/widgets/controls/board_rows.dart';
import '../../ui/widgets/section_body.dart';
import '../../ui/widgets/state_pill.dart';
import 'lab/lab_parts.dart' show LabToggle;
import 'stream_actions.dart';
import 'widgets/reference_list.dart';
import '../../ui/widgets/meta_line.dart';

/// A live PCM input as the Live PCM tab drives it: the part of a
/// [PcmSource] it uses, so a test can stand in for the engine.
abstract class LivePcm {
  /// Completes when the input can take more audio (see [PcmSource.ready]).
  Future<void> get ready;

  /// Queues a chunk of samples.
  void add(Uint8List chunk);

  /// Ends the input once the buffered audio has played.
  Future<void> close();

  /// Stops it at once.
  void abort();

  /// The audio waiting for the player.
  Duration get buffered;

  /// Whether the player is through with it (it stopped, or it drained).
  bool get isDone;
}

/// Opens a live input of [format] as the player's only entry.
typedef OpenLivePcm =
    Future<LivePcm> Function(
      PcmFormat format, {
      required bool lowLatency,
      required Map<String, Object?> extras,
    });

class _KitPcm implements LivePcm {
  _KitPcm(this._source);
  final PcmSource _source;

  @override
  Future<void> get ready => _source.ready;
  @override
  void add(Uint8List chunk) => _source.add(chunk);
  @override
  Future<void> close() => _source.close();
  @override
  void abort() => _source.abort();
  @override
  Duration get buffered => _source.buffered;
  @override
  bool get isDone => _source.isDone;
}

/// The Live PCM tab: test signals made in Dart and played as they are
/// made, through `openPcmStream`. Nothing is a file: the samples go to the
/// engine chunk by chunk, so the effects, the spectrum, the VU and the
/// loudness meter see a signal whose every value is known. Change the
/// signal while it plays: the next chunk follows within a quarter of a
/// second.
class PcmTab extends StatefulWidget {
  const PcmTab({
    super.key,
    required this.actions,
    this.open,
    this.board = false,
  });

  final StreamActions actions;

  /// The Lab board's layout: the waveforms as connected segments, the
  /// signal on a scope, the frequency and the level as big values.
  final bool board;

  /// Opens the input; the player's `openPcmStream` by default.
  final OpenLivePcm? open;

  /// The format of the samples.
  static const PcmFormat format = PcmFormat(sampleRate: 48000, channels: 2);

  /// The audio made per chunk.
  static const Duration chunk = Duration(milliseconds: 20);

  /// How far ahead of the player the tab makes audio: changes are heard
  /// within it.
  static const Duration ahead = Duration(milliseconds: 250);

  @override
  State<PcmTab> createState() => _PcmTabState();
}

class _PcmTabState extends State<PcmTab> {
  final _generator = ToneGenerator(sampleRate: PcmTab.format.sampleRate);
  LivePcm? _source;
  bool _lowLatency = false;
  bool _starting = false;
  Timer? _refresh;

  PlayerApi get _player => widget.actions.player;

  Future<LivePcm> _open(
    PcmFormat format, {
    required bool lowLatency,
    required Map<String, Object?> extras,
  }) async => _KitPcm(
    await _player.openPcmStream(
      format,
      play: true,
      lowLatency: lowLatency,
      maxBuffered: PcmTab.ahead,
      extras: extras,
    ),
  );

  static String _hz(double hz) => hz >= 1000
      ? '${(hz / 1000).toStringAsFixed(hz >= 10000 ? 0 : 1)} kHz'
      : '${hz.round()} Hz';

  Future<void> _start() async {
    if (_starting) return;
    setState(() => _starting = true);
    try {
      final open = widget.open ?? _open;
      final source = await widget.actions.guard(
        () => open(
          PcmTab.format,
          lowLatency: _lowLatency,
          // The signal changes while it plays: the entry names the kind
          // of source, not the first signal.
          extras: {'title': 'Live PCM', 'artist': 'Test signal'},
        ),
      );
      if (source == null) return;
      if (!mounted) {
        // Gone while the input opened (on the web it waits for the
        // engine's module): nobody would feed it.
        source.abort();
        return;
      }
      setState(() => _source = source);
      // The buffered readout, while the tab is the one on screen.
      _refresh = Timer.periodic(const Duration(milliseconds: 200), (_) {
        if (mounted && TickerMode.valuesOf(context).enabled) setState(() {});
      });
      unawaited(_feed(source));
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }

  /// Makes audio while [source] is the tab's and the player reads it,
  /// staying [PcmTab.ahead] in front of the player.
  Future<void> _feed(LivePcm source) async {
    while (identical(_source, source) && !source.isDone) {
      await source.ready;
      if (!identical(_source, source) || source.isDone) break;
      source.add(_generator.next(PcmTab.chunk));
    }
    if (identical(_source, source) && mounted) _stopped();
  }

  void _stopped() {
    _refresh?.cancel();
    setState(() => _source = null);
  }

  void _stop() {
    final source = _source;
    if (source == null) return;
    _source = null;
    source.abort();
    _stopped();
  }

  @override
  void dispose() {
    _refresh?.cancel();
    _source?.abort();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.board) return _board(context);
    final source = _source;
    final playing = source != null && !source.isDone;
    final g = _generator;
    final tone = g.kind == ToneKind.sine || g.kind == ToneKind.pulses;
    return StreamTabBody(
      children: [
        Text(
          'Samples made in Dart, played through openPcmStream: no '
          'file, no URL.',
          style: Tokens.body.copyWith(color: Tokens.fgDim),
        ),
        const SizedBox(height: Tokens.s16),
        SettingsGroup(
          label: 'Signal',
          children: [
            SettingTile(
              title: 'Waveform',
              below: SegmentedControl<ToneKind>(
                options: [
                  for (final k in ToneKind.values) SegmentOption(k, k.label),
                ],
                selected: g.kind,
                onSelect: (k) => setState(() => g.kind = k),
              ),
            ),
            SliderRow(
              label: 'Frequency',
              value: g.frequency,
              min: 20,
              max: 20000,
              scale: SliderScale.log,
              resetTo: 440,
              format: _hz,
              enabled: tone,
              onChanged: (v) => setState(() => g.frequency = v),
            ),
            SliderRow(
              label: 'Level',
              value: g.levelDb,
              min: -48,
              max: 0,
              step: 1,
              resetTo: -12,
              format: (v) => '${v.round()} dBFS',
              onChanged: (v) => setState(() => g.levelDb = v),
            ),
            SwitchRow(
              label: 'Low latency',
              subtitle:
                  'A 100 ms output buffer instead of 200 ms; set when '
                  'the input opens',
              value: _lowLatency,
              enabled: !playing,
              onChanged: (v) => setState(() => _lowLatency = v),
            ),
          ],
        ),
        const SizedBox(height: Tokens.s16),
        Wrap(
          spacing: Tokens.s16,
          runSpacing: Tokens.s8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            playing
                ? FilledButton.icon(
                    onPressed: _stop,
                    icon: const Icon(Icons.stop_rounded),
                    label: const Text('Stop'),
                  )
                : FilledButton.icon(
                    onPressed: _starting ? null : _start,
                    icon: const Icon(Icons.play_arrow_rounded),
                    label: const Text('Play live'),
                  ),
            StatePill(
              !playing
                  ? 'Not playing'
                  : _player.state.playback.playing
                  ? 'Feeding the engine'
                  : 'Paused, the input waits',
              on: playing && _player.state.playback.playing,
              color: Tokens.green,
              tooltip: 'PcmSource',
            ),
            if (playing)
              Text(
                'Buffered ${source.buffered.inMilliseconds} ms',
                style: Tokens.numeric,
              ),
          ],
        ),
      ],
    );
  }

  // ---- the Lab board's layout ------------------------------------------

  /// 20 ms of what the generator makes now, the left channel, -1 to 1.
  List<double> _preview() {
    final g = _generator;
    final copy = ToneGenerator(sampleRate: PcmTab.format.sampleRate)
      ..kind = g.kind
      ..frequency = g.frequency
      ..levelDb = g.levelDb;
    final bytes = copy.next(const Duration(milliseconds: 20));
    final samples = bytes.buffer.asInt16List(
      bytes.offsetInBytes,
      bytes.lengthInBytes ~/ 2,
    );
    return [for (var i = 0; i < samples.length; i += 2) samples[i] / 32767];
  }

  Widget _board(BuildContext context) {
    final source = _source;
    final playing = source != null && !source.isDone;
    final g = _generator;
    final tone = g.kind == ToneKind.sine || g.kind == ToneKind.pulses;
    final f = PcmTab.format;
    final fmt = [
      'PCM ${f.encoding.name.replaceAll('le', '')}',
      '${f.sampleRate ~/ 1000} kHz',
      '${f.channels}ch',
    ];
    final on = playing && _player.state.playback.playing;
    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 14, 20, 16),
      children: [
        Row(
          children: [
            BoardSegments<ToneKind>(
              label: 'Waveform',
              options: [for (final k in ToneKind.values) (k, k.label)],
              selected: g.kind,
              onPick: (k) => setState(() => g.kind = k),
            ),
            const Spacer(),
            MetaLine(
              fmt,
              style: Tokens.numeric.copyWith(
                fontSize: 12,
                color: Tokens.fgFaint,
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Semantics(
          label: '${g.kind.label} on the scope, 20 milliseconds',
          child: Container(
            height: 150,
            decoration: ShapeDecoration(
              color: Tokens.inset,
              shape: Tokens.shape(16),
            ),
            clipBehavior: Clip.antiAlias,
            child: Stack(
              children: [
                Positioned.fill(
                  child: CustomPaint(
                    key: const ValueKey('pcm-scope'),
                    painter: _Scope(_preview(), Tokens.accent, Tokens.line),
                  ),
                ),
                Positioned(
                  left: 12,
                  top: 8,
                  child: Text('0 dBFS', style: _faintMono),
                ),
                Positioned(
                  right: 12,
                  top: 8,
                  child: Text('20 ms', style: _faintMono),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        Row(
          spacing: 14,
          children: [
            Expanded(
              child: _Knob(
                name: 'Frequency',
                value: g.kind == ToneKind.sweep
                    ? '20 Hz – 20 kHz'
                    : g.kind == ToneKind.pinkNoise
                    ? '—'
                    : _hz(g.frequency).split(' ').first,
                unit: tone ? _hz(g.frequency).split(' ').last : null,
                ends: ('20 Hz', 'log', '20 kHz'),
                slider: AppSlider(
                  value: g.frequency,
                  min: 20,
                  max: 20000,
                  scale: SliderScale.log,
                  enabled: tone,
                  semanticLabel: 'Frequency',
                  semanticValue: _hz,
                  onChanged: (v) => setState(() => g.frequency = v),
                ),
              ),
            ),
            Expanded(
              child: _Knob(
                name: 'Level',
                value: '${g.levelDb.round()}'.replaceFirst('-', '−'),
                unit: 'dBFS',
                ends: ('−48', '', '0 dBFS'),
                slider: AppSlider(
                  value: g.levelDb,
                  min: -48,
                  max: 0,
                  step: 1,
                  semanticLabel: 'Level',
                  semanticValue: (v) => '${v.round()} dBFS',
                  onChanged: (v) => setState(() => g.levelDb = v),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Row(
          spacing: 10,
          children: [
            playing
                ? FilledButton.icon(
                    onPressed: _stop,
                    icon: const Icon(Icons.stop_rounded),
                    label: const Text('Stop'),
                  )
                : FilledButton.icon(
                    onPressed: _starting ? null : _start,
                    icon: const Icon(Icons.play_arrow_rounded),
                    label: const Text('Play live'),
                  ),
            StatePill(
              !playing
                  ? 'Not playing'
                  : on
                  ? 'Feeding the engine'
                  : 'Paused, the input waits',
              on: on,
              color: Tokens.green,
              tooltip: 'PcmSource',
            ),
            if (playing)
              Flexible(
                child: Text(
                  'Buffered ${source.buffered.inMilliseconds} ms',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Tokens.numeric.copyWith(
                    fontSize: 12.5,
                    color: Tokens.fgDim,
                  ),
                ),
              ),
            const Spacer(),
            Tooltip(
              message:
                  'A 100 ms output buffer instead of 200 ms; set when the '
                  'input opens',
              child: LabToggle(
                label: 'Low latency, set when it opens',
                value: _lowLatency,
                enabled: !playing,
                onChanged: (v) => setState(() => _lowLatency = v),
              ),
            ),
          ],
        ),
      ],
    );
  }

  TextStyle get _faintMono =>
      Tokens.numeric.copyWith(fontSize: 11, color: Tokens.fgFaint);
}

/// A value of the generator as the board shows it: its name, the value
/// large in mono, the slider and what its ends are.
class _Knob extends StatelessWidget {
  const _Knob({
    required this.name,
    required this.value,
    required this.slider,
    required this.ends,
    this.unit,
  });

  final String name, value;
  final String? unit;
  final Widget slider;
  final (String, String, String) ends;

  @override
  Widget build(BuildContext context) {
    final faint = Tokens.numeric.copyWith(
      fontSize: 11.5,
      fontWeight: FontWeight.w400,
      color: Tokens.fgFaint,
    );
    // One line height whatever the glyphs ("−48" takes its minus from
    // another face, a line taller): the two cards stand level, as tall.
    final line = StrutStyle.fromTextStyle(faint, forceStrutHeight: true);
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: ShapeDecoration(
        color: Tokens.surface,
        shape: Tokens.shape(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 6,
        children: [
          Text(
            name,
            style: Tokens.body.copyWith(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: Tokens.fgFaint,
            ),
          ),
          Text.rich(
            TextSpan(
              text: value,
              children: [
                if (unit != null)
                  TextSpan(
                    text: ' $unit',
                    style: Tokens.numeric.copyWith(
                      fontSize: 13,
                      color: Tokens.fgDim,
                    ),
                  ),
              ],
            ),
            style: Tokens.numeric.copyWith(fontSize: 22, color: Tokens.fg),
          ),
          slider,
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(ends.$1, style: faint, strutStyle: line),
              Text(ends.$2, style: faint, strutStyle: line),
              Text(ends.$3, style: faint, strutStyle: line),
            ],
          ),
        ],
      ),
    );
  }
}

/// The scope: a grid, then [samples] across the width, full scale at the
/// top and the bottom.
class _Scope extends CustomPainter {
  _Scope(this.samples, this.color, this.grid);

  final List<double> samples;
  final Color color, grid;

  @override
  void paint(Canvas canvas, Size size) {
    final g = Paint()
      ..color = grid
      ..strokeWidth = 1;
    for (var i = 1; i < 4; i++) {
      final y = size.height * i / 4;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), g);
    }
    for (var x = 60.0; x < size.width; x += 60) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), g);
    }
    if (samples.length < 2) return;
    final mid = size.height / 2;
    final amp = size.height / 2 - 8;
    final path = Path();
    for (final (i, v) in samples.indexed) {
      final x = size.width * i / (samples.length - 1);
      final y = mid - v * amp;
      i == 0 ? path.moveTo(x, y) : path.lineTo(x, y);
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_Scope old) =>
      old.color != color ||
      old.samples.length != samples.length ||
      !_same(old.samples, samples);

  static bool _same(List<double> a, List<double> b) {
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}
