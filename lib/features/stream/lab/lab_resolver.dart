import 'package:flutter/material.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart' show Media;

import '../../../shell/ui_memory.dart';
import '../../../ui/glyphs.dart';
import '../../../ui/tokens.dart';
import '../../../ui/widgets/table_columns.dart';
import '../../../ui/widgets/controls/board_rows.dart';
import '../resolver_tab.dart'
    show signableUrlProblem, signedExamples, signedMedia;
import '../signed_url_resolver.dart';
import '../stream_actions.dart';
import '../widgets/reference_list.dart' show PlaylistBuilder, playingOrigin;
import 'lab_parts.dart';
import 'lab_streams.dart';

/// What the log calls an outcome: a signed link handed out on a retry
/// renewed an expired one.
String outcomeLabel(ResolveLogEntry e) => switch (e.outcome) {
  ResolveOutcome.signed => e.isRetry ? 'renewed' : 'signed',
  ResolveOutcome.expired => 'expired',
  ResolveOutcome.kept => 'kept',
};

/// The Resolver tab of the Lab board: `Player.setSourceResolver` at work
/// on links that expire. The switch hands out an expired link first, the
/// signed streams and a URL field play through the resolver, and the log
/// lists every call as a table: when, the URL mpv was opening, what came
/// of it and how long it took; the retry carries the amber bar.
class LabResolver extends StatefulWidget {
  const LabResolver({
    super.key,
    required this.actions,
    required this.resolver,
    required this.recent,
  });

  final StreamActions actions;
  final SignedUrlResolver resolver;
  final LabRecent recent;

  @override
  State<LabResolver> createState() => _LabResolverState();
}

class _LabResolverState extends State<LabResolver> {
  String? _problem;

  void _send(String url, Future<void> Function(Media media) send) {
    final problem = signableUrlProblem(url);
    setState(() => _problem = problem);
    if (problem != null) return;
    final media = signedMedia(url);
    widget.recent.add(media);
    send(media);
  }

