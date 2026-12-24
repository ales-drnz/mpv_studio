import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../audio/pcm_analysis.dart';
import '../../../ui/glyphs.dart';
import '../../../ui/tokens.dart';
import '../../../ui/widgets/focus_ring.dart';
import 'board_graph.dart';
import 'fx_parts.dart';
import 'stage_levels.dart';

/// The meter bridge at the board's right edge: the chain's IN and OUT
/// bars with their held peaks and clips, the short-term loudness large
/// with its bar and the target, the other readings, the scan of the file
/// playing, and Reset I.
class MeterBridge extends StatefulWidget {
  const MeterBridge({
    super.key,
    this.levels,
    required this.input,
    required this.output,
    required this.reading,
    required this.tap,
    required this.target,
    required this.scan,
    required this.onReset,
    required this.onSettings,
    this.onAddMeter,
    this.thisFile = true,
    this.phone = false,
  });

  /// The phone's bridge, under the page's bar: the bars, and the
  /// readings beside them, the width of the page.
  final bool phone;

  /// Whether the scan of the file playing shows.
  final bool thisFile;

  /// Tells when [input] and [output] moved: the bars and the peaks
  /// alone rebuild then.
  final Listenable? levels;

  /// The levels into the chain and out of it.
  final SideLevels? input, output;

  /// The latest loudness reading, null while the meter is off: the
  /// readings alone rebuild as it changes.
  final ValueListenable<Loudness?> reading;

  /// Where the meter measures ("after 03"); null without a meter tap.
  final String? tap;

  /// The normalization target, in LUFS.
  final double target;
  final LoudnessScan? scan;

  /// Restarts the integrated reading.
  final VoidCallback? onReset;
  final VoidCallback onSettings;

  /// Puts a meter tap on the chain, when it has none.
  final VoidCallback? onAddMeter;

  @override
  State<MeterBridge> createState() => _MeterBridgeState();
}

class _MeterBridgeState extends State<MeterBridge> {
  static const double _width = 216;

  bool _file = true;

  /// The bars' height: 206, less in a low window, down to 110.
  double _bars = 206;

  /// What the column holds besides the bars, at the text's size: the
  /// bars give up what it lacks.
  static const _rest = 416.0;

  /// Whether the column scrolls (a low window): its bar's gutter shows.
  bool _scrolls = false;

  @override
  Widget build(BuildContext context) {
    // Its figures change all the time, the board around them does not.
    return SizedBox(
      width: widget.phone
          ? null
          : _width + (_scrolls ? Tokens.scrollGutter : 0),
      child: RepaintBoundary(
        child: widget.phone ? _build(context) : _fitted(context),
      ),
    );
  }

