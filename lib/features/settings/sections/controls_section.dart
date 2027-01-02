import 'package:material_ui/material_ui.dart';

import '../../../studio/control_steps.dart';
import '../../../ui/widgets/controls.dart';
import '../../../ui/widgets/section_body.dart';
import '../settings_catalog.dart';
import '../settings_scope.dart';
import 'anchored_rows.dart';

/// How far the keys, the buttons and the gestures go at a time.
class ControlsSection extends StatelessWidget {
  const ControlsSection({super.key});

  @override
  Widget build(BuildContext context) {
    final scope = SettingsScope.of(context);
    final settings = scope.settings;
    return ListenableBuilder(
      listenable: settings.changes,
      builder: (context, _) {
        final s = settings.controlSteps;
        const d = ControlSteps();
        Future<void> set({
          Duration? seek,
          Duration? skip,
          double? volume,
          double? rate,
        }) async => settings.recordControlSteps(
          ControlSteps(
            seek: seek ?? s.seek,
            skip: skip ?? s.skip,
            volume: volume ?? s.volume,
            rate: rate ?? s.rate,
          ),
        );
        return SettingsGroup(
          label: SettingsSections.controls,
          children: [
            anchoredSlider(
              scope,
              SettingsCatalog.keySeek,
              value: s.seek.inSeconds.toDouble(),
              min: 1,
              max: 60,
              step: 1,
              resetTo: d.seek.inSeconds.toDouble(),
              format: (x) => '${x.round()} s',
              set: (x) => set(seek: Duration(seconds: x.round())),
            ),
            anchoredSlider(
              scope,
              SettingsCatalog.skipStep,
              value: s.skip.inSeconds.toDouble(),
              min: 1,
              max: 60,
              step: 1,
              resetTo: d.skip.inSeconds.toDouble(),
              format: (x) => '${x.round()} s',
              set: (x) => set(skip: Duration(seconds: x.round())),
            ),
            anchoredSlider(
              scope,
              SettingsCatalog.volumeStep,
              value: s.volume,
              min: 1,
              max: 20,
              step: 1,
              resetTo: d.volume,
              format: (x) => '${x.round()}%',
              set: (x) => set(volume: x.roundToDouble()),
            ),
            anchoredSegments<double>(
              scope,
              SettingsCatalog.speedStep,
              selected: s.rate,
              set: (x) => set(rate: x),
              options: const [
                SegmentOption(0.01, '0.01x'),
                SegmentOption(0.05, '0.05x'),
                SegmentOption(0.1, '0.1x'),
                SegmentOption(0.25, '0.25x'),
              ],
            ),
          ],
        );
      },
    );
  }
}
