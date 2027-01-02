@Tags(['showcase'])
library;

import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/features/stream/favorites_controller.dart';
import 'package:mpv_studio/features/stream/lab/lab_board.dart';
import 'package:mpv_studio/features/stream/lab/lab_parts.dart';
import 'package:mpv_studio/features/stream/library/library_board.dart';
import 'package:mpv_studio/features/stream/media_server.dart';
import 'package:mpv_studio/features/stream/pcm_tab.dart';
import 'package:mpv_studio/features/stream/signed_url_resolver.dart';
import 'package:mpv_studio/features/stream/stream_actions.dart';
import 'package:mpv_studio/shell/sections.dart';
import 'package:mpv_studio/studio/playback_issues.dart';
import 'package:mpv_studio/ui/widgets/controls.dart';

import '../../tool/showcase/showcase.dart';
import '../support/layout_harness.dart';
import 'showcase_app.dart';
import 'showcase_library.dart';
import 'showcase_player.dart';
import 'showcase_servers.dart';
import 'showcase_track.dart';

const _address = 'https://radio.example.test/harbour.aac';

/// A live input in scene time: it holds what the tab makes and plays it
/// as the frames go by, into the level meters.
class _ScenePcm implements LivePcm {
  _ScenePcm(this.player);
  final ShowcasePlayer player;

  final _samples = <int>[];
  int _at = 0;
  Completer<void>? _room;
  bool _done = false;

  static const _rate = 48000;

  @override
  Duration get buffered =>
      Duration(microseconds: (_samples.length - _at) ~/ 2 * 1000000 ~/ _rate);

  @override
  Future<void> get ready => _done || buffered < PcmTab.ahead
      ? Future.value()
      : (_room ??= Completer<void>()).future;

  @override
  void add(Uint8List chunk) => _samples.addAll(
    chunk.buffer.asInt16List(chunk.offsetInBytes, chunk.lengthInBytes ~/ 2),
  );

  void play(Duration dt, Duration at) {
    if (_done) return;
    final n = math.min(
      dt.inMicroseconds * _rate ~/ 1000000 * 2,
      _samples.length - _at,
    );
    if (n > 0) {
      player.hear(
        PcmFrame(
          samples: Float32List.fromList([
            for (var i = _at; i < _at + n; i++) _samples[i] / 32768,
          ]),
          timestamp: at,
          sampleRate: _rate,
          channels: 2,
        ),
      );
      _at += n;
    }
    if (buffered < PcmTab.ahead) _wake();
  }

  void _wake() {
    _room?.complete();
    _room = null;
  }

  void stop() {
    _done = true;
    _wake();
  }

  @override
  Future<void> close() async => stop();
  @override
  void abort() => stop();
  @override
  bool get isDone => _done;
}

