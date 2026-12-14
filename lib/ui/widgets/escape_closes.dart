import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// A page of its own (Track info, a queue entry, the shortcuts) closes on
/// Escape, as the dialog and the sheet it replaces did. It holds the focus
/// as it opens, so the key reaches it.
class EscapeCloses extends StatelessWidget {
  const EscapeCloses({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
    bindings: {
      const SingleActivator(LogicalKeyboardKey.escape): () =>
          Navigator.of(context).maybePop(),
    },
    child: Focus(autofocus: true, child: child),
  );
}
