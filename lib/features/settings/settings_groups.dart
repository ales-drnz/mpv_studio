import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/widgets.dart';

import 'sections/advanced_sections.dart';
import 'sections/audio_track_section.dart';
import 'sections/backup_section.dart';
import 'sections/cache_sections.dart';
import 'sections/connection_section.dart';
import 'sections/controls_section.dart';
import 'sections/device_section.dart';
import 'sections/driver_section.dart';
import 'sections/files_section.dart';
import 'sections/normalization_section.dart';
import 'sections/output_status_section.dart';
import 'sections/playback_section.dart';
import 'sections/resampler_section.dart';
import 'sections/resume_section.dart';
import 'sections/server_quality_section.dart';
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
      SettingsGroupId.playback => [
        const PlaybackSection(),
        const VolumeSection(),
        const AudioTrackSection(),
        const ControlsSection(),
        FilesSection(web: web),
      ],
      SettingsGroupId.loudness => const [
        LoudnessSection(),
        ReplayGainSection(),
        DownmixSection(),
      ],
      SettingsGroupId.output => [
        const DeviceSection(),
        if (!web) ...const [
          DriverSection(),
          PassthroughSection(),
          ResamplerSection(),
        ],
        const OutputStatusSection(),
      ],
      SettingsGroupId.network => [
        ConnectionSection(web: web),
        const StreamingSection(),
        const CacheSection(),
        const DemuxerSection(),
        const ServerQualitySection(),
      ],
      SettingsGroupId.visuals => const [VisualizerSection(), CoverArtSection()],
      SettingsGroupId.advanced => const [
        LoggingSection(),
        EngineOptionsSection(),
        PlayerSection(),
        BackupSection(),
        AboutSection(),
      ],
    };

/// The pages of [group] on a desktop, each a section with its cards: the
/// cards of [settingsSections], a page per section of the outline. A card
/// with no section of its own (the output's status) goes on the page it
/// reads with. In a browser the output has no driver or passthrough page.
List<({String section, List<Widget> cards})> settingsPages(
  SettingsGroupId group, {
  bool web = kIsWeb,
}) => switch (group) {
  SettingsGroupId.general => const [
    (section: SettingsSections.appearance, cards: [AppearanceSection()]),
    (section: SettingsSections.session, cards: [SessionSection()]),
    (section: SettingsSections.resume, cards: [ResumeSection()]),
  ],
  SettingsGroupId.playback => [
    (section: SettingsSections.playback, cards: const [PlaybackSection()]),
    (section: SettingsSections.volume, cards: const [VolumeSection()]),
    (section: SettingsSections.audioTrack, cards: const [AudioTrackSection()]),
    (section: SettingsSections.controls, cards: const [ControlsSection()]),
    (section: SettingsSections.files, cards: [FilesSection(web: web)]),
  ],
  SettingsGroupId.loudness => const [
    (section: SettingsSections.loudness, cards: [LoudnessSection()]),
    (section: SettingsSections.replayGain, cards: [ReplayGainSection()]),
    (section: SettingsSections.downmix, cards: [DownmixSection()]),
  ],
  SettingsGroupId.output => [
    (
      section: SettingsSections.device,
      cards: const [DeviceSection(), OutputStatusSection()],
    ),
    if (!web) ...const [
      (section: SettingsSections.driver, cards: [DriverSection()]),
      (section: SettingsSections.passthrough, cards: [PassthroughSection()]),
      (section: SettingsSections.resampler, cards: [ResamplerSection()]),
    ],
  ],
  SettingsGroupId.network => [
    (
      section: SettingsSections.connection,
      cards: [ConnectionSection(web: web)],
    ),
    (section: SettingsSections.streaming, cards: const [StreamingSection()]),
    (section: SettingsSections.cache, cards: const [CacheSection()]),
    (section: SettingsSections.demuxer, cards: const [DemuxerSection()]),
    (
      section: SettingsSections.serverQuality,
      cards: const [ServerQualitySection()],
    ),
  ],
  SettingsGroupId.visuals => const [
    (section: SettingsSections.visualizer, cards: [VisualizerSection()]),
    (section: SettingsSections.coverArt, cards: [CoverArtSection()]),
  ],
  SettingsGroupId.advanced => const [
    (section: SettingsSections.logging, cards: [LoggingSection()]),
    (section: SettingsSections.engineOptions, cards: [EngineOptionsSection()]),
    (section: SettingsSections.player, cards: [PlayerSection()]),
    (section: SettingsSections.backup, cards: [BackupSection()]),
    (section: SettingsSections.about, cards: [AboutSection()]),
  ],
};

/// The sections of [group] that are pages on a desktop.
List<String> settingsPageNames(SettingsGroupId group) => [
  for (final p in settingsPages(group)) p.section,
];
