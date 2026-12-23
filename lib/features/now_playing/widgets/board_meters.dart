import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../audio/channel_meter.dart';
import '../../../audio/level_follower.dart';
import '../../../audio/pcm_joiner.dart';
import '../../../audio/spectrum.dart';
import '../../effects/board/chart_marks.dart' show paintLogGrid;
import '../../../ui/glyphs.dart';
import '../../../ui/tokens.dart';
import '../../../ui/meter_scale.dart';
import '../../../ui/widgets/focus_ring.dart';
import '../../../ui/widgets/info_pill.dart';
import '../../../ui/widgets/studio_popover.dart';
import '../../../util/reactive.dart';
import '../../effects/rack_catalog.dart' show isMeterStage;
import '../playback_scope.dart';
import 'spectrum_settings.dart';
import 'spectrum_levels.dart';
import '../../../ui/widgets/meta_line.dart';

/// The meters of the design board: the output spectrum on its dB and Hz
/// grid, the stereo PPM with its scale, and the small two-bar PPM of the
/// transport bar.

String _minus(double v, {int digits = 1}) =>
    '${v < 0 ? '−' : ''}${v.abs().toStringAsFixed(digits)}';

/// The two channels of a level meter, fed by `player.stream.pcm`; moving
/// only while there is something to show, and only while its page shows.
/// Painters repaint on [moved]; the widget builds again only when what it
/// says in words changes ([spoken]).
mixin StereoLevels<T extends StatefulWidget>
    on State<T>, SingleTickerProviderStateMixin<T> {
  static const double minDb = -60;

  final leftMeter = ChannelMeter(minDb: minDb);
  final rightMeter = ChannelMeter(minDb: minDb);

  LevelFollower get left => leftMeter.peak;
  LevelFollower get right => rightMeter.peak;

  final moved = MeterMoved();

  /// The words of the meter: the text and the values for screen readers.
  Object get spoken;
  Object? _said;

  /// Two frames in a row overlap: each sample is measured once.
  final _joiner = PcmJoiner();

  StreamSubscription<PcmFrame>? _sub;
  StreamSubscription<String>? _tracks;
  StreamSubscription<void>? _starts;

  /// The highest levels are those of one track. The engine names the next
  /// one while the end of this one is still on its way out, a quarter of a
  /// second when no pause parts them: they count from when the next one is
  /// heard, its position past 0, and [_joint] after that, as the step from
  /// one track to the other is a peak of neither.
  bool _newTrack = false, _started = false;
  static const Duration _joint = Duration(milliseconds: 50);
  Duration? _heardAt;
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
      _tracks?.cancel();
      _player = player;
      _sub = player?.stream.pcm.listen(_onFrame);
      _starts?.cancel();
      _newTrack = _started = false;
      // The stream first tells the path of now, whose start is past.
      var path = player?.state.file.path;
      _tracks = player?.stream.path.listen((next) {
        if (next == path) return;
        path = next;
        _newTrack = true;
        _started = false;
        _heardAt = null;
        clearMax();
      });
      _starts = player?.stream.seekCompleted.listen((_) => _started = true);
      if (player == null) {
        // Out of sight: the levels of now mean nothing when it is back.
        _quiet?.cancel();
        _ticker?.stop();
        leftMeter.reset();
        rightMeter.reset();
      }
    }
  }

  /// Forgets the highest levels and the clip lights.
  void clearMax() {
    leftMeter.resetMax();
    rightMeter.resetMax();
    moved.now();
    if (mounted) setState(() => _said = spoken);
  }

  /// The meter moves as the sound comes, some 30 times a second: more
  /// would redraw the page for steps under a pixel. Once it stops coming
  /// the ticker brings the bars down.
  void _onFrame(PcmFrame f) {
    if (f.channels < 1) return;
    final from = _joiner.firstNew(f);
    if (_newTrack) {
      leftMeter.resetMax();
      rightMeter.resetMax();
      final at = _player?.state.playback.position ?? Duration.zero;
      if (_started && at > Duration.zero) _heardAt ??= f.timestamp;
      final heard = _heardAt;
      _newTrack = heard == null || f.timestamp - heard < _joint;
    }
    leftMeter.add(
      f.samples,
      channels: f.channels,
      channel: 0,
      sampleRate: f.sampleRate,
      from: from,
    );
    rightMeter.add(
      f.samples,
      channels: f.channels,
      channel: f.channels > 1 ? 1 : 0,
      sampleRate: f.sampleRate,
      from: from,
    );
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

  bool get _resting => leftMeter.resting && rightMeter.resting;

  void _onTick(Duration elapsed) {
    final dt = (elapsed - _last).inMicroseconds / 1e6;
    _last = elapsed;
    if (dt <= 0) return;
    leftMeter.silence(dt);
    rightMeter.silence(dt);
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
    _tracks?.cancel();
    _starts?.cancel();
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

/// A level in figures, to a tenth, with its sign over full scale.
String levelFigure(double? db) => db == null
    ? '−∞'
    : db >= 0.05
    ? '+${db.toStringAsFixed(1)}'
    : db > -0.05
    ? '0.0'
    : _minus(db);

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
  Widget build(BuildContext context) {
    final name = MetaLine.text(
      title,
      overflow: TextOverflow.clip,
      style: Tokens.label.copyWith(
        fontSize: 12,
        fontWeight: FontWeight.w600,
        color: Tokens.fgDim,
      ),
    );
    return SizedBox(
      height: 28,
      child: trailing.isEmpty
          // On its own it scales down to its column in a large text.
          ? Align(
              alignment: Alignment.centerLeft,
              widthFactor: 1,
              child: FittedBox(fit: BoxFit.scaleDown, child: name),
            )
          : Row(spacing: 8, children: [name, ...trailing]),
    );
  }
}

/// Values read off a meter, in a pill: one cell each, of a fixed width, so
/// that it stands still while they change.
class MeterReadout extends StatelessWidget {
  const MeterReadout(this.text, {super.key});

  /// The values, parted by [metaSeparator].
  final String text;

  @override
  Widget build(BuildContext context) => InfoPill(
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (i, value) in text.split(metaSeparator).indexed) ...[
          if (i > 0)
            Container(
              width: 1,
              height: 10,
              margin: const EdgeInsets.symmetric(horizontal: 8),
              color: Tokens.lineRef,
            ),
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 56),
            child: Text(
              value,
              textAlign: TextAlign.center,
              maxLines: 1,
              softWrap: false,
              style: InfoPill.figures,
            ),
          ),
        ],
      ],
    ),
  );
}

