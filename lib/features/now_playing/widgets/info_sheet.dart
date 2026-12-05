import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../ui/layout/layout.dart';
import '../../../ui/tokens.dart';
import '../../../ui/widgets/escape_closes.dart';
import '../../../ui/widgets/round_icon_button.dart';
import '../../../ui/widgets/section_header.dart';
import '../../../util/reactive.dart';
import '../playback_scope.dart';
import '../track_identity.dart';
import '../phone/phone_now_playing.dart' show PhoneTrackInfo;

/// Asks the shell to show the track report in its side panel; an
/// enabled action answers true when it did.
class ShowTrackInfoIntent extends Intent {
  const ShowTrackInfoIntent();
}

/// Shows the read-only diagnostics of the current track and playback:
/// container, codec, bitrate, bit depth, channels, loudness, the output
/// format, the source paths and the timing. In the side panel's Info tab
/// on a wide window, on a page of its own elsewhere: never a dialog or a
/// sheet.
Future<void> openTrackInfo(BuildContext context) async {
  final shown = Actions.maybeInvoke(context, const ShowTrackInfoIntent());
  if (shown == true) return;
  final scope = PlaybackScope.of(context);
  await Navigator.of(context, rootNavigator: true).push(
    MaterialPageRoute<void>(
      settings: const RouteSettings(name: 'track-info'),
      // A phone has the design board's page.
      builder: (context) => context.layout.isCompact
          ? PhoneTrackInfo(
              player: scope.player,
              loudnessSeed: scope.loudnessSeed?.call(),
            )
          : TrackInfoPage(
              player: scope.player,
              loudnessSeed: scope.loudnessSeed?.call(),
            ),
    ),
  );
}

/// The track report on a page of its own, with a back arrow.
class TrackInfoPage extends StatelessWidget {
  const TrackInfoPage({super.key, required this.player, this.loudnessSeed});

  final PlayerApi player;
  final LoudnessScan? loudnessSeed;

  @override
  Widget build(BuildContext context) => EscapeCloses(
    child: Scaffold(
      backgroundColor: Tokens.bg,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(Tokens.s16),
          children: [
            Row(
              children: [
                RoundIconButton(
                  icon: Icons.arrow_back_rounded,
                  tooltip: 'Back',
                  onTap: () => Navigator.of(context).pop(),
                ),
                const SizedBox(width: Tokens.s8),
                Expanded(
                  child: Semantics(
                    header: true,
                    namesRoute: true,
                    child: Text('Track info', style: Tokens.title),
                  ),
                ),
              ],
            ),
            const SizedBox(height: Tokens.s16),
            TrackInfoReport(player: player, loudnessSeed: loudnessSeed),
          ],
        ),
      ),
    ),
  );
}

/// The track report of the side panel's Info tab and of the dialog:
/// signal facts, loudness, output, the source and the timing.
class TrackInfoReport extends StatelessWidget {
  const TrackInfoReport({super.key, required this.player, this.loudnessSeed});

  final PlayerApi player;
  final LoudnessScan? loudnessSeed;

  @override
  Widget build(BuildContext context) =>
      _InfoBody(player: player, loudnessSeed: loudnessSeed);
}

class _InfoBody extends StatelessWidget {
  final PlayerApi player;
  final LoudnessScan? loudnessSeed;
  const _InfoBody({required this.player, this.loudnessSeed});

  /// The narrowest a section of the report reads well.
  static const double _minSection = 320;

