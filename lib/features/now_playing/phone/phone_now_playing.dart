import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../shell/player_sheet.dart';
import '../../../ui/tokens.dart';
import '../../../util/reactive.dart';
import '../../stream/favorites_controller.dart';
import '../playback_scope.dart';
import '../widgets/playback_states.dart';
import '../widgets/volume_control.dart';
import 'phone_chapters.dart';
import 'phone_chips.dart';
import 'phone_controls.dart';
import 'phone_cover.dart';
import 'phone_meters.dart';
import 'phone_seek.dart';
import 'phone_sides.dart';
import 'phone_speed_panel.dart';
import 'phone_title.dart';
import 'phone_top_bar.dart';
import 'phone_waveform.dart';

export 'phone_icon_button.dart';
export 'phone_seek.dart' show WavySeek;
export 'phone_track_info.dart' show PhoneTrackInfo;

/// The phone's full-screen Now Playing, as the design board draws it: a
/// top bar (close, where it plays from, a menu), the cover in the
/// expressive cookie shape, the title with the favourite, the technical
/// chips, the wavy seek line with the chapter, the transport (previous,
/// a play that morphs, next), a connected group of modes (Shuffle,
/// Repeat, Speed, A-B) and the speed and pitch opening in place under
/// it. It scrolls when the window is lower than the board.
///
/// [onClose] closes it (the arrow); a drag down from the top takes the
/// whole page down with the finger ([PlayerSheet]).
class PhoneNowPlaying extends StatefulWidget {
  const PhoneNowPlaying({
    super.key,
    this.onClose,
    this.favorites,
    this.waveformKey,
  });

  final VoidCallback? onClose;
  final FavoritesController? favorites;

  /// The waveform's identity, shared with the desktop's page, so a window
  /// resized from one to the other keeps the waveform it has read.
  final Key? waveformKey;

  /// The cover's side on the board.
  static const double cover = 232;

  /// The cover's side on a tablet standing up.
  static const double tabletCover = 320;

  /// The narrowest page that puts the player and its graphs side by side,
  /// when it is also wider than it is high.
  static const double sideWidth = 620;

  /// The narrowest page that shows the waveform and the meters.
  static const double cardsWidth = 300;

  @override
  State<PhoneNowPlaying> createState() => _PhoneNowPlayingState();
}

class _PhoneNowPlayingState extends State<PhoneNowPlaying> {
  /// Whether the speed and pitch are open under the modes.
  bool _speedOpen = false;

  final _scroll = PlayerScrollController();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _scroll.drag = PlayerSheet.maybeOf(context)?.drag;
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// The waveform card keeps its state when a turn of the device moves it
  /// to the other column.
  final _waveCard = GlobalKey(debugLabel: 'phone waveform card');

