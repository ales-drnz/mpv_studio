import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../ui/layout/layout.dart';
import '../ui/tokens.dart';
import '../ui/widgets/fade_switch.dart';
import 'sections.dart';

/// A finger that moves the phone's Now Playing, from the mini-player up or
/// from the page down.
abstract interface class PlayerDrag {
  /// The finger moved by [dy], down when positive.
  void dragBy(double dy);

  /// The finger left at [velocity] pixels a second, down when positive:
  /// Now Playing goes on the way it was going.
  void release(double velocity);
}

/// The phone's Now Playing over the sections: how far open it is, what
/// moves it, and where it comes from. The phone's shell hands it to the
/// [SectionStack] and to the mini-player.
class PlayerSheet extends InheritedWidget {
  const PlayerSheet({
    super.key,
    required this.progress,
    required this.drag,
    this.from = Rect.zero,
    this.above = 0,
    this.inset = 0,
    required super.child,
  });

  /// 0 closed, 1 open.
  final Animation<double> progress;
  final PlayerDrag drag;

  /// The mini-player's pill, which Now Playing grows out of.
  final Rect from;

  /// The status bar's strip over the sections, which Now Playing fills with
  /// its own tone.
  final double above;

  /// The home indicator's strip: Now Playing scrolls under it, and ends its
  /// content above it.
  final double inset;

  static PlayerSheet? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PlayerSheet>();

  @override
  bool updateShouldNotify(PlayerSheet old) =>
      old.progress != progress ||
      old.drag != drag ||
      old.from != from ||
      old.above != above ||
      old.inset != inset;
}

/// The pages of the sections, all kept alive and one shown: another one
/// fades in. On a phone Now Playing lies over the rest: the mini-player
/// grows into it, and it goes back into the mini-player.
///
/// A page unseen animates nothing and analyzes no sound; one under Now
/// Playing on its way shows as it was.
class SectionStack extends StatefulWidget {
  const SectionStack({super.key, required this.index, required this.children});

  final int index;

  /// In the order of [Section.values].
  final List<Widget> children;

  @override
  State<SectionStack> createState() => _SectionStackState();
}

class _SectionStackState extends State<SectionStack> {
  static final int _player = Section.nowPlaying.index;

  /// The section under Now Playing: the last other one shown.
  int? _under;

  Animation<double>? _progress;
  bool _raised = false, _covers = false;

  bool get _onPlayer => widget.index == _player;

  void _keepUnder() {
    if (!_onPlayer) _under = widget.index;
  }

  void _follow() {
    final p = _progress?.value;
    final raised = p != null && p > 0, covers = p != null && p >= 1;
    if (raised == _raised && covers == _covers) return;
    setState(() {
      _raised = raised;
      _covers = covers;
    });
  }

  @override
  void initState() {
    super.initState();
    _keepUnder();
  }

  @override
  void didUpdateWidget(SectionStack old) {
    super.didUpdateWidget(old);
    _keepUnder();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final progress = PlayerSheet.maybeOf(context)?.progress;
    if (progress != _progress) {
      _progress?.removeListener(_follow);
      _progress = progress?..addListener(_follow);
    }
    final p = progress?.value;
    _raised = p != null && p > 0;
    _covers = p != null && p >= 1;
  }

  @override
  void dispose() {
    _progress?.removeListener(_follow);
    super.dispose();
  }

  /// Kept alive while hidden, but still, and out of the focus's way: the
  /// pages ask [Visibility] whether to read the sound.
  Widget _page(int i, {required bool shown, required bool live}) => Visibility(
    key: ValueKey(i),
    visible: shown,
    maintainState: true,
    maintainAnimation: true,
    child: TickerMode(enabled: live, child: widget.children[i]),
  );

