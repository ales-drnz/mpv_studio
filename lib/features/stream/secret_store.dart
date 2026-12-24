import 'dart:io' show Platform;

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Key and value secrets, kept by the system: the small surface of the
/// keychain the app uses, so tests can stand in for it.
abstract interface class SecretStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

/// The system keychain through `flutter_secure_storage`: the Keychain on
/// iOS and macOS, the Android Keystore, the Windows credential store and
/// the Secret Service (libsecret) on Linux.
class KeychainSecretStore implements SecretStore {
  KeychainSecretStore()
    : _storage = FlutterSecureStorage(
        // The legacy macOS keychain needs no keychain-access-groups
        // entitlement, so the existing signing setup keeps working.
        mOptions: Platform.isMacOS
            ? const MacOsOptions(usesDataProtectionKeychain: false)
            : MacOsOptions.defaultOptions,
      );

  final FlutterSecureStorage _storage;

  @override
  Future<String?> read(String key) => _storage.read(key: key);

  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);

  @override
  Future<void> delete(String key) => _storage.delete(key: key);
}
