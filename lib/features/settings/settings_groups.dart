import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/widgets.dart';

import 'sections/advanced_sections.dart';
import 'sections/audio_track_section.dart';
import 'sections/cache_sections.dart';
import 'sections/connection_section.dart';
import 'sections/device_section.dart';
import 'sections/driver_section.dart';
import 'sections/normalization_section.dart';
import 'sections/output_status_section.dart';
import 'sections/playback_section.dart';
import 'sections/resume_section.dart';
import 'sections/session_section.dart';
import 'sections/visuals_section.dart';
import 'settings_catalog.dart';

/// The section cards of [group], top to bottom. In a browser ([web]) the
/// output has one device and no driver, exclusive mode or passthrough to
/// pick, and the network leaves TLS, proxies and cookies to the browser.
List<Widget> settingsSections(SettingsGroupId group, {bool web = kIsWeb}) =>
    switch (group) {
      SettingsGroupId.general => const [
        AppearanceSection(),
        SessionSection(),
        ResumeSection(),
      ],
      SettingsGroupId.playback => const [
        PlaybackSection(),
        VolumeSection(),
        AudioTrackSection(),
      ],
      SettingsGroupId.loudness => const [
        LoudnessSection(),
        ReplayGainSection(),
        DownmixSection(),
      ],
      SettingsGroupId.output => [
        const DeviceSection(),
        if (!web) ...const [DriverSection(), PassthroughSection()],
        const OutputStatusSection(),
      ],
      SettingsGroupId.network => [
        ConnectionSection(web: web),
        const StreamingSection(),
        const CacheSection(),
        const DemuxerSection(),
      ],
      SettingsGroupId.visuals => const [VisualizerSection(), CoverArtSection()],
      SettingsGroupId.advanced => const [
        LoggingSection(),
        EngineOptionsSection(),
        PlayerSection(),
        AboutSection(),
      ],
    };
