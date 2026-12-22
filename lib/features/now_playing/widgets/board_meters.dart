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
import '../../../ui/widgets/meta_line.dart';

/// The meters of the design board: the output spectrum on its dB and Hz
/// grid, the stereo PPM with its scale, and the small two-bar PPM of the
/// transport bar.

String _minus(double v, {int digits = 1}) =>
    '${v < 0 ? '−' : ''}${v.abs().toStringAsFixed(digits)}';

/// The level followers of a stereo meter, fed by `player.stream.pcm`;
/// ticking only while there is something to show.
mixin _StereoLevels<T extends StatefulWidget>
    on State<T>, SingleTickerProviderStateMixin<T> {
  static const double minDb = -60;

  final left = LevelFollower(minDb: minDb);
  final right = LevelFollower(minDb: minDb);

  /// A sample reached full scale on that side since the last reset.
  bool clipL = false, clipR = false;

  StreamSubscription<PcmFrame>? _sub;
  Ticker? _ticker;
  Duration _last = Duration.zero;
  PlayerApi? _player;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final player = PlaybackScope.of(context).player;
    if (player != _player) {
      _sub?.cancel();
      _player = player;
      _sub = player.stream.pcm.listen(_onFrame);
    }
  }

  void _onFrame(PcmFrame f) {
    final peaks = channelPeaks(f);
    left.push(peaks.left);
    right.push(peaks.right);
    if (peaks.left >= 0.999) clipL = true;
    if (peaks.right >= 0.999) clipR = true;
    final ticker = _ticker ??= createTicker(_onTick);
    if (!ticker.isActive) {
      _last = Duration.zero;
      ticker.start();
    }
  }

  void _onTick(Duration elapsed) {
    final dt = (elapsed - _last).inMicroseconds / 1e6;
    _last = elapsed;
    if (dt <= 0) return;
    left.tick(dt, elapsed);
    right.tick(dt, elapsed);
    if (left.db <= minDb &&
        right.db <= minDb &&
        left.holdDb <= minDb &&
        right.holdDb <= minDb) {
      _ticker!.stop();
    }
    setState(() {});
  }

  @override
  void dispose() {
    _sub?.cancel();
    _ticker?.dispose();
    super.dispose();
  }
}

/// The transport bar's meter: two 4 wide bars, 2 apart, in the dim tone,
/// rising from the foot of its box.
class MiniPpm extends StatefulWidget {
  const MiniPpm({super.key});

  @override
  State<MiniPpm> createState() => _MiniPpmState();
}

class _MiniPpmState extends State<MiniPpm>
    with SingleTickerProviderStateMixin, _StereoLevels {
  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Output level',
    value: 'left ${_level(left.db)}, right ${_level(right.db)}',
    excludeSemantics: true,
    child: CustomPaint(
      size: Size.infinite,
      painter: _MiniPainter(left.db, right.db, Tokens.fgDim),
    ),
  );
}

String _level(double db) =>
    db <= _StereoLevels.minDb ? 'silent' : '${(db / 6).round() * 6} dB';

class _MiniPainter extends CustomPainter {
  _MiniPainter(this.l, this.r, this.color);

