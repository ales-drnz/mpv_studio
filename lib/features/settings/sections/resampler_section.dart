import 'package:material_ui/material_ui.dart';

import '../../../audio/resampler.dart';
import '../../../studio/engine_setting.dart';
import '../../../ui/widgets/controls.dart';
import '../../../ui/widgets/section_body.dart';
import '../setting_values.dart';
import '../settings_catalog.dart';
import '../settings_scope.dart';
import 'anchored_rows.dart';

/// The filter the engine converts the sample rate with: three qualities,
/// and the values behind them.
class ResamplerSection extends StatelessWidget {
  const ResamplerSection({super.key});

  @override
  Widget build(BuildContext context) {
    final scope = SettingsScope.of(context);
    final settings = scope.settings;
    return ListenableBuilder(
      listenable: settings.changes,
      builder: (context, _) {
        final r = ResamplerSettings.parse(
          settings.engineValue(EngineSetting.resampler),
        );
        Future<void> set(ResamplerSettings v) =>
            writeEngineSetting(scope, EngineSetting.resampler, v.encode());
        final kaiser = r.window == ResamplerWindow.kaiser;
        return SettingsGroup(
          label: SettingsSections.resampler,
          children: [
            anchoredSegments<ResamplerSettings>(
              scope,
              SettingsCatalog.resampler,
              selected: r,
              set: set,
              options: [
                const SegmentOption(
                  ResamplerSettings.standard,
                  'Standard',
                  tooltip: 'The engine default, 6 dB down at 19 kHz',
                ),
                const SegmentOption(
                  ResamplerSettings.high,
                  'High',
                  tooltip: 'Flat to 21.5 kHz',
                ),
                const SegmentOption(
                  ResamplerSettings.maximum,
                  'Maximum',
                  tooltip: 'Flat to 21.5 kHz, with the cleanest rejection',
                ),
                if (r != ResamplerSettings.standard &&
                    r != ResamplerSettings.high &&
                    r != ResamplerSettings.maximum)
                  SegmentOption(r, 'Custom', tooltip: '$r'),
              ],
            ),
            anchoredSegments<int>(
              scope,
              SettingsCatalog.resamplerLength,
              selected: r.length,
              set: (v) => set(r.copyWith(length: v)),
              options: [
                for (final l in ResamplerSettings.lengths)
                  SegmentOption(l, '$l', tooltip: '$l taps'),
              ],
            ),
            anchoredSlider(
              scope,
              SettingsCatalog.resamplerCutoff,
              value: r.effectiveCutoff * 100,
              min: ResamplerSettings.minCutoff * 100,
              max: ResamplerSettings.maxCutoff * 100,
              step: 0.5,
              format: (x) => '${x.toStringAsFixed(1)}%',
              set: (x) =>
                  set(r.copyWith(cutoff: () => (x * 10).round() / 1000)),
            ),
            anchoredSegments<ResamplerWindow>(
              scope,
              SettingsCatalog.resamplerWindow,
              selected: r.window,
              set: (v) => set(r.copyWith(window: v)),
              options: const [
                SegmentOption(
                  ResamplerWindow.blackmanNuttall,
                  'Blackman-Nuttall',
                ),
                SegmentOption(ResamplerWindow.kaiser, 'Kaiser'),
              ],
            ),
            anchoredSlider(
              scope,
              SettingsCatalog.resamplerBeta,
              value: r.beta.toDouble(),
              min: ResamplerSettings.minBeta.toDouble(),
              max: ResamplerSettings.maxBeta.toDouble(),
              step: 1,
              enabled: kaiser,
              format: (x) => '${x.round()}',
              set: (x) => set(r.copyWith(beta: x.round())),
            ),
          ],
        );
      },
    );
  }
}
