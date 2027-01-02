import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';

import '../../../ui/layout/layout.dart';
import '../../../ui/tokens.dart';
import '../../../ui/widgets/controls.dart';
import '../../../ui/widgets/round_icon_button.dart';
import '../media_server.dart';
import '../stream_actions.dart';
import '../widgets/playlist_builder.dart';
import '../widgets/stream_row.dart';
import '../widgets/stream_states.dart';
import 'server_cover.dart';
import 'server_playback.dart';
import 'track_rows.dart';

/// An album's tracks: a header with the cover, title and the album's play
/// buttons over the track rows. Loads them with [load] (cached by the
/// browser), with loading, empty and error states.
class AlbumDetail extends StatefulWidget {
  const AlbumDetail({
    super.key,
    required this.album,
    required this.load,
    required this.playback,
    required this.errorView,
    this.onBack,
  });

  final ServerAlbum album;
  final Future<List<ServerTrack>> Function(ServerAlbum album) load;
  final ServerPlayback playback;
  final Widget Function(Object error, VoidCallback retry) errorView;

  /// Shows a back button (the detail covers the album grid).
  final VoidCallback? onBack;

  @override
  State<AlbumDetail> createState() => _AlbumDetailState();
}

class _AlbumDetailState extends State<AlbumDetail> {
  late Future<List<ServerTrack>> _tracks = widget.load(widget.album);

  @override
  void didUpdateWidget(AlbumDetail old) {
    super.didUpdateWidget(old);
    if (old.album.id != widget.album.id) _tracks = widget.load(widget.album);
  }

  void _retry() => setState(() => _tracks = widget.load(widget.album));

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<ServerTrack>>(
      future: _tracks,
      builder: (context, snap) {
        final Widget body;
        if (snap.hasError) {
          body = widget.errorView(snap.error!, _retry);
        } else if (!snap.hasData) {
          body = const StreamLoading(label: 'Loading tracks');
        } else if (snap.data!.isEmpty) {
          body = const StreamMessage(
            icon: Icons.music_off_outlined,
            title: 'No tracks',
            message: 'The server lists no tracks in this album.',
          );
        } else {
          return _list(context, snap.data!);
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _header(context, null),
            Expanded(child: body),
          ],
        );
      },
    );
  }

  Widget _list(BuildContext context, List<ServerTrack> tracks) {
    final p = widget.playback;
    return PlaylistBuilder(
      player: p.actions.player,
      builder: (context, pl) {
        final (id, server) = currentServerTrack(pl);
        return ListView.separated(
          padding: PageEnd.padding(context),
          itemCount: tracks.length + 1,
          // The header brings its own space below.
          separatorBuilder: (_, i) =>
              SizedBox(height: i == 0 ? 0 : StreamRow.gap),
          itemBuilder: (context, i) {
            if (i == 0) return _header(context, tracks);
            final t = tracks[i - 1];
            return ServerTrackRow(
              track: t,
              kind: p.server.kind,
              favorites: p.favorites,
              showAlbum: false,
              current: server == p.server.kind.name && id == t.id,
              onTap: () => p.playFrom(tracks, i - 1),
              onAction: (a) => p.run(context, a, [t]),
            );
          },
        );
      },
    );
  }

  Widget _header(BuildContext context, List<ServerTrack>? tracks) {
    final a = widget.album;
    final p = widget.playback;
    final sub = [
      a.artist,
      if (a.year != null) '${a.year}',
      if (tracks != null)
        tracks.length == 1 ? '1 track' : '${tracks.length} tracks',
    ].where((e) => e.isNotEmpty).join(', ');
    final ready = tracks != null && tracks.isNotEmpty;
    final compact = context.layout.isCompact;
    final back = widget.onBack;
    return Padding(
      padding: const EdgeInsets.only(top: Tokens.s4, bottom: Tokens.s16),
      child: _DetailHead(
        lead: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (back != null) ...[
              RowButton(
                icon: Icons.arrow_back_rounded,
                tooltip: 'Back to albums',
                onPressed: back,
              ),
              const SizedBox(width: Tokens.s8),
            ],
            ServerCover(url: a.artUrl, size: compact ? 88 : 120),
          ],
        ),
        // Under the cover, not the arrow, when they go below it.
        coverStart: back == null ? 0 : context.layout.minTap + Tokens.s8,
        text: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              header: true,
              child: Text(
                a.title,
                style: Tokens.heading.copyWith(
                  fontSize: compact ? 18 : 22,
                  height: 28 / 22,
                  fontWeight: FontWeight.w700,
                ),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (sub.isNotEmpty) ...[
              const SizedBox(height: Tokens.s4),
              Text(
                sub,
                style: Tokens.body.copyWith(color: Tokens.fgDim),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ],
        ),
        actions: Wrap(
          spacing: Tokens.s8,
          runSpacing: Tokens.s8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            StreamButton(
              label: 'Play',
              icon: Icons.play_arrow_rounded,
              onPressed: ready ? () => p.playFrom(tracks, 0) : null,
            ),
            RoundIconButton(
              icon: Icons.queue_play_next_rounded,
              tooltip: 'Play next',
              tone: RoundTone.tonal,
              size: 20,
              diameter: controlHeightOf(context),
              onTap: ready
                  ? () => p.run(context, RowAction.playNext, tracks)
                  : null,
            ),
            RoundIconButton(
              icon: Icons.playlist_add_rounded,
              tooltip: 'Add to queue',
              tone: RoundTone.tonal,
              size: 20,
              diameter: controlHeightOf(context),
              onTap: ready
                  ? () => p.run(context, RowAction.addToQueue, tracks)
                  : null,
            ),
          ],
        ),
      ),
    );
  }
}

