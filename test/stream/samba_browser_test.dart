import 'dart:async';
import 'dart:io';

import 'package:dart_smb2/dart_smb2.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_studio/features/stream/samba/samba_browser.dart';
import 'package:mpv_studio/features/stream/samba/samba_folder.dart';
import 'package:mpv_studio/features/stream/samba/samba_login_store.dart';
import 'package:mpv_studio/features/stream/samba/samba_share.dart';
import 'package:mpv_studio/features/stream/samba/samba_sign_in.dart';

import 'stream_fakes.dart';

/// A store in memory that can fail.
class _Store extends SambaLoginStore {
  _Store([this.saved]) : super(secrets: FakeSecretStore());

  SambaLogin? saved;
  bool failing = false;

  void _check() {
    if (failing) throw Exception('locked');
  }

  @override
  Future<SambaLogin?> load() async {
    _check();
    return saved;
  }

  @override
  Future<void> save(SambaLogin login) async {
    _check();
    saved = login;
  }

  @override
  Future<void> clear() async {
    _check();
    saved = null;
  }
}

/// A share whose folders can stop opening; [tried] is what was asked for.
class _FailingShare extends FakeShare {
  _FailingShare(super.tree, this.tried);

  final List<String> tried;
  bool failing = false;

  @override
  Future<List<SambaEntry>> list(String path, Smb2CancelToken cancel) {
    tried.add(path);
    return failing
        ? Future.error(Exception('denied'))
        : super.list(path, cancel);
  }
}

