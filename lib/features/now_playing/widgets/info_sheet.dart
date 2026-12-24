import 'package:flutter/material.dart';

import '../phone/phone_now_playing.dart' show PhoneTrackInfo;
import '../playback_scope.dart';

/// Asks the shell to show the track report in its side panel; an
/// enabled action answers true when it did.
class ShowTrackInfoIntent extends Intent {
  const ShowTrackInfoIntent();
}

/// Shows the read-only diagnostics of the current track and playback:
/// container, codec, bitrate, bit depth, channels, loudness, the output
/// format, the source paths and the timing. In the side panel's Info tab
/// on a wide window, on a page of its own elsewhere: never a dialog or a
/// sheet.
Future<void> openTrackInfo(BuildContext context) async {
  final shown = Actions.maybeInvoke(context, const ShowTrackInfoIntent());
  if (shown == true) return;
  final scope = PlaybackScope.of(context);
  await Navigator.of(context, rootNavigator: true).push(
    MaterialPageRoute<void>(
      settings: const RouteSettings(name: 'track-info'),
      builder: (context) => PhoneTrackInfo(
        player: scope.player,
        loudnessSeed: scope.loudnessSeed?.call(),
      ),
    ),
  );
}
