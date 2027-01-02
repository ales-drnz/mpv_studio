import 'package:material_ui/material_ui.dart';

import '../../../ui/glyphs.dart';
import '../../../ui/layout/layout.dart';
import '../../../ui/tokens.dart';
import '../../../ui/widgets/escape_closes.dart';
import '../../effects/board/fx_parts.dart' show FxIconButton;

/// A queue entry's details on a page of its own (a phone, a touch
/// window), with a back arrow.
class QueueEntryPage extends StatelessWidget {
  const QueueEntryPage({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => EscapeCloses(
    child: Scaffold(
      backgroundColor: Tokens.bg,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(Tokens.s16),
          children: [
            Row(
              children: [
                FxIconButton(
                  glyph: Glyphs.back,
                  tooltip: 'Back',
                  size: context.layout.minTap,
                  onTap: () => Navigator.of(context).pop(),
                ),
                const SizedBox(width: Tokens.s8),
                Semantics(
                  header: true,
                  namesRoute: true,
                  child: Text('Track', style: Tokens.title),
                ),
              ],
            ),
            const SizedBox(height: Tokens.s16),
            child,
          ],
        ),
      ),
    ),
  );
}
