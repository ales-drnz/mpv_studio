import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../audio/level_follower.dart';
import '../../../audio/pcm_analysis.dart';
import '../../../audio/spectrum.dart';
import '../../../ui/glyphs.dart';
import '../../../ui/tokens.dart';
import '../../../ui/meter_scale.dart';
import '../../../ui/widgets/focus_ring.dart';
import '../../../ui/widgets/studio_popover.dart';
import '../../../util/reactive.dart';
import '../../effects/rack_catalog.dart' show isMeterStage;
import '../playback_scope.dart';
import 'spectrum_curve.dart';
import 'spectrum_levels.dart';
import '../../../ui/widgets/meta_line.dart';

/// The meters of the design board: the output spectrum on its dB and Hz
/// grid, the stereo PPM with its scale, and the small two-bar PPM of the
/// transport bar.

String _minus(double v, {int digits = 1}) =>
    '${v < 0 ? '−' : ''}${v.abs().toStringAsFixed(digits)}';

/// The level followers of a stereo meter, fed by `player.stream.pcm`;
/// moving only while there is something to show, and only while its page
/// shows. Painters repaint on [moved]; the widget builds again only when
/// what it says in words changes ([spoken]).
mixin StereoLevels<T extends StatefulWidget>
    on State<T>, SingleTickerProviderStateMixin<T> {
  static const double minDb = -60;

  final left = LevelFollower(minDb: minDb);
  final right = LevelFollower(minDb: minDb);

  /// A sample reached full scale on that side since the last reset.
  bool clipL = false, clipR = false;

  final moved = MeterMoved();

  /// The words of the meter: the text and the values for screen readers.
  Object get spoken;
  Object? _said;

  StreamSubscription<PcmFrame>? _sub;
  Ticker? _ticker;
  Timer? _quiet;
  Duration _last = Duration.zero, _at = Duration.zero, _clock = Duration.zero;
  PlayerApi? _player;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final player = TickerMode.valuesOf(context).enabled
        ? PlaybackScope.of(context).player
        : null;
    if (player != _player) {
      _sub?.cancel();
      _player = player;
      _sub = player?.stream.pcm.listen(_onFrame);
      if (player == null) {
        // Out of sight: the levels of now mean nothing when it is back.
        _quiet?.cancel();
        _ticker?.stop();
        left.reset();
        right.reset();
      }
    }
  }

  /// The meter moves as the sound comes, some 30 times a second: more
  /// would redraw the page for steps under a pixel. Once it stops coming
  /// the ticker brings the bars down.
  void _onFrame(PcmFrame f) {
    final peaks = channelPeaks(f);
    left.push(peaks.left);
    right.push(peaks.right);
    if (peaks.left >= 0.999) clipL = true;
    if (peaks.right >= 0.999) clipR = true;
    if (_ticker?.isActive ?? false) _ticker!.stop();
    final passed = (f.timestamp - _at).inMicroseconds / 1e6;
    _at = f.timestamp;
    // A seek or a new track turns the clock back.
    _move(passed > 0 && passed < 0.2 ? passed : 0.033);
    _quiet?.cancel();
    _quiet = Timer(const Duration(milliseconds: 120), () {
      if (_resting) return;
      _last = Duration.zero;
      (_ticker ??= createTicker(_onTick)).start();
    });
  }

  bool get _resting =>
      left.db <= minDb &&
      right.db <= minDb &&
      left.holdDb <= minDb &&
      right.holdDb <= minDb;

  void _onTick(Duration elapsed) {
    final dt = (elapsed - _last).inMicroseconds / 1e6;
    _last = elapsed;
    if (dt <= 0) return;
    _move(dt);
    if (_resting) _ticker!.stop();
  }

  void _move(double dt) {
    _clock += Duration(microseconds: (dt * 1e6).round());
    left.tick(dt, _clock);
    right.tick(dt, _clock);
    moved.now();
    final said = spoken;
    if (said != _said) setState(() => _said = said);
  }

  @override
  void dispose() {
    _quiet?.cancel();
    _sub?.cancel();
    _ticker?.dispose();
    moved.dispose();
    super.dispose();
  }
}

