import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../features/now_playing/track_identity.dart';
import '../features/queue/queue_details.dart' hide tagOf;
import '../ui/glyphs.dart';
import '../ui/tokens.dart';
import '../ui/widgets/empty_state.dart';
import '../ui/widgets/focus_ring.dart';
import '../ui/widgets/tonal_cover.dart';
import '../util/duration_format.dart';
import '../util/home_folder.dart';
import '../util/show_in_folder.dart';
import 'status_notes.dart';
import '../util/delivery.dart';
import '../util/media_labels.dart';
import '../ui/widgets/meta_line.dart';

/// The Info tab of the side panel, as the design board has it: cards of
/// keys and values (Source, Loudness, Output, and Stream for a track that
/// comes over the network), the values in mono on the right, a coloured
/// note on a card where colour says something (lossless, resampled).
class DockInfo extends StatefulWidget {
  const DockInfo({
    super.key,
    required this.player,
    this.loudnessSeed,
    this.details,
    this.builder,
  });

  /// Lays the cards out instead of the panel's list (the phone's Track
  /// info page).
  final Widget Function(BuildContext context, List<InfoCard> cards)? builder;

  /// What the engine read of the queue's entries, for a selection's
  /// summary.
  final ValueListenable<Map<Media, LoadedDetails>>? details;

  final PlayerApi player;
  final LoudnessScan? Function()? loudnessSeed;

  @override
  State<DockInfo> createState() => DockInfoState();
}

/// A titled card of rows.
typedef InfoCard = ({
  String title,
  (String, Color)? note,
  List<(String, String)> rows,
  String? box,
});

class DockInfoState extends State<DockInfo> {
  final _subs = <StreamSubscription<Object?>>[];
  LoudnessScan? _scan;

  @override
  void initState() {
    super.initState();
    _scan = widget.loudnessSeed?.call();
    final s = widget.player.stream;
    void rebuild(Object? _) {
      if (mounted) setState(() {});
    }

    _subs
      ..add(s.audioParams.listen(rebuild))
      ..add(s.audioOutParams.listen(rebuild))
      ..add(s.currentAo.listen(rebuild))
      ..add(s.audioDevice.listen(rebuild))
      ..add(s.audioBitrate.listen(rebuild))
      ..add(s.fileSize.listen(rebuild))
      ..add(s.metadata.listen(rebuild))
      ..add(s.currentAudioTrack.listen(rebuild))
      ..add(s.playlist.listen(rebuild))
      ..add(s.loudnessScan.listen((v) => setState(() => _scan = v)));
  }

  @override
  void dispose() {
    for (final sub in _subs) {
      sub.cancel();
    }
    super.dispose();
  }

