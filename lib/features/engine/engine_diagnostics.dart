import 'dart:convert';

import '../../ui/widgets/meta_line.dart';
import 'engine_format.dart';
import 'engine_frame.dart';
import 'engine_snapshot.dart';

/// "mpv 0.41 | ffmpeg 7.1 | up 2 h 14 m".
String engineBuilds(EngineFrame f) {
  final v = f.state.versions;
  String short(String s, String name) {
    final m = RegExp(r'(\d+)\.(\d+)').firstMatch(s);
    return m == null ? '' : '$name ${m.group(1)}.${m.group(2)}';
  }

  return [
    short(v.mpvVersion, 'mpv'),
    short(v.ffmpegVersion, 'ffmpeg'),
    'up ${EngineFormat.uptime(f.uptime)}',
  ].where((s) => s.isNotEmpty).join(metaSeparator);
}

/// What Copy diagnostics copies: the versions, the signal path and the
/// session in Markdown.
String diagnosticsMarkdown(EngineFrame f) {
  final p = f.path;
  final s = f.state;
  final b = StringBuffer()
    ..writeln('# MPV Studio diagnostics')
    ..writeln()
    ..writeln('- State: ${EngineFormat.playbackState(f.phase)}')
    ..writeln('- mpv: ${s.versions.mpvVersion}')
    ..writeln('- FFmpeg: ${s.versions.ffmpegVersion}')
    ..writeln('- Up: ${EngineFormat.uptime(f.uptime)}')
    ..writeln()
    ..writeln('## Signal path')
    ..writeln()
    ..writeln(p.verdict);
  for (final n in p.nodes) {
    b.writeln(
      '- ${n.name}: ${metaSpoken(n.main)}, '
      '${n.lines.map(metaSpoken).join(', ')} (${metaSpoken(n.quality)})',
    );
  }
  b
    ..writeln()
    ..writeln('## Session')
    ..writeln()
    ..writeln('- Cache ran dry: ${f.underruns}×')
    ..writeln(
      '- Paused for cache: ${f.stalls}×, '
      '${f.stalledFor.toStringAsFixed(1)} s',
    )
    ..writeln('- Read errors: ${f.readErrors}')
    ..writeln('- Tracks played: ${f.tracksPlayed}')
    ..writeln(
      '- Cached ahead: '
      '${secondsOf(s.network.bufferDuration).toStringAsFixed(1)} s',
    );
  return b.toString();
}

/// The same for a program to read.
String diagnosticsJson(EngineFrame f) {
  final p = f.path;
  return const JsonEncoder.withIndent('  ').convert({
    'state': EngineFormat.playbackState(f.phase),
    'mpv': f.state.versions.mpvVersion,
    'ffmpeg': f.state.versions.ffmpegVersion,
    'uptimeSeconds': f.uptime.inSeconds,
    'path': [
      for (final n in p.nodes)
        {
          'step': n.name,
          'main': metaSpoken(n.main),
          'details': [for (final l in n.lines) metaSpoken(l)],
          'quality': metaSpoken(n.quality),
        },
    ],
    'underruns': f.underruns,
    'pausedForCache': f.stalls,
    'stalledSeconds': f.stalledFor,
    'readErrors': f.readErrors,
    'tracksPlayed': f.tracksPlayed,
  });
}
