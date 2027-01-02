import 'package:material_ui/material_ui.dart';

import '../../../ui/studio_icon.dart';
import '../../../ui/tokens.dart';
import '../../../ui/widgets/controls.dart';
import '../../../ui/widgets/studio_popover.dart';
import '../media_server.dart';
import '../widgets/choice_row.dart';

/// The transcode bitrate ladder (kbps), matching the server transcoders'
/// useful range for music.
const transcodeBitrates = [64, 96, 128, 160, 192, 256];

/// A one-line summary of [options], for the button that opens the dialog.
String describeStreamOptions(StreamOptions options) {
  if (!options.transcodes) return 'Direct play';
  return '${options.codec.label} ${options.bitrateKbps} kbps, '
      '${options.protocol.label} ${options.effectiveTransport.label}';
}

/// [o] as one line, for [UiMemory].
String encodeStreamOptions(StreamOptions o) => [
  o.mode.name,
  o.codec.name,
  '${o.bitrateKbps}',
  o.transport.name,
  o.protocol.name,
].join('|');

/// The options [encodeStreamOptions] wrote, or null for anything else.
StreamOptions? decodeStreamOptions(String? line) {
  final p = line?.split('|');
  if (p == null || p.length != 5) return null;
  final mode = PlaybackMode.values.asNameMap()[p[0]];
  final codec = TranscodeCodec.values.asNameMap()[p[1]];
  final rate = int.tryParse(p[2]);
  final transport = StreamTransport.values.asNameMap()[p[3]];
  final protocol = StreamProtocol.values.asNameMap()[p[4]];
  if (mode == null ||
      codec == null ||
      rate == null ||
      transport == null ||
      protocol == null) {
    return null;
  }
  return StreamOptions(
    mode: mode,
    codec: codec,
    bitrateKbps: rate,
    transport: transport,
    protocol: protocol,
  );
}

/// The playback options of the server behind a button that sums them up
/// ("Direct play", "Opus 128 kbps, HLS"): direct play or a transcode, and
/// for a transcode its codec, bitrate, protocol and container, in a
/// popover under the button, not a dialog. Every change goes to
/// [onChanged] at once; the new options apply to the next track played.
class StreamOptionsButton extends StatefulWidget {
  const StreamOptionsButton({
    super.key,
    required this.name,
    required this.protocols,
    required this.options,
    required this.onChanged,
    this.trigger,
  });

  /// The server's name and its streaming protocols.
  final String name;
  final List<StreamProtocol> protocols;
  final StreamOptions options;
  final ValueChanged<StreamOptions> onChanged;

  /// What opens the popover, instead of the tonal button: given
  /// whether it is open and the toggle.
  final Widget Function(bool open, VoidCallback toggle)? trigger;

  @override
  State<StreamOptionsButton> createState() => _StreamOptionsButtonState();
}

class _StreamOptionsButtonState extends State<StreamOptionsButton> {
  final _popover = StudioPopoverController();

  @override
  void dispose() {
    _popover.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => StudioPopover(
    controller: _popover,
    maxWidth: 440,
    semanticLabel: '${widget.name} playback',
    builder: (context) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          header: true,
          child: Text('${widget.name} playback', style: Tokens.heading),
        ),
        const SizedBox(height: Tokens.s12),
        StreamOptionsForm(
          name: widget.name,
          protocols: widget.protocols,
          initial: widget.options,
          onChanged: widget.onChanged,
        ),
      ],
    ),
    child: widget.trigger != null
        ? ListenableBuilder(
            listenable: _popover,
            builder: (context, _) =>
                widget.trigger!(_popover.isOpen, _popover.toggle),
          )
        : OutlinedButton.icon(
            onPressed: _popover.toggle,
            icon: const StudioIcon(Icons.tune_rounded, size: 20),
            label: Text(describeStreamOptions(widget.options)),
            style: OutlinedButton.styleFrom(
              minimumSize: Size(0, controlHeightOf(context)),
              padding: const EdgeInsets.symmetric(horizontal: Tokens.s16),
            ),
          ),
  );
}

