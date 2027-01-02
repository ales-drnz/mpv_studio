import 'package:material_ui/material_ui.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../ui/glyphs.dart';
import '../../../ui/tokens.dart';
import '../../../ui/widgets/meta_line.dart';
import '../../../util/media_labels.dart';
import '../../../util/network_wait.dart';
import '../../effects/board/fx_parts.dart';
import '../engine_format.dart';
import '../engine_frame.dart';
import '../engine_snapshot.dart';
import 'buffers_painter.dart';
import 'engine_parts.dart';

class BuffersCard extends StatelessWidget {
  const BuffersCard({
    super.key,
    required this.frame,
    required this.window,
    required this.onWindow,
    this.narrow = false,
    this.chartHeight,
    this.onSetting,
  });

  final EngineFrame frame;
  final double window;

  /// The chart's own height, in a page that scrolls; null, it takes the
  /// room the card has. With it the lanes are named in the chart's margin.
  final double? chartHeight;

  /// A narrow window: the head's line says only the span shown, which
  /// fits beside the segments, not a cut sentence.
  final bool narrow;
  final ValueChanged<double> onWindow;
  final ValueChanged<String>? onSetting;

  static String _span(double w) => w >= 120 && w % 60 == 0 && w > 120
      ? '${(w / 60).round()} min'
      : '${w.round()} s';

  @override
  Widget build(BuildContext context) {
    final f = frame;
    final s = f.state;
    final cache = s.network.demuxerCacheState;
    final pos = s.playback.position;
    final range = cache.seekableRanges
        .where((r) => r.start <= pos && pos <= r.end)
        .firstOrNull;
    final cached = range != null;
    Widget readout(String label, String value, {Color? color}) => Semantics(
      container: true,
      label: '$label: ${metaSpoken(value)}',
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 2,
        children: [
          Text(label, style: fxCap()),
          MetaLine.text(
            value,
            maxLines: null,
            overflow: TextOverflow.clip,
            style: Tokens.numeric.copyWith(
              fontSize: 14,
              color: color ?? Tokens.fg,
            ),
          ),
        ],
      ),
    );
    final playlist = s.playback.playlist;
    final next = playlist.index + 1 < playlist.items.length
        ? playlist.items[playlist.index + 1]
        : null;
    final lastChange = f.changes.isEmpty ? null : f.now - f.changes.last;
    String ago(double secs) {
      final d = Duration(seconds: secs.round());
      return '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';
    }

    final limit = [
      '${secondsOf(s.settings.cache.secs).round()} s',
      '${(s.settings.demuxer.maxBytes / (1 << 20)).round()} MiB',
    ].join(metaSeparator);
    final chart = Semantics(
      label:
          'Cached ahead, prefetch and network over the last '
          '${_span(window)}',
      child: CustomPaint(
        painter: BuffersPainter(
          frame: f,
          window: window,
          target: secondsOf(s.settings.demuxer.readahead),
          palette: Tokens.palette,
          named: chartHeight != null,
        ),
      ),
    );
    final spans = FxSegments<double>(
      label: 'Time shown',
      mono: true,
      options: [
        for (final w in const [30.0, 60.0, 120.0, 600.0]) (w, _span(w)),
      ],
      selected: window,
      onSelect: onWindow,
    );
    return EngineCard(
      foot: chartHeight == null ? 16 : 4,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (chartHeight != null)
            // The spans go under the title when the text is large.
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              runSpacing: 8,
              children: [engineHeading('Buffers'), spans],
            )
          else
            SizedBox(
              height: 28,
              child: Row(
                spacing: 10,
                children: [
                  engineHeading('Buffers'),
                  Expanded(
                    child: MetaLine(
                      [
                        if (!narrow) 'cache and prefetch on one time axis',
                        'last ${_span(window)}',
                      ],
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: fxCap(),
                    ),
                  ),
                  spans,
                ],
              ),
            ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 22,
            runSpacing: chartHeight == null ? 0 : 8,
            children: [
              readout(
                'Buffered to',
                cached ? EngineFormat.clock(range.end) : Tokens.noValue,
              ),
              readout(
                'Behind',
                cached
                    ? '${secondsOf(pos - range.start).clamp(0, 1e9).toStringAsFixed(1)} s'
                    : Tokens.noValue,
              ),
              readout('Speed', EngineFormat.rate(s.network.cacheSpeed)),
              if (s.network.wait.phase != NetworkWaitPhase.none)
                readout(
                  'Network',
                  networkWaitBrief(s.network.wait, DateTime.now()),
                  color: Tokens.amber,
                ),
              readout('Cache limit', limit),
              readout(
                'Prefetch',
                '${s.settings.prefetchPlaylist ? _prefetchState(f) : 'off'}'
                    '${f.prefetchCached > Duration.zero ? '$metaSeparator${secondsOf(f.prefetchCached).toStringAsFixed(1)} s' : ''}',
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (chartHeight case final h?)
            SizedBox(height: h, child: chart)
          else
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 10,
                children: [
                  SizedBox(
                    width: 64,
                    child: LayoutBuilder(
                      builder: (context, c) {
                        final g = BuffersGeometry(Size(100, c.maxHeight));
                        Widget lane(String t, double top) => Positioned(
                          top: top,
                          left: 0,
                          right: 0,
                          child: Text(
                            t,
                            style: Tokens.label.copyWith(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              letterSpacing: 0,
                              color: Tokens.fgDim,
                            ),
                          ),
                        );
                        return Stack(
                          children: [
                            lane('Cached ahead', g.aheadTop + 4),
                            lane('Prefetch', g.prefetchTop + 2),
                            lane('Network', g.speedTop + 2),
                          ],
                        );
                      },
                    ),
                  ),
                  Expanded(child: chart),
                ],
              ),
            ),
          const SizedBox(height: 6),
          if (chartHeight != null && next != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: MetaLine(
                ['Next: ${titleOf(next)}', ?stringExtra(next, 'artist')],
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: fxCap(),
              ),
            ),
          Row(
            spacing: 14,
            children: [
              if (lastChange != null)
                Text('track change ${ago(lastChange)} ago', style: fxCap()),
              // The next track takes the room between; without it the
              // link still keeps to the end.
              if (chartHeight == null && next != null)
                Expanded(
                  child: MetaLine(
                    ['Next: ${titleOf(next)}', ?stringExtra(next, 'artist')],
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: fxCap(),
                  ),
                )
              else
                const Spacer(),
              EngineLinkText(
                label: 'Prefetch settings',
                glyph: Glyphs.gear,
                onTap: onSetting == null ? null : () => onSetting!('prefetch'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  static String _prefetchState(EngineFrame f) =>
      f.marks.isEmpty ? 'idle' : f.marks.last.state.name;
}