/// Says a meter moved, for its painters.
class MeterMoved extends ChangeNotifier {
  void now() => notifyListeners();
}

/// The transport bar's meter: two 4 wide bars, 2 apart, in the dim tone,
/// rising from the foot of its box.
class MiniPpm extends StatefulWidget {
  const MiniPpm({super.key});

  @override
  State<MiniPpm> createState() => _MiniPpmState();
}

class _MiniPpmState extends State<MiniPpm>
    with SingleTickerProviderStateMixin, StereoLevels {
  @override
  String get spoken =>
      'left ${levelInWords(left.db)}, right ${levelInWords(right.db)}';

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Output level',
    value: spoken,
    excludeSemantics: true,
    child: RepaintBoundary(
      child: CustomPaint(
        size: Size.infinite,
        painter: _MiniPainter(left, right, Tokens.fgDim, moved),
      ),
    ),
  );
}

/// A level for screen readers, in 6 dB steps so the value does not change
/// on every frame.
String levelInWords(double db) =>
    db <= StereoLevels.minDb ? 'silent' : '${(db / 6).round() * 6} dB';

class _MiniPainter extends CustomPainter {
  _MiniPainter(this.l, this.r, this.color, Listenable moved)
    : super(repaint: moved);

  final LevelFollower l, r;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..color = color;
    final x0 = (size.width - 10) / 2;
    for (final (i, db) in [l.db, r.db].indexed) {
      if (db <= StereoLevels.minDb) continue;
      final h = (1 - ppmShareFromTop(db)) * size.height;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x0 + i * 6, size.height - h, 4, h),
          const Radius.circular(1),
        ),
        p,
      );
    }
  }

  @override
  bool shouldRebuildSemantics(_MiniPainter oldDelegate) => false;

  @override
  bool shouldRepaint(_MiniPainter old) =>
      old.l != l || old.r != r || old.color != color;
}

/// The heading of a meter: 28 high, 12 semibold in the dim tone, then
/// whatever follows it.
class MeterHead extends StatelessWidget {
  const MeterHead(this.title, {super.key, this.trailing = const []});

  final String title;
  final List<Widget> trailing;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 28,
    child: Row(
      spacing: 8,
      children: [
        MetaLine.text(
          title,
          overflow: TextOverflow.clip,
          style: Tokens.label.copyWith(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: Tokens.fgDim,
          ),
        ),
        ...trailing,
      ],
    ),
  );
}

/// A value read off a meter: mono 11.5 in a small boxed chip.
class MeterReadout extends StatelessWidget {
  const MeterReadout(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
    decoration: ShapeDecoration(
      color: Tokens.surface2,
      shape: Tokens.shape(6, side: BorderSide(color: Tokens.line2)),
    ),
    child: MetaLine.text(
      text,
      overflow: TextOverflow.clip,
      style: Tokens.numeric.copyWith(fontSize: 11.5, color: Tokens.fg),
    ),
  );
}

/// The stereo PPM of the meter card: the dB scale, then per channel the
/// clip light (red once a sample reached full scale, cleared by a click),
/// the 14 wide bar (amber above −6 dB, the held peak as a line), the held
/// peak in dB and the channel's letter.
class BoardPpm extends StatefulWidget {
  const BoardPpm({super.key});

  static const List<int> marks = [0, -6, -10, -20, -30, -40, -60];

  @override
  State<BoardPpm> createState() => _BoardPpmState();
}

