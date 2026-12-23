import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../audio/spectrum.dart';
import '../../../ui/widgets/controls.dart';
import '../../../util/reactive.dart';

/// The spectrum's rise, fall, floor and ceiling.
class SpectrumSettingsPanel extends StatelessWidget {
  const SpectrumSettingsPanel({super.key, required this.player, this.view});

  final PlayerApi player;

  /// The channels and the detail, where the app keeps them.
  final ValueNotifier<SpectrumView>? view;

  @override
  Widget build(BuildContext context) => Live<SpectrumSettings>(
    stream: player.stream.spectrum,
    initial: player.state.settings.spectrum,
    builder: (context, spec) {
      String db(double v) => '${v.round()} dB';
      String share(double v) => v.toStringAsFixed(2);
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (view case final view?)
            ValueListenableBuilder(
              valueListenable: view,
              builder: (context, v, _) => Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SettingTile(
                    title: 'Channels',
                    description: 'All shows the loudest at each frequency',
                    below: SegmentedControl<SpectrumChannels>(
                      selected: v.channels,
                      onSelect: (c) => view.value = v.copyWith(channels: c),
                      options: [
                        for (final c in SpectrumChannels.values)
                          SegmentOption(c, c.label),
                      ],
                    ),
                  ),
                  SettingTile(
                    title: 'Detail',
                    description: 'Every point, or fractions of an octave',
                    below: SegmentedControl<SpectrumDetail>(
                      selected: v.detail,
                      onSelect: (d) => view.value = v.copyWith(detail: d),
                      options: [
                        for (final d in SpectrumDetail.values)
                          SegmentOption(d, d.label),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          SliderRow(
            label: 'Rise',
            description: 'How fast a band climbs to a louder value',
            value: spec.attackSmoothing,
            min: 0.05,
            max: 1,
            format: share,
            resetTo: const SpectrumSettings().attackSmoothing,
            onChanged: (v) =>
                player.setSpectrum(spec.copyWith(attackSmoothing: v)),
          ),
          SliderRow(
            label: 'Fall',
            description: 'How fast it sinks back; low leaves an afterglow',
            value: spec.releaseSmoothing,
            min: 0.02,
            max: 1,
            format: share,
            resetTo: const SpectrumSettings().releaseSmoothing,
            onChanged: (v) =>
                player.setSpectrum(spec.copyWith(releaseSmoothing: v)),
          ),
          SliderRow(
            label: 'Floor',
            description: 'The level drawn as silence',
            value: spec.minDb,
            min: -120,
            // A range set elsewhere (the Console) can leave no room:
            // the track always keeps one.
            max: math.max(spec.maxDb - 10, -119),
            step: 1,
            format: db,
            resetTo: kSpectrumFloorDb,
            onChanged: (v) => player.setSpectrum(spec.copyWith(minDb: v)),
          ),
          SliderRow(
            label: 'Ceiling',
            description: 'The level drawn at the top',
            value: spec.maxDb,
            min: math.min(spec.minDb + 10, -1),
            max: 0,
            step: 1,
            format: db,
            resetTo: kSpectrumCeilingDb,
            onChanged: (v) => player.setSpectrum(spec.copyWith(maxDb: v)),
          ),
        ],
      );
    },
  );
}
