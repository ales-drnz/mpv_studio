import 'package:material_ui/material_ui.dart';

/// The tabs of the side panel.
enum DockTab {
  upNext('Up next'),
  info('Info'),
  chapters('Chapters');

  const DockTab(this.label);

  final String label;
}

/// Whether the side panel is open, on which tab and how wide. One for the
/// shell: the transport bar's toggle, the palette and the panel itself
/// share it.
class DockController extends ChangeNotifier {
  DockController({
    bool open = false,
    DockTab tab = DockTab.upNext,
    double width = defaultWidth,
  }) : _open = open,
       _tab = tab,
       _width = width.clamp(minWidth, maxWidth);

  static const double minWidth = 280;
  static const double maxWidth = 480;
  static const double defaultWidth = 340;

  bool _open;
  DockTab _tab;
  double _width;

  bool get isOpen => _open;
  DockTab get tab => _tab;
  double get width => _width;

  void toggle() {
    _open = !_open;
    notifyListeners();
  }

  void close() {
    if (!_open) return;
    _open = false;
    notifyListeners();
  }

  /// Opens the panel on [tab].
  void show(DockTab tab) {
    if (_open && _tab == tab) return;
    _open = true;
    _tab = tab;
    notifyListeners();
  }

  void resize(double delta) {
    final next = (_width + delta).clamp(minWidth, maxWidth);
    if (next == _width) return;
    _width = next;
    notifyListeners();
  }
}

/// Hands the shell's [DockController] down to the transport bar and the
/// pages; a null controller says this shell has no side panel.
class DockScope extends InheritedNotifier<DockController> {
  const DockScope({
    super.key,
    required DockController? controller,
    required super.child,
  }) : super(notifier: controller);

  static DockController? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<DockScope>()?.notifier;
}