/// The stereo level meter of the meter card: the dB scale, then per
/// channel the clip light and the bar, which is the RMS in full with the
/// sample peak over it in a lighter tone and the held peak as a line.
/// Beside the bars, or under them where the room is [narrow], the highest
/// peak since the track began, or since a click.
class BoardPpm extends StatefulWidget {
  const BoardPpm({super.key, this.narrow = true});

  /// Only the highest sample peak, under the bars, in 90 of width; else a
  /// table of the peak, the true peak and the RMS, in [wideWidth].
  final bool narrow;

  static const double wideWidth = 230;

  /// The letter under each bar, and the room over it.
  static const double _letter = 14, _gap = 4;

  static const List<int> marks = [0, -3, -6, -10, -20, -30, -40, -60];

  @override
  State<BoardPpm> createState() => _BoardPpmState();
}

class _BoardPpmState extends State<BoardPpm>
    with SingleTickerProviderStateMixin, StereoLevels {
  /// The RMS in figures: a new one four times a second can be read, thirty
  /// cannot.
  (double, double) _rms = (StereoLevels.minDb, StereoLevels.minDb);
  Duration _rmsAt = Duration.zero;

  @override
  Object get spoken {
    if ((_clock - _rmsAt).inMilliseconds >= 250 || _resting) {
      _rmsAt = _clock;
      _rms = (leftMeter.rmsDb, rightMeter.rmsDb);
    }
    return [
      _value,
      for (final m in [leftMeter, rightMeter]) ...[
        levelFigure(m.maxPeakDb),
        if (!widget.narrow) levelFigure(m.maxTruePeakDb),
      ],
      if (!widget.narrow) ...[_figure(_rms.$1), _figure(_rms.$2)],
    ].join(' ');
  }

  static String _figure(double rms) =>
      levelFigure(rms <= StereoLevels.minDb ? null : rms);

  String get _value {
    final clip = leftMeter.clipped || rightMeter.clipped;
    double top(double? a, double? b) =>
        math.max(a ?? StereoLevels.minDb, b ?? StereoLevels.minDb);
    return 'left ${levelInWords(left.db)}, right ${levelInWords(right.db)}, '
        'highest peak '
        '${levelInWords(top(leftMeter.maxPeakDb, rightMeter.maxPeakDb))}'
        '${clip ? ', clipped' : ''}';
  }

  @override
  Widget build(BuildContext context) {
    final small = Tokens.numeric.copyWith(fontSize: 10, color: Tokens.fgDim);
    final letter = small.copyWith(color: Tokens.fgFaint);
    Color lit(bool over) => over
        ? Tokens.red
        : widget.narrow
        ? Tokens.fgDim
        : Tokens.fg;

    Widget bar(ChannelMeter m) => Column(
      spacing: 3,
      children: [
        Container(
          width: 14,
          height: 4,
          decoration: ShapeDecoration(
            color: m.clipped ? Tokens.red : Tokens.surface4,
            shape: Tokens.shape(1.5),
          ),
        ),
        Expanded(
          child: SizedBox(
            width: 14,
            child: RepaintBoundary(
              child: CustomPaint(
                painter: _PpmBarPainter(m, Tokens.palette, moved),
              ),
            ),
          ),
        ),
      ],
    );

    Widget channel(String name, ChannelMeter m) => SizedBox(
      width: widget.narrow ? 30 : 14,
      child: Column(
        spacing: BoardPpm._gap,
        children: [
          Expanded(child: bar(m)),
          // One line however wide: −10.0 and lower is wider than the
          // column, and scales down instead of wrapping.
          if (widget.narrow)
            SizedBox(
              height: BoardPpm._letter,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  levelFigure(m.maxPeakDb),
                  style: small.copyWith(color: lit(m.clipped)),
                  maxLines: 1,
                ),
              ),
            ),
          SizedBox(
            height: BoardPpm._letter,
            child: Center(child: Text(name, style: letter)),
          ),
        ],
      ),
    );

    final bars = Row(
      spacing: widget.narrow ? 2 : 4,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // The scale runs beside the bars: under the clip light, over what
        // stands at their foot.
        Padding(
          padding: EdgeInsets.only(
            top: 7,
            bottom:
                (BoardPpm._letter + BoardPpm._gap) * (widget.narrow ? 2 : 1),
          ),
          child: SizedBox(
            width: 26,
            child: CustomPaint(
              painter: _PpmScalePainter(Tokens.fgFaint, Tokens.lineRef),
            ),
          ),
        ),
        channel('L', leftMeter),
        channel('R', rightMeter),
      ],
    );

    return Semantics(
      label: 'Output level',
      value: _value,
      hint: 'Clear the highest levels',
      onTap: clearMax,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: clearMax,
        child: widget.narrow
            ? bars
            : Row(
                spacing: 20,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  bars,
                  Expanded(
                    child: _LevelFigures(
                      rows: [
                        (
                          'Peak',
                          Tokens.fg.withValues(alpha: peakTone),
                          [
                            for (final m in [leftMeter, rightMeter])
                              (levelFigure(m.maxPeakDb), lit(m.clipped)),
                          ],
                        ),
                        (
                          'True peak',
                          null,
                          [
                            for (final m in [leftMeter, rightMeter])
                              (
                                levelFigure(m.maxTruePeakDb),
                                lit((m.maxTruePeakDb ?? -1) > 0),
                              ),
                          ],
                        ),
                        (
                          'RMS',
                          Tokens.fg,
                          [
                            for (final db in [_rms.$1, _rms.$2])
                              (_figure(db), Tokens.fg),
                          ],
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

/// How strong the sample peak is on a bar, under the RMS in full.
const double peakTone = 0.38;

/// The figures beside the bars: a row for each reading, with the tone it
/// has on the bar, and a column for each channel. They stand on the middle
/// of the bars; a short card sets the rows closer.
class _LevelFigures extends StatelessWidget {
  const _LevelFigures({required this.rows});

  final List<(String, Color?, List<(String, Color)>)> rows;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) => c.maxHeight < BoardLoudness.fullHeight
        ? _LevelTable(rows: rows)
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 6,
            children: [
              for (final (name, tone, cells) in rows)
                Expanded(child: _box(name, tone, cells)),
            ],
          ),
  );

  Widget _box(String name, Color? tone, List<(String, Color)> cells) =>
      MeterBox(
        label: name,
        tone: tone,
        reading: (size) => Row(
          children: [
            for (final (i, (text, color)) in cells.indexed)
              Expanded(
                child: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: i == 0 ? 'L ' : 'R ',
                        style: Tokens.numeric.copyWith(
                          fontSize: 10,
                          color: Tokens.fgFaint,
                        ),
                      ),
                      TextSpan(text: text),
                    ],
                  ),
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.visible,
                  style: Tokens.numeric.copyWith(
                    fontSize: math.min(size, 15),
                    fontWeight: FontWeight.w500,
                    letterSpacing: -0.3,
                    color: color,
                  ),
                ),
              ),
          ],
        ),
      );
}

