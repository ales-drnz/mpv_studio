import 'package:material_ui/material_ui.dart';

import '../ui/layout/layout.dart';
import 'desktop_shell.dart';
import 'inspector_dock.dart';
import 'mini_player.dart';
import 'mobile_shell.dart';
import 'phone_more.dart';
import 'rail_shell.dart';
import 'sections.dart';

/// Builds the mini-player in the shape the shell asks for.
typedef MiniPlayerBuilder =
    Widget Function(BuildContext context, MiniPlayerVariant variant);

/// Picks the navigation chrome for the window ([StudioLayout.navigation]):
/// [MobileShell] with a bottom tab bar on compact windows, [RailShell] on
/// medium and low ones, [DesktopShell] with the sidebar from expanded up.
/// [miniPlayer], when given, is built in the variant that fits: a compact
/// bar above the tab bar, a vertical stack in the rail of a low window,
/// and a full bar elsewhere.
class ShellFrame extends StatelessWidget {
  const ShellFrame({
    super.key,
    required this.section,
    required this.onSelect,
    required this.body,
    this.miniPlayer,
    this.statusBar,
    this.dock,
    this.onCloseNowPlaying,
    this.sidebarTrailing,
    this.moreNotes,
    this.more,
  });

  /// Closes the phone's More, for the shell's Back and Escape.
  final PhoneMoreHandle? more;

  /// What the phone's More says under a row's title, where the app knows.
  final SectionTrailing? moreNotes;

  /// What each sidebar item shows on its right.
  final SectionTrailing? sidebarTrailing;

  final Section section;
  final ValueChanged<Section> onSelect;
  final Widget body;
  final MiniPlayerBuilder? miniPlayer;

  /// The status bar, shown along the foot of the sidebar layout only.
  final WidgetBuilder? statusBar;

  /// Builds the side panel; the sidebar layout shows it while the dock
  /// controller above says it is open and the window is wide enough.
  final WidgetBuilder? dock;

  /// Closes the phone's full-screen Now Playing.
  final VoidCallback? onCloseNowPlaying;

  /// The narrowest window that shows the side panel.
  static const double dockFrom = 1200;

  /// Whether the side panel can show in this window: the sidebar's
  /// layout, [dockFrom] wide or more. Its key, its button and the frame
  /// all ask here.
  static bool dockFits(BuildContext context) =>
      context.layout.navigation == ShellNavigation.sidebar &&
      MediaQuery.sizeOf(context).width >= dockFrom;

  @override
  Widget build(BuildContext context) {
    final layout = context.layout;
    final mini = miniPlayer;
    Widget? build(MiniPlayerVariant v) =>
        mini == null ? null : mini(context, v);
    switch (layout.navigation) {
      case ShellNavigation.bottomBar:
        return MobileShell(
          section: section,
          onSelect: onSelect,
          body: body,
          miniPlayer: build(MiniPlayerVariant.compact),
          onClose: onCloseNowPlaying,
          moreNotes: moreNotes,
          moreTrailing: sidebarTrailing,
          more: more,
        );
      case ShellNavigation.rail:
        return RailShell(
          section: section,
          onSelect: onSelect,
          body: body,
          miniPlayer: layout.isShort ? null : build(MiniPlayerVariant.bar),
          railMiniPlayer: layout.isShort ? build(MiniPlayerVariant.rail) : null,
        );
      case ShellNavigation.sidebar:
        final controller = DockScope.maybeOf(context);
        final dockShown =
            dock != null &&
            controller != null &&
            controller.isOpen &&
            dockFits(context);
        return DesktopShell(
          section: section,
          onSelect: onSelect,
          body: body,
          miniPlayer: build(MiniPlayerVariant.bar),
          statusBar: statusBar?.call(context),
          dock: dockShown ? dock!(context) : null,
          dockWidth: controller?.width ?? 0,
          onDockResize: controller?.resize,
          trailing: sidebarTrailing,
        );
    }
  }
}
