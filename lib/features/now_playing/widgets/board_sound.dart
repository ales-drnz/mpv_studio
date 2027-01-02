import 'dart:math' as math;
import 'dart:ui' show PointerDeviceKind;

import 'package:material_ui/material_ui.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../audio/output_view.dart';
import '../../../audio/spectrum.dart';
import '../../../ui/glyphs.dart';
import '../../../ui/tokens.dart';
import '../../../ui/widgets/focus_ring.dart';
import '../../../ui/widgets/meta_line.dart';
import '../../../ui/widgets/studio_popover.dart';
import '../playback_scope.dart';
import 'loudness_history_view.dart';
import 'meter_figures.dart';
import 'meter_parts.dart';
import 'sound_feed.dart';
import 'sound_tabs.dart';
import 'spectrogram_plot.dart';
import 'spectrum_geometry.dart';
import 'spectrum_levels.dart';
import 'spectrum_painters.dart';
import 'spectrum_settings_panel.dart';
import 'stereo_view.dart';

/// The pictures of the sound in the meter card: the spectrum, the
/// spectrogram, the stereo picture and the loudness heard, one at a time.
/// Over it, which one shows, what it reads and how it is set.
class BoardSound extends StatefulWidget {
  const BoardSound({super.key, this.phone = false});

  /// Taller tabs, across the width, and the reading in a row of its own.
  final bool phone;

  @override
  State<BoardSound> createState() => _BoardSoundState();
}

class _BoardSoundState extends State<BoardSound> {
  /// The pointer over the plot, in its own coordinates.
  final _hover = ValueNotifier<Offset?>(null);

  static String _hz(double f) =>
      f >= 999.5 ? '${(f / 1000).toStringAsFixed(2)} kHz' : '${f.round()} Hz';

  static String _db(double v) =>
      '${v <= SpectrumAnalyzer.silence ? '−∞' : signed(v)} dB';