/// A reading of the meter card in a box: its name over its figures, in
/// the middle of the height it is given, larger in a taller box.
class MeterBox extends StatelessWidget {
  const MeterBox({
    super.key,
    required this.label,
    required this.reading,
    this.tone,
  });

  final String label;

  /// The tone the reading has on the bar.
  final Color? tone;
  final Widget Function(double size) reading;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      final size = (c.maxHeight * 0.26).clamp(17.0, 20.0);
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: ShapeDecoration(
          color: Tokens.palette.isDark ? Tokens.surface2 : Tokens.inset,
          shape: Tokens.shape(Tokens.rSm),
        ),
        // A large text scales down to the box.
        child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: SizedBox(
            width: math.max(0, c.maxWidth - 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  spacing: 6,
                  children: [
                    Flexible(
                      child: Text(
                        label,
                        maxLines: 1,
                        softWrap: false,
                        overflow: TextOverflow.fade,
                        style: Tokens.label.copyWith(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: Tokens.fgDim,
                        ),
                      ),
                    ),
                    if (tone != null)
                      Container(
                        width: 6,
                        height: 6,
                        decoration: ShapeDecoration(
                          color: tone,
                          shape: Tokens.shape(1.5),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 2),
                reading(size),
              ],
            ),
          ),
        ),
      );
    },
  );
}

