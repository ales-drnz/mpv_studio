import 'package:material_ui/material_ui.dart';

import '../../../ui/glyphs.dart';
import '../../../ui/layout/layout.dart';
import '../../../ui/tokens.dart';
import 'library_source.dart';
import 'phone_library.dart';
import 'server_library_state.dart';

/// A phone's row of sources: the Lab, the servers (a dot when one asks to
/// sign in or is offline), the share, Add.
class PhoneSources extends StatelessWidget {
  const PhoneSources({
    super.key,
    required this.source,
    required this.states,
    required this.onOpen,
    required this.onAdd,
  });

  final LibrarySource source;
  final Map<LibrarySource, ServerLibraryState> states;
  final ValueChanged<LibrarySource> onOpen;
  final ValueChanged<Rect> onAdd;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge(states.values.toList()),
    builder: (context, _) => PhoneChipRow(
      spacing: 8,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      children: [
        PhoneSourceChip(
          label: 'Lab',
          glyph: Glyphs.lab,
          on: source == LibrarySource.lab,
          semantics: 'Lab',
          onTap: () => onOpen(LibrarySource.lab),
        ),
        for (final s in LibrarySource.servers) _server(s, states[s]!),
        PhoneSourceChip(
          label: 'Samba',
          glyph: Glyphs.folder,
          on: source == LibrarySource.samba,
          semantics: 'Samba share',
          onTap: () => onOpen(LibrarySource.samba),
        ),
        Builder(
          builder: (context) => PhoneSourceChip(
            label: 'Add',
            glyph: Glyphs.plus,
            on: false,
            semantics: 'Add source',
            onTap: () => onAdd(menuAnchor(context)),
          ),
        ),
      ],
    ),
  );

  Widget _server(LibrarySource s, ServerLibraryState state) {
    final name = state.server.name;
    final (dot, note) = switch (SourceStanding.of(state)) {
      SourceStanding.offline => (Tokens.red, 'offline'),
      SourceStanding.signedOut => (Tokens.amber, 'sign in'),
      SourceStanding.connected => (null, 'connected'),
      SourceStanding.notSetUp => (null, null),
    };
    return PhoneSourceChip(
      label: name,
      glyph: Glyphs.server,
      dot: dot,
      on: source == s,
      semantics: [name, ?note].join(', '),
      onTap: () => onOpen(s),
    );
  }
}
