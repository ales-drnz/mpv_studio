@Tags(['showcase'])
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/features/stream/lab/lab_board.dart';
import 'package:mpv_studio/features/stream/lab/lab_parts.dart';
import 'package:mpv_studio/features/stream/lab/lab_streams.dart';
import 'package:mpv_studio/features/stream/signed_url_resolver.dart';
import 'package:mpv_studio/features/stream/stream_actions.dart';
import 'package:mpv_studio/features/stream/stream_catalog.dart';
import 'package:mpv_studio/shell/sections.dart';
import 'package:mpv_studio/studio/playback_issues.dart';
import 'package:mpv_studio/ui/widgets/table_columns.dart';

import '../../tool/showcase/showcase.dart';
import '../support/layout_harness.dart';
import 'showcase_app.dart';
import 'showcase_player.dart';

/// The Lab showcase (imgs/lab.gif), on the design board's page: the
/// reference streams in their table, an HE-AAC radio playing and the side
/// panel's Probe reading it. The filter chips keep the lossless streams,
/// then all of them; the Host column widens and its edge's double click
/// puts it back; the side panel shows the streams opened lately; the
/// Resolver and Live PCM tools; back on Streams the Left key takes the
/// radio back a few seconds, which brings the scene back to its first frame.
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
    final recent = LabRecent();
    // Streams opened earlier this session, for the side panel's Recent.
    final items = [for (final c in labCatalog) ...c.items];
    StreamItem item(String label) => items.firstWhere((i) => i.label == label);
    for (final label in [
      'MP3 128k Stereo (standard)',
      'AAC-LC 128k Stereo',
      'HE-AAC v2 64k Stereo (SBR+PS)',
    ]) {
      recent.add(streamMedia(item(label)));
    }
    const radio = 'HE-AAC v1 64k Stereo (SBR)';

    // What mpv reads of the radio once it opens: the fake loads every
    // entry as a FLAC file, so the stream's own tags and formats follow.
    void tune() {
      if (player.state.file.fileFormat == 'aac') return;
      player.emit(
        (s) => s.copyWith(
          fileFormat: 'aac',
          currentDemuxer: 'aac',
          metadata: const {
            'icy-name': 'Radiomast reference',
            'icy-title': 'Radiomast reference tone',
          },
          audioBitrate: 63800.0,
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
            codecProfile: 'HE-AACv2',
            sampleRate: 48000,
            channelCount: 2,
          ),
          bufferDuration: const Duration(milliseconds: 8200),
          demuxerViaNetwork: true,
          cacheSpeed: 16000,
          cacheBufferingState: 100,
        ),
      );
    }

    // The radio is playing already, 47 s in, and read before the page
    // shows, so the side panel's bitrate line starts with the scene.
    final radioMedia = streamMedia(item(radio));
    recent.add(radioMedia, label: radio);
    player.emit(
      (s) => s.copyWith(
        playlist: Playlist([radioMedia], index: 0),
        playWhenReady: true,
        playing: true,
      ),
    );
    player
      ..playbackState = MpvPlaybackState.playing
      ..advance(Duration.zero);
    await player.seek(const Duration(seconds: 47));
    tune();

    await pumpShowcaseApp(
      tester,
      player,
      scene: scene,
      size: desktopShowcaseSize,
      section: Section.stream,
      page: (s) => LabBoard(
        actions: StreamActions(player: player, guard: unguarded),
        resolver: SignedUrlResolver(),
        recent: recent,
      ),
    );
    drivePlayer(scene, player);
    scene.keyAlignment = Alignment.topCenter;
    final advance = scene.onFrame!;
    scene.onFrame = (time, step) {
      advance(time, step);
      tune();
    };

    final hostEdge = find.byWidgetPredicate(
      (w) => w is ColumnEdge && (w.label?.startsWith('Host') ?? false),
    );

    // Home: the toolbar's empty middle, where nothing reacts.
    const rest = Offset(820, 28);
    await scene.showPointer(rest);

    await scene.wait(600);
    await scene.settleImages();

    scene.record();
    final first = player.playhead + scene.step;
    await scene.wait(500);

    // The filter chips: the lossless streams, then all of them.
    await scene.moveOnto(find.textContaining('Lossless').first);
    await scene.click();
    await scene.wait(750);
    await scene.moveOnto(find.text('All').first);
    await scene.click();
    await scene.wait(500);

    // The Host column, wider; a double click on its edge puts it back.
    await scene.moveOnto(hostEdge.first);
    await scene.wait(200);
    await scene.drag(scene.pointer - const Offset(90, 0), ms: 700);
    await scene.wait(500);
    await scene.doubleClick();
    await scene.wait(400);

    // The side panel: the streams opened lately, then the Probe again.
    await scene.moveOnto(find.text('Recent').first);
    await scene.click();
    await scene.wait(850);
    await scene.moveOnto(find.text('Probe').first);
    await scene.click();
    await scene.wait(500);

    // The other tools: the Resolver, Live PCM, back to Streams.
    await scene.moveOnto(find.text('Resolver').first);
    await scene.click();
    await scene.wait(750);
    await scene.moveOnto(find.text('Live PCM').first);
    await scene.click();
    await scene.wait(750);
    await scene.moveOnto(find.text('Streams').first);
    await scene.click();
    await scene.wait(300);

    // A look down the streams, as long as it takes for the Left key's
    // 5 s steps to land just short of the first frame.
    const home = 600;
    final ahead =
        player.playhead - first + const Duration(milliseconds: home + 1200);
    final look = math.max(0, 4600 - ahead.inMilliseconds % 5000);
    if (look > 400) {
      await scene.moveOnto(
        find.text('AAC-LC 128k Stereo').first,
        alignment: Alignment.centerRight,
        nudge: const Offset(40, 0),
        ms: look ~/ 2,
      );
      await scene.moveOnto(
        find.text('Ogg Opus 64k Stereo').first,
        alignment: Alignment.centerRight,
        nudge: const Offset(40, 0),
        ms: look - look ~/ 2,
      );
    } else {
      await scene.wait(look);
    }

    // Back to where the radio was, with the playback keys.
    await scene.moveTo(rest, ms: home);
    await rewindToLoop(scene, player, first, tailMs: 200);
    await scene.wait(200);
    await playUntilLoop(scene, player, first);

    final frames = scene.written;
    await scene.finish();
    debugPrint('showcase lab: $frames frames at ${scene.fps} fps');
  });
}
