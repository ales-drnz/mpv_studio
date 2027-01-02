import 'package:material_ui/material_ui.dart';

import '../../../ui/layout/layout.dart';
import '../stream_actions.dart';
import '../widgets/stream_states.dart';
import 'samba_browser.dart';
import 'samba_folder.dart';
import 'samba_login_store.dart';
import 'samba_share.dart';
import 'samba_sign_in.dart';

/// The Samba (SMB2 and SMB3) tab: a sign-in form until connected, then a
/// folder browser over the share. Unlike the Jellyfin and Plex libraries an
/// SMB share is a plain file tree, so this walks folders: folders first,
/// then audio files, with the path and an up button on top. The system back
/// goes up a folder before it leaves the page.
///
/// Playback hands mpv an `smb2://` URL (see [sambaUrl]): the bundled libmpv
/// links libsmb2 and opens it directly.
class SambaTab extends StatefulWidget {
  const SambaTab({
    super.key,
    required this.actions,
    this.connector = connectSmb2,
    this.lister = listSmb2Shares,
    this.store,
  });

  final StreamActions actions;

  /// Opens a share; the real one by default, a fake in tests.
  final SambaConnector connector;

  /// Lists the shares of a host, for a login without one.
  final SambaShareLister lister;

  /// Keeps the login across launches; [SambaLoginStore.shared] when null.
  final SambaLoginStore? store;

  @override
  State<SambaTab> createState() => _SambaTabState();
}

class _SambaTabState extends State<SambaTab> {
  final _form = GlobalKey<FormState>();
  final _fields = SambaFields();

  late final _browser = SambaBrowser(
    connector: widget.connector,
    lister: widget.lister,
    store: widget.store ?? SambaLoginStore.shared,
  );

  /// The connections rest with the app in the background, and are checked
  /// before the next folder is asked for.
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onHide: _browser.rest,
      onShow: _browser.wake,
    );
    _browser.restore((saved) => _fields.login = saved);
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _fields.dispose();
    _browser.dispose();
    super.dispose();
  }

  void _submit() {
    if (_browser.connecting || !(_form.currentState?.validate() ?? false)) {
      return;
    }
    _browser.signIn(_fields.login);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      _browser,
      _browser.store.keychainUnavailable,
    ]),
    builder: (context, _) {
      if (_browser.restoring) {
        return const StreamLoading(label: 'Reconnecting to the share');
      }
      if (_browser.login == null) {
        return SambaSignIn(
          formKey: _form,
          fields: _fields,
          busy: _browser.connecting,
          error: _browser.signInError,
          shares: _browser.shares,
          keychainUnavailable: _browser.store.keychainUnavailable.value,
          onSubmit: _submit,
        );
      }
      return PopScope(
        canPop: _browser.path.isEmpty,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _browser.up();
        },
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Off the folder list's scroll bar room (see ScrollRoom).
            ScrollRoom.fixed(child: SambaPathBar(browser: _browser)),
            Expanded(
              child: SambaFolder(browser: _browser, actions: widget.actions),
            ),
          ],
        ),
      );
    },
  );
}

/// The share the user last opened ("smb://nas/music"), or null.
Future<String?> savedSambaPlace() async {
  final login = await SambaLoginStore.shared.load();
  if (login == null || login.host.isEmpty) return null;
  return 'smb://${login.host}/${login.share}';
}