  @override
  void dispose() {
    _hover.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SoundFeed(
    builder: (context, spec, view, output, readings) => LayoutBuilder(
      builder: (context, c) {
        final text = MediaQuery.textScalerOf(context).scale(12) / 12;
        final phone = widget.phone;
        // Two rows where one has no room for the reading.
        final stacked =
            phone || (c.maxWidth < 300 * text + 270 && c.maxHeight >= 190);
        // The bar over the disc, its figure in the heading.
        final tall = phone || c.maxWidth < 420;
        final rows = phone
            ? 76.0
            : stacked
            ? 56.0
            : 28.0;
        final plot = Size(c.maxWidth, math.max(0, c.maxHeight - rows));
        final spectrum = SpectrumGeometry(plot, spec);
        final gram = SpectrogramGeometry(
          plot,
          spec,
          linear: output.linear,
          seconds: phone || plot.width < 420 ? 14 : 24,
          legend: !phone && plot.width >= 420,
        );
        final tabs = SoundTabs(
          selected: output.shown,
          height: phone ? 36 : 26,
          fill: stacked || c.maxWidth < 340 * text,
          onSelect: (v) {
            _hover.value = null;
            final to = PlaybackScope.of(context).outputView;
            to?.value = to.value.copyWith(shown: v);
          },
        );
        final settings = _SettingsButton(onClear: readings.clearHeld);
        final info = _info(
          output,
          view,
          spec,
          spectrum,
          gram,
          readings,
          short: phone || c.maxWidth < 700,
          tall: tall,
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (stacked) ...[
              SizedBox(
                height: phone ? 36 : 28,
                child: Align(child: tabs),
              ),
              if (phone) const SizedBox(height: 4),
              SizedBox(
                height: phone ? 36 : 28,
                child: Row(
                  spacing: 4,
                  children: [
                    Expanded(child: info),
                    settings,
                  ],
                ),
              ),
            ] else
              SizedBox(
                height: 28,
                child: Row(
                  spacing: 10,
                  children: [
                    if (c.maxWidth < 340 * text)
                      Expanded(child: tabs)
                    else ...[
                      tabs,
                      Expanded(child: info),
                    ],
                    settings,
                  ],
                ),
              ),
            Expanded(
              child: switch (output.shown) {
                SoundView.spectrum => _pointed(
                  label:
                      'Output spectrum, ${spectrumHz(spec.bandLowHz)} to '
                      '${spectrumHz(spec.bandHighHz)}',
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      RepaintBoundary(
                        child: CustomPaint(
                          painter: SpectrumGridPainter(
                            spectrum,
                            Tokens.palette,
                            tilted: output.tilt != SpectrumTilt.none,
                          ),
                        ),
                      ),
                      RepaintBoundary(
                        child: CustomPaint(
                          painter: SpectrumCurvePainter(
                            geo: spectrum,
                            levels: readings.levels,
                            hover: _hover,
                            palette: Tokens.palette,
                            dpr: MediaQuery.devicePixelRatioOf(context),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                SoundView.spectrogram => _pointed(
                  label:
                      'Spectrogram of the last ${gram.seconds.round()} '
                      'seconds, ${spectrumHz(spec.bandLowHz)} to '
                      '${spectrumHz(spec.bandHighHz)}',
                  child: SpectrogramPlot(
                    geo: gram,
                    heard: readings.spectrogram,
                    hover: _hover,
                  ),
                ),
                SoundView.stereo => StereoView(
                  stereo: readings.stereo,
                  phone: tall,
                ),
                SoundView.loudness => LoudnessHistoryView(
                  history: readings.loudness,
                  phone: phone,
                ),
              },
            ),
          ],
        );
      },
    ),
  );

  /// A plot read under the pointer, or under a finger while it is down.
  Widget _pointed({required String label, required Widget child}) => Semantics(
    image: true,
    label: label,
    excludeSemantics: true,
    child: MouseRegion(
      onHover: (e) => _hover.value = e.localPosition,
      onExit: (_) => _hover.value = null,
      child: GestureDetector(
        supportedDevices: const {
          PointerDeviceKind.touch,
          PointerDeviceKind.stylus,
        },
        onTapDown: (e) => _hover.value = e.localPosition,
        onTapUp: (_) => _hover.value = null,
        onTapCancel: () => _hover.value = null,
        onHorizontalDragStart: (e) => _hover.value = e.localPosition,
        onHorizontalDragUpdate: (e) => _hover.value = e.localPosition,
        onHorizontalDragEnd: (_) => _hover.value = null,
        onHorizontalDragCancel: () => _hover.value = null,
        child: child,
      ),
    ),
  );

  /// What the picture reads, and at the right how it is set.
  Widget _info(
    OutputView output,
    SpectrumView view,
    SpectrumSettings spec,
    SpectrumGeometry spectrum,
    SpectrogramGeometry gram,
    SoundReadings readings, {
    required bool short,
    required bool tall,
  }) {
    final channels = [
      if (view.channels != SpectrumChannels.all) view.channels.label,
    ];
    switch (output.shown) {
      case SoundView.spectrum:
        final levels = readings.levels;
        final set = output.tilt == SpectrumTilt.none
            ? (short ? 'tilt 0' : 'tilt 0, true levels')
            : '${short ? '' : 'tilt '}${output.tilt.words}';
        // Only the reading follows the sound.
        return ListenableBuilder(
          listenable: Listenable.merge([levels, _hover]),
          builder: (context, _) {
            final real = levels.real;
            final at = spectrum.reading(real, _hover.value, levels.loudestHz);
            final held = levels.heldReal;
            return _Info(
              set: [...channels, set],
              values: at == null
                  ? null
                  : [
                      _hz(at.$1),
                      _db(at.$2),
                      if (held != null)
                        'hold ${_db(spectrum.dbAt(held, at.$1, peak: _hover.value == null)).replaceFirst(' dB', '')}',
                    ],
            );
          },
        );
      case SoundView.spectrogram:
        final set = [
          'last ${gram.seconds.round()} s',
          ...channels,
          output.linear ? 'linear' : 'log',
          'FFT ${spec.fftSize}',
          if (!short) 'dBFS',
        ];
        return ListenableBuilder(
          listenable: Listenable.merge([readings.spectrogram, _hover]),
          builder: (context, _) {
            final at = gram.reading(readings.spectrogram, _hover.value);
            return _Info(
              set: set,
              left: widget.phone,
              values: at == null
                  ? null
                  : [_hz(at.hz), _db(at.db), '−${at.ago.toStringAsFixed(1)} s'],
            );
          },
        );
      case SoundView.stereo:
        return Row(
          spacing: 10,
          children: [
            if (tall) ...[
              Text(
                'Correlation',
                style: Tokens.label.copyWith(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: Tokens.fgDim,
                ),
              ),
              CorrelationFigure(readings.stereo, size: 16),
            ],
            const Expanded(child: _Info(set: ['last 600 ms'])),
          ],
        );
      case SoundView.loudness:
        return Align(
          alignment: widget.phone
              ? Alignment.centerLeft
              : Alignment.centerRight,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: LoudnessLegend(short: short),
          ),
        );
    }
  }
}

/// The values read off a picture, then how it is set in words. The words
/// are always there; where they leave no room for the third value it goes,
/// then the others scale down, then go.
class _Info extends StatelessWidget {
  const _Info({required this.set, this.values, this.left = false});

  final List<String> set;
  final List<String>? values;

  /// The words at the left while there are no values.
  final bool left;

  static const double _gap = 6;

  /// The figures of a cell in a pill, and those of the words.
  static const double _figure = 6.95, _word = 6.65;

  /// The most figures of each value, so that nothing comes and goes with
  /// the sound.
  static const _figures = [9, 8, 10];

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      final scale = MediaQuery.textScalerOf(context).scale(11.5) / 11.5;
      double pill(int cells) {
        var w = 20 + 17.0 * (cells - 1);
        for (final n in _figures.take(cells)) {
          w += math.max(56, n * _figure * scale);
        }
        return w;
      }

      final said =
          set.fold(0.0, (sum, s) => sum + s.length * _word * scale) +
          15 * (set.length - 1);
      final room = c.maxWidth - said - _gap;
      var shown = values;
      if (shown != null) {
        if (shown.length > 2 && pill(3) > room) shown = shown.sublist(0, 2);
        if (room < 0.5 * pill(shown.length)) shown = null;
      }
      return Row(
        children: [
          if (shown != null)
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: room),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                // Too quick to be read out.
                child: ExcludeSemantics(
                  child: MeterReadout(shown.join(metaSeparator)),
                ),
              ),
            ),
          Expanded(
            child: MetaLine(
              set,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: left && shown == null
                  ? TextAlign.left
                  : TextAlign.right,
              style: Tokens.numeric.copyWith(
                fontSize: 11,
                color: Tokens.fgFaint,
              ),
            ),
          ),
        ],
      );
    },
  );
}

/// The settings of the pictures: a 28 circle with the tune icon, and a
/// popover.
class _SettingsButton extends StatefulWidget {
  const _SettingsButton({required this.onClear});

  /// Lets the held peaks go.
  final VoidCallback onClear;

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
    semanticLabel: 'View settings',
    builder: (_) => SpectrumSettingsPanel(
      player: PlaybackScope.of(context).player,
      view: PlaybackScope.of(context).spectrumView,
      output: PlaybackScope.of(context).outputView,
      onClear: widget.onClear,
    ),
    child: ListenableBuilder(
      listenable: _popover,
      builder: (context, _) => Semantics(
        button: true,
        label: 'View settings',
        expanded: _popover.isOpen,
        excludeSemantics: true,
        onTap: _popover.toggle,
        child: Tooltip(
          message: 'View settings',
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
