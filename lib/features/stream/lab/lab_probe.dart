import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../shell/sections.dart';
import '../../../ui/glyphs.dart';
import '../../../ui/layout/layout.dart';
import '../../../ui/tokens.dart';
import '../../../ui/widgets/focus_ring.dart';
import '../../../ui/widgets/meta_line.dart';
import '../../../util/network_wait.dart';
import '../signed_url_resolver.dart';
import '../stream_actions.dart';
import 'lab_parts.dart';
import 'probe_readings.dart';

/// What the engine reads of [media], the stream playing: the format, the
/// network and the cache, and what was sent to open it.
class LabProbe extends StatelessWidget {
  const LabProbe({
    super.key,
    required this.media,
    required this.state,
    required this.rates,
    required this.actions,
    required this.padding,
  });

  final Media media;
  final PlayerState state;

  /// The bitrates read since it began, oldest first.
  final List<double> rates;
  final StreamActions actions;
  final EdgeInsets padding;

  static Widget _heading(String text) => Padding(
    padding: const EdgeInsets.only(top: 2),
    child: Text(text, style: labHeading),
  );

  @override
  Widget build(BuildContext context) {
    final f = state.file;
    final net = state.network;
    final url = SignedUrlResolver.unwrap(media.uri) ?? media.uri;
    final title =
        (media.extras?['title'] as String?) ??
        (f.mediaTitle.isNotEmpty ? f.mediaTitle : url);
    final demuxer = [
      if (f.currentDemuxer.isNotEmpty) f.currentDemuxer,
      if (f.metadata.keys.any((k) => k.startsWith('icy-'))) 'ICY',
    ];
    final readahead = state.settings.demuxer.readahead;
    final onAir = f.metadata['icy-title'];
    final sent = probeSent(media);
    return ListView(
      padding: padding,
      children: [
        LabCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Tokens.body.copyWith(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 3),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      url.replaceFirst(RegExp('^https?://'), ''),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Tokens.numeric.copyWith(
                        fontSize: 12,
                        fontWeight: FontWeight.w400,
                        color: Tokens.fgDim,
                      ),
                    ),
                  ),
                  LabIconButton(
                    glyph: Glyphs.copy,
                    tooltip: 'Copy URL',
                    size: context.layout.isTouch ? 40 : 28,
                    onTap: () async {
                      await Clipboard.setData(ClipboardData(text: url));
                      actions.toast?.call('URL copied');
                    },
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        _heading('What the engine reads'),
        const SizedBox(height: 10),
        LabCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              LabFacts([
                (
                  'Demuxer',
                  demuxer.isEmpty ? '—' : demuxer.join(metaSeparator),
                ),
                ('Codec', probeCodec(f.currentAudioTrack, f.audioParams)),
                (
                  'Decoded',
                  probeDecoded(f.audioParams, state.output.audioOutParams),
                ),
                ('Bitrate', probeBitrate(f.audioBitrate)),
              ]),
              if (rates.length > 1) ...[
                const SizedBox(height: 8),
                SizedBox(
                  height: 34,
                  child: CustomPaint(
                    painter: _Spark(rates, Tokens.fgDim, Tokens.surface3),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 10),
        _heading('Network'),
        const SizedBox(height: 10),
        LabCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              LabFacts([
                ('Via network', net.demuxerViaNetwork ? 'yes' : 'no'),
                if (net.wait.phase != NetworkWaitPhase.none)
                  ('Connection', networkWaitBrief(net.wait, DateTime.now())),
                ('Cache ahead', probeCache(net.bufferDuration, readahead)),
              ]),
              if (readahead > Duration.zero) ...[
                const SizedBox(height: 6),
                LabBar(
                  net.bufferDuration.inMilliseconds / readahead.inMilliseconds,
                ),
              ],
              const SizedBox(height: 8),
              LabFacts([
                ('Speed', probeSpeed(net.cacheSpeed)),
                ('Buffering', '${net.cacheBufferingState} %'),
                if (onAir != null && onAir.isNotEmpty) ('Now on air', onAir),
              ]),
            ],
          ),
        ),
        const SizedBox(height: 10),
        _heading('Sent with it'),
        const SizedBox(height: 10),
        LabCard(
          child: sent.isEmpty
              ? Text(
                  'The defaults only: no header, no option of its own',
                  style: Tokens.body.copyWith(
                    fontSize: 12.5,
                    color: Tokens.fgFaint,
                  ),
                )
              : LabFacts(sent),
        ),
        const SizedBox(height: 14),
        _Link(
          glyph: Glyphs.engine,
          label: 'Signal path in Engine',
          onTap: () => GoRouter.maybeOf(context)?.go(Section.engine.path),
        ),
        _Link(
          glyph: Glyphs.console,
          label: 'Its log in Console',
          onTap: () => GoRouter.maybeOf(context)?.go(Section.console.path),
        ),
      ],
    );
  }
}

class _Link extends StatelessWidget {
  const _Link({required this.glyph, required this.label, required this.onTap});

  final Glyph glyph;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final shape = Tokens.shape(8);
    return Semantics(
      link: true,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: FocusRing(
        child: Material(
          type: MaterialType.transparency,
          shape: shape,
          child: InkWell(
            onTap: onTap,
            customBorder: shape,
            child: Container(
              height: context.layout.isTouch ? 48 : 32,
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Row(
                spacing: 8,
                children: [
                  GlyphIcon(glyph, size: 16, color: Tokens.fg),
                  Expanded(
                    child: Text(
                      label,
                      style: Tokens.body.copyWith(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  GlyphIcon(Glyphs.chevronRight, size: 16, color: Tokens.fgDim),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The bitrate's line over the last readings, filled under it.
class _Spark extends CustomPainter {
  _Spark(this.values, this.line, this.fill);

  final List<double> values;
  final Color line, fill;

  @override
  void paint(Canvas canvas, Size size) {
    var lo = values.reduce((a, b) => a < b ? a : b);
    var hi = values.reduce((a, b) => a > b ? a : b);
    if (hi - lo < hi * 0.1) {
      final mid = (hi + lo) / 2;
      lo = mid * 0.9;
      hi = mid * 1.1;
    }
    final path = Path();
    for (final (i, v) in values.indexed) {
      final x = size.width * i / (values.length - 1);
      final y = size.height - 2 - (size.height - 4) * (v - lo) / (hi - lo);
      i == 0 ? path.moveTo(x, y) : path.lineTo(x, y);
    }
    final area = Path.from(path)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(area, Paint()..color = fill);
    canvas.drawPath(
      path,
      Paint()
        ..color = line
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
  }

  @override
  bool shouldRepaint(_Spark old) =>
      old.values.length != values.length ||
      old.line != line ||
      (values.isNotEmpty && old.values.last != values.last);
}
