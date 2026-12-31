import 'dart:async';
import 'dart:convert';

import 'package:dart_plex/dart_plex.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/features/stream/media_server.dart';
import 'package:mpv_studio/features/stream/plex_transcode_session_manager.dart';
import 'package:mpv_studio/features/stream/server_loudness.dart';

/// Answers every `/decision` with a playable code and counts the calls.
class _FakePlex {
  int decisions = 0;

  /// The sessions stopped and pinged, in order.
  final stopped = <String?>[], pinged = <String?>[];

  /// Whether the server cannot be reached at all.
  bool away = false;

  /// The decisions wait for it when set.
  Completer<void>? gate;

  /// What `/library/metadata/<id>` answers; offline when null.
  Map<String, Object?>? item;

  late final client = MockClient((request) async {
    final path = request.url.path;
    if (away) throw http.ClientException('offline', request.url);
    if (path.endsWith('/universal/stop')) {
      stopped.add(request.url.queryParameters['session']);
      return http.Response('', 200);
    }
    if (path.endsWith('/universal/ping')) {
      pinged.add(request.url.queryParameters['session']);
      return http.Response('', 200);
    }
    if (path.startsWith('/library/metadata/') && item != null) {
      return http.Response(
        jsonEncode({
          'MediaContainer': {
            'Metadata': [item],
          },
        }),
        200,
        headers: {'content-type': 'application/json'},
      );
    }
    if (request.url.path.contains('/transcode/universal/decision')) {
      decisions++;
      await gate?.future;
      return http.Response(
        jsonEncode({
          'MediaContainer': {'generalDecisionCode': 1001},
        }),
        200,
        headers: {'content-type': 'application/json'},
      );
    }
    throw http.ClientException('offline', request.url);
  });
}

SourceResolveRequest _request(String uri, {bool isRetry = false}) =>
    SourceResolveRequest(media: Media(uri), uri: uri, isRetry: isRetry);

String? _session(String url) => Uri.parse(url).queryParameters['session'];

