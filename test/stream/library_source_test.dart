import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_studio/features/stream/library/library_source.dart';
import 'package:mpv_studio/features/stream/library/server_library_state.dart';
import 'package:mpv_studio/features/stream/media_server.dart';

import 'stream_fakes.dart';

/// How a server stands among the sources, and where it says it is.
void main() {
  ServerLibraryState state({bool connected = false, String? host}) {
    final s = ServerLibraryState(FakeServer(connected: connected, host: host));
    addTearDown(s.dispose);
    return s;
  }

  test('a server stands by its session and its last ping', () {
    expect(SourceStanding.of(state()), SourceStanding.notSetUp);
    expect(
      SourceStanding.of(state(host: 'http://nas:8096')),
      SourceStanding.signedOut,
    );
    final open = state(connected: true, host: 'http://nas:8096');
    expect(SourceStanding.of(open), SourceStanding.connected);
    open.unreachable = true;
    expect(SourceStanding.of(open), SourceStanding.offline);
  });

  test('its place is its own name, else its host', () {
    expect(serverPlace(state()), 'Not set up');
    expect(serverPlace(state(host: 'http://nas:8096/jf')), 'nas');
    expect(serverPlace(state(host: 'nas')), 'nas');
    final named = state(host: 'http://nas:8096')
      ..info = const ServerInfo(serverName: 'Attic');
    expect(serverPlace(named), 'Attic');
  });
}
