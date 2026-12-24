import 'package:flutter/foundation.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart' show LogLevel;
import 'package:shared_preferences/shared_preferences.dart';

import '../../studio/studio_log.dart';
import 'secret_store.dart';

/// Keeps the media servers' tokens across launches, in the system keychain.
///
/// Where the keychain is not used or fails a token stays in the preferences,
/// where versions before 0.5.9 kept them all, so the login still survives a
/// restart. A copy in the preferences is always the newer one: it leaves
/// them only once the keychain has given the same token back.
class ServerTokenStore {
  /// [secrets] is null where there is no keychain to use.
  ServerTokenStore({required SecretStore? secrets}) : _secrets = secrets;

  /// The store the app uses, with the keychain only where it answers at once
  /// and asks nothing, since the tokens are read at the launch.
  ///
  /// macOS ties an entry to the app's signature, and a build without a
  /// Developer ID has a new one each time: it would ask for the user's
  /// password after every update, once for each token. On Linux the plugin
  /// waits on the interface's own thread, so a locked keyring would freeze
  /// the window, [_timeout] included.
  static final shared = ServerTokenStore(
    secrets:
        !kIsWeb &&
            switch (defaultTargetPlatform) {
              TargetPlatform.android ||
              TargetPlatform.iOS ||
              TargetPlatform.windows => true,
              _ => false,
            }
        ? KeychainSecretStore()
        : null,
  );

  final SecretStore? _secrets;

  /// A keychain that never answers must not hold up the launch.
  static const _timeout = Duration(seconds: 15);

  /// The token saved under [key], or null. One still in the preferences
  /// moves to the keychain.
  Future<String?> read(String key) async {
    final p = await SharedPreferences.getInstance();
    final plain = p.getString(key);
    if (plain != null) {
      if (await _keep(key, plain)) await p.remove(key);
      return plain;
    }
    try {
      return await _secrets?.read(key).timeout(_timeout);
    } catch (e) {
      _failed(key, 'not read', e);
      return null;
    }
  }

  /// Saves [token] under [key].
  Future<void> write(String key, String token) async {
    final kept = await _keep(key, token);
    final p = await SharedPreferences.getInstance();
    kept ? await p.remove(key) : await p.setString(key, token);
  }

  /// Forgets the token under [key].
  Future<void> delete(String key) async {
    final p = await SharedPreferences.getInstance();
    await p.remove(key);
    try {
      await _secrets?.delete(key).timeout(_timeout);
    } catch (e) {
      _failed(key, 'not deleted', e);
    }
  }

  /// Whether the keychain took [token] and gives it back.
  Future<bool> _keep(String key, String token) async {
    final secrets = _secrets;
    if (secrets == null) return false;
    try {
      await secrets.write(key, token).timeout(_timeout);
      return await secrets.read(key).timeout(_timeout) == token;
    } catch (e) {
      _failed(key, 'left in the preferences', e);
      return false;
    }
  }

  static void _failed(String key, String what, Object error) => StudioLog.write(
    'Servers: $key $what, the system keychain failed: $error',
    level: LogLevel.warn,
  );
}
