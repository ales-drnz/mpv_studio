import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../shell/command_palette.dart' show KeyCap;
import '../../../ui/glyphs.dart';
import '../../../ui/layout/layout.dart';
import '../../../ui/tokens.dart';
import '../../../ui/widgets/button_group.dart';
import '../../../ui/widgets/focus_ring.dart';
import '../../../ui/widgets/studio_popover.dart';
import '../../../util/duration_format.dart';
import '../queue_details.dart';
import '../../../ui/widgets/meta_line.dart';

/// The Queue's toolbar on a desktop, as the design board has it: 64
/// high, the title, the count, the length and the failures in mono, then
/// Find in queue, the Add split button and the menu.
class QueueBoardToolbar extends StatelessWidget {
  const QueueBoardToolbar({
    super.key,
    required this.count,
    required this.total,
    required this.failed,
    required this.find,
    required this.findFocus,
    required this.onAddFiles,
    required this.onAddMenu,
    required this.onMore,
    required this.addUrl,
  });

  final int count;
  final Duration total;
  final int failed;
  final TextEditingController find;
  final FocusNode findFocus;
  final VoidCallback onAddFiles;

  /// Opens the Add menu (Files, Folder, URL, Playlist file) at the
  /// chevron.
  final void Function(Offset at) onAddMenu;
  final void Function(Offset at) onMore;

  /// The popover where an address is typed, hung on the chevron.
  final StudioPopoverController addUrl;

