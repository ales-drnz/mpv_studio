import '../../studio/app_settings.dart';
import 'settings_scope.dart';

/// The settings read only when the player starts, by entry id.
const Map<RestartSetting, String> kRestartEntries = {
  RestartSetting.resumePlayback: 'resume',
  RestartSetting.watchLaterDir: 'resumeFolder',
  RestartSetting.normalizeDownmix: 'normalizeDownmix',
  RestartSetting.demuxerCacheDir: 'diskCacheFolder',
  RestartSetting.forceSeekable: 'forceSeeking',
};

/// The entries tagged "Restart": the ones above and the engine options.
final Set<String> kRestartIds = {...kRestartEntries.values, 'rawOptions'};

/// The entries whose change waits for the player to start again.
List<String> pendingRestarts(SettingsScope scope) => [
  for (final s in RestartSetting.pending(
    scope.settings,
    scope.player.configuration,
  ))
    ?kRestartEntries[s],
  if (scope.settings.rawOptionsPending) 'rawOptions',
];
