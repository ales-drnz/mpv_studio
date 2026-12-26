import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/features/stream/favorites_controller.dart';
import 'package:mpv_studio/features/stream/jellyfin_server.dart';
import 'package:mpv_studio/features/stream/library/server_playback.dart';
import 'package:mpv_studio/features/stream/media_server.dart';
import 'package:mpv_studio/features/stream/samba/samba_share.dart';
import 'package:mpv_studio/features/stream/server_token_store.dart';
import 'package:mpv_studio/features/stream/stream_actions.dart';
import 'package:mpv_studio/studio/playback_issues.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'stream_fakes.dart';

ServerTrack _track(int i) => ServerTrack(
  id: '$i',
  title: 'T$i',
  artist: '',
  album: '',
  duration: const Duration(minutes: 3),
);

void main() {
  late StreamPlayer player;
  late ServerPlayback playback;
  setUp(() {
    player = StreamPlayer();
    final server = FakeServer(connected: true);
    playback = ServerPlayback(
      server: server,
      actions: StreamActions(player: player, guard: unguarded),
      favorites: FavoritesController({ServerKind.jellyfin: server}),
      options: const StreamOptions(),
      onFailure: (e) => fail('$e'),
    );
  });

  Playlist queue() => player.state.playback.playlist;
  Object? idAt(int i) => queue().items[i].extras?['serverId'];

  test('a tap queues the whole list and starts at the track', () async {
    await playback.playFrom([for (var i = 0; i < 300; i++) _track(i)], 120);
    expect(queue().items, hasLength(300));
    expect(idAt(queue().index), '120');
    expect(idAt(0), '0');
  });

  group('a list read page by page', () {
    final shown = [for (var i = 0; i < 50; i++) _track(i)];

    test('goes on past what it shows', () async {
      await playback.playFrom(
        shown,
        49,
        more: (start, count) async => [
          for (var i = start; i < start + count && i < 320; i++) _track(i),
        ],
      );
      expect(queue().items, hasLength(320));
      expect(idAt(319), '319');
      expect(queue().index, 49);
    });

    test('and no further than a limit', () async {
      await playback.playFrom(
        shown,
        0,
        more: (start, count) async => [
          for (var i = start; i < start + count; i++) _track(i),
        ],
      );
      expect(queue().items, hasLength(50 + ServerPlayback.followed));
    });

    test('leaves alone a queue that changed meanwhile', () async {
      await playback.playFrom(
        shown,
        0,
        more: (start, count) async {
          await player.open(const Media('/other.flac'));
          return [_track(start)];
        },
      );
      expect(queue().items.single.uri, '/other.flac');
    });
  });

  group('an entry of a saved playlist', () {
    SourceResolveRequest open(String uri) =>
        SourceResolveRequest(media: Media(uri), uri: uri, isRetry: false);

    test('gets the token of its Jellyfin, and of no other', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      SharedPreferences.setMockInitialValues({
        'jellyfin.base': 'http://jf.test:8096',
        'jellyfin.userId': 'user',
        'jellyfin.token': 'a b',
      });
      final server = JellyfinServer(
        tokens: ServerTokenStore(secrets: FakeSecretStore()),
      );
      const url = 'http://jf.test:8096/Audio/1/stream';
      expect(server.signSource(open(url)), isNull);
      await server.tryRestore();
      expect(server.signSource(open(url)), '$url?ApiKey=a+b');
      expect(server.signSource(open('$url?x=1')), '$url?x=1&ApiKey=a+b');
      expect(server.signSource(open('$url?ApiKey=c')), isNull);
      expect(server.signSource(open('http://jf.test:80967/a')), isNull);
    });

    test('gets the login of its share, and of no other', () {
      const login = SambaLogin(
        host: 'NAS',
        share: 'Music',
        user: 'me',
        password: 'p@ss',
        domain: '',
      );
      expect(
        signSambaUrl(login, 'smb2://nas/Music/a%20b.flac'),
        'smb2://me:p%40ss@nas/Music/a%20b.flac',
      );
      expect(signSambaUrl(login, 'smb2://nas2/Music/a.flac'), isNull);
    });
  });
}
