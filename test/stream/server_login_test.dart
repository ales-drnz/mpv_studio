import 'dart:async';
import 'dart:convert';

import 'package:dart_jellyfin/dart_jellyfin.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mpv_studio/features/stream/jellyfin_server.dart';
import 'package:mpv_studio/features/stream/media_server.dart';
import 'package:mpv_studio/features/stream/samba/samba_browser.dart';
import 'package:mpv_studio/features/stream/samba/samba_login_store.dart';
import 'package:mpv_studio/features/stream/samba/samba_share.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'stream_fakes.dart';

/// Closes as a pool does on a dead line: late.
class _SlowShare extends FakeShare {
  _SlowShare(super.tree);
  final closed = Completer<void>();
  @override
  Future<void> disconnect() => closed.future;
}

/// A keychain that never answers.
class _Silent implements SecretStore {
  @override
  Future<void> delete(String key) => Completer<void>().future;
  @override
  Future<String?> read(String key) => Completer<String?>().future;
  @override
  Future<void> write(String key, String value) => Completer<void>().future;
}

ServerTrack _t(int i) => ServerTrack(
  id: 's$i',
  title: '$i',
  artist: '',
  album: '',
  duration: const Duration(minutes: 3),
);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  const login = SambaLogin(host: 'nas', share: 'Music', password: 'p');

  test('a share left on a dead line does not forget the next login', () async {
    final store = SambaLoginStore(secrets: FakeSecretStore());
    final shares = [_SlowShare(const {}), _SlowShare(const {})];
    var n = 0;
    final b = SambaBrowser(
      connector: (_, _) async => shares[n++],
      lister: (_, _) async => const [],
      store: store,
    );
    await b.signIn(login);
    final leaving = b.disconnect();
    expect(b.login, isNull); // the form shows
    await b.signIn(login);
    expect(b.login, isNotNull);
    shares[0].closed.complete();
    await leaving;
    expect((await store.load())?.host, 'nas');
  });

  testWidgets('a keychain that never answers does not hold the share', (
    t,
  ) async {
    SharedPreferences.setMockInitialValues({
      'samba.host': 'nas',
      'samba.share': 'Music',
    });
    final b = SambaBrowser(
      connector: (_, _) async => FakeShare(const {}),
      lister: (_, _) async => const [],
      store: SambaLoginStore(secrets: _Silent()),
    );
    unawaited(b.restore((_) {}));
    await t.pump(const Duration(minutes: 5));
    expect(b.restoring, isFalse);
  });

  group('Jellyfin reports the session the entry plays', () {
    late List<Map<String, Object?>> bodies;
    late JellyfinServer server;
    setUp(() {
      bodies = [];
      server = JellyfinServer.withClient(
        JellyfinClient(
          baseUrl: 'http://jf.test:8096',
          credentials: const JellyfinCredentials(
            client: 'x',
            device: 'x',
            deviceId: 'x',
            version: '1',
          ),
          httpClient: MockClient((r) async {
            bodies.add(jsonDecode(r.body) as Map<String, Object?>);
            return http.Response('', 204);
          }),
        )..setSession(token: 't', userId: 'u'),
      );
    });

    Future<void> check(String url) async {
      final session = Uri.parse(url).queryParametersAll.entries
          .firstWhere((e) => e.key.toLowerCase() == 'playsessionid')
          .value
          .single;
      await server.reportStart('s0', duration: const Duration(minutes: 3));
      await server.reportStopped(
        's0',
        position: Duration.zero,
        duration: const Duration(minutes: 3),
      );
      expect(bodies.first['PlayMethod'], 'Transcode');
      expect(bodies.last['PlaySessionId'], session);
    }

    test('after 200 more were queued', () async {
      final url = server.streamUrl(_t(0), const StreamOptions());
      server.playing('s0', url);
      for (var i = 1; i <= 200; i++) {
        server.streamUrl(_t(i), const StreamOptions());
      }
      await check(url);
    });

    test('after the same track was queued again', () async {
      final url = server.streamUrl(_t(0), const StreamOptions());
      server.playing('s0', url);
      server.streamUrl(_t(0), const StreamOptions());
      await check(url);
    });
  });
}
