import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../ui/glyphs.dart';
import '../../../ui/tokens.dart';
import '../../../ui/widgets/focus_ring.dart';
import 'chain_meters.dart';
import 'fx_parts.dart';
import 'loudness_readings.dart';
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
    this.place,
    this.onResetPeaks,
  });

  /// Where the bars read the sound, against the volume.
  final String? place;

  /// Starts the held peaks alone over.
  final VoidCallback? onResetPeaks;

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

  /// Starts the held peaks and the integrated reading over.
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
  static const _rest = 434.0;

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
    Widget readings(Loudness? r) => LoudnessReadings(
      reading: r,
      target: widget.target,
      file: !widget.thisFile
          ? null
          : FileLoudness(
              scan: widget.scan,
              target: widget.target,
              open: _file,
              onToggle: () => setState(() => _file = !_file),
            ),
    );

    Widget buttons() => Row(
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
                  tooltip: 'Start the peaks and the integrated reading over',
                  onTap: widget.onReset,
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

    // The bars and the peaks follow the levels, the readings follow the
    // loudness: neither rebuilds the rest.
    final levels = widget.levels;
    Widget metersBlock() {
      Widget col() => ChainMeters(
        input: widget.input,
        output: widget.output,
        height: _bars,
        place: widget.place,
        onReset: widget.onResetPeaks,
      );
      if (levels == null) return col();
      return RepaintBoundary(
        child: ListenableBuilder(
          listenable: levels,
          builder: (context, _) => col(),
        ),
      );
    }

    Widget reading(Widget Function(Loudness? r) of) =>
        ValueListenableBuilder<Loudness?>(
          valueListenable: widget.reading,
          builder: (context, r, _) => of(r),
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
                        (r) => Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            readings(r),
                            const SizedBox(height: 10),
                            buttons(),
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
            reading(readings),
            const Spacer(),
            buttons(),
          ],
        ],
      ),
    );
    return column;
  }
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
