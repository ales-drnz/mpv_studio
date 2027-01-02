import 'package:material_ui/material_ui.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../ui/tokens.dart';
import '../../../util/delivery.dart';
import '../../../util/reactive.dart';
import '../playback_scope.dart';
import '../track_identity.dart';
import 'meter_figures.dart';

/// The track's technical chips: codec, rate, channels, loudness, the
/// ReplayGain of its tags.
class BoardChips extends StatelessWidget {
  const BoardChips({super.key, required this.player, required this.scope});

  final PlayerApi player;
  final PlaybackScope scope;

  static String? _channels(AudioParams p) => switch (p.channelCount) {
    1 => '1.0',
    2 => '2.0',
    6 => '5.1',
    8 => '7.1',
    null => switch (p.hrChannels) {
      'mono' => '1.0',
      'stereo' => '2.0',
      _ => p.hrChannels,
    },
    final n => '$n ch',
  };

  /// A ReplayGain tag ("-6.10 dB") as a number.
  static double? _gain(String? tag) => tag == null
      ? null
      : double.tryParse(
          RegExp(r'[-+]?\d+(\.\d+)?').firstMatch(tag)?.group(0) ?? '',
        );

  @override
  Widget build(BuildContext context) => Live<AudioParams>(
    stream: player.stream.audioParams,
    initial: player.state.file.audioParams,
    builder: (context, p) => Live<LoudnessScan?>(
      stream: player.stream.loudnessScan,
      initial: scope.loudnessSeed?.call(),
      builder: (context, scan) {
        final hz = p.sampleRate;
        final rg = firstTagOf(player.state.file.metadata, [
          'replaygain_track_gain',
        ]);
        final lufs = scan?.integrated;
        final chips = [
          ?(p.codecName ?? p.codec)?.toUpperCase(),
          if (hz != null && hz > 0)
            '${(hz / 1000).toStringAsFixed(hz % 1000 == 0 ? 0 : 1)} kHz',
          ?_channels(p),
          if (lufs != null && lufs.isFinite) '${signed(lufs)} LUFS',
          if (_gain(rg) case final g?)
            'RG ${g < 0 ? '−' : '+'}${g.abs().toStringAsFixed(1)} dB',
        ];
        // One row, as the board has it: a narrow window clips the last.
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          physics: const NeverScrollableScrollPhysics(),
          child: Row(
            spacing: 6,
            children: [
              for (final c in chips)
                Container(
                  height: 26,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  alignment: Alignment.center,
                  decoration: ShapeDecoration(
                    color: Tokens.surface3,
                    shape: Tokens.shape(Tokens.rXs),
                  ),
                  child: Text(
                    c,
                    style: Tokens.numeric.copyWith(
                      fontSize: 11.5,
                      color: Tokens.fgDim,
                    ),
                  ),
                ),
              if (player.state.playback.playlist.current case final m?)
                if (deliveryOf(m) case final d?) _DeliveryChip(d),
            ],
          ),
        );
      },
    ),
  );
}

/// Whether the track is played as it is or re-encoded on the way: a chip
/// with a dot, green or amber.
class _DeliveryChip extends StatelessWidget {
  const _DeliveryChip(this.delivery);

  final Delivery delivery;

  @override
  Widget build(BuildContext context) {
    final color = delivery == Delivery.direct ? Tokens.green : Tokens.amber;
    return Container(
      height: 26,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: ShapeDecoration(
        color: Tokens.surface3,
        shape: Tokens.shape(Tokens.rXs),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 6,
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          Text(
            delivery.label,
            style: Tokens.label.copyWith(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}
