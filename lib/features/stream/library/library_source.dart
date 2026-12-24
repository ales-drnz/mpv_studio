import '../media_server.dart';
import 'server_library_state.dart';

/// Where the Library looks: one of the servers, the Samba share, or
/// the Lab, which plays any address and the test streams.
enum LibrarySource {
  jellyfin,
  plex,
  samba,
  lab;

  /// The sources that are media servers, in the order they are listed.
  static const servers = [jellyfin, plex];
}

/// How a server of the sources stands.
enum SourceStanding {
  /// Never signed in.
  notSetUp,
  connected,

  /// Signed in, but the last ping failed.
  offline,

  /// Known, with no session: it asks to sign in.
  signedOut;

  static SourceStanding of(ServerLibraryState state) => switch (state.server) {
    MediaServer(isConnected: true) => state.unreachable ? offline : connected,
    MediaServer(host: null) => notSetUp,
    _ => signedOut,
  };
}

/// Where the server of [state] is: the name it gives itself, else its host.
String serverPlace(ServerLibraryState state) {
  if (state.info?.serverName case final name?) return name;
  final host = state.server.host;
  if (host == null) return 'Not set up';
  final name = Uri.tryParse(host)?.host ?? '';
  return name.isEmpty ? host : name;
}
