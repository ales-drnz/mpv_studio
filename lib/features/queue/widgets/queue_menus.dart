import 'package:material_ui/material_ui.dart';

import '../../../ui/layout/layout.dart';
import '../../../util/save_text.dart';
import '../queue_edits.dart' show QueueBulk;
import '../queue_groups.dart';

/// What the row menu offers.
enum QueueAction {
  play,
  playNext,
  moveToTop,
  moveToBottom,
  info,
  copyUrl,
  replace,

  /// Starts picking entries from this one (touch: a pointer has Ctrl and
  /// Shift clicks).
  select,
  remove,
}

/// The menu items for the entry at [index] of a queue of [count] entries
/// whose current entry is [current].
List<StudioMenuItem<QueueAction>> queueMenuItems({
  required int index,
  required int count,
  required int current,
  bool selects = false,
}) => [
  const StudioMenuItem(
    value: QueueAction.play,
    label: 'Play',
    icon: Icons.play_arrow_rounded,
  ),
  StudioMenuItem(
    value: QueueAction.playNext,
    label: 'Play next',
    icon: Icons.queue_play_next_rounded,
    enabled: current >= 0 && index != current && index != current + 1,
  ),
  StudioMenuItem(
    value: QueueAction.moveToTop,
    label: 'Move to top',
    icon: Icons.vertical_align_top_rounded,
    enabled: index > 0,
  ),
  StudioMenuItem(
    value: QueueAction.moveToBottom,
    label: 'Move to bottom',
    icon: Icons.vertical_align_bottom_rounded,
    enabled: index < count - 1,
  ),
  if (selects)
    const StudioMenuItem(
      value: QueueAction.select,
      label: 'Select',
      icon: Icons.check_box_outlined,
    ),
  const StudioMenuItem(
    value: QueueAction.info,
    label: 'Show info',
    icon: Icons.info_outline_rounded,
  ),
  const StudioMenuItem(
    value: QueueAction.copyUrl,
    label: 'Copy location',
    icon: Icons.link_rounded,
  ),
  const StudioMenuItem(
    value: QueueAction.replace,
    label: 'Replace with a file',
    icon: Icons.swap_horiz_rounded,
  ),
  const StudioMenuItem(
    value: QueueAction.remove,
    label: 'Remove',
    icon: Icons.close_rounded,
    destructive: true,
  ),
];

/// Where the picked entries go.
Future<QueueBulk?> showQueueMoveMenu(BuildContext context, Rect at) =>
    showStudioMenu<QueueBulk>(
      context,
      position: at,
      items: const [
        StudioMenuItem(
          value: QueueBulk.toTop,
          label: 'To the top',
          icon: Icons.vertical_align_top_rounded,
        ),
        StudioMenuItem(
          value: QueueBulk.playNext,
          label: 'After the playing track',
          icon: Icons.queue_play_next_rounded,
        ),
        StudioMenuItem(
          value: QueueBulk.toBottom,
          label: 'To the bottom',
          icon: Icons.vertical_align_bottom_rounded,
        ),
      ],
    );

/// What a group's menu does to its entries.
enum QueueGroupAction { savePlaylist, remove }

Future<QueueGroupAction?> showQueueGroupMenu(
  BuildContext context,
  QueueGroup group,
  Rect at,
) => showStudioMenu<QueueGroupAction>(
  context,
  position: at,
  title: group.title,
  items: [
    StudioMenuItem(
      value: QueueGroupAction.savePlaylist,
      label: savesToFile ? 'Save as playlist' : 'Copy as playlist',
      icon: Icons.playlist_add_rounded,
    ),
    const StudioMenuItem(
      value: QueueGroupAction.remove,
      label: 'Remove these',
      icon: Icons.close_rounded,
      destructive: true,
    ),
  ],
);

/// The Add menu's items.
enum QueueAddWay { files, folder, url, playlist }

Future<QueueAddWay?> showAddMenu(
  BuildContext context,
  Rect at, {
  required bool canFolder,
}) => showStudioMenu<QueueAddWay>(
  context,
  position: at,
  items: [
    const StudioMenuItem(
      value: QueueAddWay.files,
      label: 'Files…',
      icon: Icons.audio_file_outlined,
    ),
    StudioMenuItem(
      value: QueueAddWay.folder,
      label: 'Folder…',
      icon: Icons.folder_open_outlined,
      enabled: canFolder,
    ),
    const StudioMenuItem(
      value: QueueAddWay.url,
      label: 'URL…',
      icon: Icons.link_rounded,
    ),
    const StudioMenuItem(
      value: QueueAddWay.playlist,
      label: 'Playlist file…',
      icon: Icons.playlist_play_rounded,
    ),
  ],
);

/// The toolbar menu's items.
enum QueueMore { removeFailed, removeDuplicates, shuffleOnce, clear }

Future<QueueMore?> showQueueMoreMenu(
  BuildContext context,
  Rect at, {
  required bool anyFailed,
  required bool empty,
}) => showStudioMenu<QueueMore>(
  context,
  position: at,
  items: [
    StudioMenuItem(
      value: QueueMore.removeFailed,
      label: 'Remove failed',
      icon: Icons.error_outline_rounded,
      enabled: anyFailed,
    ),
    StudioMenuItem(
      value: QueueMore.removeDuplicates,
      label: 'Remove duplicates',
      icon: Icons.filter_none_rounded,
      enabled: !empty,
    ),
    StudioMenuItem(
      value: QueueMore.shuffleOnce,
      label: 'Shuffle once',
      icon: Icons.shuffle_rounded,
      enabled: !empty,
    ),
    StudioMenuItem(
      value: QueueMore.clear,
      label: 'Clear',
      icon: Icons.clear_all_rounded,
      enabled: !empty,
      destructive: true,
    ),
  ],
);