  Widget _fitted(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) {
        final rest = MediaQuery.textScalerOf(context).scale(_rest);
        _bars = c.hasBoundedHeight
            ? (c.maxHeight - rest - 17).clamp(110, 206).toDouble()
            : 206;
        // Lower still, the column scrolls rather than overflow, with the
        // scroll bar's gutter beside it once it does.
        return NotificationListener<ScrollMetricsNotification>(
          // Sent after the layout, outside it.
          onNotification: (n) {
            final scrolls = n.metrics.maxScrollExtent > 1;
            if (n.depth == 0 && scrolls != _scrolls && mounted) {
              setState(() => _scrolls = scrolls);
            }
            return false;
          },
          child: SingleChildScrollView(
            padding: EdgeInsets.only(right: _scrolls ? Tokens.scrollGutter : 0),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: c.hasBoundedHeight ? c.maxHeight : 0,
              ),
              child: IntrinsicHeight(child: _build(context)),
            ),
          ),
        );
      },
    );
  }

  Widget _build(BuildContext context) {
    final i = widget.input, o = widget.output;
    String peak(SideLevels? s) {
      final h = s?.hold;
      if (h == null || h <= SideLevels.floor) return Tokens.noValue;
      return signed(h, 1, plus: false);
    }

    List<Widget> meters() => <Widget>[
      ExcludeSemantics(
        child: SizedBox(
          height: _bars + 4 + MediaQuery.textScalerOf(context).scale(13),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _io('IN', i),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: SizedBox(height: _bars, child: const BoardMeterScale()),
              ),
              _io('OUT', o),
            ],
          ),
        ),
      ),
      const SizedBox(height: 6),
      Semantics(
        container: true,
        label: 'Peak in ${peak(i)}, out ${peak(o)} dBFS',
        excludeSemantics: true,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            // Each under its own bars, the unit under the scale.
            _under(peak(i), _mono),
            SizedBox(
              width: BoardMeterScale.width,
              child: Text(
                'dBFS',
                textAlign: TextAlign.center,
                softWrap: false,
                style: fxCap(mono: true).copyWith(fontSize: 10),
              ),
            ),
            _under(peak(o), _mono),
          ],
        ),
      ),
    ];
    List<Widget> readings(Loudness? r) {
      final st = r?.shortTerm;
      final has = st != null && st > -70;
      return <Widget>[
        Semantics(
          container: true,
          label: 'Short-term loudness',
          value: has ? '${st.toStringAsFixed(1)} LUFS' : 'none',
          excludeSemantics: true,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            spacing: 6,
            children: [
              Text(
                has ? signed(st, 1, plus: false) : Tokens.noValue,
                style: Tokens.numeric.copyWith(
                  fontSize: 28,
                  height: 1,
                  letterSpacing: -0.5,
                  color: Tokens.fg,
                ),
              ),
              Text('LUFS S', style: fxCap()),
            ],
          ),
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: 14,
          child: CustomPaint(
            painter: _LufsBar(
              value: has ? st : null,
              target: widget.target,
              palette: Tokens.palette,
            ),
          ),
        ),
        const SizedBox(height: 2),
        _Kv('Momentary', _lufs(r?.momentary), 'LUFS'),
        _Kv('Integrated', _lufs(r?.integrated), 'LUFS'),
        _Kv(
          'Range',
          r?.range == null ? Tokens.noValue : r!.range!.toStringAsFixed(1),
          'LU',
        ),
        _Kv(
          'Target',
          signed(widget.target, 1, plus: false),
          'LUFS',
          faint: true,
          color: Tokens.amber,
        ),
        if (widget.thisFile) ..._thisFile(),
      ];
    }

    Widget buttons(bool has) => Row(
      spacing: 6,
      children: [
        Expanded(
          child: widget.tap == null && widget.onAddMeter != null
              ? _Button(
                  glyph: Glyphs.diamond,
                  label: 'Add meter tap',
                  onTap: widget.onAddMeter,
                )
              : _Button(
                  glyph: Glyphs.reset,
                  label: 'Reset',
                  tooltip: 'Start the integrated reading over',
                  onTap: has ? widget.onReset : null,
                ),
        ),
        FxIconButton(
          glyph: Glyphs.gear,
          tooltip: 'Loudness settings',
          size: 32,
          iconSize: 16,
          fill: Tokens.tonal,
          color: Tokens.onTonal,
          onTap: widget.onSettings,
        ),
      ],
    );

    // The bars and the peaks follow the levels, the readings and the
    // reset follow the loudness: neither rebuilds the rest.
    final levels = widget.levels;
    Widget metersBlock() {
      Widget col() => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: meters(),
      );
      if (levels == null) return col();
      return RepaintBoundary(
        child: ListenableBuilder(
          listenable: levels,
          builder: (context, _) => col(),
        ),
      );
    }

    Widget reading(Widget Function(Loudness? r, bool has) of) =>
        ValueListenableBuilder<Loudness?>(
          valueListenable: widget.reading,
          builder: (context, r, _) {
            final st = r?.shortTerm;
            return of(r, st != null && st > -70);
          },
        );

    final column = Container(
      width: widget.phone ? null : _width,
      padding: const EdgeInsets.all(12),
      decoration: ShapeDecoration(
        color: Tokens.surface,
        shape: Tokens.shape(Tokens.rMd),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 28,
            child: Row(
              spacing: 6,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    'Meters',
                    style: fxLabel(Tokens.fg).copyWith(fontSize: 13),
                  ),
                ),
                const Spacer(),
                FxTag(
                  widget.tap ?? 'no tap',
                  mono: true,
                  leading: widget.tap == null
                      ? null
                      : Padding(
                          padding: const EdgeInsets.only(right: 3),
                          child: GlyphIcon(
                            Glyphs.diamond,
                            size: 10,
                            strokeWidth: 3,
                            color: Tokens.fgDim,
                          ),
                        ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          if (widget.phone)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 16,
              children: [
                SizedBox(
                  width: 116,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [metersBlock()],
                  ),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      reading(
                        (r, has) => Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            ...readings(r),
                            const SizedBox(height: 10),
                            buttons(has),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            )
          else ...[
            metersBlock(),
            const SizedBox(height: 10),
            Container(height: 1, color: Tokens.line),
            const SizedBox(height: 10),
            reading(
              (r, _) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: readings(r),
              ),
            ),
            const Spacer(),
            reading((_, has) => buttons(has)),
          ],
        ],
      ),
    );
    return column;
  }

  TextStyle get _mono =>
      Tokens.numeric.copyWith(fontSize: 11.5, color: Tokens.fgDim);

  /// A figure in the middle of the bars over it, 27 wide and 6 off the
  /// scale.
  Widget _under(String text, TextStyle style) => SizedBox(
    width: 39,
    child: Text(
      text,
      textAlign: TextAlign.center,
      softWrap: false,
      overflow: TextOverflow.visible,
      style: style,
    ),
  );

  Widget _io(String label, SideLevels? s) {
    final bars = BoardVMeter(
      levels: [s?.left ?? -60, s?.right ?? -60],
      peaks: s == null ? null : [s.holdLeft, s.holdRight],
      clips: s == null ? null : [s.holdLeft >= -0.1, s.holdRight >= -0.1],
      barWidth: 12,
      gap: 3,
    );
    return Column(
      spacing: 4,
      children: [
        SizedBox(height: _bars, width: bars.width, child: bars),
        Padding(
          padding: EdgeInsets.zero,
          child: Text(
            label,
            style: Tokens.label.copyWith(
              fontSize: 9.5,
              height: 1.35,
              fontWeight: FontWeight.w600,
              letterSpacing: 0,
              color: Tokens.fgFaint,
            ),
          ),
        ),
      ],
    );
  }

  List<Widget> _thisFile() {
    final s = widget.scan;
    final ready = s?.state == LoudnessScanState.ready;
    final tag = switch (s?.state) {
      LoudnessScanState.ready => 'scanned',
      LoudnessScanState.scanning =>
        s!.progress == null
            ? 'scanning'
            : 'scanning ${(s.progress! * 100).round()}%',
      LoudnessScanState.failed => 'failed',
      LoudnessScanState.unavailable => 'not scanned',
      _ => 'waiting',
    };
    final tp = ready && s!.truePeak != null ? amplitudeToDb(s.truePeak!) : null;
    final integrated = ready ? s!.integrated : null;
    void toggle() => setState(() => _file = !_file);
    return [
      const SizedBox(height: 8),
      Container(height: 1, color: Tokens.line),
      const SizedBox(height: 10),
      Semantics(
        button: true,
        expanded: _file,
        label: 'This file, $tag',
        excludeSemantics: true,
        onTap: toggle,
        child: InkWell(
          onTap: toggle,
          borderRadius: BorderRadius.circular(6),
          child: SizedBox(
            height: 24,
            child: Row(
              spacing: 6,
              children: [
                GlyphIcon(
                  _file ? Glyphs.fxDown : Glyphs.fxRight,
                  size: 16,
                  color: Tokens.fgDim,
                ),
                Text('This file', style: fxLabel(Tokens.fg)),
                const Spacer(),
                FxTag(tag),
              ],
            ),
          ),
        ),
      ),
      if (_file) ...[
        const SizedBox(height: 4),
        _Kv('Integrated', _lufs(integrated), 'LUFS'),
        _Kv(
          'Range',
          ready && s!.range != null
              ? s.range!.toStringAsFixed(1)
              : Tokens.noValue,
          'LU',
        ),
        _Kv(
          'True peak',
          tp == null ? Tokens.noValue : signed(tp, 1),
          'dBTP',
          color: tp != null && tp > 0 ? Tokens.red : null,
        ),
        _Kv(
          'ReplayGain',
          integrated == null || integrated <= -70
              ? Tokens.noValue
              : signed(widget.target - integrated, 1),
          'dB',
        ),
      ],
    ];
  }

  static String _lufs(double? v) =>
      v == null || v <= -70 ? Tokens.noValue : signed(v, 1, plus: false);
}