/// A Samba share without a widget: the sign in, the folders, the queue.
void main() {
  const login = SambaLogin(host: 'nas', share: 'Music');
  final tree = {
    '': const [
      SambaEntry(name: 'b.flac', isDirectory: false),
      SambaEntry(name: 'Jazz', isDirectory: true),
      SambaEntry(name: 'notes.txt', isDirectory: false),
      SambaEntry(name: 'a.mp3', isDirectory: false),
    ],
    'Jazz': [
      for (var i = 0; i < 300; i++)
        SambaEntry(name: '${'$i'.padLeft(3, '0')}.flac', isDirectory: false),
    ],
  };

  SambaBrowser on(
    FakeShare share, {
    _Store? store,
    SambaConnector? connector,
    List<String> shares = const [],
  }) => SambaBrowser(
    connector: connector ?? (_, _) async => share,
    lister: (_, _) async => shares,
    store: store ?? _Store(),
  );

  test('nothing saved goes to the sign in', () async {
    final b = on(FakeShare(tree));
    addTearDown(b.dispose);
    expect(b.restoring, isTrue);
    await b.restore((_) => fail('no login to show'));
    expect(b.restoring, isFalse);
    expect(b.login, isNull);
  });

  test('a saved login opens its share, folders first', () async {
    final b = on(FakeShare(tree), store: _Store(login));
    addTearDown(b.dispose);
    SambaLogin? shown;
    await b.restore((saved) => shown = saved);
    expect(shown, login);
    expect(b.login, login);
    expect([for (final e in b.entries!) e.name], ['Jazz', 'a.mp3', 'b.flac']);
  });

  test('an unreadable store is a sign in, not a failure', () async {
    final b = on(FakeShare(tree), store: _Store()..failing = true);
    addTearDown(b.dispose);
    await b.restore((_) {});
    expect(b.restoring, isFalse);
    expect(b.signInError, isNull);
  });

  test('a share that opens is saved, one that does not is not', () async {
    final store = _Store();
    final failing = on(
      FakeShare(tree),
      store: store,
      connector: (_, _) async => throw Exception('host down'),
    );
    addTearDown(failing.dispose);
    await failing.signIn(login);
    expect(failing.signInError, isNotNull);
    expect(failing.connecting, isFalse);
    expect(store.saved, isNull);

    final b = on(FakeShare(tree), store: store);
    addTearDown(b.dispose);
    await b.signIn(login);
    expect(store.saved, login);
  });

  test('without a share the host is asked for its own', () async {
    const host = SambaLogin(host: 'nas', share: '');
    final b = on(FakeShare(tree), shares: ['Films', 'Music']);
    addTearDown(b.dispose);
    await b.signIn(host);
    expect(b.shares, ['Films', 'Music']);
    expect(b.login, isNull);

    final none = on(FakeShare(tree));
    addTearDown(none.dispose);
    await none.signIn(host);
    expect(none.signInError, 'nas shares no folder.');
  });

  test('up goes to the folder above, and stops at the root', () async {
    final share = FakeShare({...tree, 'Jazz/Live': const []});
    final b = on(share);
    addTearDown(b.dispose);
    await b.signIn(login);
    await b.open('Jazz/Live');
    b.up();
    await pumpEventQueue();
    expect(b.path, 'Jazz');
    b.up();
    await pumpEventQueue();
    expect(b.path, '');
    b.up();
    expect(b.listing, isFalse);
  });

  test('a folder that cannot be read is the one tried again', () async {
    final tried = <String>[];
    final share = _FailingShare(tree, tried);
    final b = on(share);
    addTearDown(b.dispose);
    await b.signIn(login);
    share.failing = true;
    await b.open('Jazz');
    expect(b.listError, isNotNull);
    expect(b.path, 'Jazz');
    expect(b.entries, isNull);

    share.failing = false;
    await b.open(b.path);
    expect(tried, ['', 'Jazz', 'Jazz']);
    expect(b.listError, isNull);
    expect(b.entries, hasLength(300));
  });

  test('up leaves a folder that cannot be read', () async {
    final share = _FailingShare(tree, []);
    final b = on(share);
    addTearDown(b.dispose);
    await b.signIn(login);
    share.failing = true;
    await b.open('Jazz');
    share.failing = false;
    b.up();
    await pumpEventQueue();
    expect(b.path, '');
    expect(b.listError, isNull);
    expect(b.entries, hasLength(3));
  });

  test('a folder that comes after the share was left is dropped', () async {
    final share = FakeShare(tree);
    final b = on(share);
    addTearDown(b.dispose);
    await b.signIn(login);
    final slow = share.gates['Jazz'] = Completer<void>();
    final opening = b.open('Jazz');
    await b.disconnect();
    slow.complete();
    await opening;
    expect(b.path, '');
    expect(b.entries, isNull);
  });

  test('a tap queues the files of the folder and starts at its own', () async {
    final b = on(FakeShare(tree));
    addTearDown(b.dispose);
    await b.signIn(login);
    expect(b.queueFrom(b.entries!.first).files, isEmpty, reason: 'a folder');
    final (:files, :index) = b.queueFrom(b.entries!.last);
    expect(files[index].uri, 'smb2://nas/Music/b.flac');
    await b.open('Jazz');
    final jazz = b.queueFrom(b.entries![290]);
    expect(jazz.files, hasLength(300));
    expect(jazz.index, 290);
  });

  test('a share that opens after dispose is closed again', () async {
    final share = FakeShare(tree);
    final opened = Completer<SambaShare>();
    final b = on(share, connector: (_, _) => opened.future);
    final signing = b.signIn(login);
    b.dispose();
    opened.complete(share);
    await signing;
    expect(share.disconnected, isTrue);
  });

  test('leaving a slow folder cancels its listing', () async {
    final share = FakeShare({...tree, 'Rock': const []});
    final b = on(share);
    await b.signIn(login);
    share.gates['Jazz'] = Completer<void>();
    unawaited(b.open('Jazz'));
    expect(share.cancels['Jazz']!.isCancelled, isFalse);
    await b.open('Rock');
    expect(share.cancels['Jazz']!.isCancelled, isTrue);
    expect(share.cancels['Rock']!.isCancelled, isFalse);

    unawaited(b.open('Jazz'));
    b.dispose();
    expect(share.cancels['Jazz']!.isCancelled, isTrue);
  });

  test('leaving the page cancels a sign in', () async {
    Smb2CancelToken? token;
    final b = on(
      FakeShare(tree),
      connector: (_, cancel) async {
        token = cancel;
        await cancel.whenCancelled;
        throw const Smb2Exception('Cancelled', type: Smb2ErrorType.cancelled);
      },
    );
    final signing = b.signIn(login);
    b.dispose();
    await signing;
    expect(token!.isCancelled, isTrue);
  });

  test('a share is browsed over one connection, dropped on cancel', () async {
    final host = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(host.close);
    final lines = <Socket>[];
    host.listen(lines.add);
    final cancel = Smb2CancelToken();
    final connecting = connectSmb2(
      SambaLogin(host: '127.0.0.1:${host.port}', share: 'Music'),
      cancel,
    );
    final failed = expectLater(
      connecting,
      throwsA(
        isA<Smb2Exception>().having((e) => e.isCancelled, 'cancelled', isTrue),
      ),
    );
    // The host never answers: long enough for every connection to come.
    await Future<void>.delayed(const Duration(seconds: 2));
    expect(lines, hasLength(1));
    cancel.cancel();
    await failed.timeout(const Duration(seconds: 2));
  });

  test('hidden and system files are left out', () {
    bool shown(String name, {bool folder = false, int attributes = 0}) =>
        showsSambaEntry(
          Smb2DirEntry(
            name: name,
            stat: Smb2Stat(
              type: folder ? Smb2FileType.directory : Smb2FileType.file,
              size: 1,
              modified: DateTime(2026),
              created: DateTime(2026),
              accessed: DateTime(2026),
              changed: DateTime(2026),
              attributes: attributes,
            ),
          ),
        );
    expect(shown('song.flac', attributes: 0x20), isTrue);
    expect(shown('._song.flac'), isFalse);
    expect(shown('song.flac', attributes: 0x2), isFalse);
    expect(shown('song.flac', attributes: 0x4), isFalse);
    expect(shown('Jazz', folder: true), isTrue);
    expect(shown('.Trashes', folder: true), isFalse);
    expect(shown(r'$RECYCLE.BIN', folder: true, attributes: 0x6), isFalse);
    // A Windows folder with an icon of its own.
    expect(shown('Jazz', folder: true, attributes: 0x4), isTrue);
  });

  test('the fields trim all but the password', () {
    final f = SambaFields();
    addTearDown(f.dispose);
    f.host.text = ' nas ';
    f.password.text = ' p w ';
    expect(f.login.host, 'nas');
    expect(f.login.password, ' p w ');
    f.login = login;
    expect(f.share.text, 'Music');
    expect(f.password.text, isEmpty);
  });

  test('file sizes are short', () {
    expect(formatFileSize(0), '');
    expect(formatFileSize(900), '900 B');
    expect(formatFileSize(4404019), '4.2 MB');
    expect(formatFileSize(25 * 1024 * 1024), '25 MB');
  });
}