  static String _grouped(int v) {
    final s = v.toString();
    final out = StringBuffer();
    for (var i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) out.write(' ');
      out.write(s[i]);
    }
    return out.toString().replaceAll(' ', ' ');
  }

  static String _hz(int? hz) =>
      hz == null || hz <= 0 ? Tokens.noValue : '${_grouped(hz)} Hz';

  static String _khz(int? hz) {
    if (hz == null || hz <= 0) return Tokens.noValue;
    final k = hz / 1000;
    return '${k == k.roundToDouble() ? k.round() : k} kHz';
  }

  static String _size(int bytes) {
    final mib = bytes / (1024 * 1024);
    return mib >= 1
        ? '${mib.toStringAsFixed(1)} MiB'
        : '${(bytes / 1024).toStringAsFixed(1)} KiB';
  }

  static String _minus(double v, int digits) =>
      '${v < 0 ? '−' : ''}${v.abs().toStringAsFixed(digits)}';

  /// The depth a sample format pins down; an integer 32 holds 16 to 32
  /// bits of the source, so it says only its format.
  static String _depth(Format? f) => switch (f) {
    null || Format.auto => Tokens.noValue,
    Format.u8 || Format.u8Planar => '8 bit$metaSeparator${f.mpvValue}',
    Format.s16 || Format.s16Planar => '16 bit$metaSeparator${f.mpvValue}',
    Format.float32 ||
    Format.float32Planar => '32 bit float$metaSeparator${f.mpvValue}',
    Format.float64 ||
    Format.float64Planar => '64 bit float$metaSeparator${f.mpvValue}',
    _ => f.mpvValue,
  };

  static String _channels(AudioParams p) {
    final n = p.channelCount;
    final hr = p.hrChannels;
    final layout = switch (n ??
        (hr == 'stereo'
            ? 2
            : hr == 'mono'
            ? 1
            : 0)) {
      1 => '1.0',
      2 => '2.0',
      6 => '5.1',
      8 => '7.1',
      _ => null,
    };
    final words = [?layout, if (hr != null && hr.isNotEmpty) hr];
    return words.isEmpty ? Tokens.noValue : words.join(' ');
  }

  /// The number a tag starts with ("-7.2 dB").
  static double? _number(String? tag) => tag == null
      ? null
      : double.tryParse(
          RegExp(r'[-+]?\d+(\.\d+)?').firstMatch(tag)?.group(0) ?? '',
        );

  /// The cards as they stand, for the panel and for Copy.
  List<InfoCard> cards() {
    final st = widget.player.state;
    final src = st.file.audioParams;
    final out = st.output.audioOutParams;
    final codec = src.codec ?? src.codecName;
    final tags = st.file.metadata;
    final kbps = st.file.audioBitrate;
    final scan = _scan;
    final rg = [
      // The gain the engine applies, which it also reads where there is no
      // such tag (Opus has its own); the tag until it says.
      for (final (gain, k, name) in [
        (
          st.file.currentAudioTrack?.replayGainTrackGain,
          'replaygain_track_gain',
          'track',
        ),
        (
          st.file.currentAudioTrack?.replayGainAlbumGain,
          'replaygain_album_gain',
          'album',
        ),
      ])
        if (gain ?? _number(tagOf(tags, k)) case final g?)
          '$name ${_minus(g, 1)} dB',
    ];
    final peak = scan?.truePeak;
    final media = st.playback.playlist.current;
    final origin = media == null ? null : originOf(media);
    final delivery = media == null ? null : deliveryOf(media);
    final resampled =
        (out.sampleRate ?? 0) > 0 &&
        (src.sampleRate ?? 0) > 0 &&
        out.sampleRate != src.sampleRate;
    final device = st.output.audioDevice.description;
    return [
      (
        title: 'Source',
        note: isLossless(codec) ? ('lossless', Tokens.green) : null,
        rows: [
          (
            'Container',
            st.file.fileFormat.isEmpty ? Tokens.noValue : st.file.fileFormat,
          ),
          (
            'Codec',
            [
              if (src.codecName case final n? when n.isNotEmpty) n,
              if (src.codecName == null && codec != null) codec,
            ].join(' ').ifEmpty(Tokens.noValue),
          ),
          ('Sample rate', _hz(src.sampleRate)),
          ('Decoded as', _depth(src.format)),
          ('Channels', _channels(src)),
          (
            'Bitrate',
            kbps == null || kbps <= 0
                ? Tokens.noValue
                : '${_grouped((kbps / 1000).round())} kbps',
          ),
          if (st.file.fileSize > 0) ('Size', _size(st.file.fileSize)),
        ],
        box: null,
      ),
      (
        title: 'Loudness',
        note: null,
        rows: [
          (
            'Integrated',
            scan?.integrated == null
                ? Tokens.noValue
                : '${_minus(scan!.integrated!, 1)} LUFS',
          ),
          (
            'Range',
            scan?.range == null
                ? Tokens.noValue
                : '${scan!.range!.toStringAsFixed(1)} LU',
          ),
          (
            'True peak',
            peak == null || peak <= 0
                ? Tokens.noValue
                : '${_minus(20 * math.log(peak) / math.ln10, 1)} dBTP',
          ),
          if (scan?.samplePeak case final sample? when sample > 0)
            (
              'Sample peak',
              '${_minus(20 * math.log(sample) / math.ln10, 1)} dBFS',
            ),
          ('ReplayGain', rg.isEmpty ? Tokens.noValue : rg.join(metaSeparator)),
        ],
        box: null,
      ),
      (
        title: 'Output',
        note: resampled ? ('resampled', Tokens.amber) : null,
        rows: [
          (
            'Format',
            [
              if (out.format case final f? when f != Format.auto) f.mpvValue,
              if ((out.sampleRate ?? 0) > 0) _khz(out.sampleRate),
            ].join(metaSeparator).ifEmpty(Tokens.noValue),
          ),
          (
            'Device',
            [
              if (st.output.currentAo.isNotEmpty)
                driverLabel(st.output.currentAo),
              if (device.isNotEmpty && device != st.output.currentAo) device,
            ].join(metaSeparator).ifEmpty(Tokens.noValue),
          ),
          ('Rate sent', _hz(out.sampleRate)),
        ],
        box: null,
      ),
      if (origin != null && origin != MediaOrigin.file)
        (
          title: 'Stream',
          note: (
            [
              origin.label,
              if (delivery != null) delivery.label.toLowerCase(),
            ].join(metaSeparator),
            Tokens.fgFaint,
          ),
          rows: const [],
          box: st.file.streamPath.isNotEmpty ? st.file.streamPath : media!.uri,
        ),
    ];
  }

  /// The cards as text, for the clipboard.
  String asText() => [
    for (final c in cards())
      [
        c.title + (c.note == null ? '' : '  ${metaSpoken(c.note!.$1)}'),
        for (final (k, v) in c.rows) '  $k: ${metaSpoken(v)}',
        if (c.box case final b?) '  $b',
      ].join('\n'),
  ].join('\n\n');

  Future<void> copy() => Clipboard.setData(ClipboardData(text: asText()));

  @override
  Widget build(BuildContext context) {
    if (widget.builder case final b?) return b(context, cards());
    final picked = QueueSelectionScope.maybeOf(context)?.value ?? const [];
    if (picked.isNotEmpty) {
      return ValueListenableBuilder(
        valueListenable: widget.details ?? _noDetails,
        builder: (context, details, _) => SelectionInfo(
          picked: picked,
          items: widget.player.state.playback.playlist.items,
          details: details,
        ),
      );
    }
    final all = cards();
    // Nothing playing: no rows of dashes for a track that is not there,
    // a note instead, and the output, which is there.
    if (widget.player.state.playback.playlist.current == null) {
      return ListView(
        // The right 12 is the scroll bar's gutter.
        padding: const EdgeInsets.fromLTRB(8, 0, Tokens.scrollGutter, 8),
        children: [
          const EmptyState(
            icon: Icons.info_outline_rounded,
            title: 'Nothing playing',
            message: 'The source, loudness and stream of a track show here.',
            compact: true,
            scrolls: false,
          ),
          for (final c in all)
            if (c.title == 'Output') InfoCardView(c),
        ],
      );
    }
    return ListView(
      // The right 12 is the scroll bar's gutter.
      padding: const EdgeInsets.fromLTRB(8, 0, Tokens.scrollGutter, 8),
      children: [for (final c in all) InfoCardView(c)],
    );
  }

  static final _noDetails = ValueNotifier<Map<Media, LoadedDetails>>(const {});
}

