import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../shell/dock_info.dart';
import '../../../shell/sections.dart';
import '../../../ui/glyphs.dart';
import '../../../ui/layout/layout.dart';
import '../../../ui/tokens.dart';
import '../../../ui/widgets/escape_closes.dart';
import '../../../ui/widgets/meta_line.dart';
import '../../../ui/widgets/studio_snack.dart';
import '../../../util/delivery.dart';
import '../../../util/reactive.dart';
import '../track_identity.dart';
import '../widgets/cover_art_view.dart';
import 'phone_chips.dart';
import 'phone_icon_button.dart';

/// Track info on a phone or a tablet, as the design board draws it: a page
/// of its own
/// (never a sheet) with the back arrow, the title, Copy and a menu; the
/// cover, the title and the format chips; then the side panel's cards
/// (Source, Loudness, Output, Stream) at the phone's size, the stream's
/// address with Copy location and Show in queue under it.
class PhoneTrackInfo extends StatefulWidget {
  const PhoneTrackInfo({super.key, required this.player, this.loudnessSeed});

  final PlayerApi player;
  final LoudnessScan? loudnessSeed;

  @override
  State<PhoneTrackInfo> createState() => _PhoneTrackInfoState();
}

class _PhoneTrackInfoState extends State<PhoneTrackInfo> {
  final _info = GlobalKey<DockInfoState>();

  PlayerApi get _player => widget.player;

  /// Where the track is: the stream's address, else the queue entry's.
  String? get _location {
    final st = _player.state;
    if (st.file.streamPath.isNotEmpty) return st.file.streamPath;
    return st.playback.playlist.current?.uri;
  }

  Future<void> _copyAll() async {
    final info = _info.currentState;
    if (info == null) return;
    await info.copy();
    if (mounted) showStudioSnack(context, 'Copied the track info');
  }

  Future<void> _copyLocation() async {
    final at = _location;
    if (at == null) return;
    await Clipboard.setData(ClipboardData(text: at));
    if (mounted) showStudioSnack(context, 'Copied the location');
  }

  /// Back to the app, on the Queue.
  void _showInQueue() {
    final router = GoRouter.maybeOf(context);
    Navigator.of(context).maybePop();
    router?.go(Section.queue.path);
  }

  Future<void> _menu(BuildContext context) async {
    final picked = await showStudioMenu<String>(
      context,
      title: 'Track info',
      items: const [
        StudioMenuItem(
          value: 'location',
          label: 'Copy location',
          icon: Icons.link_rounded,
        ),
        StudioMenuItem(
          value: 'queue',
          label: 'Show in queue',
          icon: Icons.queue_music_rounded,
        ),
      ],
    );
    // Back may have closed the page meanwhile.
    if (!mounted) return;
    switch (picked) {
      case 'location':
        await _copyLocation();
      case 'queue':
        _showInQueue();
    }
  }

  /// The stream's card has its actions under the address.
  Widget _card(InfoCard c) => InfoCardView(
    c,
    phone: true,
    actions: c.box == null
        ? null
        : Row(
            spacing: 8,
            children: [
              InfoButton(
                glyph: Glyphs.copy,
                label: 'Copy location',
                tonal: true,
                onTap: _copyLocation,
              ),
              InfoButton(
                glyph: Glyphs.queue,
                label: 'Show in queue',
                onTap: _showInQueue,
              ),
            ],
          ),
  );

  /// The cards one under the other, or in two columns on a tablet.
  Widget _columns(List<Widget> cards) => LayoutBuilder(
    builder: (context, c) {
      Widget column(Iterable<Widget> of) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [...of],
      );
      if (c.maxWidth < 640) return column(cards);
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          Expanded(child: column(cards.take(2))),
          Expanded(child: column(cards.skip(2))),
        ],
      );
    },
  );

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.viewPaddingOf(context).bottom;
    return EscapeCloses(
      child: Scaffold(
        backgroundColor: Tokens.surface2,
        body: SafeArea(
          bottom: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                height: 64,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Row(
                    spacing: 4,
                    children: [
                      PhoneIconButton(
                        glyph: Glyphs.back,
                        tooltip: 'Back',
                        size: 24,
                        onTap: () => Navigator.of(context).maybePop(),
                      ),
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.only(left: 4),
                          child: Semantics(
                            header: true,
                            namesRoute: true,
                            child: Text(
                              'Track info',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Tokens.title.copyWith(
                                fontSize: 22,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                      ),
                      PhoneIconButton(
                        glyph: Glyphs.copy,
                        tooltip: 'Copy track info',
                        size: 22,
                        onTap: _copyAll,
                      ),
                      Builder(
                        builder: (context) => PhoneIconButton(
                          glyph: Glyphs.more,
                          tooltip: 'More actions',
                          size: 24,
                          onTap: () => _menu(context),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Expanded(
                child: DockInfo(
                  key: _info,
                  player: _player,
                  loudnessSeed: () => widget.loudnessSeed,
                  builder: (context, cards) => ListView(
                    padding: EdgeInsets.fromLTRB(12, 0, 12, bottom + 16),
                    children: [
                      _InfoHead(player: _player),
                      _columns([for (final c in cards) _card(c)]),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The page's head: the cover in its 20 corner, the title over the
/// artist and album, the format and the delivery as chips.
class _InfoHead extends StatelessWidget {
  const _InfoHead({required this.player});

  final PlayerApi player;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(8, 8, 8, 16),
    child: Row(
      spacing: 16,
      children: [
        CoverArtView(player: player, size: 80, radius: 20),
        Expanded(
          child: LiveTrackIdentity(
            player: player,
            builder: (context, id) => Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  id.displayTitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Tokens.heading.copyWith(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (id.subtitle() case final sub?)
                  MetaLine.text(
                    sub,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Tokens.body.copyWith(
                      fontSize: 14,
                      color: Tokens.fgDim,
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  // The track's delivery follows the track.
                  child: Live<Playlist>(
                    stream: player.stream.playlist,
                    initial: player.state.playback.playlist,
                    builder: (context, _) => Live<AudioParams>(
                      stream: player.stream.audioParams,
                      initial: player.state.file.audioParams,
                      builder: (context, p) {
                        final codec = (p.codecName ?? p.codec)?.toUpperCase();
                        final rate = PhoneChips.rate(p);
                        final m = player.state.playback.playlist.current;
                        final delivery = m == null ? null : deliveryOf(m);
                        return Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            if (codec != null && codec.isNotEmpty)
                              PhoneChip(codec),
                            ?(rate == null ? null : PhoneChip(rate)),
                            if (delivery != null)
                              PhoneChip(
                                delivery.label,
                                mono: false,
                                color: delivery == Delivery.direct
                                    ? Tokens.green
                                    : Tokens.amber,
                              ),
                          ],
                        );
                      },
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}