  @override
  Widget build(BuildContext context) {
    final mono = Tokens.numeric.copyWith(fontSize: 12, color: Tokens.fgDim);
    return SizedBox(
      height: 64,
      child: Padding(
        padding: const EdgeInsets.only(left: 24, right: 12),
        child: LayoutBuilder(
          builder: (context, box) => Row(
            spacing: 10,
            children: [
              Padding(
                padding: const EdgeInsets.only(right: 4),
                child: Semantics(
                  header: true,
                  child: Text(
                    'Queue',
                    style: Tokens.heading.copyWith(
                      fontSize: 20,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
              Expanded(
                child: Row(
                  children: [
                    Text(count == 1 ? '1 track' : '$count tracks', style: mono),
                    if (total > Duration.zero && box.maxWidth >= 640) ...[
                      MetaRule(style: mono),
                      Text(formatDuration(total), style: mono),
                    ],
                    if (failed > 0) ...[
                      MetaRule(style: mono),
                      Text(
                        '$failed failed',
                        style: mono.copyWith(color: Tokens.amber),
                      ),
                    ],
                  ],
                ),
              ),
              // Nothing to find in an empty queue: only the ways to add.
              if (count > 0 || find.text.isNotEmpty)
                QueueFindField(
                  controller: find,
                  focus: findFocus,
                  width: (box.maxWidth - 500).clamp(120, 220).toDouble(),
                ),
              _AddSplit(onAdd: onAddFiles, onMenu: onAddMenu, popover: addUrl),
              Builder(
                builder: (context) => _Icon(
                  glyph: Glyphs.more,
                  tooltip: 'More',
                  onTap: () => onMore(belowBox(context)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The bottom left corner of [context]'s box, for a menu.
Offset belowBox(BuildContext context) {
  final box = context.findRenderObject() as RenderBox?;
  return box?.localToGlobal(box.size.bottomLeft(Offset.zero)) ?? Offset.zero;
}

/// Find in queue: a pill as wide as [width].
class QueueFindField extends StatelessWidget {
  const QueueFindField({
    super.key,
    required this.controller,
    required this.focus,
    required this.width,
  });

  final double width;

  final TextEditingController controller;
  final FocusNode focus;

  @override
  Widget build(BuildContext context) {
    final touch = context.layout.isTouch;
    final apple =
        Theme.of(context).platform == TargetPlatform.macOS ||
        Theme.of(context).platform == TargetPlatform.iOS;
    return Container(
      width: width,
      height: touch ? 44 : 36,
      padding: EdgeInsets.only(left: touch ? 14 : 12, right: touch ? 2 : 10),
      decoration: ShapeDecoration(color: Tokens.surface3, shape: Tokens.pill),
      child: Row(
        spacing: 8,
        children: [
          GlyphIcon(Glyphs.search, size: 18, color: Tokens.fgFaint),
          Expanded(
            child: CallbackShortcuts(
              bindings: {
                const SingleActivator(LogicalKeyboardKey.escape): () {
                  controller.clear();
                  focus.unfocus();
                },
              },
              child: TextField(
                controller: controller,
                focusNode: focus,
                style: Tokens.body.copyWith(fontSize: touch ? 14 : 13),
                cursorHeight: 16,
                decoration:
                    InputDecoration.collapsed(
                      hintText: 'Find in queue',
                      hintStyle: Tokens.body.copyWith(
                        fontSize: touch ? 14 : 13,
                        color: Tokens.fgFaint,
                      ),
                    ).copyWith(
                      // Not the theme's focus ring: the box is the field.
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                    ),
              ),
            ),
          ),
          ListenableBuilder(
            listenable: controller,
            builder: (context, _) =>
                controller.text.isEmpty && (touch || width < 180)
                ? const SizedBox.shrink()
                : controller.text.isEmpty
                ? ExcludeSemantics(child: KeyCap(apple ? 'Cmd F' : 'Ctrl F'))
                : _Icon(
                    glyph: Glyphs.close,
                    tooltip: 'Clear the search',
                    size: touch ? 40 : 24,
                    onTap: controller.clear,
                  ),
          ),
        ],
      ),
    );
  }
}

/// Add, and its menu on the chevron: a connected pair in the tonal fill.
class _AddSplit extends StatelessWidget {
  const _AddSplit({
    required this.onAdd,
    required this.onMenu,
    required this.popover,
  });

  final VoidCallback onAdd;
  final void Function(Offset at) onMenu;
  final StudioPopoverController popover;

  @override
  Widget build(BuildContext context) {
    final fg = Tokens.onTonal;
    final label = Tokens.label.copyWith(
      fontSize: 13,
      fontWeight: FontWeight.w600,
      color: fg,
    );
    final left = connectedSegmentShape(first: true, last: false, outer: 18);
    final right = connectedSegmentShape(first: false, last: true, outer: 18);
    Widget part(
      ShapeBorder shape,
      String semantics,
      VoidCallback onTap,
      Widget child,
      EdgeInsets padding,
    ) => Semantics(
      button: true,
      label: semantics,
      excludeSemantics: true,
      onTap: onTap,
      child: FocusRing(
        shape: shape,
        child: Material(
          color: Tokens.tonal,
          shape: shape,
          child: InkWell(
            onTap: onTap,
            customBorder: shape,
            child: Container(height: 36, padding: padding, child: child),
          ),
        ),
      ),
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 2,
      children: [
        part(
          left,
          'Add files',
          onAdd,
          Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 6,
            children: [
              GlyphIcon(Glyphs.plus, size: 18, color: fg),
              Text('Add', style: label),
            ],
          ),
          const EdgeInsets.symmetric(horizontal: 14),
        ),
        StudioPopover(
          controller: popover,
          maxWidth: 420,
          semanticLabel: 'Add an address',
          builder: (context) => QueueUrlForm(popover: popover),
          child: Builder(
            builder: (context) => part(
              right,
              'More ways to add',
              () => onMenu(belowBox(context)),
              Center(
                widthFactor: 1,
                child: GlyphIcon(Glyphs.chevronDown, size: 18, color: fg),
              ),
              const EdgeInsets.symmetric(horizontal: 8),
            ),
          ),
        ),
      ],
    );
  }
}

/// What the URL popover hands back: the address typed.
class UrlEntry extends InheritedWidget {
  const UrlEntry({super.key, required this.onAdd, required super.child});

  final ValueChanged<String> onAdd;

  static UrlEntry? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<UrlEntry>();

  @override
  bool updateShouldNotify(UrlEntry old) => old.onAdd != onAdd;
}

/// The address to add, typed.
class QueueUrlForm extends StatefulWidget {
  const QueueUrlForm({super.key, required this.popover});

  final StudioPopoverController popover;

  @override
  State<QueueUrlForm> createState() => _QueueUrlFormState();
}

class _QueueUrlFormState extends State<QueueUrlForm> {
  final _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _add() {
    final url = _text.text.trim();
    if (url.isEmpty) return;
    UrlEntry.of(context)?.onAdd(url);
    widget.popover.close();
  }

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 12,
    children: [
      Text(
        'Add an address',
        style: Tokens.label.copyWith(
          fontSize: 14,
          fontWeight: FontWeight.w600,
          color: Tokens.fg,
        ),
      ),
      TextField(
        controller: _text,
        autofocus: true,
        onSubmitted: (_) => _add(),
        style: Tokens.numeric.copyWith(fontSize: 13),
        decoration: const InputDecoration(
          hintText: 'https://… or a path',
          isDense: true,
        ),
      ),
      Align(
        alignment: AlignmentDirectional.centerEnd,
        child: FilledButton(onPressed: _add, child: const Text('Add')),
      ),
    ],
  );
}

class _Icon extends StatelessWidget {
  const _Icon({
    required this.glyph,
    required this.tooltip,
    required this.onTap,
    this.size = 32,
  });

  final Glyph glyph;
  final String tooltip;
  final VoidCallback onTap;
  final double size;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: tooltip,
    excludeSemantics: true,
    onTap: onTap,
    child: Tooltip(
      message: tooltip,
      child: FocusRing(
        shape: const CircleBorder(),
        child: Material(
          type: MaterialType.transparency,
          shape: const CircleBorder(),
          child: InkWell(
            onTap: onTap,
            customBorder: const CircleBorder(),
            child: SizedBox.square(
              dimension: size,
              child: Center(
                child: GlyphIcon(
                  glyph,
                  size: size >= 32 ? 20 : 16,
                  color: Tokens.fgDim,
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// The Add menu's items.
enum QueueAddWay { files, folder, url, playlist }

Future<QueueAddWay?> showAddMenu(
  BuildContext context,
  Offset at, {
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
  Offset at, {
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

/// The failed entries of [items].
int failedIn(List<Media> items, Map<Media, EntryOutcome> outcomes) =>
    items.where((m) => outcomes[m]?.end == EntryEnd.failed).length;
