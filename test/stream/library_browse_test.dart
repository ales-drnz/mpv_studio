import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:infinite_scroll_pagination/infinite_scroll_pagination.dart';
import 'package:mpv_studio/features/stream/library/board_view.dart';
import 'package:mpv_studio/features/stream/library/grouped_count.dart';
import 'package:mpv_studio/features/stream/library/library_browse.dart';
import 'package:mpv_studio/features/stream/library/server_library_state.dart';
import 'package:mpv_studio/features/stream/media_server.dart';

import 'stream_fakes.dart';

ServerTrack _track(String id, String title) => ServerTrack(
  id: id,
  title: title,
  artist: 'Juniper',
  album: 'Tidal Clocks',
  duration: const Duration(minutes: 3),
);

const _lossless = ServerAlbum(id: 'a0', title: 'Field Lines', artist: 'T');
const _lossy = ServerAlbum(id: 'a1', title: 'Tidal Clocks', artist: 'J');

FakeServer _server({int songs = 3}) => FakeServer(
  connected: true,
  tracks: [
    for (var i = 0; i < songs; i++) _track('s$i', i.isEven ? 'Amber' : 'Low'),
  ],
  albums: const [_lossless, _lossy],
  playlists: const [
    ServerPlaylist(id: 'p0', name: 'Morning run'),
    ServerPlaylist(id: 'p1', name: 'Late night'),
  ],
  counts: const LibraryCounts(albums: 2),
  formats: const {
    'a0': ServerFormat(codec: 'flac', sampleRate: 96000, bitDepth: 24),
    'a1': ServerFormat(codec: 'mp3', bitrateKbps: 320),
  },
);

