import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/features/queue/queue_details.dart';
import 'package:mpv_studio/shell/selection_info.dart';
import 'package:mpv_studio/shell/track_report.dart';
import 'package:mpv_studio/ui/tokens.dart';

/// The Info tab's figures, read from a state with no widget.
void main() {
  Map<String, String> rowsOf(List<InfoCard> cards, String title) => {
    for (final (k, v) in cards.firstWhere((c) => c.title == title).rows) k: v,
  };

  test('a file that says nothing gives dashes, and no stream', () {
    final cards = trackReport(
      const PlayerState(
        playback: PlaybackState(playlist: Playlist([Media('/music/a.flac')])),
      ),
      null,
    );
    expect([for (final c in cards) c.title], ['Source', 'Loudness', 'Output']);
    expect(rowsOf(cards, 'Source')['Codec'], Tokens.noValue);
    expect(rowsOf(cards, 'Source').containsKey('Size'), isFalse);
    expect(rowsOf(cards, 'Loudness')['Integrated'], Tokens.noValue);
  });

  test('the source and the output in the units they are read in', () {
    final cards = trackReport(
      const PlayerState(
        file: FileState(
          fileFormat: 'flac',
          fileSize: 3 * 1024 * 1024,
          audioBitrate: 1411200,
          audioParams: AudioParams(
            codec: 'flac',
            sampleRate: 44100,
            format: Format.s16,
            channelCount: 2,
          ),
        ),
        output: OutputState(audioOutParams: AudioParams(sampleRate: 48000)),
      ),
      null,
    );
    final source = rowsOf(cards, 'Source');
    expect(source['Sample rate'], '44 100 Hz');
    expect(source['Bitrate'], '1 411 kbps');
    expect(source['Channels'], '2.0');
    expect(source['Decoded as'], startsWith('16 bit'));
    expect(source['Size'], '3.0 MiB');
    expect(cards.first.note?.$1, 'lossless');
    expect(cards.last.note?.$1, 'resampled');
  });

  test('the loudness has a true minus, and its peaks are in dB', () {
    final rows = rowsOf(
      trackReport(
        const PlayerState(),
        const LoudnessScan(
          state: LoudnessScanState.ready,
          integrated: -9.34,
          range: 5.2,
          truePeak: 0.5,
        ),
      ),
      'Loudness',
    );
    expect(rows['Integrated'], '−9.3 LUFS');
    expect(rows['Range'], '5.2 LU');
    expect(rows['True peak'], '−6.0 dBTP');
  });

  test('the peak of the ReplayGain tags is there when they have one', () {
    Map<String, String> rows(double? peak) => rowsOf(
      trackReport(
        PlayerState(
          file: FileState(
            currentAudioTrack: MpvTrack(
              id: 1,
              type: 'audio',
              replayGainTrackGain: -7,
              replayGainTrackPeak: peak,
            ),
          ),
        ),
        null,
      ),
      'Loudness',
    );
    expect(rows(0.5)['ReplayGain peak'], '−6.0 dBFS');
    expect(rows(null).containsKey('ReplayGain peak'), isFalse);
  });

  test('as text, a card has its note and a row to a line', () {
    expect(
      reportText([
        (
          title: 'Output',
          note: ('resampled', Tokens.amber),
          rows: const [('Rate sent', '48 000 Hz')],
          box: null,
        ),
        (title: 'Stream', note: null, rows: const [], box: 'https://a/b'),
      ]),
      'Output  resampled\n  Rate sent: 48 000 Hz\n\nStream\n  https://a/b',
    );
  });

  test('a selection says what its entries have in common', () {
    const a = Media('/music/a.flac'), b = Media('/music/b.mp3');
    final s = SelectionSummary.of(const [b, a], const [a, b], {
      a: const LoadedDetails(
        title: 'A',
        artist: 'One',
        album: 'X',
        duration: Duration(minutes: 3),
        format: 'FLAC 44.1/16',
      ),
      b: const LoadedDetails(title: 'B', artist: 'Two', format: 'MP3 320'),
    });
    expect(s.rows, [1, 2]);
    expect(s.artists, 'Two +1');
    expect(s.albums, 1);
    expect(s.length, '3:00 +');
    expect(s.sources, 'Local 2');
    expect(s.formats, contains('FLAC ×1'));
    expect(s.formats, isNot(contains('lossless')));
    expect(s.local, isTrue);
  });
}
