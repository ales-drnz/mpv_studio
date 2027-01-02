import 'package:material_ui/material_ui.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../ui/tokens.dart';
import '../../../util/delivery.dart';
import '../../../util/reactive.dart';
import '../playback_scope.dart';
import '../widgets/meter_figures.dart';

/// The technical chips of the board's phone: the codec with its rate
/// (and depth, where it is known), the integrated loudness and how the
/// track reaches the player.
class PhoneChips extends StatelessWidget {
  const PhoneChips({super.key, required this.player, required this.scope});

  final PlayerApi player;
  final PlaybackScope scope;

  /// "96/24", "44.1/16"; "96 kHz" where the depth is not the file's (mpv
  /// decodes 24 bit FLAC to s32).
  static String? rate(AudioParams p) {
    final hz = p.sampleRate;
    if (hz == null || hz <= 0) return null;
    final k = (hz / 1000).toStringAsFixed(hz % 1000 == 0 ? 0 : 1);
    final bits = switch (p.format) {
      Format.u8 || Format.u8Planar => 8,
      Format.s16 || Format.s16Planar => 16,
      _ => null,
    };
    return bits == null ? '$k kHz' : '$k/$bits';
  }

  @override
  Widget build(BuildContext context) => Live<AudioParams>(
    stream: player.stream.audioParams,
    initial: player.state.file.audioParams,
    builder: (context, p) => Live<LoudnessScan?>(
      stream: player.stream.loudnessScan,
      initial: scope.loudnessSeed?.call(),
      builder: (context, scan) {
        final codec = (p.codecName ?? p.codec)?.toUpperCase();
        final format = [?codec, ?rate(p)].join(' ');
        final lufs = scan?.integrated;
        final m = player.state.playback.playlist.current;
        final delivery = m == null ? null : deliveryOf(m);
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          physics: const NeverScrollableScrollPhysics(),
          child: Row(
            spacing: 6,
            children: [
              if (format.isNotEmpty) PhoneChip(format),
              if (lufs != null && lufs.isFinite)
                PhoneChip('${signed(lufs)} LUFS'),
              if (delivery != null)
                PhoneChip(
                  delivery.label,
                  mono: false,
                  color: delivery == Delivery.direct
                      ? Tokens.green
                      : Tokens.amber,
                ),
            ],
          ),
        );
      },
    ),
  );
}

class PhoneChip extends StatelessWidget {
  const PhoneChip(this.text, {super.key, this.mono = true, this.color});

  final String text;
  final bool mono;

  /// A state chip: a dot and the text in this colour.
  final Color? color;

  @override
  Widget build(BuildContext context) => Container(
    // No alignment: in a Wrap it would stretch the chip to the line.
    height: 24,
    padding: const EdgeInsets.symmetric(horizontal: 10),
    decoration: ShapeDecoration(
      color: Tokens.surface3,
      shape: Tokens.shape(Tokens.rXs),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 6,
      children: [
        if (color case final c?)
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: c, shape: BoxShape.circle),
          ),
        Text(
          text,
          style: mono
              ? Tokens.numeric.copyWith(
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
                  color: Tokens.fgDim,
                )
              : Tokens.label.copyWith(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: color ?? Tokens.fgDim,
                ),
        ),
      ],
    ),
  );
}