/// Browsing a library without a widget: what is asked of the server and
/// what a reply that comes late may change.
void main() {
  late FakeServer server;
  late ServerLibraryState state;
  late LibraryBrowse browse;
  late int expired;

  /// [body] on a library whose state was read, in a fake clock.
  void browsing(
    String name,
    void Function(FakeAsync clock) body, {
    BoardView view = BoardView.albums,
    FakeServer Function() on = _server,
  }) => test(name, () {
    fakeAsync((clock) {
      expired = 0;
      server = on();
      state = ServerLibraryState(server, every: const Duration(hours: 1))
        ..start();
      browse = LibraryBrowse(
        server: server,
        state: state,
        view: view,
        onExpired: () => expired++,
      );
      clock.flushMicrotasks();
      body(clock);
      browse.dispose();
      state.dispose();
    });
  });

  void search(FakeAsync clock, String text, {bool albumCovers = false}) {
    browse.search(text, albumCovers: albumCovers);
    clock.elapse(LibraryBrowse.searchDelay);
  }

  List<String> songIds() => [for (final t in browse.songs.value.items) t.id];

  browsing('pages until the total, then stops', on: () => _server(songs: 70), (
    clock,
  ) {
    browse.songs.fetchNextPage();
    clock.flushMicrotasks();
    expect(songIds(), hasLength(50));
    browse.songs.fetchNextPage();
    clock.flushMicrotasks();
    expect(songIds(), hasLength(70));
    browse.songs.fetchNextPage();
    clock.flushMicrotasks();
    expect(server.trackStarts, [0, 50]);
    expect(browse.songs.value.hasNextPage, isFalse);
  }, view: BoardView.songs);

  browsing('the search waits for the typing to rest', (clock) {
    var changes = 0;
    browse
      ..addListener(() => changes++)
      ..search('lo', albumCovers: false);
    clock.elapse(const Duration(milliseconds: 200));
    browse.search(' low ', albumCovers: false);
    clock.elapse(const Duration(milliseconds: 200));
    expect(browse.query, '');
    clock.elapse(const Duration(milliseconds: 150));
    expect(browse.query, 'low');
    expect(changes, 1);
    search(clock, 'low  ');
    expect(changes, 1, reason: 'the same words are not searched again');
  }, view: BoardView.songs);

  browsing('a reply to the last search is not kept', (clock) {
    server.holdTracks = true;
    browse.songs.fetchNextPage();
    search(clock, 'low');
    browse.songs.fetchNextPage();
    clock.flushMicrotasks();
    server.trackGates[1].complete();
    clock.flushMicrotasks();
    server.trackGates[0].complete();
    clock.flushMicrotasks();
    expect(songIds(), ['s1']);
    browse.songs.fetchNextPage();
    clock.flushMicrotasks();
    expect(server.trackStarts, [0, 0], reason: 'the total is one, not three');
  }, view: BoardView.songs);

  browsing('albums kept by format do not outlive their search', (clock) {
    server.holdAlbums = true;
    browse.lossless = true;
    browse.albums.fetchNextPage();
    clock.flushMicrotasks();
    search(clock, 'tidal');
    browse.albums.fetchNextPage();
    clock.flushMicrotasks();
    server.albumGates[1].complete();
    clock.flushMicrotasks();
    server.albumGates[0].complete();
    clock.flushMicrotasks();
    expect(browse.albums.value.items, isEmpty);
    expect(browse.summary, startsWith('0 of 2'));
  });

  browsing(
    'a format filter waits for the formats',
    on: () => _server()..formatsGate = Completer<void>(),
    (clock) {
      browse.lossless = true;
      browse.albums.fetchNextPage();
      clock.flushMicrotasks();
      expect(browse.albums.value.isLoading, isTrue);
      expect(server.albumReads, 0);
      expect(browse.summary, 'lossless');
      server.formatsGate!.complete();
      clock.flushMicrotasks();
      expect(browse.albums.value.items, [_lossless]);
      expect(browse.summary, startsWith('1 of 2'));
    },
  );

  browsing(
    'formats that fail end the wait with an error',
    on: () => _server()
      ..formatsGate = Completer<void>()
      ..formatsError = Exception('offline'),
    (clock) {
      browse.hiRes = true;
      browse.albums.fetchNextPage();
      clock.flushMicrotasks();
      server.formatsGate!.complete();
      clock.flushMicrotasks();
      expect(
        '${browse.albums.value.error}',
        'The album formats could not be read',
      );
    },
  );

  browsing('a filter waiting goes on with another server\'s formats', (clock) {
    final other = ServerLibraryState(server);
    browse.attach(server, other);
    browse.lossless = true;
    browse.albums.fetchNextPage();
    clock.flushMicrotasks();
    expect(browse.albums.value.isLoading, isTrue);
    browse.attach(server, state);
    clock.flushMicrotasks();
    expect(browse.albums.value.items, [_lossless]);
    other.dispose();
  });

  browsing('the order and the filters reach the server', (clock) {
    browse
      ..sort = AlbumSort.year
      ..favouritesOnly = true
      ..year = 1999;
    browse.albums.fetchNextPage();
    clock.flushMicrotasks();
    expect(server.lastSort, AlbumSort.year);
    expect(server.lastFilter, const AlbumFilter(favourites: true, year: 1999));
    // Recently added keeps its own order.
    browse.view = BoardView.recent;
    browse.albums.fetchNextPage();
    clock.flushMicrotasks();
    expect(server.lastSort, AlbumSort.recentlyAdded);
    expect(browse.sort, AlbumSort.year);
  });

  browsing('playlists are matched by name', (clock) {
    search(clock, 'NIGHT');
    browse.playlists.fetchNextPage();
    clock.flushMicrotasks();
    expect([for (final p in browse.playlists.value.items) p.id], ['p1']);
  }, view: BoardView.playlists);

  browsing('a search closes what covers its results', (clock) {
    browse.openAlbum(_lossless);
    search(clock, 'a');
    expect(browse.album, _lossless, reason: 'it stands beside the list');
    search(clock, 'b', albumCovers: true);
    expect(browse.album, isNull);
    browse.view = BoardView.artists;
    browse
      ..openArtist(const ServerArtist(id: 'ar0', name: 'T'))
      ..openAlbum(_lossless);
    expect(browse.canGoUp, isTrue);
    search(clock, 'c');
    expect(browse.canGoUp, isFalse);
    expect(browse.album, isNull);
  });

  browsing('another view closes what was open', (clock) {
    browse.openAlbum(_lossless);
    browse.view = BoardView.songs;
    expect(browse.album, isNull);
  });

  browsing('an expired session is told once per reading', (clock) {
    server.fetchError = FakeAuthError();
    browse.songs.fetchNextPage();
    clock.flushMicrotasks();
    expect(expired, 1);
  }, view: BoardView.songs);

  test('nothing is told or changed after dispose', () {
    fakeAsync((clock) {
      final server = _server()..trackGate = Completer<void>();
      final state = ServerLibraryState(server);
      var expired = 0;
      final browse = LibraryBrowse(
        server: server,
        state: state,
        view: BoardView.songs,
        onExpired: () => expired++,
      );
      browse
        ..songs.fetchNextPage()
        ..search('late', albumCovers: false);
      browse.dispose();
      server
        ..fetchError = FakeAuthError()
        ..trackGate!.complete();
      clock.elapse(const Duration(seconds: 1));
      browse.lossless = true;
      expect(expired, 0);
      state.dispose();
    });
  });

  test('counts have their thousands apart', () {
    expect(groupedCount(412), '412');
    expect(groupedCount(12480), '12 480');
    expect(groupedCount(1234567), '1 234 567');
  });
}
