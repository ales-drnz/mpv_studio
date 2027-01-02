import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../../../ui/glyphs.dart';
import '../../../ui/tokens.dart';
import '../../../ui/undo.dart' show isEditingText;
import '../console_controller.dart';
import 'command_line.dart';
import 'console_parts.dart';
import 'console_side.dart';
import 'console_toolbar.dart';

/// The Console as the design board draws it: one toolbar (levels with
/// their counts, the search, the modules, Follow, ⋯, the side panel),
/// the log in columns, the command line with its completion at the
/// caret, and the side panel's Reference, History and Watches.
class ConsoleBoard extends StatelessWidget {
  const ConsoleBoard(this.console, {super.key, this.onSetting});

  final ConsoleController console;

  /// Opens a setting by its id.
  final ValueChanged<String>? onSetting;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, page) {
        final side = console.side ?? page.maxWidth >= 1000;
        // Hidden (the shell keeps the page built behind another): no
        // reading four times a second of what nobody sees.
        console.watches.keep(
          side &&
              console.tab == ConsoleSideTab.watches &&
              Visibility.of(context),
        );
        return CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.keyL, control: true):
                console.clear,
            const SingleActivator(LogicalKeyboardKey.keyF, control: true):
                console.searchFocus.requestFocus,
            const SingleActivator(LogicalKeyboardKey.f3): () => console.step(1),
            const SingleActivator(LogicalKeyboardKey.f3, shift: true): () =>
                console.step(-1),
            const SingleActivator(LogicalKeyboardKey.f1): console.showReference,
          },
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _ConsoleToolbar(console, sideOn: side, width: page.maxWidth),
              Container(height: 1, color: Tokens.line),
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: _LogAndLine(console)),
                    if (side) ...[
                      Container(width: 1, color: Tokens.line),
                      SizedBox(
                        width: kConsoleSideWidth - 1,
                        child: ConsoleSidePanel(console, onSetting: onSetting),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _ConsoleToolbar extends StatelessWidget {
  const _ConsoleToolbar(
    this.console, {
    required this.sideOn,
    required this.width,
  });

  final ConsoleController console;
  final bool sideOn;

  /// The page's width.
  final double width;

  @override
  Widget build(BuildContext context) {
    // A narrow page gives the search a line of its own under the bar,
    // where it has the room to be typed in.
    final lowSearch = width < 900;
    final search = ConsoleSearch(console);
    final bar = Container(
      height: 56,
      padding: const EdgeInsets.only(left: 24, right: 12),
      child: Row(
        spacing: 8,
        children: [
          // The left group gives way first: the search narrows when the
          // levels and their counts need the room.
          Expanded(
            child: Row(
              spacing: 8,
              children: [
                // A narrow page leaves its name to the sidebar, the room
                // to the search.
                if (width >= 1100)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: Text(
                      'Console',
                      style: Tokens.body.copyWith(
                        fontSize: 20,
                        height: 28 / 20,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ConsoleLevelRow(console, compact: width < 1000),
                if (!lowSearch) Flexible(child: search),
                ConsoleModules(console),
              ],
            ),
          ),
          FollowToggle(
            on: console.follow.following,
            onTap: console.toggleFollow,
          ),
          ToolbarIcon(
            glyph: Glyphs.more,
            tooltip: 'More',
            onTap: (context) => showConsoleMenu(context, console),
          ),
          ToolbarIcon(
            glyph: Glyphs.dock,
            tooltip: sideOn ? 'Hide the side panel' : 'Show the side panel',
            on: sideOn,
            onTap: (_) => console.showSide(!sideOn),
          ),
        ],
      ),
    );
    if (!lowSearch) return bar;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        bar,
        Padding(
          // The whole line, its right edge under the bar's last button.
          padding: const EdgeInsets.fromLTRB(24, 0, 12, 10),
          child: search,
        ),
      ],
    );
  }
}

/// The log with the completion over its foot, and the command line.
class _LogAndLine extends StatelessWidget {
  const _LogAndLine(this.console);

  final ConsoleController console;

  @override
  Widget build(BuildContext context) {
    final line = console.line;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: LayoutBuilder(
            builder: (context, c) => Stack(
              key: console.logKey,
              children: [
                Positioned.fill(
                  child: CallbackShortcuts(
                    bindings: {
                      const SingleActivator(
                        LogicalKeyboardKey.keyC,
                        control: true,
                      ): () {
                        if (!isEditingText()) console.copyPicked();
                      },
                      const SingleActivator(LogicalKeyboardKey.escape): () =>
                          console.log.dropPicked(),
                    },
                    child: Focus(
                      focusNode: console.logFocus,
                      child: ConsoleLogTable(
                        console,
                        onTapRow: (i) {
                          console.logFocus.requestFocus();
                          console.log.pick(
                            i,
                            extend: HardwareKeyboard.instance.isShiftPressed,
                          );
                        },
                      ),
                    ),
                  ),
                ),
                if (line.result.suggestions.isNotEmpty)
                  Positioned(
                    left: _cardLeft(context, c.maxWidth),
                    bottom: 3,
                    child: ConsoleCompletion(console),
                  ),
              ],
            ),
          ),
        ),
        Container(height: 1, color: Tokens.line),
        TapRegion(
          groupId: console.inputGroup,
          onTapOutside: (_) => line.dismiss(),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 10, 20, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ConsoleCommandField(console),
                SignatureLine(command: line.active, arg: line.argument),
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// Where the completion card starts: by the token being completed.
  double _cardLeft(BuildContext context, double width) {
    final line = console.line;
    final style = TextStyle(
      fontFamily: Tokens.mono,
      fontSize: 14,
      fontWeight: FontWeight.w400,
    );
    double measure(String s, [FontWeight? w]) {
      final p = TextPainter(
        text: TextSpan(
          text: s,
          style: style.copyWith(fontWeight: w),
        ),
        textDirection: TextDirection.ltr,
        textScaler: MediaQuery.textScalerOf(context),
      )..layout();
      final out = p.width;
      p.dispose();
      return out;
    }

    final start = line.result.tokenStart.clamp(0, line.input.text.length);
    final x =
        24 +
        kPromptInset +
        measure('›', FontWeight.w600) +
        8 +
        measure(line.input.text.substring(0, start));
    return (x - 22).clamp(8, math.max(8, width - CompletionCard.width - 8));
  }
}
