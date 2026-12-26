import 'package:dart_smb2/dart_smb2.dart';
import 'package:flutter/foundation.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../source_failure.dart';

/// What the Samba tab signs in with.
@immutable
class SambaLogin {
  const SambaLogin({
    required this.host,
    required this.share,
    this.user = '',
    this.password = '',
    this.domain = '',
  });

  final String host;
  final String share;
  final String user;
  final String password;
  final String domain;
}

/// One entry of a share folder.
@immutable
class SambaEntry {
  const SambaEntry({
    required this.name,
    required this.isDirectory,
    this.size = 0,
  });

  final String name;
  final bool isDirectory;

  /// The file size in bytes; 0 for folders.
  final int size;
}

/// A connected SMB2 or SMB3 share, reduced to what the tab needs.
abstract class SambaShare {
  /// The entries of [path] (relative to the share root, '' for the root),
  /// until [cancel].
  Future<List<SambaEntry>> list(String path, Smb2CancelToken cancel);

  /// Stops the checks of the idle connections, for an app that goes to the
  /// background.
  void rest();

  /// Checks the connections and restores the dead ones, for an app back in
  /// the foreground.
  Future<void> wake();

  Future<void> disconnect();
}

/// Opens a [SambaShare] for a login, until [cancel].
typedef SambaConnector =
    Future<SambaShare> Function(SambaLogin login, Smb2CancelToken cancel);

/// Lists the names of the shares a login's host offers; its own `share` is
/// not used.
typedef SambaShareLister =
    Future<List<String>> Function(SambaLogin login, Smb2CancelToken cancel);

/// How long a host may take to answer: a wrong address is given up long
/// before a slow request is.
const _connectTimeout = Duration(seconds: 8);

/// The folders the host shares, hidden and printer ones left out.
Future<List<String>> listSmb2Shares(
  SambaLogin login,
  Smb2CancelToken cancel,
) async => [
  for (final s in await Smb2Pool.listSharesOn(
    host: login.host,
    user: login.user.isEmpty ? null : login.user,
    password: login.user.isEmpty ? null : login.password,
    domain: login.domain.isEmpty ? null : login.domain,
    timeout: _connectTimeout,
    cancelToken: cancel,
  ))
    if (s.isDisk && !s.isHidden) s.name,
]..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));

/// The real share, through `dart_smb2`.
Future<SambaShare> connectSmb2(SambaLogin login, Smb2CancelToken cancel) async {
  final pool = await Smb2Pool.connect(
    host: login.host,
    share: login.share,
    // With a user, an empty password logs on as that user; without one,
    // the logon is anonymous.
    user: login.user.isEmpty ? null : login.user,
    password: login.user.isEmpty ? null : login.password,
    domain: login.domain.isEmpty ? null : login.domain,
    // Folders are read one at a time, and mpv plays over its own connection.
    workers: 1,
    connectTimeout: _connectTimeout,
    // A line that died while the computer slept is found and reopened.
    idleCheck: const Duration(seconds: 30),
    cancelToken: cancel,
  );
  return _Smb2Share(pool);
}

class _Smb2Share implements SambaShare {
  _Smb2Share(this._pool);

  final Smb2Pool _pool;

  @override
  Future<List<SambaEntry>> list(String path, Smb2CancelToken cancel) async => [
    for (final e in await _pool.listDirectory(path, cancelToken: cancel))
      if (showsSambaEntry(e))
        SambaEntry(name: e.name, isDirectory: e.isDirectory, size: e.size),
  ];

  @override
  void rest() => _pool.pauseChecks();

  @override
  Future<void> wake() async => _pool.checkConnections();

  @override
  Future<void> disconnect() => _pool.disconnect();
}

/// FILE_ATTRIBUTE_SYSTEM.
const _systemAttribute = 0x4;

/// Whether the browser shows [e]: a file or a folder that neither its name
/// (`._song.flac`, which macOS writes next to `song.flac`) nor the server
/// hides. Windows marks a folder with an icon of its own as a system one
/// too, so that alone hides only files.
@visibleForTesting
bool showsSambaEntry(Smb2DirEntry e) =>
    (e.isDirectory || e.isFile) &&
    !e.name.startsWith('.') &&
    !e.stat.isHidden &&
    (e.isDirectory || e.stat.attributes & _systemAttribute == 0);

