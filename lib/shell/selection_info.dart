import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../features/queue/queue_details.dart' hide tagOf;
import '../ui/glyphs.dart';
import '../ui/tokens.dart';
import '../ui/widgets/meta_line.dart';
import '../ui/widgets/tonal_cover.dart';
import '../util/delivery.dart';
import '../util/duration_format.dart';
import '../util/home_folder.dart';
import '../util/media_labels.dart';
import '../util/show_in_folder.dart';
import 'dock_info.dart';
import 'info_card_view.dart';

/// The side panel's Info for entries picked on the Queue page: their
/// covers stacked, how many and which rows, a summary (length, artists,
/// albums, sources, formats) and their locations to copy or show.
class SelectionInfo extends StatelessWidget {
  const SelectionInfo({
    super.key,
    required this.picked,
    required this.items,
    required this.details,
  });

  final List<Media> picked;
  final List<Media> items;
  final Map<Media, LoadedDetails> details;

  @override
  Widget build(BuildContext context) {
    final summary = SelectionSummary.of(picked, items, details);
    final rows = summary.rows;
    final n = picked.length;
    final locations = summary.locations;
    final reveal = summary.local ? showInFolder : null;
    final cover = Stack(
      children: [
        for (final (k, seed)
            in summary.covers.take(3).toList().reversed.indexed)
          Positioned(
            left: (math.min(n, 3) - 1 - k) * 12.0,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(Tokens.rSm),
              child: SizedBox.square(
                dimension: 52,
                child: TonalCover(seed: seed),
              ),
            ),
          ),
      ],
    );
    return ListView(
      // The right 12 is the scroll bar's gutter.
      padding: const EdgeInsets.fromLTRB(8, 0, Tokens.scrollGutter, 8),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 8, 8, 12),
          child: Row(
            spacing: 12,
            children: [
              SizedBox(
                width: 52 + 12.0 * (math.min(n, 3) - 1),
                height: 52,
                child: cover,
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      n == 1 ? '1 track selected' : '$n tracks selected',
                      style: Tokens.heading.copyWith(
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    MetaLine(
                      [
                        '${rows.length == 1 ? 'row' : 'rows'} '
                            '${rows.take(8).join(', ')}'
                            '${rows.length > 8 ? '…' : ''}',
                        'follows the selection',
                      ],
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Tokens.body.copyWith(
                        fontSize: 12.5,
                        color: Tokens.fgDim,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        InfoCardView((
          title: 'Selection',
          note: null,
          rows: [
            ('Total time', summary.length),
            ('Artists', summary.artists),
            ('Albums', '${summary.albums}'),
            ('Sources', summary.sources),
            ('Formats', summary.formats),
          ],
          box: null,
        )),
        Container(
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.fromLTRB(4, 4, 4, 6),
          decoration: ShapeDecoration(
            color: Tokens.surface,
            shape: Tokens.shape(Tokens.rMd),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 10, 8, 4),
                child: Semantics(
                  header: true,
                  child: Text(
                    'Locations',
                    style: Tokens.label.copyWith(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: Tokens.fgFaint,
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 2, 8, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 4,
                  children: [
                    for (final l in locations.take(6))
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        decoration: ShapeDecoration(
                          color: Tokens.inset,
                          shape: Tokens.shape(10),
                        ),
                        child: Text(
                          _tilde(l),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Tokens.numeric.copyWith(
                            fontSize: 11,
                            height: 1.4,
                            color: Tokens.fgDim,
                          ),
                        ),
                      ),
                    if (locations.length > 6)
                      Text(
                        'and ${locations.length - 6} more',
                        style: Tokens.numeric.copyWith(
                          fontSize: 11,
                          color: Tokens.fgFaint,
                        ),
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                child: Row(
                  spacing: 8,
                  children: [
                    InfoButton(
                      glyph: Glyphs.copy,
                      label: 'Copy locations',
                      tonal: true,
                      onTap: () => Clipboard.setData(
                        ClipboardData(text: locations.join('\n')),
                      ),
                    ),
                    if (reveal != null)
                      InfoButton(
                        glyph: Glyphs.folder,
                        label: 'Show in folder',
                        onTap: () => reveal(picked.first.uri),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  static String _tilde(String path) {
    final home = homeFolder();
    if (home == null || home.isEmpty) return path;
    return path.startsWith('$home/') ? '~${path.substring(home.length)}' : path;
  }
}

/// What the entries picked have in common, as the panel says it.
@immutable
class SelectionSummary {
  const SelectionSummary({
    required this.rows,
    required this.covers,
    required this.length,
    required this.artists,
    required this.albums,
    required this.sources,
    required this.formats,
    required this.locations,
    required this.local,
  });

  /// The summary of [picked] among the queue's [items], with what the
  /// engine read of each in [details].
  factory SelectionSummary.of(
    List<Media> picked,
    List<Media> items,
    Map<Media, LoadedDetails> details,
  ) {
    final infos = [for (final m in picked) QueueRowInfo.of(m, details[m])];
    final formats = [
      for (final m in picked) entryFormat(m, details[m]).split(' ').first,
    ];
    final artists = {for (final i in infos) ?i.artist};
    final known = infos.fold(
      Duration.zero,
      (sum, i) => sum + (i.duration ?? Duration.zero),
    );
    return SelectionSummary(
      rows: [
        for (final m in picked)
          if (items.indexOf(m) case final i when i >= 0) i + 1,
      ]..sort(),
      covers: [for (final i in infos) i.album ?? i.title],
      length:
          '${formatDuration(known)}'
          '${infos.any((i) => i.duration == null) ? ' +' : ''}',
      artists: switch (artists.length) {
        0 => Tokens.noValue,
        1 => artists.first,
        final n => '${artists.first} +${n - 1}',
      },
      albums: {for (final i in infos) ?i.album}.length,
      sources: [
        for (final MapEntry(:key, :value) in _tally([
          for (final i in infos)
            switch (i.origin) {
              MediaOrigin.file || MediaOrigin.smb => 'Local',
              final o => o.label,
            },
        ]).entries)
          '$key $value',
      ].join(metaSeparator),
      formats: [
        for (final MapEntry(:key, :value) in _tally(formats).entries)
          '$key ×$value',
        if (formats.every(isLossless)) 'lossless',
      ].join(metaSeparator),
      locations: [for (final m in picked) shareableLocation(m)],
      local: picked.every(
        (m) => originOf(m) == MediaOrigin.file && !m.uri.contains('://'),
      ),
    );
  }

  /// Their places in the queue, from 1.
  final List<int> rows;

  /// What each entry's cover is drawn from.
  final List<String> covers;

  /// How long they last, with a plus when some do not say.
  final String length;

  /// The first artist, and how many more.
  final String artists;
  final int albums;

  /// How many come from where, and how many are in which format.
  final String sources, formats;
  final List<String> locations;

  /// Whether all are files of this computer.
  final bool local;

  static Map<String, int> _tally(List<String> names) {
    final counts = <String, int>{};
    for (final n in names) {
      counts[n] = (counts[n] ?? 0) + 1;
    }
    return counts;
  }
}
