import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../features/queue/queue_details.dart' hide tagOf;
import '../ui/tokens.dart';
import '../ui/widgets/empty_state.dart';
import '../util/reactive.dart';
import 'info_card_view.dart';
import 'selection_info.dart';
import 'status_notes.dart';
import 'track_report.dart';

export 'info_card_view.dart';
export 'selection_info.dart';
export 'track_report.dart' show InfoCard;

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

class DockInfoState extends State<DockInfo> with StreamListenerState<DockInfo> {
  LoudnessScan? _scan;

  @override
  void initState() {
    super.initState();
    _scan = widget.loudnessSeed?.call();
  }

  @override
  void onSubscribe() {
    final s = widget.player.stream;
    for (final Stream<Object?> stream in [
      s.audioParams,
      s.audioOutParams,
      s.currentAo,
      s.audioDevice,
      s.audioBitrate,
      s.fileSize,
      s.metadata,
      s.currentAudioTrack,
      s.playlist,
    ]) {
      listen(stream, (_) => setState(() {}));
    }
    listen(s.loudnessScan, (v) => setState(() => _scan = v));
  }

  /// The cards as they stand, for the panel and for Copy.
  List<InfoCard> cards() => trackReport(widget.player.state, _scan);

  /// The cards as text, for the clipboard.
  String asText() => reportText(cards());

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
            if (c.title == outputCardTitle) InfoCardView(c),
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
