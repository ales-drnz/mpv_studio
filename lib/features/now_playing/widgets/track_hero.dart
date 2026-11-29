import 'package:flutter/material.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../ui/tokens.dart';
import '../../../util/reactive.dart';
import '../playback_scope.dart';
import '../track_identity.dart';

/// The head of Now Playing on a wide window, in the Stage register: where
/// the track sits in the queue, its title in display type, the artist and
/// the album, and its technical facts as chips (codec, rate, channels,
/// loudness), the numbers a professional listener checks first.
class TrackHero extends StatelessWidget {
  const TrackHero({super.key});

  /// The title's type: the page's one display size.
  static TextStyle get titleStyle =>
      Tokens.display.copyWith(fontSize: 48, height: 56 / 48, letterSpacing: -1);

  @override
  Widget build(BuildContext context) {
    final scope = PlaybackScope.of(context);
    final player = scope.player;
    return LiveTrackIdentity(
      player: player,
      builder: (context, id) {
        final pl = player.state.playback.playlist;
        final where = pl.index >= 0 && pl.items.length > 1
            ? 'Queue ${pl.index + 1} of ${pl.items.length}'
            : null;
        final sub = id.subtitle();
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (where != null) ...[
              Text(where, style: Tokens.numeric.copyWith(fontSize: 13)),
              const SizedBox(height: Tokens.s8),
            ],
            Semantics(
              header: true,
              child: Text(
                id.displayTitle,
                style: titleStyle,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (sub != null) ...[
              const SizedBox(height: Tokens.s4),
              Text(
                sub,
                style: Tokens.heading.copyWith(color: Tokens.fgDim),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
            const SizedBox(height: Tokens.s16),
            TechChips(player: player, loudnessSeed: scope.loudnessSeed),
          ],
        );
      },
    );
  }
}

/// The current track's technical facts as small mono chips: the codec,
/// the sample rate, the channels and, once scanned, the integrated
/// loudness.
class TechChips extends StatelessWidget {
  const TechChips({super.key, required this.player, this.loudnessSeed});

  final PlayerApi player;
  final LoudnessScan? Function()? loudnessSeed;

  static String? _rate(int? hz) {
    if (hz == null || hz <= 0) return null;
    final k = hz / 1000;
    return k == k.roundToDouble() ? '${k.round()} kHz' : '$k kHz';
  }

  @override
  Widget build(BuildContext context) => Live<AudioParams>(
    stream: player.stream.audioParams,
    initial: player.state.file.audioParams,
    builder: (context, p) => Live<LoudnessScan?>(
      stream: player.stream.loudnessScan,
      initial: loudnessSeed?.call(),
      builder: (context, scan) {
        final codec = (p.codecName ?? p.codec)?.toUpperCase();
        final channels =
            p.hrChannels ??
            (p.channelCount == null ? null : '${p.channelCount} ch');
        final lufs = scan?.integrated;
        final chips = [
          ?codec,
          ?_rate(p.sampleRate),
          ?channels,
          if (lufs != null && lufs.isFinite) '${lufs.toStringAsFixed(1)} LUFS',
        ];
        if (chips.isEmpty) return const SizedBox.shrink();
        return Semantics(
          label: chips.join(', '),
          excludeSemantics: true,
          child: Wrap(
            spacing: Tokens.s8,
            runSpacing: Tokens.s8,
            children: [for (final c in chips) _Chip(c)],
          ),
        );
      },
    ),
  );
}

class _Chip extends StatelessWidget {
  const _Chip(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(
      horizontal: Tokens.s12,
      vertical: Tokens.s4 + 2,
    ),
    decoration: ShapeDecoration(
      color: Tokens.surface3,
      shape: Tokens.shape(Tokens.rXs),
    ),
    child: Text(text, style: Tokens.numeric.copyWith(color: Tokens.fg)),
  );
}