  @override
  Widget build(BuildContext context) {
    final a = widget.actions;
    final r = widget.resolver;
    return PlaylistBuilder(
      player: a.player,
      builder: (context, pl) => ListenableBuilder(
        listenable: r,
        builder: (context, _) {
          final origin = playingOrigin(pl);
          final log = r.log;
          return ListView(
            padding: const EdgeInsets.only(bottom: 16),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 14, 20, 10),
                child: Row(
                  children: [
                    LabToggle(
                      label: 'First link expired',
                      value: r.simulateExpiry,
                      onChanged: (v) => r.simulateExpiry = v,
                    ),
                    const Spacer(),
                    BoardTextButton(
                      label: 'Clear the log',
                      glyph: Glyphs.trash,
                      onTap: log.isEmpty ? null : r.clearLog,
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 0, 20, 10),
                child: LabUrlField(
                  hint: 'URL to sign, e.g. http://localhost:8000/a.flac',
                  onPlay: (url) => _send(url, a.play),
                  onQueue: (url) => _send(url, (m) => a.enqueue([m])),
                ),
              ),
              if (_problem != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(38, 0, 20, 10),
                  child: Semantics(
                    liveRegion: true,
                    child: Text(
                      _problem!,
                      style: Tokens.label.copyWith(color: Tokens.red),
                    ),
                  ),
                ),
              LabColumns(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const LabTableHeader(),
                    for (final c in signedExamples) ...[
                      LabGroupHeader(c.name, c.items.length),
                      for (final item in c.items)
                        LabStreamRow(
                          item: item,
                          media: signedMedia(item.url, title: item.label),
                          playing:
                              signedMedia(item.url, title: item.label).uri ==
                              origin,
                          actions: a,
                          recent: widget.recent,
                          glyph: Glyphs.lock,
                        ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 14),
              LabGroupHeader('Calls', log.length),
              const SizedBox(height: 4),
              _LogColumns(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const _LogHeader(),
                    if (log.isEmpty)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(24, 12, 20, 0),
                        child: Text(
                          'No call yet: play a signed link.',
                          style: Tokens.body.copyWith(
                            fontSize: 13,
                            color: Tokens.fgFaint,
                          ),
                        ),
                      ),
                    for (final e in log) _LogRow(e),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 12, 20, 0),
                child: Text(
                  'A resolver runs right before each stream opens, and once '
                  'more after a failed open with isRetry set, so an expired '
                  'link can be renewed. The amber bar marks the retry. This '
                  'one signs links on the device; the app chains it after '
                  'the Plex resolver.',
                  style: Tokens.body.copyWith(
                    fontSize: 12.5,
                    height: 1.5,
                    color: Tokens.fgFaint,
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// The log's columns: time, the URL, the outcome, how long it took.
const _logColumns = [
  TableColumn('Time', width: 96, initial: 96, min: 72, max: 200),
  TableColumn('URL mpv was opening'),
  TableColumn('Outcome', width: 70, initial: 70, min: 56, max: 160),
  TableColumn('Took', width: 64, end: true),
];

/// The log's columns for its header and rows, resized from the header and
/// kept between sessions.
class _LogColumns extends StatelessWidget {
  const _LogColumns({required this.child});

  final Widget child;

  static String _key(TableColumn c) => 'labLogColumn.${c.label}';

  @override
  Widget build(BuildContext context) => ResizableColumns(
    columns: _logColumns,
    gap: 12,
    inset: 40,
    restored: [
      for (final c in _logColumns)
        c.resizable ? UiMemory.recall<double>(context, _key(c)) : null,
    ],
    onKeep: (widths) {
      for (final (i, c) in _logColumns.indexed) {
        if (c.resizable) UiMemory.keep(context, _key(c), widths[i]);
      }
    },
    child: child,
  );
}

class _LogHeader extends StatelessWidget {
  const _LogHeader();

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const TableHeader(padding: EdgeInsets.only(left: 24, right: 16)),
      Container(height: 1, color: Tokens.line),
    ],
  );
}

class _LogRow extends StatelessWidget {
  const _LogRow(this.entry);

  final ResolveLogEntry entry;

  static String _clock(DateTime t) {
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(t.hour)}:${two(t.minute)}:${two(t.second)}.'
        '${t.millisecond.toString().padLeft(3, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final e = entry;
    final inner = SignedUrlResolver.unwrap(e.uri);
    final shown = inner == null
        ? e.uri
        : 'signed://${inner.replaceFirst(RegExp('^https?://'), '')}';
    final label = outcomeLabel(e);
    final (fg, edge) = switch (label) {
      'expired' => (Tokens.amber, Tokens.amber.withValues(alpha: 0.4)),
      'kept' => (Tokens.fgFaint, Tokens.line2),
      _ => (Tokens.green, Tokens.green.withValues(alpha: 0.4)),
    };
    final ms = e.elapsed.inMicroseconds / 1000;
    return Semantics(
      container: true,
      label:
          '${e.isRetry ? 'Retry, ' : ''}$shown, $label, '
          '${ms.round()} milliseconds',
      excludeSemantics: true,
      child: SizedBox(
        height: 34,
        child: Stack(
          children: [
            Positioned.fill(
              child: Padding(
                padding: const EdgeInsets.only(left: 24, right: 16),
                child: TableCells(
                  children: [
                    Text(
                      _clock(e.at),
                      maxLines: 1,
                      overflow: TextOverflow.clip,
                      style: labMono.copyWith(color: Tokens.fgFaint),
                    ),
                    Text(
                      '${e.isRetry ? 'retry · ' : ''}$shown',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: labMono.copyWith(color: Tokens.fg),
                    ),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Container(
                        height: 20,
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        alignment: Alignment.center,
                        decoration: ShapeDecoration(
                          shape: Tokens.shape(
                            6,
                            side: BorderSide(
                              color: edge,
                              strokeAlign: BorderSide.strokeAlignInside,
                            ),
                          ),
                        ),
                        child: Text(
                          label,
                          style: Tokens.numeric.copyWith(
                            fontSize: 11,
                            color: fg,
                          ),
                        ),
                      ),
                    ),
                    Text(
                      ms < 1 ? '<1 ms' : '${ms.round()} ms',
                      textAlign: TextAlign.right,
                      maxLines: 1,
                      style: labMono,
                    ),
                  ],
                ),
              ),
            ),
            if (e.isRetry)
              Positioned(
                left: 8,
                top: 7,
                bottom: 7,
                child: Container(
                  width: 3,
                  decoration: ShapeDecoration(
                    color: Tokens.amber,
                    shape: Tokens.shape(2),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
