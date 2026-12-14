import 'dart:convert';

import 'package:dart_jellyfin/dart_jellyfin.dart';
import 'package:dart_plex/dart_plex.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mpv_studio/features/stream/jellyfin_server.dart';
import 'package:mpv_studio/features/stream/media_server.dart';
import 'package:mpv_studio/features/stream/plex_server.dart';

/// What the Library asks of a server beyond songs and albums: the album
/// order and filters, the artists, the playlists, the genres and years,
/// the counts, who the session is, and the format of every album.
class _Fake {
  _Fake(this.route);

  final Object? Function(String path, Map<String, List<String>> query) route;
  final requests = <Uri>[];

  late final client = MockClient((request) async {
    requests.add(request.url);
    final data = route(request.url.path, request.url.queryParametersAll);
    if (data == null) throw http.ClientException('unexpected', request.url);
    return http.Response(
      jsonEncode(data),
      200,
      headers: {'content-type': 'application/json'},
    );
  });

  /// The query values of the last request to [path], split on commas.
  List<String> last(String path, String key) {
    final url = requests.lastWhere((u) => u.path.endsWith(path));
    return [
      for (final v in url.queryParametersAll[key] ?? const <String>[])
        ...v.split(','),
    ];
  }
}

Map<String, Object?> _jfPage(List<Map<String, Object?>> items, [int? total]) =>
    {'Items': items, 'TotalRecordCount': total ?? items.length};

JellyfinServer _jellyfin(_Fake fake) {
  final client = JellyfinClient(
    baseUrl: 'http://jf.test:8096',
    credentials: const JellyfinCredentials(
      client: 'MPV Studio',
      device: 'test',
      deviceId: 'test-device',
      version: '0.5.0',
    ),
    httpClient: fake.client,
  );
  client.setSession(token: 'token', userId: 'user');
  return JellyfinServer.withClient(client);
}

PlexServer _plex(_Fake fake) {
  final client = PlexClient(
    credentials: const PlexCredentials(
      clientIdentifier: 'test-client',
      product: 'MPV Studio',
      version: '0.5.0',
      device: 'test',
      deviceName: 'test',
      platform: 'Generic',
    ),
    httpClient: fake.client,
  );
  client.setToken('token');
  client.connect('http://plex.test:32400', accessToken: 'token');
  return PlexServer.withClient(client, '7');
}

Map<String, Object?> _plexPage(
  List<Map<String, Object?>> items, [
  int? total,
]) => {
  'MediaContainer': {
    'Metadata': items,
    'totalSize': total ?? items.length,
    'size': items.length,
  },
};