extension on String {
  String ifEmpty(String other) => isEmpty ? other : this;
}

/// A card of the Info tab: its title and note, its rows, the box of a
/// long value. On a [phone] the board's larger rows (32 high, 14 and 13)
/// and [actions] under the box.
class InfoCardView extends StatelessWidget {
  const InfoCardView(this.card, {super.key, this.phone = false, this.actions});

  final InfoCard card;
  final bool phone;
  final Widget? actions;

  @override
  Widget build(BuildContext context) {
    final head = Tokens.label.copyWith(
      fontSize: phone ? 12.5 : 11.5,
      fontWeight: FontWeight.w600,
      color: Tokens.fgFaint,
    );
    return Container(
      margin: EdgeInsets.only(bottom: phone ? 0 : 8),
      padding: const EdgeInsets.all(4),
      decoration: ShapeDecoration(
        // A phone's page sits on the chrome: white on white in light.
        color: phone ? Tokens.cardOnChrome : Tokens.surface,
        shape: Tokens.shape(Tokens.rMd),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 10, 8, 4),
            child: Row(
              children: [
                Semantics(header: true, child: Text(card.title, style: head)),
                // The note at the end of the head, as the board's.
                if (card.note case (final text, final color))
                  Expanded(
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        // A coloured note says a state: a dot before it.
                        if (color != Tokens.fgFaint) ...[
                          Container(
                            width: 6,
                            height: 6,
                            decoration: BoxDecoration(
                              color: color,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 6),
                        ],
                        Flexible(
                          child: MetaLine.text(
                            text,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Tokens.numeric.copyWith(
                              fontSize: 11,
                              fontWeight: FontWeight.w500,
                              color: color,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          for (final (k, v) in card.rows)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: SizedBox(
                height: phone ? 32 : 30,
                child: Row(
                  children: [
                    SizedBox(
                      width: 104,
                      child: Text(
                        k,
                        style: Tokens.body.copyWith(
                          fontSize: phone ? 14 : 13,
                          color: Tokens.fgDim,
                        ),
                      ),
                    ),
                    Expanded(
                      child: MetaLine.text(
                        v,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.end,
                        style: Tokens.numeric.copyWith(
                          fontSize: phone ? 13 : 12.5,
                          fontWeight: phone ? FontWeight.w400 : null,
                          color: Tokens.fg,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          if (card.box case final b?)
            Container(
              margin: phone
                  ? const EdgeInsets.fromLTRB(8, 2, 8, 8)
                  : const EdgeInsets.fromLTRB(8, 2, 8, 8),
              padding: phone
                  ? const EdgeInsets.symmetric(horizontal: 12, vertical: 10)
                  : const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: ShapeDecoration(
                // On the phone's card: where it shares the inset's tone
                // (light), the box takes the white back.
                color: phone && Tokens.cardOnChrome == Tokens.inset
                    ? Tokens.surface
                    : Tokens.inset,
                shape: Tokens.shape(phone ? Tokens.rSm : 10),
              ),
              child: SelectableText(
                b,
                style: Tokens.numeric.copyWith(
                  fontSize: phone ? 12 : 11.5,
                  fontWeight: phone ? FontWeight.w500 : null,
                  height: 1.5,
                  color: Tokens.fgDim,
                ),
              ),
            ),
          if (actions case final a?)
            Padding(padding: const EdgeInsets.fromLTRB(8, 0, 8, 8), child: a),
        ],
      ),
    );
  }
}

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

  static String _plusMore(List<String> names) => names.isEmpty
      ? Tokens.noValue
      : names.length == 1
      ? names.first
      : '${names.first} +${names.length - 1}';

  @override
  Widget build(BuildContext context) {
    final infos = [for (final m in picked) QueueRowInfo.of(m, details[m])];
    var total = Duration.zero;
    var unknown = false;
    for (final i in infos) {
      if (i.duration == null) unknown = true;
      total += i.duration ?? Duration.zero;
    }
    final artists = <String>{for (final i in infos) ?i.artist}.toList();
    final albums = <String>{for (final i in infos) ?i.album};
    final sources = <String, int>{};
    for (final i in infos) {
      final name = switch (i.origin) {
        MediaOrigin.file || MediaOrigin.smb => 'Local',
        final o => o.label,
      };
      sources[name] = (sources[name] ?? 0) + 1;
    }
    final formats = <String, int>{};
    for (final m in picked) {
      final f = entryFormat(m, details[m]).split(' ').first;
      formats[f] = (formats[f] ?? 0) + 1;
    }
    final allLossless = picked.every(
      (m) => isLossless(entryFormat(m, details[m]).split(' ').first),
    );
    final rows = [
      for (final m in picked)
        if (items.indexOf(m) case final i when i >= 0) i + 1,
    ]..sort();
    final n = picked.length;
    final locations = [for (final m in picked) shareableLocation(m)];
    final local = picked.every(
      (m) => originOf(m) == MediaOrigin.file && !m.uri.contains('://'),
    );
    final reveal = local ? showInFolder : null;
    final cover = Stack(
      children: [
        for (final (k, i) in infos.take(3).toList().reversed.indexed)
          Positioned(
            left: (math.min(n, 3) - 1 - k) * 12.0,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(Tokens.rSm),
              child: SizedBox.square(
                dimension: 52,
                child: TonalCover(seed: i.album ?? i.title),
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
            ('Total time', '${formatDuration(total)}${unknown ? ' +' : ''}'),
            ('Artists', _plusMore(artists)),
            ('Albums', '${albums.length}'),
            (
              'Sources',
              [
                for (final e in sources.entries) '${e.key} ${e.value}',
              ].join(metaSeparator),
            ),
            (
              'Formats',
              [
                for (final e in formats.entries) '${e.key} ×${e.value}',
                if (allLossless) 'lossless',
              ].join(metaSeparator),
            ),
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

/// A small button of the panel: 32 high, its icon and label; tonal, or
/// plain text.
class InfoButton extends StatelessWidget {
  const InfoButton({
    super.key,
    required this.glyph,
    required this.label,
    required this.onTap,
    this.tonal = false,
  });

  final Glyph glyph;
  final String label;
  final VoidCallback onTap;
  final bool tonal;

  @override
  Widget build(BuildContext context) {
    final fg = tonal ? Tokens.onTonal : Tokens.fg;
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: FocusRing(
        shape: Tokens.pill,
        child: Material(
          color: tonal ? Tokens.tonal : Colors.transparent,
          shape: Tokens.pill,
          child: InkWell(
            onTap: onTap,
            customBorder: Tokens.pill,
            child: Container(
              height: 32,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 8,
                children: [
                  GlyphIcon(glyph, size: 16, color: fg),
                  Text(
                    label,
                    style: Tokens.label.copyWith(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: fg,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