/// The Lab showcase (imgs/lab.gif): sound the engine is fed by hand. A
/// tone made in Dart plays while its frequency is dragged up, down and
/// back, and the scope follows the pointer; noise takes its place and its
/// level falls and swells; then an address is pasted and plays, and the
/// Probe fills in with what the engine reads of it; back on Live PCM the
/// tone plays again, where the scene began.
///
/// The scene plays twice, the first time unrecorded: every state is then
/// the same at both ends of the recording.
///
/// Rendered by `tool/showcase/render.sh lab`; skipped otherwise.
void main() {
  setUpAll(loadStudioFonts);

  testWidgets('lab scene', (tester) async {
    final scene = Scene(tester, outDir: showcaseOut);
    final player = ShowcasePlayer.queue(
      const [],
      covers: const {},
      playing: false,
    );
    addTearDown(player.close);
    player.emit(
      (s) => s.copyWith(
        demuxer: s.settings.demuxer.copyWith(
          readahead: const Duration(seconds: 10),
        ),
      ),
    );

    // The clipboard holds the address.
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async => switch (call.method) {
        'Clipboard.getData' => {'text': _address},
        'Clipboard.hasStrings' => {'value': true},
        _ => null,
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );

    // What plays, and for how long.
    _ScenePcm? pcm;
    var at = Duration.zero;

    void begin([String title = '']) {
      at = Duration.zero;
      player.playbackState = MpvPlaybackState.playing;
      player.emit(
        (s) => s.copyWith(
          playWhenReady: true,
          playing: true,
          duration: Duration.zero,
          position: Duration.zero,
          audioPts: Duration.zero,
          audioParams: const AudioParams(),
          currentAudioTrack: null,
          currentDemuxer: '',
          fileFormat: '',
          mediaTitle: title,
          metadata: const {},
          audioBitrate: null,
          bufferDuration: Duration.zero,
          cacheSpeed: 0.0,
          cacheBufferingState: 0,
          demuxerViaNetwork: false,
        ),
      );
    }

    // Before another entry opens: the bitrate read goes with the old one.
    void clearRate() => player.emit((s) => s.copyWith(audioBitrate: null));

    Future<LivePcm> openPcm(
      PcmFormat format, {
      required bool lowLatency,
      required Map<String, Object?> extras,
    }) async {
      clearRate();
      await player.open(Media('mak-pcm://1', extras: extras), play: true);
      begin();
      player.emit(
        (s) => s.copyWith(
          currentDemuxer: 'rawaudio',
          audioParams: const AudioParams(
            codec: 'pcm_s16le',
            codecName: 'pcm_s16le',
            format: Format.s16,
            sampleRate: 48000,
            channelCount: 2,
            hrChannels: 'stereo',
          ),
          audioBitrate: 1536000.0,
        ),
      );
      return pcm = _ScenePcm(player);
    }

    player.onOpen = (media) {
      if (media.uri != _address) return;
      pcm?.stop();
      pcm = null;
      // mpv names an entry after its file until the tags arrive.
      begin('harbour.aac');
    };

    // What the engine learns of the radio as it opens: the connection,
    // the format, the station's tags, then a cache that fills and a
    // bitrate that moves as AAC's does.
    void radio(Duration before) {
      bool passed(int ms) =>
          before.inMilliseconds < ms && at.inMilliseconds >= ms;
      if (passed(300)) {
        player.emit(
          (s) => s.copyWith(
            demuxerViaNetwork: true,
            currentDemuxer: 'aac',
            fileFormat: 'aac',
          ),
        );
      }
      if (passed(600)) {
        player.emit(
          (s) => s.copyWith(
            audioParams: const AudioParams(
              codec: 'aac',
              codecName: 'aac',
              format: Format.float32Planar,
              sampleRate: 48000,
              channelCount: 2,
              hrChannels: 'stereo',
            ),
            currentAudioTrack: const MpvTrack(
              id: 1,
              type: 'audio',
              selected: true,
              codec: 'aac',
              codecProfile: 'LC',
              sampleRate: 48000,
              channelCount: 2,
            ),
          ),
        );
      }
      if (passed(900)) {
        player.emit(
          (s) => s.copyWith(
            mediaTitle: 'Harbour FM',
            metadata: const {
              'icy-name': 'Harbour FM',
              'icy-title': 'Juniper Avenue - Paper Lanterns',
            },
          ),
        );
      }
      const every = 200000;
      if (at.inMicroseconds ~/ every == before.inMicroseconds ~/ every) return;
      final t = at.inMicroseconds / 1e6;
      final ahead = 9.6 * (1 - math.exp(-t / 1.1));
      player.emit(
        (s) => s.copyWith(
          bufferDuration: Duration(milliseconds: (ahead * 1000).round()),
          cacheBufferingState: math.min(100, (t * 160).round()),
          cacheSpeed: 16384 + 150000 * math.exp(-t / 1.1),
          audioBitrate: t < 0.8
              ? null
              : 128000.0 + 5200 * math.sin(t * 5.1) + 3900 * math.sin(t * 12.7),
        ),
      );
    }

    final actions = StreamActions(player: player, guard: unguarded);
    final jellyfin = ShowcaseServer(ServerKind.jellyfin, showcaseAlbums)
      ..host = 'https://jellyfin.example.test';
    final plex = ShowcaseServer(ServerKind.plex, showcaseAlbums)
      ..host = 'https://plex.example.test';
    final recent = LabRecent();
    final resolver = SignedUrlResolver();

    await pumpShowcaseApp(
      tester,
      player,
      scene: scene,
      size: desktopShowcaseSize,
      section: Section.stream,
      page: (s) => LibraryBoard(
        lab: ({required stacked, urlRequest}) => LabBoard(
          actions: actions,
          resolver: resolver,
          recent: recent,
          openPcm: openPcm,
          stacked: stacked,
          urlRequest: urlRequest,
        ),
        jellyfin: jellyfin,
        plex: plex,
        actions: actions,
        favorites: FavoritesController({
          ServerKind.jellyfin: jellyfin,
          ServerKind.plex: plex,
        }),
        samba: const SizedBox(),
        sambaPlace: () async => 'smb://nas.example.test/music',
      ),
      memory: const {'librarySource': 'lab', 'labTab': 'pcm'},
    );
    scene.keyAlignment = Alignment.topCenter;
    scene.onFrame = (_, step) {
      if (!player.state.playback.playing) return;
      final before = at;
      at += step;
      player.emit((s) => s.copyWith(position: at, audioPts: at));
      final live = pcm;
      if (live != null) {
        live.play(step, at);
      } else {
        player.hear(ShowcaseSong.levels(60 + at.inMicroseconds / 1e6));
        radio(before);
      }
    };

    Finder slider(String name) => find.byWidgetPredicate(
      (w) => w is AppSlider && w.semanticLabel == name,
    );
    Offset on(String name, double f) {
      final r = scene.rectOf(slider(name));
      return Offset(r.left + r.width * f, r.center.dy);
    }

    double hz(double v) => math.log(v / 20) / math.log(1000);
    double db(double v) => (v + 48) / 48;

    /// The scene, from the tone playing to the tone playing.
    Future<void> round() async {
      await scene.wait(250);
      // The tone's frequency: the scope follows the pointer.
      await scene.dragThrough([
        (on('Frequency', hz(1800)), 850),
        (on('Frequency', hz(110)), 1150),
        (on('Frequency', hz(440)), 600),
      ]);
      await scene.wait(250);

      // Noise instead, quieter, then loud.
      await scene.moveOnto(find.text('Pink noise'));
      await scene.click();
      await scene.wait(350);
      await scene.moveTo(on('Level', db(-6)));
      await scene.dragThrough([
        (on('Level', db(-30)), 650),
        (on('Level', db(0)), 900),
        (on('Level', db(-6)), 400),
      ]);
      await scene.wait(200);

      // An address from the clipboard plays, and the Probe reads it.
      await scene.moveOnto(find.text('Streams').first);
      await scene.click();
      await scene.wait(200);
      await scene.moveOnto(
        find.descendant(
          of: find.byType(LabUrlField),
          matching: find.byType(TextField),
        ),
      );
      await scene.click();
      await scene.wait(150);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await scene.press(LogicalKeyboardKey.keyV, label: 'Ctrl V');
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await scene.wait(300);
      await scene.press(LogicalKeyboardKey.enter, label: 'Enter');
      clearRate();
      await tester.testTextInput.receiveAction(TextInputAction.go);
      expect(player.state.playback.playlist.current?.uri, _address);
      await scene.wait(2900);

      // The tone again.
      await scene.moveOnto(find.text('Live PCM').first);
      await scene.click();
      await scene.wait(150);
      await scene.moveOnto(find.text('Sine'));
      await scene.click();
      await scene.moveOnto(find.text('Play live'));
      await scene.click();
      expect(find.text('Stop'), findsOneWidget);
      await scene.moveTo(on('Frequency', hz(440)));
      await scene.wait(250);
      // Out of sight, the address field is as it was at the start.
      tester
          .widget<TextField>(
            find.descendant(
              of: find.byType(LabUrlField, skipOffstage: false),
              matching: find.byType(TextField, skipOffstage: false),
              skipOffstage: false,
            ),
          )
          .controller!
          .clear();
    }

    await scene.showPointer(on('Level', db(-6)));
    await scene.click();
    await scene.moveOnto(find.text('Play live'));
    await scene.click();
    await scene.moveTo(on('Frequency', hz(440)));
    await round();
    await scene.settleImages();

    scene.record();
    await round();

    final frames = scene.written;
    await scene.finish();
    debugPrint('showcase lab: $frames frames at ${scene.fps} fps');
  });
}