void main() {
  test('a format: lossless and hi-res, and how the column says it', () {
    const hi = ServerFormat(codec: 'flac', sampleRate: 96000, bitDepth: 24);
    const cd = ServerFormat(codec: 'flac', sampleRate: 44100, bitDepth: 16);
    const lossy = ServerFormat(codec: 'mp3', bitrateKbps: 320);
    expect((hi.label, hi.lossless, hi.hiRes), ('FLAC 96/24', true, true));
    expect((cd.label, cd.hiRes), ('FLAC 44.1/16', false));
    expect((lossy.label, lossy.lossless), ('MP3 320', false));
    expect(commonFormat([cd, hi, cd]), cd);
  });

  group('Jellyfin', () {
    test('albums: newest first, favourites of a genre and a year', () async {
      final fake = _Fake((p, q) => _jfPage([]));
      await _jellyfin(fake).fetchAlbums(
        startIndex: 0,
        pageSize: 50,
        sort: AlbumSort.recentlyAdded,
        filter: const AlbumFilter(
          favourites: true,
          genre: ServerGenre('Jazz'),
          year: 2019,
        ),
      );
      expect(fake.last('/Items', 'sortBy'), ['DateCreated']);
      expect(fake.last('/Items', 'sortOrder'), ['Descending']);
      expect(fake.last('/Items', 'isFavorite'), ['true']);
      expect(fake.last('/Items', 'genres'), ['Jazz']);
      expect(fake.last('/Items', 'years'), ['2019']);
    });

    test('artists, their albums; playlists and their tracks', () async {
      final fake = _Fake((p, q) {
        if (p.endsWith('/Artists/AlbumArtists')) {
          return _jfPage([
            {'Id': 'ar1', 'Name': 'Tessellate', 'Type': 'MusicArtist'},
          ]);
        }
        if (p.endsWith('/Playlists/pl1/Items')) {
          return _jfPage([
            {
              'Id': 't1',
              'Name': 'Slow Orbit',
              'Artists': ['Tessellate'],
            },
          ]);
        }
        final types = q['includeItemTypes']?.join(',') ?? '';
        if (types.contains('Playlist')) {
          return _jfPage([
            {
              'Id': 'pl1',
              'Name': 'Road trip',
              'ChildCount': 18,
              'RunTimeTicks': 50910000000,
            },
          ]);
        }
        return _jfPage([
          {'Id': 'al1', 'Name': 'Field Lines', 'ProductionYear': 2024},
        ]);
      });
      final s = _jellyfin(fake);
      final artists = await s.fetchArtists(startIndex: 0, pageSize: 50);
      expect(artists.items.single.name, 'Tessellate');
      final albums = await s.fetchArtistAlbums(artists.items.single);
      expect(albums.single.title, 'Field Lines');
      expect(fake.last('/Items', 'albumArtistIds'), ['ar1']);
      final lists = await s.fetchPlaylists(startIndex: 0, pageSize: 50);
      final road = lists.items.single;
      expect((road.name, road.trackCount), ('Road trip', 18));
      expect(road.duration, const Duration(minutes: 84, seconds: 51));
      expect((await s.fetchPlaylistTracks(road)).single.title, 'Slow Orbit');
    });

    test('counts, who is signed in, the album formats', () async {
      final fake = _Fake((p, q) {
        if (p.endsWith('/System/Info/Public')) {
          return {'ServerName': 'home-server', 'Version': '10.11.2'};
        }
        if (p.endsWith('/Artists/AlbumArtists')) return _jfPage([], 186);
        final types = q['includeItemTypes']?.join(',') ?? '';
        if (q['fields']?.join(',').contains('MediaStreams') ?? false) {
          return _jfPage([
            for (final (i, rate) in [96000, 96000, 44100].indexed)
              {
                'Id': 't$i',
                'Name': 'T$i',
                'AlbumId': 'al1',
                'MediaStreams': [
                  {
                    'Type': 'Audio',
                    'Codec': 'flac',
                    'SampleRate': rate,
                    'BitDepth': 24,
                  },
                ],
              },
          ]);
        }
        if (types.contains('MusicAlbum')) return _jfPage([], 412);
        if (types.contains('Playlist')) return _jfPage([], 23);
        if (q['isFavorite']?.single == 'true') return _jfPage([], 57);
        return _jfPage([], 2418);
      });
      final s = _jellyfin(fake);
      final c = await s.fetchCounts();
      expect(
        [c.songs, c.albums, c.artists, c.playlists, c.favourites],
        [2418, 412, 186, 23, 57],
      );
      final info = await s.fetchInfo();
      expect(
        (info.serverName, info.version, info.tracks),
        ('home-server', '10.11.2', 2418),
      );
      final formats = await s.fetchAlbumFormats();
      expect(formats['al1']?.label, 'FLAC 96/24');
    });
  });

  group('Plex', () {
    test('albums: newest first, favourites of a genre and a year', () async {
      final fake = _Fake((p, q) => _plexPage([]));
      await _plex(fake).fetchAlbums(
        startIndex: 0,
        pageSize: 50,
        sort: AlbumSort.recentlyAdded,
        filter: const AlbumFilter(
          favourites: true,
          genre: ServerGenre('Jazz', key: '42'),
          year: 2019,
        ),
      );
      final url = fake.requests.last;
      expect(url.queryParameters['sort'], 'addedAt:desc');
      expect(url.queryParameters['genre'], '42');
      expect(url.queryParameters['year'], '2019');
      expect(url.query, contains('userRating%3E%3E=9'));
    });

    test('the album formats, from the tracks\' media', () async {
      final fake = _Fake(
        (p, q) => _plexPage([
          for (final i in [1, 2])
            {
              'ratingKey': '1$i',
              'type': 'track',
              'title': 'T$i',
              'parentRatingKey': '21',
              'Media': [
                {'audioCodec': 'mp3', 'bitrate': 320},
              ],
            },
        ]),
      );
      final formats = await _plex(fake).fetchAlbumFormats();
      expect(formats['21']?.label, 'MP3 320');
    });
  });
}
