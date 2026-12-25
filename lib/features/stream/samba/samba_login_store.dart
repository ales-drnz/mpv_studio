import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart' show LogLevel;
import 'package:shared_preferences/shared_preferences.dart';

import '../../../studio/studio_log.dart';
import '../secret_store.dart';
import 'samba_share.dart';

export '../secret_store.dart';

/// Saves the Samba login across launches: the host, share, user and domain
/// in the preferences, the password in the system keychain only.
///
/// When the keychain fails (Linux without a running secret service, for
/// one) the password is kept in memory for this session and never written
/// in plain text; [keychainUnavailable] then turns on, for the sign-in form
/// to say so.
class SambaLoginStore {
  SambaLoginStore({SecretStore? secrets})
    : _secrets = secrets ?? KeychainSecretStore();

  /// The store the app uses.
  static final shared = SambaLoginStore();

  final SecretStore _secrets;

  /// A keychain that never answers must not hold up the share.
  static const _timeout = Duration(seconds: 15);

  /// The last write, for the next one to wait for: two at once would mix
  /// one login with another.
  Future<void> _writing = Future.value();

  Future<void> _inTurn(Future<void> Function() write) {
    final done = _writing.then((_) => write());
    _writing = done.then((_) {}, onError: (_) {});
    return done;
  }

  /// The password when the keychain could not keep it, for this session.
  String? _sessionPassword;

  /// Whether the last keychain access failed.
  final keychainUnavailable = ValueNotifier<bool>(false);

  static const _kHost = 'samba.host';
  static const _kShare = 'samba.share';
  static const _kUser = 'samba.user';
  static const _kDomain = 'samba.domain';

  /// Where versions before 0.3.0 kept the password, in plain text.
  static const _kOldPass = 'samba.pass';

  /// The keychain entry of the password.
  static const passwordKey = 'samba.password';

  /// The saved login, or null when there is none. A password still in the
  /// old plain preference moves to the keychain (or to memory, when the
  /// keychain fails) and leaves the preferences either way.
  Future<SambaLogin?> load() async {
    final p = await SharedPreferences.getInstance();
    final host = p.getString(_kHost);
    final share = p.getString(_kShare);
    final old = p.getString(_kOldPass);
    if (old != null) {
      if (old.isNotEmpty) await _keep(old);
      await p.remove(_kOldPass);
    }
    if (host == null || share == null) return null;
    return SambaLogin(
      host: host,
      share: share,
      user: p.getString(_kUser) ?? '',
      password: await _password(),
      domain: p.getString(_kDomain) ?? '',
    );
  }

  /// Saves [login], so the tab reconnects on the next launch.
  Future<void> save(SambaLogin login) => _inTurn(() => _save(login));

  Future<void> _save(SambaLogin login) async {
    final p = await SharedPreferences.getInstance();
    await p.setString(_kHost, login.host);
    await p.setString(_kShare, login.share);
    await p.setString(_kUser, login.user);
    await p.setString(_kDomain, login.domain);
    if (login.password.isEmpty) {
      _sessionPassword = null;
      await _delete();
    } else {
      await _keep(login.password);
    }
  }

  /// Forgets the saved login, the password included.
  Future<void> clear() => _inTurn(_clear);

  Future<void> _clear() async {
    final p = await SharedPreferences.getInstance();
    for (final k in [_kHost, _kShare, _kUser, _kDomain, _kOldPass]) {
      await p.remove(k);
    }
    _sessionPassword = null;
    await _delete();
  }

  Future<void> _keep(String password) async {
    try {
      await _secrets.write(passwordKey, password).timeout(_timeout);
      _sessionPassword = null;
      keychainUnavailable.value = false;
    } catch (e) {
      _sessionPassword = password;
      _failed('saved for this session only', e);
    }
  }

  Future<String> _password() async {
    try {
      final stored = await _secrets.read(passwordKey).timeout(_timeout);
      return stored ?? _sessionPassword ?? '';
    } catch (e) {
      _failed('not read', e);
      return _sessionPassword ?? '';
    }
  }

  Future<void> _delete() async {
    try {
      await _secrets.delete(passwordKey).timeout(_timeout);
    } catch (e) {
      _failed('not deleted', e);
    }
  }

  void _failed(String what, Object error) {
    keychainUnavailable.value = true;
    StudioLog.write(
      'Samba: password $what, the system keychain failed: $error',
      level: LogLevel.warn,
    );
  }
}
