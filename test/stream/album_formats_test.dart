import 'dart:async';
import 'dart:convert';

import 'package:dart_jellyfin/dart_jellyfin.dart';
import 'package:dart_plex/dart_plex.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mpv_studio/features/stream/jellyfin_server.dart';
import 'package:mpv_studio/features/stream/media_server.dart';
import 'package:mpv_studio/features/stream/plex_server.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The formats index: read page by page, one format per album, and never
/// left behind for the next account.
void main() {
  const flac = ServerFormat(codec: 'flac', sampleRate: 44100, bitDepth: 16);
  const mp3 = ServerFormat(codec: 'mp3', bitrateKbps: 320);

  test('the tracks are read whole and grouped by album', () async {
    final starts = <int>[];
    final formats = await readAlbumFormats((start, size) async {
      starts.add(start);
      final left = 700 - start;
      return LibraryPage([
        for (var i = 0; i < (left < size ? left : size); i++)
          switch ((start + i) % 3) {
            0 => ('a', flac),
            1 => ('b', mp3),
            _ => null,
          },
      ], 700);
    });
    expect(starts, [0, 500]);
    expect(formats.keys, ['a', 'b']);
    expect(formats['a']!.label, flac.label);
  });

  MockClient answering(Completer<void> asked, Completer<void> gate, Object o) =>
      MockClient((request) async {
        if (!asked.isCompleted) asked.complete();
        await gate.future;
        return http.Response(
          jsonEncode(o),
          200,
          headers: {'content-type': 'application/json'},
        );
      });

  Future<void> outlive(
    MediaServer server,
    Completer<void> asked,
    Completer<void> gate,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final reading = server.fetchAlbumFormats();
    await asked.future;
    await server.logout();
    gate.complete();
    expect(await reading, hasLength(1));
    await expectLater(
      server.fetchAlbumFormats(),
      throwsA(isA<NotConnectedException>()),
    );
  }

  test('a Jellyfin reading that ends after a sign out is not kept', () async {
    final (asked, gate) = (Completer<void>(), Completer<void>());
    final client = JellyfinClient(
      baseUrl: 'http://jf.test:8096',
      credentials: const JellyfinCredentials(
        client: 'MPV Studio',
        device: 'test',
        deviceId: 'test-device',
        version: '0.3.0',
      ),
      httpClient: answering(asked, gate, {
        'Items': [
          {
            'Id': 's1',
            'Name': 'Amber',
            'AlbumId': 'al1',
            'MediaStreams': [
              {'Type': 'Audio', 'Codec': 'flac', 'SampleRate': 44100},
            ],
          },
        ],
        'TotalRecordCount': 1,
      }),
    )..setSession(token: 'token', userId: 'user');
    await outlive(JellyfinServer.withClient(client), asked, gate);
  });

  test('a Plex reading that ends after a sign out is not kept', () async {
    final (asked, gate) = (Completer<void>(), Completer<void>());
    final client =
        PlexClient(
            credentials: const PlexCredentials(
              clientIdentifier: 'test-client',
              product: 'MPV Studio',
              version: '0.3.0',
              device: 'test',
              deviceName: 'test',
              platform: 'Generic',
            ),
            httpClient: answering(asked, gate, {
              'MediaContainer': {
                'Metadata': [
                  {
                    'ratingKey': '11',
                    'type': 'track',
                    'title': 'Amber',
                    'parentRatingKey': '21',
                    'Media': [
                      {'id': 1, 'audioCodec': 'flac'},
                    ],
                  },
                ],
                'totalSize': 1,
                'size': 1,
              },
            }),
          )
          ..setToken('token')
          ..connect('http://plex.test:32400', accessToken: 'token');
    await outlive(PlexServer.withClient(client, '7'), asked, gate);
  });
}
