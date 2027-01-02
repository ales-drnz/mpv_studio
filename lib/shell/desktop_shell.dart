import 'package:material_ui/material_ui.dart';

import '../ui/layout/transport_presence.dart';
import '../ui/tokens.dart';
import '../ui/widgets/resize_handle.dart';
import 'nav_parts.dart';
import 'sections.dart';
import 'shell_tool_button.dart';
import 'sidebar.dart';
import 'snack_clearance.dart';
import 'ui_memory.dart';

export 'sidebar.dart';
export 'sidebar_marks.dart';

/// The sidebar chrome (expanded windows and up): a tonal sidebar on the
/// left, the section body in a rounded [StagePanel] beside it, and the
/// [miniPlayer], when given, along the bottom under both. There is no
/// drag handle: the sidebar has two widths, full (the search field, the
/// sections grouped under Listen, Process and Tools, Settings at the foot)
/// and collapsed (icons in pill indicators), toggled by the round button
/// at its foot. The theme switch and the shortcut list are commands of
/// the palette. The safe area is applied here; the soft keyboard lifts
/// the whole shell.
class DesktopShell extends StatefulWidget {
  final Section section;
  final ValueChanged<Section> onSelect;
  final Widget body;
  final Widget? miniPlayer;

  /// Along the whole foot of the window, under the sidebar too.
  final Widget? statusBar;

  /// The side panel, to the right of the page and above the transport
  /// bar, [dockWidth] wide; its seam drags through [onDockResize].
  final Widget? dock;
  final double dockWidth;
  final ValueChanged<double>? onDockResize;

  const DesktopShell({
    super.key,
    required this.section,
    required this.onSelect,
    required this.body,
    this.miniPlayer,
    this.statusBar,
    this.dock,
    this.dockWidth = 0,
    this.onDockResize,
    this.trailing,
  });

  /// What each sidebar item shows on its right (counts, dots, badges).
  final SectionTrailing? trailing;

  /// The sidebar width when open and when collapsed.
  static const double openWidth = 232;
  static const double collapsedWidth = 64;

  @override
  State<DesktopShell> createState() => _DesktopShellState();
}

class _DesktopShellState extends State<DesktopShell> {
  /// The grab width of the seam between the page and the side panel.
  static const double _seam = 9;

  /// As the user left it.
  late bool _collapsed =
      UiMemory.recall<bool>(context, 'sidebarCollapsed') ?? false;

  /// Whether the items are laid out narrow. Opening, they stay narrow
  /// until the sidebar has its width, so they never overflow on the way.
  late bool _narrow = _collapsed;

  void _toggle() {
    setState(() {
      _collapsed = !_collapsed;
      if (_collapsed) _narrow = true;
    });
    UiMemory.keep(context, 'sidebarCollapsed', _collapsed);
  }

  @override
  Widget build(BuildContext context) {
    final mini = widget.miniPlayer;
    final status = widget.statusBar;
    // The sidebar covers the left inset, so the stage must not see it;
    // the panel clips the stage, so a full-bleed painter never bleeds over
    // the sidebar.
    final dock = widget.dock;
    Widget stage = withoutLeftInset(
      SafeArea(
        bottom: mini == null && status == null,
        child: StagePanel(
          bottom: mini == null ? Tokens.s8 : 0,
          child: TransportPresence(barShown: mini != null, child: widget.body),
        ),
      ),
    );
    if (dock != null) {
      final width = widget.dockWidth;
      stage = Stack(
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: stage),
              SizedBox(
                width: width + Tokens.s8,
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    0,
                    Tokens.s8,
                    Tokens.s8,
                    mini == null ? Tokens.s8 : 0,
                  ),
                  child: dock,
                ),
              ),
            ],
          ),
          // The grip sits in the gap between the page and the panel.
          Positioned(
            top: 0,
            bottom: 0,
            right: width + Tokens.s8 + Tokens.s4 - _seam / 2,
            width: _seam,
            child: ResizeHandle(
              axis: Axis.vertical,
              hitThickness: _seam,
              label: 'Side panel width',
              quiet: true,
              onDelta: (d) => widget.onDockResize?.call(-d),
            ),
          ),
        ],
      );
    }
    // The chrome is the tonal container; the stage panel and the cards
    // in it sit one and two steps away from it. The transport bar runs
    // along the whole window under the sidebar and the stage, as the
    // board draws it.
    final top = Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Toasts float over the stage, beside the sidebar.
        SnackObstacle(
          edge: SnackEdge.left,
          child: Sidebar(
            section: widget.section,
            onSelect: widget.onSelect,
            collapsed: _collapsed,
            narrow: _narrow,
            onWidthSettled: () {
              if (!_collapsed && _narrow) setState(() => _narrow = false);
            },
            onToggle: _toggle,
            trailing: widget.trailing,
          ),
        ),
        Expanded(child: stage),
      ],
    );
    return ColoredBox(
      color: Tokens.surface2,
      child: liftAboveKeyboard(
        context,
        _withStatus(
          status,
          mini == null
              ? top
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: top),
                    // Toasts float above the transport bar.
                    SnackObstacle(
                      edge: SnackEdge.bottom,
                      child: SafeArea(
                        top: false,
                        bottom: status == null,
                        child: mini,
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }

  /// [content] above the status bar, when there is one.
  Widget _withStatus(Widget? status, Widget content) => status == null
      ? content
      : Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: content),
            SnackObstacle(
              edge: SnackEdge.bottom,
              child: SafeArea(top: false, child: status),
            ),
          ],
        );
}