  @override
  Widget build(BuildContext context) {
    final source = _source();
    // `stream.loudnessScan` replays the current result to every
    // listener, but only after the first frame, and `player.state` has no
    // loudness field: the seed fills that first frame.
    final loudness = _loudness(loudnessSeed);
    final output = _output();
    final stream = _stream();
    final playback = _playback();
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Inset like the group labels and the text in the boxes below.
        Padding(
          padding: const EdgeInsets.fromLTRB(
            Tokens.s16,
            0,
            Tokens.s16,
            Tokens.s8,
          ),
          child: _identity(),
        ),
        LayoutBuilder(
          builder: (context, c) {
            final gap = context.layout.gap;
            // As many columns as fit, the sections balanced by height.
            if (c.maxWidth >= 3 * _minSection + 2 * gap) {
              // Three short sections in a row, then the stream's long
              // addresses on two thirds of the width beside the playback.
              Widget row(List<(Widget, int)> cells) => Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final (i, (cell, flex)) in cells.indexed) ...[
                    if (i > 0) SizedBox(width: gap),
                    Expanded(flex: flex, child: cell),
                  ],
                ],
              );
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  row([(source, 1), (output, 1), (loudness, 1)]),
                  row([(stream, 2), (playback, 1)]),
                ],
              );
            }
            final List<List<Widget>> columns =
                c.maxWidth >= 2 * _minSection + gap
                ? [
                    [source, loudness, output],
                    [stream, playback],
                  ]
                : [
                    [source, loudness, output, stream, playback],
                  ];
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final (i, sections) in columns.indexed) ...[
                  if (i > 0) SizedBox(width: gap),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: sections,
                    ),
                  ),
                ],
              ],
            );
          },
        ),
      ],
    );
  }

  // ── Header: title, artist and album ─────────────────────────────────

  Widget _identity() {
    return LiveTrackIdentity(
      player: player,
      builder: (context, id) {
        final sub = id.subtitle(separator: '  ·  ');
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              id.displayTitle,
              style: Tokens.heading,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            if (sub != null) ...[
              const SizedBox(height: Tokens.s4),
              Text(
                sub,
                style: Tokens.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ],
        );
      },
    );
  }

  // ── Source signal: stat grid ───────────────────────────────────────

  Widget _source() {
    return Live<AudioParams>(
      stream: player.stream.audioParams,
      initial: player.state.file.audioParams,
      builder: (context, p) => Live<String>(
        stream: player.stream.fileFormat,
        initial: player.state.file.fileFormat,
        builder: (context, container) => Live<double?>(
          stream: player.stream.audioBitrate,
          initial: player.state.file.audioBitrate,
          builder: (context, bitrate) {
            // `file-format` is the protocol for adaptive streams (hls/dash);
            // the true segment container (fMP4) is something only the app
            // knows, passed through the queue item's extras.
            final segment = _currentExtra('segment');
            return _section(
              'Source',
              _statGrid([
                ('Container', _friendlyContainer(container)),
                if (segment != null) ('Segment', segment),
                ('Codec', _codec(p)),
                ('Bitrate', _bitrate(bitrate)),
                ('Sample rate', _sampleRate(p.sampleRate)),
                ('Bit depth', _bitDepth(p.format)),
                ('Channels', _channels(p)),
              ]),
            );
          },
        ),
      ),
    );
  }

  // ── Loudness (offline EBU R128 scan of the whole track) ─────────────

  Widget _loudness(LoudnessScan? initialScan) {
    return Live<LoudnessScan?>(
      stream: player.stream.loudnessScan,
      initial: initialScan,
      builder: (context, scan) {
        // Always render the section so the sheet height is stable: it used to
        // pop in only once the scan landed, reflowing the list mid-scroll.
        // Real values when ready, a placeholder until the measurement exists.
        final s = scan?.state == LoudnessScanState.ready ? scan : null;
        return _section(
          'Loudness (EBU R128)',
          _statGrid([
            (
              'Integrated',
              s?.integrated != null
                  ? '${s!.integrated!.toStringAsFixed(1)} LUFS'
                  : Tokens.noValue,
            ),
            (
              'Range',
              s?.range != null
                  ? '${s!.range!.toStringAsFixed(1)} LU'
                  : Tokens.noValue,
            ),
            (
              'True peak',
              s?.truePeak != null
                  ? _peakDb(s!.truePeak!, 'dBTP')
                  : Tokens.noValue,
            ),
            (
              'Sample peak',
              s?.samplePeak != null
                  ? _peakDb(s!.samplePeak!, 'dBFS')
                  : Tokens.noValue,
            ),
          ]),
        );
      },
    );
  }

  /// A linear peak in decibels: dBTP for the true (inter-sample) peak,
  /// dBFS for the sample peak.
  String _peakDb(double linear, String unit) {
    if (linear <= 0) return Tokens.noValue;
    final db = 20 * math.log(linear) / math.ln10;
    return '${db.toStringAsFixed(1)} $unit';
  }

  // ── Output (device side): stat grid ────────────────────────────────

  Widget _output() {
    return Live<AudioParams>(
      stream: player.stream.audioOutParams,
      initial: player.state.output.audioOutParams,
      builder: (context, p) => Live<double>(
        stream: player.stream.volumeGain,
        initial: player.state.settings.volumeGain,
        builder: (context, gain) => _section(
          'Output',
          _statGrid([
            ('Format', _bitDepth(p.format)),
            ('Sample rate', _sampleRate(p.sampleRate)),
            ('Channels', _channels(p)),
            ('Gain', '${gain.toStringAsFixed(1)} dB'),
          ]),
        ),
      ),
    );
  }

  // ── Open pipeline: dense rows ──────────────────────────────────────

  Widget _stream() {
    return _section(
      'Stream',
      _card([
        _kvLive(
          player.stream.streamPath,
          player.state.file.streamPath,
          'Requested',
          _orDash,
        ),
        _kvLive(
          player.stream.path,
          player.state.file.path,
          'Resolved',
          _orDash,
        ),
        _kvLive(
          player.stream.filename,
          player.state.file.filename,
          'Filename',
          _orDash,
        ),
        _kvLive<int>(
          player.stream.fileSize,
          player.state.file.fileSize,
          'Size',
          _bytes,
        ),
      ]),
    );
  }

  // ── Lifecycle and timing: dense rows ─────────────────────────────────

  Widget _playback() {
    return _section(
      'Playback',
      _card([
        StreamBuilder<MpvPlaybackState>(
          stream: player.stream.playbackState,
          builder: (c, s) =>
              _kv('State', (s.data ?? MpvPlaybackState.idle).name),
        ),
        _kvLive<Duration>(
          player.stream.audioPts,
          player.state.playback.audioPts,
          'Position',
          _secs,
        ),
        _kvLive<Duration>(
          player.stream.timeRemaining,
          player.state.playback.timeRemaining,
          'Remaining',
          _secs,
        ),
        _kvLive<bool>(
          player.stream.seekable,
          player.state.playback.seekable,
          'Seekable',
          _yn,
        ),
        _kvLive<bool>(
          player.stream.partiallySeekable,
          player.state.playback.partiallySeekable,
          'Partial seek',
          _yn,
        ),
        _kvLive<bool>(
          player.stream.eofReached,
          player.state.playback.eofReached,
          'EOF',
          _yn,
        ),
      ]),
    );
  }

  // ── Building blocks ─────────────────────────────────────────────────

  Widget _section(String label, Widget child) => Padding(
    padding: const EdgeInsets.only(bottom: Tokens.s16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [SectionHeader(label), child],
    ),
  );

  /// Two-column grid of small stat cells.
  Widget _statGrid(List<(String, String)> stats) {
    final rows = <Widget>[];
    for (var i = 0; i < stats.length; i += 2) {
      rows.add(
        Padding(
          padding: EdgeInsets.only(
            bottom: i + 2 < stats.length ? Tokens.s8 : 0,
          ),
          child: Row(
            children: [
              Expanded(child: _StatCell(stats[i].$1, stats[i].$2)),
              const SizedBox(width: Tokens.s8),
              if (i + 1 < stats.length)
                Expanded(child: _StatCell(stats[i + 1].$1, stats[i + 1].$2))
              else
                const Spacer(),
            ],
          ),
        ),
      );
    }
    return Column(children: rows);
  }

  /// A tonal box holding dense key and value rows.
  Widget _card(List<Widget> rows) => Container(
    padding: const EdgeInsets.symmetric(
      horizontal: Tokens.s16,
      vertical: Tokens.s8,
    ),
    decoration: ShapeDecoration(
      color: _boxFill,
      shape: Tokens.shape(Tokens.rSm),
    ),
    child: Column(children: rows),
  );

  static Widget _kv(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: Tokens.s4),
    child: Row(
      children: [
        Text(label, style: Tokens.caption),
        const SizedBox(width: Tokens.s12),
        Expanded(
          child: Text(
            value,
            textAlign: TextAlign.end,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Tokens.numeric.copyWith(color: Tokens.fg),
          ),
        ),
      ],
    ),
  );

  static Widget _kvLive<T>(
    Stream<T> stream,
    T initial,
    String label,
    String Function(T) format,
  ) => Live<T>(
    stream: stream,
    initial: initial,
    builder: (c, v) => _kv(label, format(v)),
  );

  // ── Formatters ──────────────────────────────────────────────────────

  String? _currentExtra(String key) =>
      currentExtra(player.state.playback.playlist, key);

  /// Friendly label for mpv's `file-format` (the demuxer name). For
  /// adaptive streams this is the protocol (HLS/DASH); for direct files
  /// it's the real container.
  static String _friendlyContainer(String f) {
    if (f.isEmpty) return Tokens.noValue;
    final l = f.toLowerCase();
    if (l.startsWith('hls')) return 'HLS';
    if (l.startsWith('dash')) return 'DASH';
    if (l.contains('mov,mp4') || l == 'mp4' || l == 'm4a') return 'MP4';
    if (l.startsWith('matroska') || l.contains('webm')) return 'Matroska';
    if (l == 'ogg') return 'Ogg';
    if (l == 'flac') return 'FLAC';
    if (l == 'wav') return 'WAV';
    if (l == 'aac') return 'ADTS';
    if (l == 'mp3') return 'MP3';
    return f.split(',').first;
  }

  static String _orDash(String v) => v.isEmpty ? Tokens.noValue : v;
  static String _yn(bool v) => v ? 'yes' : 'no';
  static String _secs(Duration d) =>
      '${(d.inMicroseconds / 1e6).toStringAsFixed(3)} s';
  static String _bitrate(double? v) => v == null || v <= 0
      ? Tokens.noValue
      : '${(v / 1000).toStringAsFixed(0)} kbps';

  static String _bytes(int b) {
    if (b <= 0) return Tokens.noValue;
    final mib = b / (1024 * 1024);
    return mib >= 1 ? '${mib.toStringAsFixed(2)} MiB' : '$b B';
  }

  static String _sampleRate(int? hz) => hz == null || hz <= 0
      ? Tokens.noValue
      : '${(hz / 1000).toStringAsFixed(1)} kHz';

  static String _codec(AudioParams p) {
    final c = p.codec ?? p.codecName;
    return (c == null || c.isEmpty) ? Tokens.noValue : c;
  }

  static String _channels(AudioParams p) {
    if (p.hrChannels != null && p.hrChannels!.isNotEmpty) return p.hrChannels!;
    if (p.channelCount != null && p.channelCount! > 0) {
      return '${p.channelCount} ch';
    }
    return Tokens.noValue;
  }

  static String _bitDepth(Format? f) {
    switch (f) {
      case Format.u8:
      case Format.u8Planar:
        return '8-bit int';
      case Format.s16:
      case Format.s16Planar:
        return '16-bit int';
      case Format.s32:
      case Format.s32Planar:
        return '32-bit int';
      case Format.s64:
      case Format.s64Planar:
        return '64-bit int';
      case Format.float32:
      case Format.float32Planar:
        return '32-bit float';
      case Format.float64:
      case Format.float64Planar:
        return '64-bit float';
      case Format.auto:
      case null:
        return Tokens.noValue;
    }
  }
}

/// The tonal fill of the stat cells and the row boxes, one step off the
/// sheet and dialog chrome ([Tokens.surface2]) in both themes: the card
/// tone on the dark chrome, the stage tone on the white light chrome,
/// where the white card tone would vanish. The text keeps its contrast
/// (light: fg 12.8:1, the caption 6.7:1 on the stage).
Color get _boxFill => Tokens.cardOnChrome;

/// A small stat cell: a caption label over a numeric value, in a tonal
/// box that reads on the sheet and dialog chrome in both themes.
class _StatCell extends StatelessWidget {
  final String label;
  final String value;
  const _StatCell(this.label, this.value);

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: Tokens.s16,
        vertical: Tokens.s8,
      ),
      decoration: ShapeDecoration(
        color: _boxFill,
        shape: Tokens.shape(Tokens.rSm),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: Tokens.caption,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: Tokens.s4),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Tokens.numericLg.copyWith(fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }
}