class _BoardPpmState extends State<BoardPpm>
    with SingleTickerProviderStateMixin, StereoLevels {
  void _reset() => setState(() => clipL = clipR = false);

  @override
  Object get spoken => (_value, _held(left), _held(right), clipL, clipR);

  String _held(LevelFollower f) =>
      f.holdDb <= StereoLevels.minDb ? '−∞' : _minus(f.holdDb);

  String get _value =>
      'left ${levelInWords(left.db)}, right ${levelInWords(right.db)}, '
      'peak ${levelInWords(math.max(left.holdDb, right.holdDb))}'
      '${clipL || clipR ? ', clipped' : ''}';

  @override
  Widget build(BuildContext context) {
    final small = Tokens.numeric.copyWith(fontSize: 10, color: Tokens.fgDim);
    Widget channel(String name, LevelFollower f, bool clip) {
      return SizedBox(
        width: 30,
        child: Column(
          spacing: 4,
          children: [
            Container(
              width: 14,
              height: 6,
              decoration: ShapeDecoration(
                color: clip ? Tokens.red : Tokens.surface4,
                shape: Tokens.shape(2),
              ),
            ),
            Expanded(
              child: SizedBox(
                width: 14,
                child: RepaintBoundary(
                  child: CustomPaint(
                    painter: _PpmBarPainter(f, Tokens.palette, moved),
                  ),
                ),
              ),
            ),
            // One line however wide: −10.0 and lower is wider than the
            // column, and scales down instead of wrapping.
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(_held(f), style: small, maxLines: 1),
            ),
            Text(name, style: small.copyWith(color: Tokens.fgFaint)),
          ],
        ),
      );
    }

    return Semantics(
      label: 'Output level',
      value: _value,
      hint: clipL || clipR ? 'Clear the clip lights' : null,
      onTap: clipL || clipR ? _reset : null,
      excludeSemantics: true,
      child: GestureDetector(
        onTap: _reset,
        child: Row(
          spacing: 2,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // The scale runs beside the bars: under the clip light, over
            // the readouts.
            Padding(
              padding: const EdgeInsets.only(top: 10, bottom: 36),
              child: SizedBox(
                width: 26,
                child: CustomPaint(painter: _PpmScalePainter(Tokens.fgFaint)),
              ),
            ),
            channel('L', left, clipL),
            channel('R', right, clipR),
          ],
        ),
      ),
    );
  }
}

class _PpmBarPainter extends CustomPainter {
  _PpmBarPainter(this.level, this.palette, Listenable moved)
    : super(repaint: moved);

  final LevelFollower level;
  final Palette palette;