/// The figures of a short card, in a table.
class _LevelTable extends StatelessWidget {
  const _LevelTable({required this.rows});

  final List<(String, Color?, List<(String, Color)>)> rows;

  static const double _column = 38;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: BoardPpm._letter + BoardPpm._gap),
    child: LayoutBuilder(
      builder: (context, c) {
        final height = (c.maxHeight / (rows.length + 1)).clamp(12.0, 24.0);
        final figure = Tokens.numeric.copyWith(fontSize: 11.5, height: 1);
        Widget cell(String text, Color color) => SizedBox(
          width: _column,
          child: Text(
            text,
            textAlign: TextAlign.right,
            maxLines: 1,
            softWrap: false,
            overflow: TextOverflow.visible,
            style: figure.copyWith(color: color),
          ),
        );
        return Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SizedBox(
              height: height,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                spacing: 6,
                children: [
                  for (final name in const ['L', 'R'])
                    SizedBox(
                      width: _column,
                      child: Text(
                        name,
                        textAlign: TextAlign.center,
                        style: figure.copyWith(
                          fontSize: 10,
                          color: Tokens.fgFaint,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            for (final (name, tone, cells) in rows)
              SizedBox(
                height: height,
                child: Row(
                  spacing: 6,
                  children: [
                    Container(
                      width: 6,
                      height: 6,
                      decoration: ShapeDecoration(
                        color: tone,
                        shape: Tokens.shape(1.5),
                      ),
                    ),
                    Expanded(
                      child: Text(
                        name,
                        maxLines: 1,
                        softWrap: false,
                        overflow: TextOverflow.visible,
                        style: Tokens.label.copyWith(
                          fontSize: 11.5,
                          height: 1,
                          color: Tokens.fgDim,
                        ),
                      ),
                    ),
                    for (final (text, color) in cells) cell(text, color),
                  ],
                ),
              ),
          ],
        );
      },
    ),
  );
}

class _PpmBarPainter extends CustomPainter {
  _PpmBarPainter(this.level, this.palette, Listenable moved)
    : super(repaint: moved);

  final ChannelMeter level;
  final Palette palette;

  @override
  void paint(Canvas canvas, Size size) {
    final h = size.height;
    final rr = RRect.fromRectAndRadius(
      Offset.zero & size,
      const Radius.circular(2),
    );
    canvas.drawRRect(rr, Paint()..color = palette.surface3);
    canvas.save();
    canvas.clipRRect(rr);
    double y(double d) => ppmShareFromTop(d) * h;
    final hot = y(kMeterHot);
    void rise(double db, Color low, Color high) {
      if (db <= StereoLevels.minDb) return;
      final top = y(db);
      canvas.drawRect(
        Rect.fromLTRB(0, math.max(top, hot), size.width, h),
        Paint()..color = low,
      );
      if (top < hot) {
        canvas.drawRect(
          Rect.fromLTRB(0, top, size.width, hot),
          Paint()..color = high,
        );
      }
    }

    // The peak in a lighter tone, and the RMS in full over it.
    final peak = level.peak;
    rise(
      peak.db,
      palette.fg.withValues(alpha: peakTone),
      palette.amber.withValues(alpha: 0.55),
    );
    rise(level.rmsDb, palette.fg, palette.amber);
    if (peak.holdDb > StereoLevels.minDb) {
      // Its top edge on the level; whole at full scale.
      canvas.drawRect(
        Rect.fromLTWH(0, math.min(y(peak.holdDb), h - 1.5), size.width, 1.5),
        Paint()..color = peak.holdDb > kMeterHot ? palette.amber : palette.fg,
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

/// The levels between [ppmScaleMarks] that get a short tick: each dB down
/// to −10 and every 5 below, where a scale [height] high sets them at
/// least 3 apart.
@visibleForTesting
List<int> ppmScaleTicks(double height) {
  double y(int d) => ppmShareFromTop(d.toDouble()) * height;
  return [
    if (y(-1) - y(0) >= 3)
      for (var d = -1; d > -10; d--) d,
    if (y(-25) - y(-20) >= 3)
      for (var d = -15; d > -60; d -= 5) d,
  ];
}

class _PpmScalePainter extends CustomPainter {
  _PpmScalePainter(this.color, this.tick);

  final Color color, tick;

  @override
  void paint(Canvas canvas, Size size) {
    TextPainter painter(int d) => TextPainter(
      text: TextSpan(
        text: d == 0 ? '0' : '−${-d}',
        style: Tokens.numeric.copyWith(fontSize: 10, color: color),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    double y(int d) => ppmShareFromTop(d.toDouble()) * size.height;
    void mark(int d, double length, Color c) => canvas.drawRect(
      Rect.fromLTWH(
        size.width - length,
        (y(d) - 0.5).clamp(0, size.height - 1),
        length,
        1,
      ),
      Paint()..color = c,
    );
    final probe = painter(0);
    final marks = ppmScaleMarks(size.height, probe.height);
    for (final d in ppmScaleTicks(size.height)) {
      if (!marks.contains(d)) mark(d, 2, tick);
    }
    for (final d in marks) {
      mark(d, 4, color);
      final tp = painter(d);
      tp.paint(canvas, Offset(size.width - 6 - tp.width, y(d) - tp.height / 2));
      tp.dispose();
    }
    probe.dispose();
  }

  @override
  bool shouldRebuildSemantics(_PpmScalePainter oldDelegate) => false;

  @override
  bool shouldRepaint(_PpmScalePainter old) =>
      old.color != color || old.tick != tick;
}

/// The loudness of the meter card: momentary, short-term and integrated
/// in LUFS, in three boxes. The live readings come from the meter of the
/// effect chain, which the first box adds when there is none; the third
/// is then the scan of the whole file, and says so.
class BoardLoudness extends StatelessWidget {
  const BoardLoudness({
    super.key,
    this.dense = false,
    this.across = false,
    this.fill = false,
  });

  /// The boxes share the height given, as those of the level beside them.
  final bool fill;

  /// A short card's boxes: the label and the reading on one line, so the
  /// three still show without scrolling. The unit is in the heading.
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
              final integrated = l?.integrated ?? scan?.integrated;
              if (fill) {
                Widget box(String label, double? v) => MeterBox(
                  label: label,
                  reading: (size) => Text(
                    v == null || !v.isFinite ? Tokens.noValue : _minus(v),
                    maxLines: 1,
                    style: Tokens.numeric.copyWith(
                      fontSize: size,
                      fontWeight: FontWeight.w500,
                      letterSpacing: -0.3,
                      color: Tokens.fg,
                    ),
                  ),
                );
                return Column(
                  spacing: 6,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (!metered && scope.onAddMeter != null)
                      // The room of the two readings it turns on.
                      Expanded(
                        flex: 2,
                        child: Container(
                          padding: const EdgeInsets.all(10),
                          alignment: Alignment.center,
                          decoration: ShapeDecoration(
                            color: Tokens.surface2,
                            shape: Tokens.shape(Tokens.rSm),
                          ),
                          child: _AddMeter(
                            onTap: scope.onAddMeter!,
                            dense: false,
                          ),
                        ),
                      )
                    else ...[
                      Expanded(child: box('Momentary', l?.momentary)),
                      Expanded(child: box('Short-term', l?.shortTerm)),
                    ],
                    Expanded(
                      child: box(
                        whole ? 'Whole file' : 'Integrated',
                        integrated,
                      ),
                    ),
                  ],
                );
              }
              final boxes = [
                if (!metered && scope.onAddMeter != null)
                  _AddMeter(onTap: scope.onAddMeter!, dense: dense)
                else ...[
                  _LufsBox(
                    'Momentary',
                    l?.momentary,
                    dense: dense,
                    unit: across,
                  ),
                  _LufsBox(
                    'Short-term',
                    l?.shortTerm,
                    dense: dense,
                    unit: across,
                  ),
                ],
                _LufsBox(
                  whole ? 'Whole file' : 'Integrated',
                  integrated,
                  unit: across,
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
                  widthFactor: 1,
                  heightFactor: 1,
                  child: Text(
                    'Turn on live meter',
                    maxLines: 2,
                    textAlign: TextAlign.center,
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
  const _LufsBox(
    this.label,
    this.value, {
    this.dense = false,
    this.unit = false,
  });

  /// Whether it says LUFS itself, with no heading over it that does.
  final bool unit;

  final String label;
  final double? value;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final v = value;
    final name = Semantics(
      label: label,
      excludeSemantics: true,
      child: Text(
        label,
        maxLines: 1,
        softWrap: false,
        overflow: TextOverflow.fade,
        style: Tokens.label.copyWith(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: dense ? Tokens.fgDim : Tokens.fgFaint,
        ),
      ),
    );
    final reading = Text.rich(
      TextSpan(
        children: [
          TextSpan(text: v == null || !v.isFinite ? Tokens.noValue : _minus(v)),
          if (unit)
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
        fontSize: dense ? 14 : 17,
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
                        // Given less room than it takes, the reading
                        // scales down.
                        Expanded(
                          child: reading == null || c.maxWidth < 250
                              ? const SizedBox()
                              : Align(
                                  alignment: Alignment.centerLeft,
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    // Too quick to be read out.
                                    child: ExcludeSemantics(
                                      child: MeterReadout(
                                        '${_hz(reading.$1)}$metaSeparator'
                                        '${_minus(reading.$2)} dB',
                                      ),
                                    ),
                                  ),
                                ),
                        ),
                        // The settings in words where they fit whole.
                        if (c.maxWidth >= 560) label,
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
    paintLogGrid(
      canvas,
      Rect.fromLTRB(_SpectrumGeometry.padL, 0, w, bottom),
      low: geo.lowHz,
      high: geo.highHz,
      x: geo.fx,
      palette: palette,
    );
    for (final (i, (f, label)) in shown.indexed) {
      final x = geo.fx(f);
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
