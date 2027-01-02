import 'package:material_ui/material_ui.dart';

import '../../../ui/widgets/empty_state.dart';
import '../settings_filter.dart';

/// What the search and the filters say when they leave no setting: the
/// app's empty state, its words after what emptied the list.
class NoSettings extends StatelessWidget {
  const NoSettings(this.filter, {super.key, this.scrolls = true, this.padding});

  final SettingsFilter filter;
  final bool scrolls;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    final (icon, title, message) = filter.text.isNotEmpty
        ? (
            Icons.search_off_rounded,
            'No setting matches',
            filter.chips
                ? 'Nothing the filters keep matches "${filter.text}".'
                : 'Nothing in Settings matches "${filter.text}".',
          )
        : filter.restartOnly
        ? (
            Icons.restart_alt_rounded,
            'Nothing waits for a restart',
            'Every change so far already applies.',
          )
        : (
            Icons.tune_rounded,
            'No setting changed',
            'Every setting is at its default.',
          );
    return Semantics(
      liveRegion: true,
      child: EmptyState(
        key: const ValueKey('settings-no-results'),
        compact: true,
        scrolls: scrolls,
        padding: padding,
        icon: icon,
        title: title,
        message: message,
      ),
    );
  }
}
