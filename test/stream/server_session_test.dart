import 'dart:async';
import 'dart:convert';

import 'package:dart_jellyfin/dart_jellyfin.dart';
import 'package:dart_plex/dart_plex.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart' show Media;
import 'package:mpv_studio/features/stream/device_identity.dart';
import 'package:mpv_studio/features/stream/jellyfin_server.dart';
import 'package:mpv_studio/features/stream/library/track_rows.dart';
import 'package:mpv_studio/features/stream/media_server.dart';
import 'package:mpv_studio/features/stream/plex_server.dart';
import 'package:mpv_studio/features/stream/server_loudness.dart';
import 'package:mpv_studio/features/stream/server_token_store.dart';
import 'package:mpv_studio/studio/app_info.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'stream_fakes.dart';

/// A keychain that takes a secret and loses it.
class _ForgetfulStore extends FakeSecretStore {
  @override
  Future<void> write(String key, String value) async {}
}

const _track = ServerTrack(
  id: 's1',
  title: 'Song',
  artist: 'Band',
  album: 'Record',
  duration: Duration(seconds: 200),
);

/// The session with a server: its token, its reports, its end.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late List<http.Request> requests;

  /// Every request waits for it when set.
  Completer<void>? gate;
  Object? answer;

  setUp(() {
    requests = [];
    gate = null;
    answer = null;
    SharedPreferences.setMockInitialValues({});
  });

  MockClient http_() => MockClient((request) async {
    requests.add(request);
    await gate?.future;
    return http.Response(
      jsonEncode(answer ?? const {}),
      200,
      headers: {'content-type': 'application/json'},
    );
  });

  JellyfinServer jellyfin(JellyfinClient client) => JellyfinServer.withClient(
    client,
    tokens: ServerTokenStore(secrets: FakeSecretStore()),
  );

  JellyfinClient jellyfinClient() => JellyfinClient(
    baseUrl: 'http://jf.test:8096',
    credentials: const JellyfinCredentials(
      client: 'MPV Studio',
      device: 'test',
      deviceId: 'test-device',
      version: '1',
    ),
    httpClient: http_(),
  )..setSession(token: 'token', userId: 'user');

  PlexClient plexClient() =>
      PlexClient(
          credentials: const PlexCredentials(
            clientIdentifier: 'test-client',
            product: 'MPV Studio',
            version: '1',
            device: 'test',
            deviceName: 'test',
            platform: 'Generic',
          ),
          httpClient: http_(),
        )
        ..setToken('token')
        ..connect('http://plex.test:32400', accessToken: 'token');

  test('the servers are told the version of the app', () {
    expect(DeviceIdentity.version, appVersion);
  });

  test('Jellyfin is told whether a track is transcoded', () async {
    final server = jellyfin(jellyfinClient());
    Future<Set<Object?>> methods(StreamOptions options) async {
      requests.clear();
      server.streamUrl(_track, options);
      await server.reportStart('s1', duration: _track.duration);
      await server.reportProgress(
        's1',
        position: Duration.zero,
        duration: _track.duration,
        paused: false,
      );
      expect(requests, hasLength(2));
      return {
        for (final r in requests) (jsonDecode(r.body) as Map)['PlayMethod'],
      };
    }

    expect(await methods(const StreamOptions()), {'Transcode'});
    // Played again from the queue, after its stop.
    await server.reportStopped(
      's1',
      position: Duration.zero,
      duration: _track.duration,
    );
    requests.clear();
    await server.reportStart('s1', duration: _track.duration);
    expect(
      (jsonDecode(requests.single.body) as Map)['PlayMethod'],
      'Transcode',
    );
    expect(await methods(const StreamOptions(mode: PlaybackMode.direct)), {
      'DirectPlay',
    });
  });

  test('Jellyfin gets one report at a time, in order', () async {
    final server = jellyfin(jellyfinClient());
    gate = Completer<void>();
    final all = [
      server.reportStart(
        's1',
        duration: _track.duration,
        position: const Duration(seconds: 90),
      ),
      server.reportProgress(
        's1',
        position: const Duration(seconds: 100),
        duration: _track.duration,
        paused: true,
      ),
      server.reportStopped(
        's1',
        position: const Duration(seconds: 101),
        duration: _track.duration,
      ),
      server.reportStart('s2', duration: _track.duration),
    ];
    await pumpEventQueue();
    expect(requests, hasLength(1));
    expect(jsonDecode(requests.single.body)['PositionTicks'], 900000000);
    gate!.complete();
    await Future.wait(all);
    expect(
      [for (final r in requests) r.url.path],
      [
        '/Sessions/Playing',
        '/Sessions/Playing/Progress',
        '/Sessions/Playing/Stopped',
        '/Sessions/Playing',
      ],
    );
  });

  test('a server that does not answer does not pile up reports', () async {
    final server = jellyfin(jellyfinClient());
    gate = Completer<void>();
    final all = [
      for (var i = 0; i < 50; i++)
        server.reportProgress(
          's1',
          position: Duration(seconds: i),
          duration: _track.duration,
          paused: false,
        ),
      server.reportStopped(
        's1',
        position: const Duration(seconds: 50),
        duration: _track.duration,
      ),
    ];
    gate!.complete();
    await Future.wait(all);
    expect(requests, hasLength(3));
    expect(requests.last.url.path, '/Sessions/Playing/Stopped');
  });

  test('a Jellyfin cover is the track\'s, or its album\'s', () async {
    answer = {
      'Items': [
        {
          'Id': 'own',
          'Name': 'Own',
          'ImageTags': {'Primary': 't1'},
        },
        {
          'Id': 'album',
          'Name': 'Album',
          'AlbumId': 'a1',
          'AlbumPrimaryImageTag': 't2',
        },
        {'Id': 'none', 'Name': 'None'},
      ],
      'TotalRecordCount': 3,
    };
    final page = await jellyfin(
      jellyfinClient(),
    ).fetchTracks(startIndex: 0, pageSize: 10);
    final [own, album, none] = [
      for (final t in page.items)
        t.artUrl == null ? null : Uri.parse(t.artUrl!),
    ];
    expect(own!.path, '/Items/own/Images/Primary');
    expect(own.queryParameters['tag'], 't1');
    expect(album!.path, '/Items/a1/Images/Primary');
    expect(none, isNull);
    // The queue keeps the address: no login in it.
    expect('$own$album'.toLowerCase(), isNot(contains('apikey')));
  });

  test('a user without the right is not asked to sign in again', () {
    final server = jellyfin(jellyfinClient());
    FailureKind of(int status) => server.classify(
      JellyfinException('', type: JellyfinErrorType.auth, statusCode: status),
    );
    expect(of(401), FailureKind.auth);
    expect(of(403), FailureKind.forbidden);
  });

  test('a queue entry says how long a server\'s track is', () {
    final media = serverMedia(
      jellyfin(jellyfinClient()),
      _track,
      const StreamOptions(),
      isFavorite: false,
    );
    expect(media.waveformDurationHint, _track.duration);
  });

  test('a Jellyfin list tells how loud its tracks are', () async {
    answer = {
      'Items': [
        {'Id': 'loud', 'Name': 'Loud', 'NormalizationGain': -8.0},
      ],
      'TotalRecordCount': 1,
    };
    final server = jellyfin(jellyfinClient());
    await server.fetchTracks(startIndex: 0, pageSize: 10);
    expect(
      ServerLoudnessStore.shared
          .of(
            const Media('', extras: {'server': 'jellyfin', 'serverId': 'loud'}),
          )
          ?.integrated,
      -10,
    );
  });

  group('signing out', () {
    test('ends the Jellyfin session, without waiting for it', () async {
      gate = Completer<void>();
      final client = jellyfinClient();
      final server = jellyfin(client);
      await server.logout().timeout(const Duration(seconds: 1));
      expect(server.isConnected, isFalse);
      await pumpEventQueue();
      expect(requests.single.url.path, '/Sessions/Logout');
      expect(requests.single.headers.toString(), contains('token'));
      gate!.complete();
      await pumpEventQueue();
      await expectLater(client.system.publicInfo(), throwsA(_closed));
    });

    test('ends the token at plex.tv and closes the client', () async {
      await DeviceIdentity.resolve();
      final client = plexClient();
      final server = PlexServer.withClient(
        client,
        '7',
        tokens: ServerTokenStore(secrets: FakeSecretStore()),
      );
      await server.logout();
      await pumpEventQueue();
      final out = requests.single;
      expect(out.method, 'DELETE');
      expect(
        out.url.toString(),
        startsWith('https://plex.tv/api/v2/users/signout'),
      );
      await expectLater(client.server.identity(), throwsA(_closed));
    });

    test('works offline', () async {
      final client = JellyfinClient(
        baseUrl: 'http://jf.test:8096',
        credentials: const JellyfinCredentials(
          client: 'MPV Studio',
          device: 'test',
          deviceId: 'test-device',
          version: '1',
        ),
        httpClient: MockClient(
          (r) async => throw http.ClientException('offline', r.url),
        ),
      )..setSession(token: 'token', userId: 'user');
      final secrets = FakeSecretStore()..values['jellyfin.token'] = 'token';
      final server = JellyfinServer.withClient(
        client,
        tokens: ServerTokenStore(secrets: secrets),
      );
      await server.logout();
      await pumpEventQueue();
      expect(server.isConnected, isFalse);
      expect(secrets.values, isEmpty);
    });
  });

  group('the token', () {
    const key = 'plex.token';
    Future<String?> plain() async =>
        (await SharedPreferences.getInstance()).getString(key);

    test('moves to the keychain, and signs nobody out', () async {
      SharedPreferences.setMockInitialValues({
        'jellyfin.base': 'http://jf.test:8096',
        'jellyfin.userId': 'user',
        'jellyfin.token': 'jf-token',
        'plex.base': 'http://plex.test:32400',
        'plex.section': '7',
        key: 'px-token',
      });
      final secrets = FakeSecretStore();
      for (var launch = 0; launch < 2; launch++) {
        final tokens = ServerTokenStore(secrets: secrets);
        expect(await JellyfinServer(tokens: tokens).tryRestore(), isTrue);
        final plex = PlexServer(tokens: tokens);
        expect(await plex.tryRestore(), isTrue);
        expect(plex.isConnected, isTrue);
        expect(secrets.values, {'jellyfin.token': 'jf-token', key: 'px-token'});
        expect(await plain(), isNull);
      }
    });

    test('stays where it was without a keychain that works', () async {
      for (final secrets in [
        null,
        FakeSecretStore(failing: true),
        _ForgetfulStore(),
      ]) {
        SharedPreferences.setMockInitialValues({key: 'old'});
        final store = ServerTokenStore(secrets: secrets);
        expect(await store.read(key), 'old');
        expect(await plain(), 'old');
        await store.write(key, 'new');
        expect(await ServerTokenStore(secrets: secrets).read(key), 'new');
        await store.delete(key);
        expect(await store.read(key), isNull);
      }
    });

    test('a sign in while the keychain failed wins over its old one', () async {
      final secrets = FakeSecretStore();
      final store = ServerTokenStore(secrets: secrets);
      await store.write(key, 'old');
      expect(await plain(), isNull);
      secrets.failing = true;
      await store.write(key, 'new');
      secrets.failing = false;
      expect(await store.read(key), 'new');
      expect(secrets.values[key], 'new');
      expect(await plain(), isNull);
    });
  });
}

/// The failure of a request through a closed client.
final _closed = predicate<Object>(
  (e) => '$e'.contains('close() has been called'),
  'says the client is closed',
);