  @override
  void paint(Canvas canvas, Size size) {
    final db = level.db, hold = level.holdDb;
    final h = size.height;
    final rr = RRect.fromRectAndRadius(
      Offset.zero & size,
      const Radius.circular(3),
    );
    canvas.drawRRect(rr, Paint()..color = palette.surface3);
    canvas.save();
    canvas.clipRRect(rr);
    double y(double d) => ppmShareFromTop(d) * h;
    if (db > StereoLevels.minDb) {
      final top = y(db);
      final hot = y(-6);
      canvas.drawRect(
        Rect.fromLTRB(0, math.max(top, hot), size.width, h),
        Paint()..color = palette.fg,
      );
      if (top < hot) {
        canvas.drawRect(
          Rect.fromLTRB(0, top, size.width, hot),
          Paint()..color = palette.amber,
        );
      }
    }
    if (hold > StereoLevels.minDb) {
      final hy = y(hold);
      canvas.drawRect(
        Rect.fromLTWH(0, hy - 2, size.width, 2),
        Paint()..color = palette.fg,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRebuildSemantics(_PpmBarPainter oldDelegate) => false;

  @override
  bool shouldRepaint(_PpmBarPainter old) =>
      old.level != level || old.palette != palette;
}

/// The marks of the PPM's scale that a scale [height] high can label
/// with [labelHeight] high text without two labels touching: all of
/// [BoardPpm.marks] on a tall card; on a short one, from the top, each
/// mark clear of the last kept, and −60 at the foot always.
@visibleForTesting
List<int> ppmScaleMarks(double height, double labelHeight) {
  const gap = 2.0;
  final kept = <int>[];
  double y(int d) => ppmShareFromTop(d.toDouble()) * height;
  for (final d in BoardPpm.marks) {
    if (kept.isEmpty || y(d) - y(kept.last) >= labelHeight + gap) {
      kept.add(d);
    } else if (d == BoardPpm.marks.last) {
      // The foot of the scale wins over the mark above it.
      kept
        ..removeLast()
        ..add(d);
    }
  }
  return kept;
}

class _PpmScalePainter extends CustomPainter {
  _PpmScalePainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    TextPainter painter(int d) => TextPainter(
      text: TextSpan(
        text: d == 0 ? '0' : '−${-d}',
        style: Tokens.numeric.copyWith(fontSize: 10, color: color),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final probe = painter(0);
    for (final d in ppmScaleMarks(size.height, probe.height)) {
      final tp = painter(d);
      tp.paint(
        canvas,
        Offset(
          size.width - tp.width,
          ppmShareFromTop(d.toDouble()) * size.height - tp.height / 2,
        ),
      );
      tp.dispose();
    }
    probe.dispose();
  }

  @override
  bool shouldRebuildSemantics(_PpmScalePainter oldDelegate) => false;

  @override
  bool shouldRepaint(_PpmScalePainter old) => old.color != color;
}

/// The loudness of the meter card: momentary, short-term and integrated
/// in LUFS, in three boxes. The live readings come from the meter of the
/// effect chain, which the first box adds when there is none; the third
/// is then the scan of the whole file, and says so.
class BoardLoudness extends StatelessWidget {
  const BoardLoudness({super.key, this.dense = false, this.across = false});

  /// A short card's boxes: the label and the reading on one line, so the
  /// three still show without scrolling.
  final bool dense;

  /// The boxes side by side, for the phone.
  final bool across;

  /// The height the three boxes take stacked as the board draws them;
  /// a card with less room for them sets them dense.
  static const double fullHeight = 3 * 52 + 2 * 6;

  @override
  Widget build(BuildContext context) {
    final scope = PlaybackScope.of(context);
    final player = scope.player;
    return Live<List<AudioEffect>>(
      stream: player.stream.audioEffects,
      initial: player.state.settings.audioEffects,
      builder: (context, chain) {
        final metered = chain.any((e) => isMeterStage(e) && e.enabled);
        return Live<Loudness?>(
          stream: player.stream.loudnessMeter,
          initial: null,
          builder: (context, live) => Live<LoudnessScan?>(
            stream: player.stream.loudnessScan,
            initial: scope.loudnessSeed?.call(),
            builder: (context, scan) {
              // The last reading of a meter that is gone is not a reading.
              final l = metered ? live : null;
              final whole = l?.integrated == null;
              final boxes = [
                if (!metered && scope.onAddMeter != null)
                  _AddMeter(onTap: scope.onAddMeter!, dense: dense)
                else ...[
                  _LufsBox('Momentary', l?.momentary, dense: dense),
                  _LufsBox('Short-term', l?.shortTerm, dense: dense),
                ],
                _LufsBox(
                  whole ? 'Whole file' : 'Integrated',
                  l?.integrated ?? scan?.integrated,
                  short: whole ? 'File' : 'I',
                  dense: dense,
                ),
              ];
              if (across) {
                return Row(
                  spacing: 6,
                  children: [for (final b in boxes) Expanded(child: b)],
                );
              }
              return Column(
                spacing: dense ? 4 : 6,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: boxes,
              );
            },
          ),
        );
      },
    );
  }
}

/// In place of the live readings when the chain has no meter: adds it.
class _AddMeter extends StatelessWidget {
  const _AddMeter({required this.onTap, required this.dense});

  final VoidCallback onTap;
  final bool dense;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: 'Turn on the live loudness meter',
    excludeSemantics: true,
    onTap: onTap,
    child: Tooltip(
      message: 'Adds the loudness meter to the effect chain',
      child: FocusRing(
        shape: Tokens.shape(Tokens.rSm),
        child: Material(
          color: Tokens.tonal,
          shape: Tokens.shape(Tokens.rSm),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: dense ? 30 : 48),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Align(
                  alignment: Alignment.centerLeft,
                  widthFactor: 1,
                  heightFactor: 1,
                  child: Text(
                    dense ? 'Live meter' : 'Turn on live meter',
                    maxLines: 2,
                    style: Tokens.label.copyWith(
                      fontSize: 11.5,
                      height: 1.25,
                      fontWeight: FontWeight.w600,
                      color: Tokens.onTonal,
                    ),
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

class _LufsBox extends StatelessWidget {
  const _LufsBox(this.label, this.value, {this.dense = false, this.short});

  final String label;
  final double? value;
  final bool dense;

  /// What a dense box calls it; its first letter when null.
  final String? short;

  @override
  Widget build(BuildContext context) {
    final v = value;
    // A dense box names the reading as EBU R 128 does, M, S and I,
    // beside it: the full name does not fit the line with the value.
    final name = Semantics(
      label: label,
      excludeSemantics: true,
      child: Text(
        dense ? short ?? label.substring(0, 1) : label,
        maxLines: 1,
        style: Tokens.label.copyWith(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: Tokens.fgFaint,
        ),
      ),
    );
    final reading = Text.rich(
      TextSpan(
        children: [
          TextSpan(text: v == null || !v.isFinite ? Tokens.noValue : _minus(v)),
          TextSpan(
            text: ' LUFS',
            style: Tokens.numeric.copyWith(
              fontSize: 11,
              fontWeight: FontWeight.w500,
              color: Tokens.fgDim,
            ),
          ),
        ],
      ),
      style: Tokens.numeric.copyWith(
        fontSize: dense ? 15 : 17,
        fontWeight: FontWeight.w500,
        letterSpacing: -0.3,
        color: Tokens.fg,
      ),
    );
    return Container(
      constraints: dense ? const BoxConstraints(minHeight: 30) : null,
      padding: EdgeInsets.symmetric(horizontal: 10, vertical: dense ? 4 : 6),
      alignment: dense ? Alignment.centerLeft : null,
      decoration: ShapeDecoration(
        color: Tokens.surface2,
        shape: Tokens.shape(Tokens.rSm),
      ),
      child: dense
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Expanded(child: name),
                reading,
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [name, reading],
            ),
    );
  }
}

/// The output spectrum of the meter card: its heading (the reading at
/// the pointer, or the loudest band, the FFT size and the fall, the
/// settings), then the curve over a grid of dBFS (the spectrum's floor to
/// its ceiling) and Hz (50 to 20k on a log axis), as a wash under a 1.5 line.
class BoardSpectrum extends StatefulWidget {
  const BoardSpectrum({super.key});

  @override
  State<BoardSpectrum> createState() => _BoardSpectrumState();
}

class _BoardSpectrumState extends State<BoardSpectrum> {
  /// The pointer over the plot, in its own coordinates.
  final _hover = ValueNotifier<Offset?>(null);

  static String _hz(double f) =>
      f >= 999.5 ? '${(f / 1000).toStringAsFixed(2)} kHz' : '${f.round()} Hz';

  static String _fall(double release) => release <= 0.15
      ? 'slow fall'
      : release <= 0.4
      ? 'medium fall'
      : 'fast fall';

  @override
  void dispose() {
    _hover.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final player = PlaybackScope.of(context).player;
    return SpectrumFeed(
      builder: (context, spec, view, levels) {
        final label = Expanded(
          child: MetaLine(
            [
              if (view.channels != SpectrumChannels.all) view.channels.label,
              'FFT ${spec.fftSize}',
              _fall(spec.releaseSmoothing),
            ],
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.right,
            style: Tokens.numeric.copyWith(fontSize: 11, color: Tokens.fgFaint),
          ),
        );
        final settings = _SettingsButton(player: player);
        return LayoutBuilder(
          builder: (context, c) {
            final geo = _SpectrumGeometry(
              Size(c.maxWidth, math.max(0, c.maxHeight - 28)),
              spec,
            );
            final narrow = c.maxWidth < 330;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Only the reading follows the sound.
                ListenableBuilder(
                  listenable: Listenable.merge([levels, _hover]),
                  builder: (context, _) {
                    final reading = geo.reading(
                      levels.bands,
                      _hover.value,
                      levels.loudestHz,
                    );
                    return MeterHead(
                      // A phone's column: the short name, then no reading.
                      narrow ? 'Spectrum' : 'Output spectrum',
                      trailing: [
                        if (reading != null && c.maxWidth >= 250)
                          // Too quick to be read out.
                          ExcludeSemantics(
                            child: MeterReadout(
                              '${_hz(reading.$1)}$metaSeparator'
                              '${_minus(reading.$2)} dB',
                            ),
                          ),
                        // Right-aligned in the room left, the first to give
                        // way in a narrow window.
                        if (narrow) const Spacer() else label,
                        settings,
                      ],
                    );
                  },
                ),
                Expanded(
                  child: Semantics(
                    image: true,
                    label:
                        'Output spectrum, ${spectrumHz(spec.bandLowHz)} to '
                        '${spectrumHz(spec.bandHighHz)}',
                    excludeSemantics: true,
                    child: MouseRegion(
                      onHover: (e) => _hover.value = e.localPosition,
                      onExit: (_) => _hover.value = null,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          RepaintBoundary(
                            child: CustomPaint(
                              painter: _SpectrumGridPainter(
                                geo,
                                Tokens.palette,
                              ),
                            ),
                          ),
                          RepaintBoundary(
                            child: CustomPaint(
                              painter: _BoardSpectrumPainter(
                                geo: geo,
                                levels: levels,
                                hover: _hover,
                                palette: Tokens.palette,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }
}

@immutable
class _SpectrumGeometry {
  _SpectrumGeometry(this.size, SpectrumSettings spec)
    : lowHz = math.max(spec.bandLowHz, 1),
      highHz = spec.bandHighHz,
      floorDb = spec.minDb,
      ceilingDb = spec.maxDb;

  final Size size;

  /// The frequencies at the left and at the right.
  final double lowHz, highHz;

  /// The levels at the foot and at the top, the spectrum's own range.
  final double floorDb, ceilingDb;
  static const padL = 34.0, padB = 18.0, padT = 6.0;

  double get plotW => size.width - padL;
  double get plotH => size.height - padB - padT;
  double get bottom => plotH + padT;

  late final double _span = math.log(highHz / lowHz);

  double fx(double f) => padL + plotW * math.log(f / lowHz) / _span;
  double freqAt(double x) =>
      lowHz * math.exp(((x - padL) / plotW).clamp(0.0, 1.0) * _span);
  double fy(double db) =>
      padT + plotH * (ceilingDb - db) / (ceilingDb - floorDb);

  /// Where level [i] of [n] is, and how high [level] is, 0 to 1.
  double xOf(int i, int n) => padL + plotW * (i + 0.5) / n;
  double yOf(double level) => padT + plotH * (1 - level.clamp(0.0, 1.0));

  double _dbOf(double level) =>
      floorDb + level.clamp(0.0, 1.0) * (ceilingDb - floorDb);

  /// The levels to mark: every 12 dB, or more where the plot is low.
  List<int> get marks {
    final span = ceilingDb - floorDb;
    final step = const [
      6,
      12,
      24,
      48,
    ].firstWhere((s) => plotH * s / span >= 18, orElse: () => 48);
    return [
      for (var d = (ceilingDb / step).floor() * step; d >= floorDb; d -= step)
        d,
    ];
  }

  /// The frequency and the level at [hover], else of the loudest point.
  (double, double)? reading(
    Float32List? bands,
    Offset? hover, [
    double? loudest,
  ]) {
    if (bands == null || bands.length < 2) return null;
    final n = bands.length;
    if (hover != null) {
      final f = freqAt(hover.dx);
      final at = (math.log(f / lowHz) / _span * n - 0.5).clamp(0.0, n - 1.0);
      final i = math.min(at.floor(), n - 2);
      return (f, _dbOf(bands[i] + (bands[i + 1] - bands[i]) * (at - i)));
    }
    var top = 0;
    for (var i = 1; i < n; i++) {
      if (bands[i] > bands[top]) top = i;
    }
    return (
      loudest ?? lowHz * math.exp(_span * (top + 0.5) / n),
      _dbOf(bands[top]),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is _SpectrumGeometry &&
      other.size == size &&
      other.lowHz == lowHz &&
      other.highHz == highHz &&
      other.floorDb == floorDb &&
      other.ceilingDb == ceilingDb;

  @override
  int get hashCode => Object.hash(size, lowHz, highHz, floorDb, ceilingDb);
}

/// The grid under the spectrum, with its dB and its Hz.
class _SpectrumGridPainter extends CustomPainter {
  _SpectrumGridPainter(this.geo, this.palette);

  final _SpectrumGeometry geo;
  final Palette palette;

  static const _hz = [
    (20.0, '20'),
    (50.0, '50'),
    (100.0, '100'),
    (200.0, '200'),
    (500.0, '500'),
    (1000.0, '1k'),
    (2000.0, '2k'),
    (5000.0, '5k'),
    (10000.0, '10k'),
    (20000.0, '20k'),
  ];

  void _label(
    Canvas canvas,
    String text,
    double x,
    double baseline, {
    required bool end,
    bool centre = false,
  }) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: Tokens.numeric.copyWith(fontSize: 10, color: palette.fgFaint),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final dx = end
        ? x - tp.width
        : centre
        ? x - tp.width / 2
        : x;
    final ascent = tp.computeDistanceToActualBaseline(TextBaseline.alphabetic);
    tp.paint(canvas, Offset(dx, baseline - ascent));
    tp.dispose();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    if (w <= _SpectrumGeometry.padL || h <= 30) return;
    final grid = Paint()
      ..color = palette.line
      ..strokeWidth = 1;
    final bottom = geo.bottom;
    for (final db in geo.marks) {
      final y = geo.fy(db.toDouble());
      canvas.drawLine(Offset(_SpectrumGeometry.padL, y), Offset(w, y), grid);
      // The foot's own label would run into the frequencies.
      if (y < bottom - 6) {
        _label(
          canvas,
          db == 0 ? '0' : '−${-db}',
          _SpectrumGeometry.padL - 6,
          y + 3.5,
          end: true,
        );
      }
    }
    // The left edge has no mark of its own: the levels are there.
    final shown = [
      for (final m in _hz)
        if (geo.fx(m.$1) > _SpectrumGeometry.padL + 1 && m.$1 <= geo.highHz) m,
    ];
    for (final (i, (f, label)) in shown.indexed) {
      final x = geo.fx(f);
      canvas.drawLine(Offset(x, 0), Offset(x, bottom), grid);
      // At the edge a label ends there, and on a phone the one before
      // would touch it.
      final edge = x > w - 10;
      if (i == shown.length - 2) {
        final last = geo.fx(shown.last.$1);
        if (last > w - 10 && last - x < 38) continue;
      }
      _label(canvas, label, x, h - 4, end: edge, centre: !edge);
    }
  }

  @override
  bool shouldRebuildSemantics(_SpectrumGridPainter oldDelegate) => false;

  @override
  bool shouldRepaint(_SpectrumGridPainter old) =>
      old.geo != geo || old.palette != palette;
}

class _BoardSpectrumPainter extends CustomPainter {
  _BoardSpectrumPainter({
    required this.geo,
    required this.levels,
    required this.hover,
    required this.palette,
  }) : super(repaint: Listenable.merge([levels, hover]));

  final _SpectrumGeometry geo;
  final SpectrumLevels levels;
  final ValueNotifier<Offset?> hover;
  final Palette palette;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    if (w <= _SpectrumGeometry.padL || h <= 30) return;
    final bands = levels.bands;
    if (bands == null || bands.length < 2) return;
    final bottom = geo.bottom;
    final n = bands.length;
    final line = Path()..moveTo(geo.xOf(0, n), geo.yOf(bands[0]));
    for (var i = 1; i < n; i++) {
      line.lineTo(geo.xOf(i, n), geo.yOf(bands[i]));
    }
    final area = Path.from(line)
      ..lineTo(geo.xOf(n - 1, n), bottom)
      ..lineTo(geo.xOf(0, n), bottom)
      ..close();
    canvas.drawPath(area, Paint()..color = palette.accentWash);
    canvas.drawPath(
      line,
      Paint()
        ..color = palette.accent
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..strokeJoin = StrokeJoin.round,
    );
    if (hover.value == null) return;
    final c = geo.reading(bands, hover.value)!;
    final x = geo.fx(c.$1), y = geo.fy(c.$2);
    final dash = Paint()
      ..color = palette.fgDim
      ..strokeWidth = 1;
    for (var yy = _SpectrumGeometry.padT; yy < bottom; yy += 6) {
      canvas.drawLine(Offset(x, yy), Offset(x, math.min(yy + 3, bottom)), dash);
    }
    for (var xx = _SpectrumGeometry.padL; xx < w; xx += 6) {
      canvas.drawLine(Offset(xx, y), Offset(math.min(xx + 3, w), y), dash);
    }
    canvas.drawCircle(Offset(x, y), 4, Paint()..color = palette.accent);
  }

  @override
  bool shouldRepaint(_BoardSpectrumPainter old) =>
      old.geo != geo || old.levels != levels || old.palette != palette;

  @override
  bool shouldRebuildSemantics(_BoardSpectrumPainter oldDelegate) => false;
}

/// The spectrum's settings button: a 28 circle with the tune icon, its
/// rise, fall, floor and ceiling in a popover.
class _SettingsButton extends StatefulWidget {
  const _SettingsButton({required this.player});

  final PlayerApi player;

  @override
  State<_SettingsButton> createState() => _SettingsButtonState();
}

class _SettingsButtonState extends State<_SettingsButton> {
  final _popover = StudioPopoverController();

  @override
  void dispose() {
    _popover.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => StudioPopover(
    controller: _popover,
    preferAbove: true,
    maxWidth: 400,
    semanticLabel: 'Spectrum settings',
    builder: (_) => SpectrumSettingsPanel(
      player: widget.player,
      view: PlaybackScope.of(context).spectrumView,
    ),
    child: ListenableBuilder(
      listenable: _popover,
      builder: (context, _) => Semantics(
        button: true,
        label: 'Spectrum settings',
        expanded: _popover.isOpen,
        excludeSemantics: true,
        onTap: _popover.toggle,
        child: Tooltip(
          message: 'Spectrum settings',
          child: FocusRing(
            shape: const CircleBorder(),
            child: Material(
              color: _popover.isOpen ? Tokens.accentWash : Colors.transparent,
              shape: const CircleBorder(),
              child: InkWell(
                onTap: _popover.toggle,
                customBorder: const CircleBorder(),
                child: SizedBox.square(
                  dimension: 28,
                  child: Center(
                    child: GlyphIcon(
                      Glyphs.tune,
                      size: 16,
                      color: Tokens.fgDim,
                    ),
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