  final double l, r;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..color = color;
    final x0 = (size.width - 10) / 2;
    for (final (i, db) in [l, r].indexed) {
      if (db <= _StereoLevels.minDb) continue;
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
    with SingleTickerProviderStateMixin, _StereoLevels {
  void _reset() => setState(() => clipL = clipR = false);

  @override
  Widget build(BuildContext context) {
    final small = Tokens.numeric.copyWith(fontSize: 10, color: Tokens.fgDim);
    Widget channel(String name, LevelFollower f, bool clip) {
      final hold = f.holdDb;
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
                child: CustomPaint(
                  painter: _PpmBarPainter(
                    db: f.db,
                    hold: hold,
                    palette: Tokens.palette,
                  ),
                ),
              ),
            ),
            // One line however wide: −10.0 and lower is wider than the
            // column, and scales down instead of wrapping.
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                hold <= _StereoLevels.minDb ? '−∞' : _minus(hold),
                style: small,
                maxLines: 1,
              ),
            ),
            Text(name, style: small.copyWith(color: Tokens.fgFaint)),
          ],
        ),
      );
    }

    return Semantics(
      label: 'Output level',
      value:
          'left ${_level(left.db)}, right ${_level(right.db)}, '
          'peak ${_level(math.max(left.holdDb, right.holdDb))}'
          '${clipL || clipR ? ', clipped' : ''}',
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
  _PpmBarPainter({required this.db, required this.hold, required this.palette});

  final double db, hold;
  final Palette palette;

  @override
  void paint(Canvas canvas, Size size) {
    final h = size.height;
    final rr = RRect.fromRectAndRadius(
      Offset.zero & size,
      const Radius.circular(3),
    );
    canvas.drawRRect(rr, Paint()..color = palette.surface3);
    canvas.save();
    canvas.clipRRect(rr);
    double y(double d) => ppmShareFromTop(d) * h;
    if (db > _StereoLevels.minDb) {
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
    if (hold > _StereoLevels.minDb) {
      final hy = y(hold);
      canvas.drawRect(
        Rect.fromLTWH(0, hy - 2, size.width, 2),
        Paint()..color = palette.fg,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_PpmBarPainter old) =>
      old.db != db || old.hold != hold || old.palette != palette;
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
        return StreamBuilder<Loudness>(
          stream: player.stream.loudnessMeter,
          builder: (context, live) => Live<LoudnessScan?>(
            stream: player.stream.loudnessScan,
            initial: scope.loudnessSeed?.call(),
            builder: (context, scan) {
              // The last reading of a meter that is gone is not a reading.
              final l = metered ? live.data : null;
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
  final _reader = SpectrumReader();

  /// The pointer over the plot, in its own coordinates.
  Offset? _hover;

  static String _hz(double f) =>
      f >= 1000 ? '${(f / 1000).toStringAsFixed(2)} kHz' : '${f.round()} Hz';

  static String _fall(double release) => release <= 0.15
      ? 'slow fall'
      : release <= 0.4
      ? 'medium fall'
      : 'fast fall';

  @override
  Widget build(BuildContext context) {
    final player = PlaybackScope.of(context).player;
    return Live<SpectrumSettings>(
      stream: player.stream.spectrum,
      initial: player.state.settings.spectrum,
      builder: (context, spec) {
        // Built once per setting, not per frame: the same widgets handed
        // back, the frames rebuild the reading and the curve only.
        final label = Expanded(
          child: MetaLine(
            ['FFT ${spec.fftSize}', _fall(spec.releaseSmoothing)],
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.right,
            style: Tokens.numeric.copyWith(fontSize: 11, color: Tokens.fgFaint),
          ),
        );
        final settings = _SettingsButton(player: player);
        return StreamBuilder<FftFrame>(
          stream: player.stream.fft,
          builder: (context, snap) => LayoutBuilder(
            builder: (context, c) {
              final bands = switch (snap.data) {
                final frame? => _reader.read(frame, spec),
                null => null,
              };
              final geo = _SpectrumGeometry(
                Size(c.maxWidth, math.max(0, c.maxHeight - 28)),
                floorDb: spec.minDb,
                ceilingDb: spec.maxDb,
              );
              final pts = geo.points(bands, spec);
              final narrow = c.maxWidth < 330;
              // The reading: at the pointer, else the loudest band.
              (double, double)? reading;
              final hover = _hover;
              if (hover != null && pts.isNotEmpty) {
                final f = geo.freqAt(hover.dx);
                reading = (f, geo.dbAtFreq(pts, f));
              } else if (pts.isNotEmpty) {
                final top = pts.reduce((a, b) => a.$2 >= b.$2 ? a : b);
                reading = top;
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  MeterHead(
                    // A phone's column: the short name, then no reading.
                    narrow ? 'Spectrum' : 'Output spectrum',
                    trailing: [
                      if (reading != null && c.maxWidth >= 250)
                        MeterReadout(
                          '${_hz(reading.$1)}$metaSeparator'
                          '${_minus(reading.$2)} dB',
                        ),
                      // Right-aligned in the room left, the first to give way
                      // in a narrow window.
                      if (narrow) const Spacer() else label,
                      settings,
                    ],
                  ),
                  Expanded(
                    child: Semantics(
                      image: true,
                      label: 'Output spectrum, 20 Hz to 20 kHz',
                      excludeSemantics: true,
                      child: MouseRegion(
                        onHover: (e) =>
                            setState(() => _hover = e.localPosition),
                        onExit: (_) => setState(() => _hover = null),
                        child: CustomPaint(
                          size: Size.infinite,
                          painter: _BoardSpectrumPainter(
                            geo: geo,
                            points: pts,
                            cross: hover == null ? null : reading,
                            palette: Tokens.palette,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        );
      },
    );
  }
}

class _SpectrumGeometry {
  _SpectrumGeometry(
    this.size, {
    required this.floorDb,
    required this.ceilingDb,
  });

  final Size size;

  /// The levels at the foot and at the top, the spectrum's own range.
  final double floorDb, ceilingDb;
  static const padL = 34.0, padB = 18.0, padT = 6.0;

  double get plotW => size.width - padL;
  double get plotH => size.height - padB - padT;

  static final _l20 = math.log(20) / math.ln10;
  static final _l20k = math.log(20000) / math.ln10;

  double fx(double f) =>
      padL + plotW * ((math.log(f) / math.ln10) - _l20) / (_l20k - _l20);
  double freqAt(double x) => math
      .pow(10, _l20 + ((x - padL) / plotW).clamp(0.0, 1.0) * (_l20k - _l20))
      .toDouble();
  double fy(double db) =>
      padT + plotH * (ceilingDb - db) / (ceilingDb - floorDb);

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

  /// Each band as (centre frequency, level in dB).
  List<(double, double)> points(Float32List? bands, SpectrumSettings spec) {
    if (bands == null || bands.length < 2) return const [];
    final n = bands.length;
    final lo = spec.bandLowHz, hi = spec.bandHighHz;
    return [
      for (var i = 0; i < n; i++)
        (
          lo * math.pow(hi / lo, (i + 0.5) / n).toDouble(),
          (spec.minDb + bands[i].clamp(0.0, 1.0) * (spec.maxDb - spec.minDb))
              .clamp(floorDb, ceilingDb),
        ),
    ];
  }

  double dbAtFreq(List<(double, double)> pts, double f) {
    if (f <= pts.first.$1) return pts.first.$2;
    for (var i = 1; i < pts.length; i++) {
      if (f <= pts[i].$1) {
        final (f0, d0) = pts[i - 1];
        final (f1, d1) = pts[i];
        final t = math.log(f / f0) / math.log(f1 / f0);
        return d0 + (d1 - d0) * t;
      }
    }
    return pts.last.$2;
  }
}

class _BoardSpectrumPainter extends CustomPainter {
  _BoardSpectrumPainter({
    required this.geo,
    required this.points,
    required this.palette,
    this.cross,
  });

  final _SpectrumGeometry geo;
  final List<(double, double)> points;
  final (double, double)? cross;
  final Palette palette;

  static const _hz = [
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
  }

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    if (w <= _SpectrumGeometry.padL || h <= 30) return;
    final grid = Paint()
      ..color = palette.line
      ..strokeWidth = 1;
    final bottom = geo.plotH + _SpectrumGeometry.padT;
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
    for (final (f, label) in _hz) {
      final x = geo.fx(f);
      canvas.drawLine(Offset(x, 0), Offset(x, bottom), grid);
      // On a phone 10k would touch the 20k at the edge.
      if (f == 10000 && geo.fx(20000) - x < 38) continue;
      _label(canvas, label, x, h - 4, end: f == 20000, centre: f != 20000);
    }
    if (points.isEmpty) return;
    final line = Path();
    for (final (i, (f, db)) in points.indexed) {
      final p = Offset(geo.fx(f), geo.fy(db));
      if (i == 0) {
        line.moveTo(p.dx, p.dy);
      } else {
        line.lineTo(p.dx, p.dy);
      }
    }
    final area = Path.from(line)
      ..lineTo(geo.fx(points.last.$1), bottom)
      ..lineTo(geo.fx(points.first.$1), bottom)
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
    final c = cross;
    if (c != null) {
      final x = geo.fx(c.$1), y = geo.fy(c.$2);
      final dash = Paint()
        ..color = palette.fgDim
        ..strokeWidth = 1;
      for (var yy = _SpectrumGeometry.padT; yy < bottom; yy += 6) {
        canvas.drawLine(
          Offset(x, yy),
          Offset(x, math.min(yy + 3, bottom)),
          dash,
        );
      }
      for (var xx = _SpectrumGeometry.padL; xx < w; xx += 6) {
        canvas.drawLine(Offset(xx, y), Offset(math.min(xx + 3, w), y), dash);
      }
      canvas.drawCircle(Offset(x, y), 4, Paint()..color = palette.accent);
    }
  }

  @override
  bool shouldRepaint(_BoardSpectrumPainter old) =>
      !identical(old.points, points) ||
      old.cross != cross ||
      old.palette != palette ||
      old.geo.size != geo.size ||
      old.geo.floorDb != geo.floorDb ||
      old.geo.ceilingDb != geo.ceilingDb;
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
    builder: (context) => SpectrumSettingsPanel(player: widget.player),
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
