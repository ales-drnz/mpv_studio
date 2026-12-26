import 'package:mpv_audio_kit/mpv_audio_kit.dart' show SourceResolveRequest;

import 'samba_login_store.dart';
import 'samba_share.dart';

/// A `SourceResolver`: an address of the share signed in to that carries no
/// login, as a saved playlist holds it, gets the saved one.
Future<String?> signSambaSource(SourceResolveRequest request) async {
  final uri = request.media.uri;
  if (!uri.startsWith('smb2://') || uri.contains('@')) return null;
  final login = await SambaLoginStore.shared.load();
  return login == null ? null : signSambaUrl(login, uri);
}
