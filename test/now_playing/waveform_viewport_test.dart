import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/features/now_playing/widgets/waveform/waveform_viewport.dart';

WaveformData _live({required int startSecs, required int spanSecs}) =>
    WaveformData(
      start: Duration(seconds: startSecs),
      duration: Duration(seconds: spanSecs),
      min: Float32List(4),
      max: Float32List(4),
      filled: Uint8List(4),
      live: true,
    );

void main() {
  const track = WaveformViewport(duration: Duration(minutes: 5));

  test('a track starts whole', () {
    expect(track.visibleSecs, 300);
    expect(track.canScroll, isFalse);
    expect(track.canZoomOut, isFalse);
    expect(track.canZoomIn, isTrue);
    expect(track.timeAtX(500, 1000), const Duration(seconds: 150));
  });

  test('nothing loaded shows a placeholder timeline', () {
    expect(const WaveformViewport().timelineSecs, 300);
  });

  test('zooming in centres on the playhead, zooming out fits again', () {
    final zoomed = track.zoomBy(0.1, around: const Duration(seconds: 200));
    expect(zoomed.visibleSecs, 30);
    expect(zoomed.leftRel, 185);
    expect(zoomed.canScroll, isTrue);
    final back = zoomed.zoomBy(100);
    expect(back.visibleSecs, 300);
    expect(back.canZoomOut, isFalse);
  });

  test('zooming stops at the narrowest window', () {
    expect(track.zoomBy(0.001).visibleSecs, WaveformViewport.minWindow);
  });

  test('a track shorter than the zoom floor zooms without throwing', () {
    const short = WaveformViewport(duration: Duration(seconds: 2));
    expect(short.zoomBy(0.5).visibleSecs, 2);
    expect(short.canZoomIn, isFalse);
  });

  test('scrolling stays within the track', () {
    final zoomed = track.zoomBy(0.1);
    expect(zoomed.scrollTo(-20).leftRel, 0);
    expect(zoomed.scrollTo(1000).leftRel, 270);
    expect(zoomed.scrollTo(0).scrollByPixels(100, 1000).leftRel, 3);
  });

  test('seek times clamp to the track and survive a zero width', () {
    expect(track.timeAtX(-50, 1000), Duration.zero);
    expect(track.timeAtX(5000, 1000), const Duration(minutes: 5));
    expect(track.timeAtX(10, 0), Duration.zero);
    expect(track.xOf(const Duration(seconds: 150), 1000), 500);
  });

  test('a new track resets the view; a new envelope keeps it', () {
    final zoomed = track.zoomBy(0.1).scrollTo(100);
    final sameTrack = zoomed.withSource(wave: _live(startSecs: 0, spanSecs: 1));
    expect(sameTrack.duration, zoomed.duration);
    final next = zoomed.withSource(duration: const Duration(minutes: 3));
    expect(next.visibleSecs, 180);
    expect(next.leftRel, 0);
  });

  test('a live window is anchored in media time and clamps seeks', () {
    final live = const WaveformViewport().withSource(
      wave: _live(startSecs: 100, spanSecs: 120),
    );
    expect(live.live, isTrue);
    expect(live.visibleSecs, WaveformViewport.liveWindow);
    expect(live.originSecs, 100);
    final panned = live.scrollTo(40);
    expect(panned.viewStartAbs, 140);
    // The cache slides on: the view holds its media time.
    final slid = panned.withSource(wave: _live(startSecs: 110, spanSecs: 120));
    expect(slid.viewStartAbs, 140);
    expect(slid.timeAtX(0, 300), const Duration(seconds: 140));
    expect(slid.timeAtX(-500, 300), const Duration(seconds: 110));
  });

  // The audio of a radio arrives in bursts: the view hangs from the
  // playhead, never from the newest end.
  test('a live view keeps the playhead still while audio arrives', () {
    var live = const WaveformViewport()
        .withSource(wave: _live(startSecs: 100, spanSecs: 120))
        .withHead(200);
    expect(live.followsLive, isTrue);
    final x = live.xOf(const Duration(seconds: 200), 1000);
    expect(x, 1000 * WaveformViewport.pin);
    // A burst of audio, and a second more played.
    live = live.withSource(wave: _live(startSecs: 110, spanSecs: 130));
    expect(live.xOf(const Duration(seconds: 200), 1000), x);
    live = live.withHead(201);
    expect(live.xOf(const Duration(seconds: 201), 1000), x);
  });

  test('the audio always there ends at the right edge', () {
    final live = const WaveformViewport()
        .withSource(wave: _live(startSecs: 0, spanSecs: 60))
        .withHead(55, ahead: 4);
    expect(live.viewStartAbs + live.visibleSecs, 59);
    // From the first second: what is missing is the past, to the left.
    expect(live.withHead(3, ahead: 3).viewStartAbs, 6 - 30);
    // A long cache leaves the playhead at its furthest.
    expect(live.withHead(20, ahead: 40).viewStartAbs, 20 - 0.75 * 30);
  });

  test('the lead is the least of a while, bursts or not', () {
    final lead = LiveLead();
    var end = 4.0;
    double? steady;
    for (var i = 0; i <= 600; i++) {
      final head = i / 10;
      if (i > 0 && i % 30 == 0) end += 3;
      final a = lead.update(head, end);
      expect(head + a, lessThanOrEqualTo(end + 1e-9), reason: '$head');
      if (i == 30) steady = a;
      if (i > 30) expect(a, closeTo(steady!, 0.15), reason: '$head');
    }
    // More comes in ahead: it grows, in small steps.
    var last = lead.update(60, end);
    for (var i = 1; i <= 400; i++) {
      final a = lead.update(60 + i / 10, 60 + i / 10 + 9);
      expect(a - last, inInclusiveRange(-1e-9, 0.5));
      last = a;
    }
    expect(last, greaterThan(8));
    // A seek is another place, with its own lead.
    expect(lead.update(10, 100), 90);
  });

  test('scrolling away holds; scrolling back to the playhead follows', () {
    final live = const WaveformViewport()
        .withSource(wave: _live(startSecs: 100, spanSecs: 120))
        .withHead(200);
    final back = live.scrollTo(20);
    expect(back.followsLive, isFalse);
    final slid = back
        .withSource(wave: _live(startSecs: 110, spanSecs: 130))
        .withHead(210);
    expect(slid.viewStartAbs, 120);
    expect(slid.scrollTo(slid.followRel).followsLive, isTrue);
    expect(slid.toLive().viewStartAbs, 210 - 0.75 * 30);
    // A slow scroll away starts with a pixel.
    expect(live.scrollByPixels(-1, 1000).followsLive, isFalse);
  });

  test('zooming a live view keeps the playhead in its place', () {
    final live = const WaveformViewport()
        .withSource(wave: _live(startSecs: 100, spanSecs: 120))
        .withHead(200)
        .zoomBy(0.5);
    expect(live.followsLive, isTrue);
    expect(live.xOf(const Duration(seconds: 200), 1000), 750);
  });

  test('another live stream follows its own end', () {
    final back = const WaveformViewport()
        .withSource(wave: _live(startSecs: 500, spanSecs: 120))
        .scrollTo(20);
    final next = back.withSource(wave: _live(startSecs: 0, spanSecs: 40));
    expect(next.followsLive, isTrue);
  });

  test('between two tracks, an envelope without a length keeps its scale', () {
    const length = Duration(minutes: 3);
    final wave = WaveformData(
      start: Duration.zero,
      duration: length,
      min: Float32List(4),
      max: Float32List(4),
      filled: Uint8List(4),
    );
    expect(WaveformViewport(wave: wave).timelineSecs, 180);
    expect(
      const WaveformViewport().timelineSecs,
      WaveformViewport.placeholderSecs,
    );
  });
}
