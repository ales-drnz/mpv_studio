import 'dart:math' as math;

import 'package:dart_smb2/dart_smb2.dart' show Smb2CancelToken;
import 'package:flutter/foundation.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart' show LogLevel, Media;

import '../../../studio/studio_log.dart';
import '../source_failure.dart';
import 'samba_login_store.dart';
import 'samba_share.dart';

/// Browsing a Samba share: the saved login and the sign in, the folder on
/// show, and what a tap on one of its files queues.
class SambaBrowser extends ChangeNotifier {
  SambaBrowser({
    required this.connector,
    required this.lister,
    required this.store,
  });

  final SambaConnector connector;
  final SambaShareLister lister;
  final SambaLoginStore store;

  /// How many files a tap queues, from the tapped one on.
  static const queueWindow = 200;

  SambaShare? _connection;
  SambaLogin? _login;
  bool _restoring = true;
  bool _connecting = false;
  String? _signInError;
  List<String>? _shares;
  String _path = '';
  List<SambaEntry>? _entries;
  Object? _listError;
  bool _listing = false;
  bool _disposed = false;

  /// Cancels the sign in, or the folder, being waited for.
  Smb2CancelToken? _waiting;

  /// A token for the next wait, which takes the place of the one before.
  Smb2CancelToken _wait() {
    _waiting?.cancel();
    return _waiting = Smb2CancelToken();
  }

  /// The login of the share open, null while signed out.
  SambaLogin? get login => _login;

  /// Whether the saved login is being tried, at launch.
  bool get restoring => _restoring;

  /// Whether a host is being asked for a share or for its list.
  bool get connecting => _connecting;

  /// Why the last sign in failed, for the form.
  String? get signInError => _signInError;

  /// The shares the host offers, once asked for: one tap opens one.
  List<String>? get shares => _shares;

  /// The folder shown, relative to the share root ('' for the root).
  String get path => _path;

  /// What the folder holds; null until it is read.
  List<SambaEntry>? get entries => _entries;

  /// Why the last folder could not be read.
  Object? get listError => _listError;

  /// Whether a folder is being read.
  bool get listing => _listing;

  /// Opens the share saved last. [onSaved] is given its login first, for
  /// the form to show should it fail.
  Future<void> restore(ValueChanged<SambaLogin> onSaved) async {
    SambaLogin? saved;
    try {
      saved = await store.load();
    } catch (e) {
      _warn('saved login unreadable', e);
    }
    if (_disposed) return;
    if (saved != null) {
      onSaved(saved);
      await _connect(saved, persist: false);
    }
    _set(() => _restoring = false);
  }

  /// Opens the share of [login]; without one named, asks the host which it
  /// has.
  Future<void> signIn(SambaLogin login) =>
      login.share.isEmpty ? _find(login) : _connect(login, persist: true);

  Future<void> _find(SambaLogin login) async {
    _set(() {
      _connecting = true;
      _signInError = null;
      _shares = null;
    });
    List<String>? found;
    String? error;
    try {
      found = await lister(login, _wait());
      if (found.isEmpty) error = '${login.host} shares no folder.';
    } catch (e) {
      error = describeFailure(classifySambaError(e), e, signingIn: true);
    }
    _set(() {
      _connecting = false;
      _shares = found;
      _signInError = error;
    });
  }

  Future<void> _connect(SambaLogin login, {required bool persist}) async {
    _set(() {
      _connecting = true;
      _signInError = null;
    });
    try {
      final share = await connector(login, _wait());
      if (persist) {
        try {
          await store.save(login);
        } catch (e) {
          _warn('login not saved', e);
        }
      }
      if (_disposed) {
        await share.disconnect();
        return;
      }
      _set(() {
        _connection = share;
        _login = login;
        _connecting = false;
      });
      await open('');
    } catch (e) {
      _set(() {
        _connecting = false;
        _signInError = describeFailure(
          classifySambaError(e),
          e,
          signingIn: true,
        );
      });
    }
  }

  /// Leaves the share and forgets its login.
  Future<void> disconnect() async {
    final share = _connection;
    _waiting?.cancel();
    _set(() {
      _connection = null;
      _login = null;
      _path = '';
      _entries = null;
      _listError = null;
    });
    // The login goes first: a dead connection (the usual reason to sign in
    // again) closes late or refuses to, and by then another may be saved.
    try {
      await store.clear();
    } catch (e) {
      _warn('saved login not cleared', e);
    }
    try {
      await share?.disconnect();
    } catch (e) {
      _warn('disconnect failed', e);
    }
  }

  /// Counts [open] calls, so only the latest listing is shown.
  int _listRequest = 0;

  /// Lists [path] and shows it, unless another folder was opened (or the
  /// share left) while it loaded.
  Future<void> open(String path) async {
    final share = _connection;
    if (share == null) return;
    final request = ++_listRequest;
    bool stale() => request != _listRequest || share != _connection;
    _set(() {
      _listing = true;
      _listError = null;
    });
    try {
      final entries = sortSambaEntries(await share.list(path, _wait()));
      if (stale()) return;
      _set(() {
        _path = path;
        _entries = entries;
        _listing = false;
      });
    } catch (e) {
      if (stale()) return;
      // Where it failed: tried again from there, or left by going up.
      _set(() {
        _path = path;
        _entries = null;
        _listing = false;
        _listError = e;
      });
    }
  }

  void up() {
    if (_path.isNotEmpty) open(parentSambaPath(_path));
  }

  /// The files of the folder from [tapped] on, at most [queueWindow], as
  /// queue entries; empty when it is not one of them.
  List<Media> queueFrom(SambaEntry tapped) {
    final login = _login;
    if (login == null) return const [];
    final files = [
      for (final e in _entries ?? const <SambaEntry>[])
        if (!e.isDirectory) e,
    ];
    final start = files.indexOf(tapped);
    if (start < 0) return const [];
    final end = math.min(start + queueWindow, files.length);
    return [
      for (final f in files.sublist(start, end))
        sambaMedia(login, _path, f.name),
    ];
  }

  /// The connections rest with the app in the background.
  void rest() => _connection?.rest();

  /// Checks them, before the next folder is asked for.
  Future<void> wake() async {
    try {
      await _connection?.wake();
    } on Object catch (e) {
      _warn('check failed', e);
    }
  }

  void _set(VoidCallback change) {
    if (_disposed) return;
    change();
    notifyListeners();
  }

  static void _warn(String what, Object error) =>
      StudioLog.write('Samba: $what: $error', level: LogLevel.warn);

  @override
  void dispose() {
    _disposed = true;
    _waiting?.cancel();
    _connection?.disconnect().catchError((Object e) {
      _warn('disconnect failed', e);
    });
    super.dispose();
  }
}
