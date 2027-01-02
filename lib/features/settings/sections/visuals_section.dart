import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../audio/spectrum.dart';
import '../../../ui/studio_theme_host.dart';
import '../../../ui/widgets/controls.dart';
import '../../../ui/widgets/section_body.dart';
import '../../../util/reactive.dart';
import '../setting_anchor.dart';
import '../settings_catalog.dart';
import '../settings_scope.dart';
import 'anchored_rows.dart';

/// The spectrum analyzer behind the visualizers.
class VisualizerSection extends StatelessWidget {
  const VisualizerSection({super.key});

  @override
  Widget build(BuildContext context) {
    final scope = SettingsScope.of(context);
    final p = scope.player;
    return Live<SpectrumSettings>(
      stream: p.stream.spectrum,
      initial: p.state.settings.spectrum,
      builder: (context, spec) => SettingsGroup(
        label: SettingsSections.visualizer,
        children: [
          anchoredSegments(
            scope,
            SettingsCatalog.fftWindow,
            selected: spec.window,
            set: (w) async => p.setSpectrum(spec.copyWith(window: w)),
            options: const [
              SegmentOption(WindowFunction.hann, 'Hann'),
              SegmentOption(WindowFunction.blackmanHarris, 'Blackman-Harris'),
              SegmentOption(
                WindowFunction.rectangular,
                'Rect',
                tooltip: 'Rectangular',
              ),
            ],
          ),
          anchoredSegments(
            scope,
            SettingsCatalog.fftSize,
            selected: spec.fftSize,
            set: (s) async => p.setSpectrum(spec.copyWith(fftSize: s)),
            options: const [
              SegmentOption(512, '512'),
              SegmentOption(1024, '1024'),
              SegmentOption(2048, '2048'),
              SegmentOption(4096, '4096'),
            ],
          ),
          ValueListenableBuilder(
            valueListenable: scope.settings.spectrumView,
            builder: (context, view, _) => anchoredSegments(
              scope,
              SettingsCatalog.spectrumChannels,
              selected: view.channels,
              set: (v) async => scope.settings.spectrumView.value = view
                  .copyWith(channels: v),
              options: [
                for (final c in SpectrumChannels.values)
                  SegmentOption(c, c.label),
              ],
            ),
          ),
          ValueListenableBuilder(
            valueListenable: scope.settings.spectrumView,
            builder: (context, view, _) => anchoredSegments(
              scope,
              SettingsCatalog.spectrumDetail,
              selected: view.detail,
              set: (v) async =>
                  scope.settings.spectrumView.value = view.copyWith(detail: v),
              options: [
                for (final d in SpectrumDetail.values)
                  SegmentOption(d, d.label),
              ],
            ),
          ),
          ValueListenableBuilder(
            valueListenable: scope.settings.outputView,
            builder: (context, output, _) => anchoredSegments(
              scope,
              SettingsCatalog.spectrumTilt,
              selected: output.tilt,
              set: (v) async =>
                  scope.settings.outputView.value = output.copyWith(tilt: v),
              options: [
                for (final t in SpectrumTilt.values) SegmentOption(t, t.label),
              ],
            ),
          ),
          ValueListenableBuilder(
            valueListenable: scope.settings.outputView,
            builder: (context, output, _) => anchoredSwitch(
              scope,
              SettingsCatalog.spectrumHold,
              value: output.hold,
              set: (v) async =>
                  scope.settings.outputView.value = output.copyWith(hold: v),
            ),
          ),
          ValueListenableBuilder(
            valueListenable: scope.settings.outputView,
            builder: (context, output, _) => anchoredSegments(
              scope,
              SettingsCatalog.spectrogramScale,
              selected: output.linear,
              set: (v) async =>
                  scope.settings.outputView.value = output.copyWith(linear: v),
              options: const [
                SegmentOption(false, 'Logarithmic'),
                SegmentOption(true, 'Linear'),
              ],
            ),
          ),
          anchoredSlider(
            scope,
            SettingsCatalog.spectrumRise,
            value: spec.attackSmoothing,
            min: 0.05,
            max: 1,
            resetTo: 0.5,
            format: (x) => x.toStringAsFixed(2),
            set: (x) async => p.setSpectrum(spec.copyWith(attackSmoothing: x)),
          ),
          anchoredSlider(
            scope,
            SettingsCatalog.spectrumFall,
            value: spec.releaseSmoothing,
            min: 0.02,
            max: 1,
            resetTo: 0.1,
            format: (x) => x.toStringAsFixed(2),
            set: (x) async => p.setSpectrum(spec.copyWith(releaseSmoothing: x)),
          ),
          anchoredSlider(
            scope,
            SettingsCatalog.spectrumFloor,
            value: spec.minDb,
            min: -120,
            max: math.max(spec.maxDb - 10, -119),
            step: 1,
            resetTo: kSpectrumFloorDb,
            format: (x) => '${x.round()} dB',
            set: (x) async =>
                p.setSpectrum(spec.copyWith(minDb: x.roundToDouble())),
          ),
          anchoredSlider(
            scope,
            SettingsCatalog.spectrumCeiling,
            value: spec.maxDb,
            min: math.min(spec.minDb + 10, -1),
            max: 0,
            step: 1,
            resetTo: kSpectrumCeilingDb,
            format: (x) => '${x.round()} dB',
            set: (x) async =>
                p.setSpectrum(spec.copyWith(maxDb: x.roundToDouble())),
          ),
          anchoredSlider(
            scope,
            SettingsCatalog.spectrumLow,
            value: spec.bandLowHz,
            min: 10,
            max: 500,
            scale: SliderScale.log,
            resetTo: 20,
            format: (x) => '${x.round()} Hz',
            set: (x) async =>
                p.setSpectrum(spec.copyWith(bandLowHz: x.roundToDouble())),
          ),
          anchoredSlider(
            scope,
            SettingsCatalog.spectrumHigh,
            value: spec.bandHighHz,
            min: 2000,
            max: 20000,
            scale: SliderScale.log,
            resetTo: 20000,
            format: (x) =>
                '${(x / 1000).toStringAsFixed(1).replaceFirst('.0', '')} kHz',
            set: (x) async =>
                p.setSpectrum(spec.copyWith(bandHighHz: x.roundToDouble())),
          ),
        ],
      ),
    );
  }
}

