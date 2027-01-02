import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../features/queue/queue_details.dart';
import '../features/queue/widgets/queue_tile.dart';
import '../studio/playback_issues.dart';
import '../ui/glyphs.dart';
import '../ui/tokens.dart';
import '../ui/widgets/edge_hairline.dart';
import '../ui/widgets/focus_ring.dart';
import '../ui/widgets/meta_line.dart';
import '../util/duration_format.dart';
import '../util/reactive.dart';
import 'dock_list_parts.dart';

/// The Up next tab: the entry on, those after it, and how long they last.
class DockUpNext extends StatelessWidget {
  const DockUpNext({
    super.key,
    required this.player,
    required this.guard,
    this.details,
    this.onOpenQueue,
  });

  final VoidCallback? onOpenQueue;

  final PlayerApi player;
  final CallGuard guard;
  final ValueListenable<Map<Media, LoadedDetails>>? details;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: details ?? _noDetails,
    builder: (context, loaded, _) => _list(context, loaded),
  );

  static final _noDetails = ValueNotifier<Map<Media, LoadedDetails>>(const {});

  /// Where the queue came from, as the caption's note: the playlist file.
  String? _from() {
    final path = player.state.file.playlistPath;
    if (path.isEmpty) return null;
    return 'from ${path.split(RegExp(r'[\\/]')).last}';
  }

  Widget _list(BuildContext context, Map<Media, LoadedDetails> loaded) =>
      Live<Playlist>(
        stream: player.stream.playlist,
        initial: player.state.playback.playlist,
        builder: (context, playlist) {
          final items = playlist.items;
          if (items.isEmpty) {
            return const DockEmpty('The queue is empty');
          }
          // The first entry after the current one (all of them before
          // the queue starts).
          final next = playlist.index + 1;
          Widget row(int i) {
            final info = QueueRowInfo.of(items[i], loaded[items[i]]);
            final current = i == playlist.index;
            final sub = [?info.artist, ?info.album].join(metaSeparator);
            return DockRow(
              title: info.title,
              subtitle: sub.isEmpty ? info.origin.label : sub,
              trailing: info.duration == null
                  ? null
                  : formatDuration(info.duration!),
              current: current,
              cover: QueueThumb(
                artUrl: info.artUrl,
                current: current,
                player: player,
                size: 36,
                radius: Tokens.rXs,
                seed: info.album ?? info.title,
              ),
              lead: current
                  ? GlyphIcon(Glyphs.eq, size: 14, color: Tokens.fg)
                  : Text(
                      '${i + 1}',
                      style: Tokens.numeric.copyWith(
                        fontSize: 11.5,
                        color: Tokens.fgFaint,
                      ),
                    ),
              onTap: current ? null : () => guard(() => player.jump(i)),
            );
          }

          // Built as it scrolls: a queue can hold thousands of entries.
          final current = playlist.index >= 0;
          final head = current ? 2 : 0;
          final rest = items.length - next;
          // The foot: how many come after this one, how long they last,
          // and the way to the Queue page.
          var known = Duration.zero;
          for (var i = next; i < items.length; i++) {
            known +=
                QueueRowInfo.durationOf(items[i], loaded[items[i]]) ??
                Duration.zero;
          }
          final foot = Container(
            height: 40,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            foregroundDecoration: EdgeHairline(Tokens.line, top: true),
            child: Row(
              children: [
                MetaLine(
                  [
                    '${math.max(rest, 0)} after this',
                    if (known > Duration.zero) formatDuration(known),
                  ],
                  overflow: TextOverflow.clip,
                  style: Tokens.numeric.copyWith(
                    fontSize: 11.5,
                    color: Tokens.fgDim,
                  ),
                ),
                const Spacer(),
                if (onOpenQueue != null)
                  Semantics(
                    button: true,
                    label: 'Open Queue',
                    excludeSemantics: true,
                    onTap: onOpenQueue,
                    child: FocusRing(
                      child: InkWell(
                        onTap: onOpenQueue,
                        customBorder: Tokens.shape(Tokens.rXs),
                        child: SizedBox(
                          height: 40,
                          child: Center(
                            widthFactor: 1,
                            child: Text(
                              'Open Queue',
                              style: Tokens.label.copyWith(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: Tokens.fg,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          );
          final list = ListView.builder(
            // The right 12 is the scroll bar's gutter.
            padding: const EdgeInsets.fromLTRB(8, 0, Tokens.scrollGutter, 8),
            itemCount: head + 1 + math.max(rest, 0),
            itemBuilder: (context, i) {
              if (current && i == 0) {
                return const DockListCaption('Now playing');
              }
              if (current && i == 1) return dockRowGap(row(playlist.index));
              if (i == head) {
                return rest > 0
                    ? DockListCaption('Up next', note: _from())
                    : const Padding(
                        padding: EdgeInsets.only(top: Tokens.s16),
                        child: DockEmpty('Nothing after this track'),
                      );
              }
              return dockRowGap(row(next + i - head - 1));
            },
          );
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: list),
              foot,
            ],
          );
        },
      );
}