class _Kv extends StatelessWidget {
  const _Kv(
    this.label,
    this.value,
    this.unit, {
    this.faint = false,
    this.color,
  });

  final String label, value, unit;
  final bool faint;
  final Color? color;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    label: '$label $value $unit',
    excludeSemantics: true,
    child: SizedBox(
      height: 22,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Text(
            label,
            style: Tokens.body.copyWith(
              fontSize: 12,
              color: faint ? Tokens.fgFaint : Tokens.fgDim,
            ),
          ),
          const Spacer(),
          Text(
            value,
            style: Tokens.numeric.copyWith(
              fontSize: 12.5,
              color: color ?? Tokens.fg,
            ),
          ),
          SizedBox(
            width: 34,
            child: Text(
              unit,
              textAlign: TextAlign.right,
              style: Tokens.numeric.copyWith(
                fontSize: 10.5,
                color: Tokens.fgFaint,
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

/// The short-term bar: −36 to 0 LUFS, the target as an amber tick.
class _LufsBar extends CustomPainter {
  _LufsBar({required this.value, required this.target, required this.palette});

  final double? value;
  final double target;
  final Palette palette;

  @override
  void paint(Canvas canvas, Size size) {
    const top = 4.0;
    final w = size.width;
    final track = RRect.fromRectAndRadius(
      Rect.fromLTWH(0, top, w, 6),
      const Radius.circular(3),
    );
    canvas.drawRRect(track, Paint()..color = palette.surface4);
    if (value case final v?) {
      final f = ((v + 36) / 36).clamp(0.0, 1.0);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(0, top, w * f, 6),
          const Radius.circular(3),
        ),
        Paint()..color = palette.accent,
      );
    }
    final t = ((target + 36) / 36).clamp(0.0, 1.0);
    canvas.drawRect(
      Rect.fromLTWH(w * t, 0, 2, 14),
      Paint()..color = palette.amber,
    );
  }

  @override
  bool shouldRebuildSemantics(_LufsBar oldDelegate) => false;

  @override
  bool shouldRepaint(_LufsBar old) =>
      old.value != value || old.target != target || old.palette != palette;
}

class _Button extends StatelessWidget {
  const _Button({
    required this.glyph,
    required this.label,
    required this.onTap,
    this.tooltip,
  });

  final Glyph glyph;
  final String label;
  final String? tooltip;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final fg = onTap == null ? Tokens.fgFaint : Tokens.onTonal;
    final button = Semantics(
      button: true,
      enabled: onTap != null,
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
              height: 32,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                spacing: 8,
                children: [
                  GlyphIcon(glyph, size: 16, color: fg),
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Tokens.label.copyWith(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0,
                        color: fg,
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
    return tooltip == null ? button : Tooltip(message: tooltip!, child: button);
  }
}