/// Cover images found next to the audio file.
class CoverArtSection extends StatelessWidget {
  const CoverArtSection({super.key});

  @override
  Widget build(BuildContext context) {
    final scope = SettingsScope.of(context);
    final p = scope.player;
    return SettingsGroup(
      label: SettingsSections.coverArt,
      children: [
        Live<Cover>(
          stream: p.stream.coverArtAuto,
          initial: p.state.settings.coverArtAuto,
          builder: (context, v) => anchoredSegments(
            scope,
            SettingsCatalog.coverArt,
            selected: v,
            set: p.setCoverArtAuto,
            options: const [
              SegmentOption(Cover.no, 'Off'),
              SegmentOption(Cover.exact, 'Exact'),
              SegmentOption(Cover.fuzzy, 'Fuzzy'),
              SegmentOption(Cover.all, 'All'),
            ],
          ),
        ),
      ],
    );
  }
}

/// The app theme: dark, light, or the same as the system.
class AppearanceSection extends StatelessWidget {
  const AppearanceSection({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = ThemeController.maybeOf(context);
    return SettingsGroup(
      label: SettingsSections.appearance,
      children: [
        SettingAnchor(
          entry: SettingsCatalog.theme,
          child: SettingTile(
            title: SettingsCatalog.theme.title,
            description: SettingsCatalog.theme.description,
            enabled: theme != null,
            below: SegmentedControl<ThemeMode>(
              selected: theme?.mode ?? ThemeMode.dark,
              enabled: theme != null,
              onSelect: (m) => theme?.mode = m,
              options: const [
                SegmentOption(ThemeMode.dark, 'Dark'),
                SegmentOption(ThemeMode.light, 'Light'),
                SegmentOption(ThemeMode.system, 'System'),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
