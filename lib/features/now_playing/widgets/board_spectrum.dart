import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../audio/spectrum.dart';
import '../../../ui/glyphs.dart';
import '../../../ui/tokens.dart';
import '../../../ui/widgets/focus_ring.dart';
import '../../../ui/widgets/meta_line.dart';
import '../../../ui/widgets/studio_popover.dart';
import '../playback_scope.dart';
import 'meter_figures.dart';
import 'meter_parts.dart';
import 'spectrum_geometry.dart';
import 'spectrum_levels.dart';
import 'spectrum_painters.dart';
import 'spectrum_settings_panel.dart';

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
            final geo = SpectrumGeometry(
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
                                        '${signed(reading.$2)} dB',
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
                              painter: SpectrumGridPainter(geo, Tokens.palette),
                            ),
                          ),
                          RepaintBoundary(
                            child: CustomPaint(
                              painter: SpectrumCurvePainter(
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
