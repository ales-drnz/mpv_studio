import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../../../shell/phone_more.dart';
import '../../../ui/glyphs.dart';
import '../../../ui/layout/layout.dart';
import '../../../ui/tokens.dart';
import '../../effects/board/fx_parts.dart' show FxIconButton;
import '../console_controller.dart';
import 'command_line.dart';
import 'console_parts.dart';
import 'console_side.dart';

/// The Console without the desktop's frame: a phone held upright, a
/// tablet, a narrow window. The same log, search, levels, Reference,
/// History and watches as the board, one above the other: the side
/// panel's tabs join the log's, and the command line stays at the foot of
/// them all, above the keyboard.
class ConsoleColumn extends StatelessWidget {
  const ConsoleColumn(this.console, {super.key, this.onSetting});

  final ConsoleController console;

  /// Opens a setting by its id.
  final ValueChanged<String>? onSetting;

  /// From this width the side panel stands beside the log, as on the
  /// board, and there are no tabs.
  static const double _besideAt = 900;

  /// Below this height, a phone on its side or with the keyboard up, the
  /// tabs and the levels share a line.
  static const double _lowAt = 440;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, page) {
        final beside = page.maxWidth >= _besideAt;
        final low = page.maxHeight < _lowAt;
        final pane = !beside && console.paneShown;
        console.watches.keep(
          (beside || pane) &&
              console.tab == ConsoleSideTab.watches &&
              Visibility.of(context),
        );
        final tap = context.layout.minTap;
        return CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.keyL, control: true):
                console.clear,
            const SingleActivator(LogicalKeyboardKey.keyF, control: true):
                console.openSearch,
            const SingleActivator(LogicalKeyboardKey.f3): () => console.step(1),
            const SingleActivator(LogicalKeyboardKey.f3, shift: true): () =>
                console.step(-1),
          },
          child: PageFrame(
            title: 'Console',
            onBack: PhoneMoreScope.maybeOf(context),
            scrollable: false,
            maxWidth: beside ? Breakpoints.full : Breakpoints.wide,
            actions: [
              if (!pane) ...[
                FxIconButton(
                  glyph: Glyphs.search,
                  tooltip: console.searching
                      ? 'Close the search'
                      : 'Search the log',
                  size: tap,
                  selected: console.searching,
                  color: console.searching ? Tokens.onAccentContainer : null,
                  fill: console.searching ? Tokens.accentContainer : null,
                  onTap: console.searching
                      ? console.closeSearch
                      : console.openSearch,
                ),
                const SizedBox(width: 4),
                FxIconButton(
                  glyph: Glyphs.followLog,
                  tooltip: console.follow.following
                      ? 'Stop following new lines'
                      : 'Follow new lines',
                  size: tap,
                  selected: console.follow.following,
                  color: console.follow.following
                      ? Tokens.onAccentContainer
                      : null,
                  fill: console.follow.following
                      ? Tokens.accentContainer
                      : null,
                  onTap: console.toggleFollow,
                ),
              ],
              Builder(
                builder: (context) => FxIconButton(
                  glyph: Glyphs.moreV,
                  tooltip: 'More',
                  size: tap,
                  onTap: () => showConsoleMenu(context, console),
                ),
              ),
            ],
            bottom: _head(beside: beside, low: low, pane: pane),
            body: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: ScrollRoom.fixed(child: _body(pane: pane)),
                ),
                if (beside)
                  SizedBox(
                    width: kConsoleSideWidth,
                    child: ConsoleSidePanel(console, onSetting: onSetting),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// Under the title: the tabs, then the levels and the modules (or what
  /// to do with the lines picked), then the search while it is open.
  Widget _head({required bool beside, required bool low, required bool pane}) {
    final sel = console.log.selection;
    Widget across(List<Widget> children) => SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      // What does not fit runs to the edge of the screen, not of the
      // page's margin: it reads as going on.
      clipBehavior: Clip.none,
      child: Row(spacing: 8, children: children),
    );
    final tabs = ListenableBuilder(
      listenable: console.watches,
      builder: (context, _) => ConsoleTabs(
        withLog: true,
        tab: console.paneShown ? console.tab : null,
        onTab: console.showPane,
        history: console.line.history.runs.length,
        watches: console.watches.length,
      ),
    );
    final filters = [
      ConsoleLevelRow(console, compact: low),
      ConsoleModules(console),
    ];
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          if (!beside && !(low && sel != null && !pane))
            across([tabs, if (low && !pane) ...filters]),
          if (!pane)
            if (sel != null)
              _picked(sel)
            else if (beside || !low)
              across(filters),
          if (!pane && console.searching) ConsoleSearch(console),
        ],
      ),
    );
  }

  /// The lines picked: how many, and what to do with them.
  Widget _picked((int, int) sel) {
    final n = sel.$2 - sel.$1 + 1;
    final module = n == 1 ? console.log.shown.lines[sel.$1].module : '';
    return SizedBox(
      height: 40,
      child: Row(
        spacing: 8,
        children: [
          FxIconButton(
            glyph: Glyphs.close,
            tooltip: 'Drop the selection',
            size: 40,
            onTap: console.log.dropPicked,
          ),
          Expanded(
            child: Text(
              n == 1 ? '1 line' : '$n lines',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Tokens.body.copyWith(fontWeight: FontWeight.w600),
            ),
          ),
          if (module.isNotEmpty)
            Flexible(
              flex: 2,
              child: _PickedAction(
                label: 'Only $module',
                glyph: Glyphs.filter,
                onTap: () => console.log
                  ..modules = {module}
                  ..dropPicked(),
              ),
            ),
          _PickedAction(
            label: 'Copy',
            glyph: Glyphs.copy,
            onTap: console.copyPicked,
          ),
        ],
      ),
    );
  }

  /// The log, or the tab picked, with the command line under it.
  Widget _body({required bool pane}) {
    final line = console.line;
    final active = line.active;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: Stack(
            key: console.logKey,
            children: [
              Positioned.fill(
                child: pane
                    ? ConsolePane(console, onSetting: onSetting)
                    : Material(
                        color: Tokens.surface,
                        shape: Tokens.shape(Tokens.rLg),
                        clipBehavior: Clip.antiAlias,
                        child: ConsoleLogTable(
                          console,
                          stacked: true,
                          onTapRow: console.pickByTouch,
                        ),
                      ),
              ),
              // Over the foot of the log, right above the line it
              // completes: it scrolls rather than push the field down.
              if (line.result.suggestions.isNotEmpty)
                Positioned.fill(
                  child: Align(
                    alignment: Alignment.bottomCenter,
                    child: ConsoleCompletion(console),
                  ),
                ),
            ],
          ),
        ),
        TapRegion(
          groupId: console.inputGroup,
          onTapOutside: (_) => line.dismiss(),
          child: Builder(
            builder: (context) => Padding(
              padding: EdgeInsets.only(top: 8, bottom: PageEnd.of(context)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (active != null && active.signature.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: SignatureLine(command: active, arg: line.argument),
                    ),
                  ConsoleCommandField(console),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// A named action on the lines picked.
class _PickedAction extends StatelessWidget {
  const _PickedAction({
    required this.label,
    required this.glyph,
    required this.onTap,
  });

  final String label;
  final Glyph glyph;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: label,
    excludeSemantics: true,
    onTap: onTap,
    child: Material(
      color: Tokens.tonal,
      shape: Tokens.pill,
      child: InkWell(
        onTap: onTap,
        customBorder: Tokens.pill,
        child: Container(
          height: 40,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 6,
            children: [
              GlyphIcon(glyph, size: 16, color: Tokens.onTonal),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Tokens.body.copyWith(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: Tokens.onTonal,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