/// The choices of a server's playback, without the popover.
class StreamOptionsForm extends StatefulWidget {
  const StreamOptionsForm({
    super.key,
    required this.name,
    required this.protocols,
    required this.initial,
    required this.onChanged,
  });

  /// The server's name and its streaming protocols.
  final String name;
  final List<StreamProtocol> protocols;
  final StreamOptions initial;
  final ValueChanged<StreamOptions> onChanged;

  @override
  State<StreamOptionsForm> createState() => _StreamOptionsFormState();
}

class _StreamOptionsFormState extends State<StreamOptionsForm> {
  late StreamOptions _o = widget.initial;

  @override
  void didUpdateWidget(StreamOptionsForm old) {
    super.didUpdateWidget(old);
    if (old.initial != widget.initial) _o = widget.initial;
  }

  void _set(StreamOptions next) {
    setState(() => _o = next);
    widget.onChanged(next);
  }

  @override
  Widget build(BuildContext context) {
    final protocols = widget.protocols;
    final dash = _o.protocol == StreamProtocol.dash;
    const gap = SizedBox(height: Tokens.s16);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Labelled(
          label: 'Mode',
          child: SegmentedControl<PlaybackMode>(
            options: [
              for (final m in PlaybackMode.values) SegmentOption(m, m.label),
            ],
            selected: _o.mode,
            onSelect: (m) => _set(_o.copyWith(mode: m)),
          ),
        ),
        const SizedBox(height: Tokens.s4),
        Text(
          _o.transcodes
              ? 'The server re-encodes each track as it plays.'
              : 'The original file, untouched.',
          style: Tokens.caption,
        ),
        if (_o.transcodes) ...[
          gap,
          _Labelled(
            label: 'Codec',
            child: SegmentedControl<TranscodeCodec>(
              options: [
                for (final c in TranscodeCodec.values)
                  SegmentOption(c, c.label),
              ],
              selected: _o.codec,
              onSelect: (c) => _set(_o.copyWith(codec: c)),
            ),
          ),
          gap,
          // Six short values in one pill: they no longer wrap and leave
          // one alone on a second line.
          _Labelled(
            label: 'Bitrate, kbps',
            child: SegmentedControl<int>(
              options: [
                for (final b in transcodeBitrates)
                  SegmentOption(b, '$b', tooltip: '$b kbps'),
              ],
              selected: _o.bitrateKbps,
              onSelect: (b) => _set(_o.copyWith(bitrateKbps: b)),
            ),
          ),
          gap,
          ChoiceRow<StreamProtocol>(
            label: 'Protocol',
            selected: _o.protocol,
            choices: [
              for (final p in StreamProtocol.values)
                Choice(
                  p,
                  p.label,
                  disabledReason: protocols.contains(p)
                      ? null
                      : '${p.label} is not available on ${widget.name}',
                ),
            ],
            onSelected: (p) => _set(_o.copyWith(protocol: p)),
          ),
          gap,
          ChoiceRow<StreamTransport>(
            label: 'Container',
            selected: _o.effectiveTransport,
            choices: [
              const Choice(StreamTransport.fmp4, 'fMP4'),
              Choice(
                StreamTransport.mpegts,
                'MPEG-TS',
                disabledReason: dash
                    ? 'MPEG-TS is not available over DASH'
                    : !mpegtsAllowed(_o.codec)
                    ? 'MPEG-TS is available only with the MP3 codec'
                    : null,
              ),
            ],
            onSelected: (t) => _set(_o.copyWith(transport: t)),
          ),
        ],
      ],
    );
  }
}

/// A control under its label, as a [ChoiceRow] lays out its pills.
class _Labelled extends StatelessWidget {
  const _Labelled({required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: Tokens.body.copyWith(fontWeight: FontWeight.w500)),
      const SizedBox(height: Tokens.s8),
      child,
    ],
  );
}