  @override
  Widget build(BuildContext context) {
    final scope = PlaybackScope.of(context);
    // It scrolls to the screen's edge, under the home indicator.
    final foot = MediaQuery.paddingOf(context).bottom;
    return LayoutBuilder(
      builder: (context, c) {
        final side =
            c.maxWidth >= PhoneNowPlaying.sideWidth && c.maxWidth > c.maxHeight;
        final low = side && c.maxHeight < 480;
        final bar = PhoneTopBar(
          player: scope.player,
          guard: scope.guard,
          onClose: widget.onClose,
        );
        final Widget page;
        if (side) {
          page = Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const PlaybackBanners(),
              bar,
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: _player(
                        cover: low
                            ? 88
                            : math.min(
                                PhoneNowPlaying.cover,
                                c.maxHeight * 0.34,
                              ),
                        low: low,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: _graphs(),
                    ),
                  ),
                ],
              ),
              SizedBox(height: Tokens.s16 + foot),
            ],
          );
        } else {
          final tablet = c.maxWidth >= 560 && c.maxHeight >= 1000;
          final cover = tablet
              ? PhoneNowPlaying.tabletCover
              : PhoneNowPlaying.cover;
          page = Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const PlaybackBanners(),
              bar,
              const SizedBox(height: 4),
              Center(
                child: CookieCover(player: scope.player, size: cover),
              ),
              const SizedBox(height: 20),
              ..._player(),
              // A window too narrow for their figures leaves them out.
              if (c.maxWidth >= PhoneNowPlaying.cardsWidth) ...[
                const SizedBox(height: 6),
                ..._graphs(),
              ] else
                PhoneChapters(player: scope.player, guard: scope.guard),
              SizedBox(height: Tokens.s24 + foot),
            ],
          );
        }
        return SingleChildScrollView(
          controller: _scroll,
          // The drag that closes it works on a page that fits, too.
          physics: _scroll.drag == null
              ? null
              : const AlwaysScrollableScrollPhysics(),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: c.maxHeight),
            child: page,
          ),
        );
      },
    );
  }

  /// The title, the chips, the seek line and the controls; the [cover]
  /// over them, or beside the title in a [low] window.
  List<Widget> _player({double? cover, bool low = false}) {
    final scope = PlaybackScope.of(context);
    final title = PhoneTitle(
      player: scope.player,
      favorites: widget.favorites,
      low: low,
    );
    final chips = Padding(
      padding: EdgeInsets.symmetric(horizontal: low ? 16 : 24),
      // The track's delivery follows the track.
      child: Live<Playlist>(
        stream: scope.player.stream.playlist,
        initial: scope.player.state.playback.playlist,
        builder: (context, _) => PhoneChips(player: scope.player, scope: scope),
      ),
    );
    return [
      if (low && cover != null)
        Padding(
          padding: const EdgeInsets.only(left: 16),
          child: Row(
            children: [
              CookieCover(player: scope.player, size: cover),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 8,
                  children: [title, chips],
                ),
              ),
            ],
          ),
        )
      else ...[
        if (cover != null) ...[
          Center(
            child: CookieCover(player: scope.player, size: cover),
          ),
          const SizedBox(height: 16),
        ],
        title,
        const SizedBox(height: 12),
        chips,
      ],
      SizedBox(height: low ? 8 : 14),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: WavySeek(player: scope.player, guard: scope.guard),
      ),
      SizedBox(height: low ? 4 : 14),
      FittedBox(
        fit: BoxFit.scaleDown,
        child: PhoneTransport(player: scope.player, guard: scope.guard),
      ),
      SizedBox(height: low ? 8 : 18),
      Padding(
        padding: EdgeInsets.symmetric(horizontal: cardSide(context)),
        child: PhoneModes(
          player: scope.player,
          guard: scope.guard,
          speedOpen: _speedOpen,
          onSpeed: () => setState(() => _speedOpen = !_speedOpen),
        ),
      ),
      AnimatedSize(
        duration: Tokens.motion(context, Tokens.motionMedium),
        curve: Curves.easeOutCubic,
        alignment: Alignment.topCenter,
        child: _speedOpen
            ? Padding(
                padding: EdgeInsets.fromLTRB(
                  cardSide(context),
                  3,
                  cardSide(context),
                  0,
                ),
                child: PhoneSpeedPanel(
                  player: scope.player,
                  guard: scope.guard,
                ),
              )
            : const SizedBox(width: double.infinity),
      ),
      const SizedBox(height: 6),
      const Padding(
        padding: EdgeInsets.only(left: 16, right: 24),
        child: VolumeControl(),
      ),
    ];
  }

  /// The waveform, the meters and the chapters.
  List<Widget> _graphs() {
    final scope = PlaybackScope.of(context);
    final sides = EdgeInsets.symmetric(horizontal: cardSide(context));
    return [
      Padding(
        padding: sides,
        child: PhoneWaveform(
          key: _waveCard,
          player: scope.player,
          guard: scope.guard,
          meterKey: widget.waveformKey,
        ),
      ),
      const SizedBox(height: 8),
      Padding(padding: sides, child: const PhoneMeters()),
      PhoneChapters(player: scope.player, guard: scope.guard),
    ];
  }
}