/// The [FailureKind] of a Samba error.
FailureKind classifySambaError(Object error) {
  if (error is Smb2Exception) {
    if (error.type == Smb2ErrorType.auth ||
        error.type == Smb2ErrorType.accessDenied) {
      return FailureKind.auth;
    }
    if (error.isNetworkFailure) return FailureKind.network;
  }
  return commonFailureKind(error) ?? FailureKind.other;
}

/// Extensions mpv can decode that the browser lists as tracks.
const sambaAudioExtensions = {
  'flac', 'mp3', 'm4a', 'm4b', 'aac', 'ogg', 'oga', 'opus', 'wav', 'aif', //
  'aiff', 'alac', 'wma', 'ape', 'wv', 'mka', 'mp2', 'caf', 'dsf', 'dff',
  'mpc',
};

/// The lower-case extension of [name], '' when it has none.
String extensionOf(String name) {
  final dot = name.lastIndexOf('.');
  return dot < 0 ? '' : name.substring(dot + 1).toLowerCase();
}

/// [name] without its extension (a leading dot is part of the name).
String withoutExtension(String name) {
  final dot = name.lastIndexOf('.');
  return dot <= 0 ? name : name.substring(0, dot);
}

/// [name] inside the folder [base] ('' for the root).
String joinSambaPath(String base, String name) =>
    base.isEmpty ? name : '$base/$name';

/// The folder above [path]; '' above a top-level folder.
String parentSambaPath(String path) {
  final i = path.lastIndexOf('/');
  return i < 0 ? '' : path.substring(0, i);
}

/// The folders first, then the audio files, each sorted by name ignoring
/// case. Other files are left out.
List<SambaEntry> sortSambaEntries(Iterable<SambaEntry> entries) {
  int byName(SambaEntry a, SambaEntry b) =>
      a.name.toLowerCase().compareTo(b.name.toLowerCase());
  final dirs = entries.where((e) => e.isDirectory).toList()..sort(byName);
  final files =
      entries
          .where(
            (e) =>
                !e.isDirectory &&
                sambaAudioExtensions.contains(extensionOf(e.name)),
          )
          .toList()
        ..sort(byName);
  return [...dirs, ...files];
}

/// `smb2://[domain;]user:password@host/share/path`, percent-encoded.
///
/// The bundled libmpv's libsmb2 decodes the domain, user, password, share
/// and path, so spaces, accents and reserved characters (`#`, `?`, `&`) in
/// folder and file names survive. The host is left verbatim (an IP or a
/// host name); share and path are encoded per segment so the `/`
/// separators stay literal. Needs the libsmb2 path-decode patch of the
/// bundled libmpv: an older libmpv decodes only the password.
String sambaUrl(SambaLogin login, String filePath) {
  String enc(String s) => Uri.encodeComponent(s);
  String encPath(String p) =>
      p.split('/').where((s) => s.isNotEmpty).map(enc).join('/');
  final dom = login.domain.isEmpty ? '' : '${enc(login.domain)};';
  final auth = login.user.isEmpty
      ? ''
      : login.password.isEmpty
      ? '$dom${enc(login.user)}@'
      : '$dom${enc(login.user)}:${enc(login.password)}@';
  return 'smb2://$auth${login.host}/${encPath(login.share)}/'
      '${encPath(filePath)}';
}

/// [uri], an `smb2://` address with no login as a saved playlist holds it,
/// with the one of [login] when it is on the same host; null otherwise.
String? signSambaUrl(SambaLogin login, String uri) {
  const scheme = 'smb2://';
  final host = '${login.host}/';
  if (login.user.isEmpty ||
      !uri.startsWith(scheme) ||
      !uri
          .substring(scheme.length)
          .toLowerCase()
          .startsWith(host.toLowerCase())) {
    return null;
  }
  // The login as every address of the share has it.
  final signed = sambaUrl(login, '');
  return signed.substring(0, signed.lastIndexOf('@') + 1) +
      uri.substring(scheme.length);
}

/// The audio file [name] in the folder [path] of [login]'s share as a queue
/// entry, its title the file name and its album the folder.
Media sambaMedia(SambaLogin login, String path, String name) => Media(
  sambaUrl(login, joinSambaPath(path, name)),
  extras: {
    'title': withoutExtension(name),
    'album': path.isEmpty ? login.share : path.split('/').last,
  },
);
