import 'package:material_ui/material_ui.dart';

import '../../../ui/studio_icon.dart';
import '../../../ui/tokens.dart';
import '../widgets/stream_form.dart';
import 'samba_share.dart';

/// What is typed in the sign in to a share. It outlives [SambaSignIn], so
/// leaving a share finds the fields as they were.
class SambaFields {
  final host = TextEditingController();
  final share = TextEditingController();
  final user = TextEditingController();
  final password = TextEditingController();
  final domain = TextEditingController();

  /// The login the fields make, the password as typed.
  SambaLogin get login => SambaLogin(
    host: host.text.trim(),
    share: share.text.trim(),
    user: user.text.trim(),
    password: password.text,
    domain: domain.text.trim(),
  );

  set login(SambaLogin login) {
    host.text = login.host;
    share.text = login.share;
    user.text = login.user;
    password.text = login.password;
    domain.text = login.domain;
  }

  void dispose() {
    for (final c in [host, share, user, password, domain]) {
      c.dispose();
    }
  }
}

/// The sign in to a Samba share; once the host was asked for its shares,
/// they are listed under the field and one tap opens one.
class SambaSignIn extends StatelessWidget {
  const SambaSignIn({
    super.key,
    required this.formKey,
    required this.fields,
    required this.busy,
    required this.error,
    required this.shares,
    required this.keychainUnavailable,
    required this.onSubmit,
  });

  final GlobalKey<FormState> formKey;
  final SambaFields fields;
  final bool busy;
  final String? error;
  final List<String>? shares;

  /// The password could not be saved, and the form says so.
  final bool keychainUnavailable;
  final VoidCallback onSubmit;

  void _pick(String share) {
    fields.share.text = share;
    onSubmit();
  }

  @override
  Widget build(BuildContext context) => SignInCard(
    formKey: formKey,
    icon: Icons.folder_shared_rounded,
    title: 'Connect to Samba',
    subtitle:
        'The host and, unless it is open to guests, your credentials. '
        'Without a share, the ones it has are listed.',
    busy: busy,
    error: error,
    onSubmit: onSubmit,
    fields: [
      StreamTextField(
        controller: fields.host,
        label: 'Host',
        hint: '192.168.1.10',
        icon: Icons.dns_outlined,
        keyboardType: TextInputType.url,
        validator: requiredField('The host'),
      ),
      StreamTextField(
        controller: fields.share,
        label: 'Share (optional)',
        hint: 'Music',
        icon: Icons.folder_shared_outlined,
      ),
      if (shares case final shares? when shares.isNotEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Tokens.s16),
          child: Wrap(
            spacing: Tokens.s8,
            runSpacing: Tokens.s8,
            children: [
              for (final name in shares)
                ActionChip(
                  avatar: const StudioIcon(
                    Icons.folder_shared_outlined,
                    size: 18,
                  ),
                  label: Text(name),
                  onPressed: busy ? null : () => _pick(name),
                ),
            ],
          ),
        ),
      StreamTextField(
        controller: fields.user,
        label: 'Username (optional)',
        icon: Icons.person_outline_rounded,
        autofillHints: const [AutofillHints.username],
      ),
      StreamTextField(
        controller: fields.password,
        label: 'Password (optional)',
        icon: Icons.lock_outline_rounded,
        obscure: true,
      ),
      if (keychainUnavailable)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Tokens.s16),
          child: Text(
            'Password not saved: no system keychain.',
            style: Tokens.label.copyWith(color: Tokens.amber),
          ),
        ),
      StreamTextField(
        controller: fields.domain,
        label: 'Domain (optional)',
        icon: Icons.workspaces_outline,
        last: true,
        onSubmitted: onSubmit,
      ),
    ],
  );
}