void main() {
  late _FakePlex fake;
  late PlexTranscodeSessionManager manager;
  late PlexClient client;

  setUp(() {
    fake = _FakePlex();
    client = PlexClient(
      credentials: const PlexCredentials(
        clientIdentifier: 'test-client',
        product: 'MPV Studio',
        version: '0.3.0',
        device: 'test',
        deviceName: 'test',
        platform: 'Generic',
      ),
      httpClient: fake.client,
    );
    client.setToken('token');
    client.connect('http://plex.test:32400', accessToken: 'token');
    manager = PlexTranscodeSessionManager(client);
  });

  tearDown(() => manager.dispose());

  test('leaves entries that are not Plex markers alone', () async {
    expect(
      await manager.resolveSource(_request('https://example.com/a.mp3')),
      isNull,
    );
    expect(
      await manager.resolveSource(_request('plex-transcode://unknown')),
      isNull,
    );
    expect(fake.decisions, 0);
  });

  test('resolves a marker once and reuses the URL on a re-open', () async {
    final marker = manager.register(ratingKey: '42', codec: 'aac');
    final first = await manager.resolveSource(_request(marker));
    expect(first, contains('/music/:/transcode/universal/start.mpd'));
    final again = await manager.resolveSource(_request(marker));
    expect(again, first);
    expect(fake.decisions, 1);
  });

  test('a retry opens a fresh session with a new URL', () async {
    final marker = manager.register(ratingKey: '42', codec: 'aac');
    final first = (await manager.resolveSource(_request(marker)))!;
    // On a retry the entry is still the marker; the uri is the failed URL.
    final retry = (await manager.resolveSource(
      SourceResolveRequest(media: Media(marker), uri: first, isRetry: true),
    ))!;
    expect(retry, isNot(first));
    expect(_session(retry), isNot(_session(first)));
    expect(fake.decisions, 2);
  });

  test(
    'direct play falls back to a transcode when the part is unknown',
    () async {
      fake.item = {'ratingKey': '42', 'type': 'track', 'title': 'No part'};
      final marker = manager.register(
        ratingKey: '42',
        codec: 'aac',
        transcode: false,
      );
      final url = await manager.resolveSource(_request(marker));
      expect(url, contains('/music/:/transcode/universal/start.m3u8'));
      expect(url, contains('path=%2Flibrary%2Fmetadata%2F42'));
      expect(marker, endsWith(_session(url!)!));
      expect(fake.decisions, 1);
    },
  );

  test('without a network the player is told to wait for it', () async {
    for (final transcode in [true, false]) {
      final marker = manager.register(
        ratingKey: '42',
        codec: 'aac',
        bitrateKbps: 128,
        transcode: transcode,
      );
      fake
        ..away = true
        ..item = _item();
      await expectLater(
        manager.resolveSource(_request(marker)),
        throwsA(isA<TimeoutException>()),
      );
      // Then what was asked for, and not what was at hand meanwhile.
      fake.away = false;
      final url = await manager.resolveSource(_request(marker));
      expect(url, contains(transcode ? '/start.mpd' : '/library/parts/'));
    }
  });

  test('a marker from an earlier manager resolves from its extras', () async {
    // The in-app player restart builds a new Plex server and session
    // manager, while the restored queue keeps the old markers.
    final marker = manager.register(ratingKey: '42', codec: 'mp3');
    final entry = Media(
      marker,
      extras: {
        PlexTranscodeSessionManager.extrasKey:
            PlexTranscodeSessionManager.sessionExtras(
              ratingKey: '42',
              codec: 'mp3',
              bitrateKbps: 128,
              protocol: 'hls',
              container: 'mpegts',
            ),
      },
    );
    final fresh = PlexTranscodeSessionManager(client);
    addTearDown(fresh.dispose);
    final url = await fresh.resolveSource(
      SourceResolveRequest(media: entry, uri: marker, isRetry: false),
    );
    expect(url, contains('/music/:/transcode/universal/start.m3u8'));
    // Where the server reads them.
    final profile = Uri.parse(
      url!,
    ).queryParameters['X-Plex-Client-Profile-Extra'];
    expect(profile, contains('container=mpegts&audioCodec=mp3'));
    expect(profile, contains('name=audio.bitrate&value=128'));
    expect(fake.decisions, 1);

    // Without the extras there is nothing to rebuild.
    final bare = manager.register(ratingKey: '7', codec: 'aac');
    expect(await fresh.resolveSource(_request(bare)), isNull);
  });

  group('sessions are stopped', () {
    Future<(String, String)> opened(String key) async {
      final marker = manager.register(ratingKey: key, codec: 'aac');
      final url = await manager.resolveSource(_request(marker));
      return (marker, _session(url!)!);
    }

    test('when the queue leaves their entry, and not before', () async {
      final (a, sa) = await opened('1');
      // Opened early, before the queue names it as the next.
      final (b, sb) = await opened('2');
      manager.keepEntries([Media(a)]);
      expect(fake.stopped, isEmpty);
      manager.keepEntries([Media(a), Media(b)]);
      expect(fake.stopped, isEmpty);
      manager.keepEntries([Media(b)]);
      await pumpEventQueue();
      expect(fake.stopped, [sa]);

      // Back to the first: it opens under a session of its own.
      final again = await manager.resolveSource(_request(a));
      expect(_session(again!), isNot(sa));
      expect(fake.stopped, [sa]);

      manager.keepEntries(const []);
      await pumpEventQueue();
      expect(fake.stopped, unorderedEquals([sa, sb, _session(again)]));
    });

    test('when it opened early and another entry plays instead', () async {
      final (a, sa) = await opened('1');
      final (b, sb) = await opened('2');
      manager.keepEntries([Media(a), Media(b)]);
      final (c, _) = await opened('3');
      manager.keepEntries([Media(c)]);
      await pumpEventQueue();
      expect(fake.stopped, unorderedEquals([sa, sb]));
    });

    test('when it is renewed', () async {
      final (a, sa) = await opened('1');
      await manager.resolveSource(_request(a, isRetry: true));
      await pumpEventQueue();
      expect(fake.stopped, [sa]);
    });

    test('when it was left while the server was starting it', () async {
      fake.gate = Completer<void>();
      final marker = manager.register(ratingKey: '1', codec: 'aac');
      final opening = manager.resolveSource(_request(marker));
      await pumpEventQueue();
      manager.keepEntries(const []);
      await pumpEventQueue();
      expect(fake.stopped, hasLength(1));
      fake.gate!.complete();
      final session = _session((await opening)!);
      await pumpEventQueue();
      expect(fake.stopped, [session, session]);
    });

    test('at the end, and a direct play has none to stop', () async {
      final (_, sa) = await opened('1');
      fake.item = _item();
      final direct = manager.register(
        ratingKey: '2',
        codec: 'aac',
        transcode: false,
      );
      await manager.resolveSource(_request(direct));
      await manager.dispose();
      expect(fake.stopped, [sa]);
    });
  });

  test('the loudness of a transcoded track is read', () async {
    final store = ServerLoudnessStore.shared..clear(ServerKind.plex);
    fake.item = _item(loudness: -9, peak: 0.5);
    final marker = manager.register(ratingKey: '42', codec: 'aac');
    await manager.resolveSource(_request(marker));
    await pumpEventQueue();
    final loudness = store.of(
      const Media('', extras: {'server': 'plex', 'serverId': '42'}),
    );
    expect(loudness!.integrated, -9);
    expect(loudness.peak, closeTo(-6.02, 0.01));
  });

  // What the app built by hand before it used the library's.
  test('the direct play URL is the one that worked', () async {
    fake.item = _item();
    final marker = manager.register(
      ratingKey: '42',
      codec: 'aac',
      transcode: false,
    );
    final url = Uri.parse((await manager.resolveSource(_request(marker)))!);
    final old = Uri.parse(
      'http://plex.test:32400/library/parts/8/13/a%20b.flac?download=0'
      '&X-Plex-Token=token',
    );
    expect(url.replace(query: ''), old.replace(query: ''));
    expect(
      url.queryParameters,
      {...old.queryParameters}..remove('download'),
      reason: 'no download is the default',
    );
  });

  test('the profile is the one that worked', () async {
    final marker = manager.register(
      ratingKey: '42',
      codec: 'opus',
      bitrateKbps: 128,
      protocol: 'dash',
    );
    final url = Uri.parse((await manager.resolveSource(_request(marker)))!);
    expect(
      url.queryParameters['X-Plex-Client-Profile-Extra'],
      'add-transcode-target(type=musicProfile&context=streaming'
              '&protocol=dash&container=mp4&audioCodec=opus)'
              '+add-limitation(scope=musicCodec&scopeName=opus'
              '&type=upperBound&name=audio.bitrate&value=128'
              '&isRequired=false&reason=)'
          // An empty reason says nothing.
          .replaceFirst('&reason=', ''),
    );
  });
}

Map<String, Object?> _item({double? loudness, double? peak}) => {
  'ratingKey': '42',
  'type': 'track',
  'title': 'Song',
  'Media': [
    {
      'id': 1,
      'Part': [
        {
          'id': 8,
          'key': '/library/parts/8/13/a%20b.flac',
          'Stream': [
            {'id': 5, 'streamType': 2, 'loudness': ?loudness, 'peak': ?peak},
          ],
        },
      ],
    },
  ],
};