/// An album's head: the [lead] (the arrow back and the cover), its
/// [text] beside it, and the [actions] under the text while they fit
/// there on one line; under the cover, from [coverStart], otherwise, so
/// no button is left alone on a line of its own.
class _DetailHead extends MultiChildRenderObjectWidget {
  _DetailHead({
    required Widget lead,
    required Widget text,
    required Widget actions,
    required this.coverStart,
  }) : super(children: [lead, text, actions]);

  final double coverStart;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderDetailHead(coverStart);

  @override
  void updateRenderObject(BuildContext context, _RenderDetailHead render) {
    render.coverStart = coverStart;
  }
}

class _HeadSlot extends ContainerBoxParentData<RenderBox> {}

class _RenderDetailHead extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _HeadSlot>,
        RenderBoxContainerDefaultsMixin<RenderBox, _HeadSlot> {
  _RenderDetailHead(this._coverStart);

  double _coverStart;
  set coverStart(double v) {
    if (v == _coverStart) return;
    _coverStart = v;
    markNeedsLayout();
  }

  /// Between the cover and the text.
  static const double _gap = Tokens.s16;

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _HeadSlot) child.parentData = _HeadSlot();
  }

  @override
  void performLayout() {
    final width = constraints.maxWidth;
    final lead = firstChild!;
    final text = childAfter(lead)!;
    final actions = childAfter(text)!;
    lead.layout(BoxConstraints(maxWidth: width), parentUsesSize: true);
    final indent = lead.size.width + _gap;
    final beside = math.max(0.0, width - indent);
    text.layout(BoxConstraints(maxWidth: beside), parentUsesSize: true);
    final fits = actions.getMaxIntrinsicWidth(double.infinity) <= beside + 0.5;
    final start = fits ? indent : math.min(_coverStart, width);
    actions.layout(
      BoxConstraints(maxWidth: width - start),
      parentUsesSize: true,
    );
    (lead.parentData! as _HeadSlot).offset = Offset.zero;
    (text.parentData! as _HeadSlot).offset = Offset(indent, 0);
    final top = fits
        ? text.size.height + Tokens.s12
        : math.max(lead.size.height, text.size.height) + Tokens.s16;
    (actions.parentData! as _HeadSlot).offset = Offset(start, top);
    final height = math.max(lead.size.height, top + actions.size.height);
    size = constraints.constrain(Size(width, height));
  }

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);
}