  @override
  Widget build(BuildContext context) {
    final sheet = PlayerSheet.maybeOf(context);
    final media = MediaQuery.of(context);
    final progress = sheet?.progress ?? kAlwaysCompleteAnimation;
    // On a phone how far open it is says what shows; elsewhere the section.
    final player = _onPlayer || _raised;
    final under = sheet == null ? !_onPlayer : !(_onPlayer && _covers);
    final moving = sheet != null && player && under;
    final others = Stack(
      fit: StackFit.expand,
      children: [
        for (final i in Iterable<int>.generate(widget.children.length))
          if (i != _player)
            _page(
              i,
              shown: under && i == _under,
              live: i == widget.index && !_raised,
            ),
      ],
    );
    return Stack(
      fit: StackFit.expand,
      clipBehavior: Clip.none,
      children: [
        FadeSwitch(
          of: sheet == null && _onPlayer ? null : _under,
          child: RepaintBoundary(child: others),
        ),
        // Both are of one tone: what lies under steps back.
        if (moving)
          Positioned.fill(
            key: const ValueKey('scrim'),
            top: -sheet.above,
            child: IgnorePointer(
              child: AnimatedBuilder(
                animation: progress,
                builder: (context, _) =>
                    ColoredBox(color: Tokens.pageScrim(progress.value)),
              ),
            ),
          ),
        Visibility(
          key: const ValueKey('player'),
          visible: player,
          maintainState: true,
          maintainAnimation: true,
          child: FadeSwitch(
            of: sheet == null && _onPlayer,
            child: LayoutBuilder(
              builder: (context, c) => AnimatedBuilder(
                animation: progress,
                builder: (context, page) => _grown(
                  c.biggest,
                  moving ? sheet : null,
                  progress.value,
                  page!,
                ),
                child: RepaintBoundary(
                  child: FloatingChrome(
                    height: sheet == null ? FloatingChrome.of(context) : 0,
                    child: MediaQuery(
                      data: sheet == null
                          ? media
                          : media.copyWith(
                              padding: media.padding.copyWith(
                                bottom: sheet.inset,
                              ),
                            ),
                      child: TickerMode(
                        enabled: player,
                        child: widget.children[_player],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// [page] in the pill of [sheet] on its way to the whole of [size]. It is
  /// laid out once, at its own size, and only cut by the pill's edge; it
  /// fades in once the mini-player's own content has gone.
  Widget _grown(Size size, PlayerSheet? sheet, double t, Widget page) {
    final above = sheet?.above ?? 0;
    final whole = Rect.fromLTRB(0, -above, size.width, size.height);
    // The top goes with the finger; the sides and the foot are at the
    // screen's edges by half way, so no strip of the page under it is left
    // round it.
    final wide = sheet == null
        ? whole
        : Rect.lerp(sheet.from, whole, math.min(1, t * 2))!;
    final rect = sheet == null
        ? whole
        : Rect.fromLTRB(
            wide.left,
            sheet.from.top + (whole.top - sheet.from.top) * t,
            wide.right,
            wide.bottom,
          );
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned.fromRect(
          rect: rect,
          child: ClipRRect(
            clipBehavior: sheet == null ? Clip.none : Clip.antiAlias,
            borderRadius: BorderRadius.circular(
              sheet == null ? 0 : Tokens.rXl * (1 - t),
            ),
            child: ColoredBox(
              color: sheet == null
                  ? Colors.transparent
                  : Color.lerp(Tokens.surface3, Tokens.surface2, t)!,
              child: OverflowBox(
                alignment: Alignment.topCenter,
                minWidth: size.width,
                maxWidth: size.width,
                minHeight: size.height,
                maxHeight: size.height,
                child: Transform.translate(
                  offset: Offset(0, above * t),
                  child: Opacity(
                    opacity: sheet == null
                        ? 1
                        : ((t - 0.3) / 0.6).clamp(0.0, 1.0),
                    child: page,
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// The scroll of a page on the [PlayerSheet]: a drag down from its top
/// moves the sheet, not the page, and so does the way back up until the
/// sheet is where it was.
class PlayerScrollController extends ScrollController {
  /// Null where the page is no sheet.
  PlayerDrag? drag;

  @override
  ScrollPosition createScrollPosition(
    ScrollPhysics physics,
    ScrollContext context,
    ScrollPosition? oldPosition,
  ) => _PlayerScrollPosition(
    physics: physics,
    context: context,
    oldPosition: oldPosition,
    controller: this,
  );
}

class _PlayerScrollPosition extends ScrollPositionWithSingleContext {
  _PlayerScrollPosition({
    required super.physics,
    required super.context,
    super.oldPosition,
    required this.controller,
  });

  final PlayerScrollController controller;

  /// How far down the finger holds the sheet; null while the page scrolls.
  double? _pulled;

  @override
  void applyUserOffset(double delta) {
    final drag = controller.drag;
    final pulled = _pulled;
    if (drag == null ||
        (pulled == null && (delta <= 0 || pixels > minScrollExtent))) {
      return super.applyUserOffset(delta);
    }
    final to = math.max(0.0, (pulled ?? 0) + delta);
    drag.dragBy(to - (pulled ?? 0));
    _pulled = to;
    // Back where it was: what is left of the move scrolls the page.
    final rest = (pulled ?? 0) + delta;
    if (rest < 0 && maxScrollExtent > minScrollExtent) {
      super.applyUserOffset(rest);
    }
  }

  @override
  void goBallistic(double velocity) {
    if (_pulled == null) return super.goBallistic(velocity);
    _pulled = null;
    controller.drag?.release(-velocity);
    super.goBallistic(0);
  }
}
