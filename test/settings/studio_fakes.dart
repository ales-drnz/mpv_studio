import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/features/settings/settings_scope.dart';
import 'package:mpv_studio/studio/app_settings.dart';
import 'package:mpv_studio/studio/loudness_normalizer.dart';
import 'package:mpv_studio/studio/settings_store.dart';
import 'package:mpv_studio/ui/widgets/controls/board_rows.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/fake_player.dart';

/// A [FakePlayer] that accepts every call: setters are recorded in
/// [calls] as `name args name=value` and succeed, unless their name is in [refuse]
/// (they then throw an [MpvCommandException]). Streams it does not wire
/// stay silent, so widgets show the [state] they start from.
class StudioFakePlayer extends FakePlayer {
  StudioFakePlayer({
    PlayerState? initial,
    this.configuration = const PlayerConfiguration(),
  }) : super(initial);

  @override
  final PlayerConfiguration configuration;

  /// Member names whose call throws.
  final Set<String> refuse = {};

  /// mpv restarting playback (an entry opened), for `stream.seekCompleted`.
  final opened = StreamController<void>.broadcast(sync: true);

  /// The ends of entries, for `stream.endFile`.
  final ended = StreamController<MpvFileEndedEvent>.broadcast(sync: true);

  /// What `getRawProperty` answers, by name (null when absent). Reads
  /// are not recorded in [calls].
  final Map<String, String> rawProperties = {};

  @override
  late final PlayerStream stream = FakeStudioStream(this);

  @override
  Future<String?> getRawProperty(String name) async => rawProperties[name];

  @override
  dynamic noSuchMethod(Invocation invocation) {
    final name = _name(invocation.memberName);
    calls.add(
      [
        name,
        ...invocation.positionalArguments.map((a) => '$a'),
        for (final e in invocation.namedArguments.entries)
          '${_name(e.key)}=${e.value}',
      ].join(' '),
    );
    if (refuse.contains(name)) {
      return Future<void>.error(
        MpvCommandException(name: name, code: -12, message: 'refused'),
      );
    }
    return Future<void>.value();
  }
}

/// A [StudioFakePlayer] whose one-value setters (`setNetworkTimeout(v)`)
/// change its state, on the player's settings or the state itself, as
/// the player would.
class LiveStudioPlayer extends StudioFakePlayer {
  LiveStudioPlayer({super.initial, super.configuration});

  late final _live = _LiveStudioStream(this);

  /// How long a set value takes to show in [state]; none by default.
  Duration lag = Duration.zero;

  @override
  PlayerStream get stream => _live;

  @override
  dynamic noSuchMethod(Invocation invocation) {
    final result = super.noSuchMethod(invocation);
    final member = _name(invocation.memberName);
    if (member.startsWith('set') &&
        !refuse.contains(member) &&
        invocation.positionalArguments.length == 1) {
      final field = Symbol(member[3].toLowerCase() + member.substring(4));
      final value = invocation.positionalArguments.single;
      PlayerState next(PlayerState s) {
        try {
          return s.copyWith(
            settings:
                Function.apply(s.settings.copyWith, const [], {field: value})
                    as PlayerSettings,
          );
        } on NoSuchMethodError {
          try {
            return Function.apply(s.copyWith, const [], {field: value})
                as PlayerState;
          } on NoSuchMethodError {
            return s;
          }
        }
      }

      // After the call, and only for a change: a listener may set another
      // value as this one lands (the normalizer its gain).
      if (next(state) != state) {
        void land() {
          if (next(state) != state) emit(next);
        }

        lag == Duration.zero ? scheduleMicrotask(land) : Timer(lag, land);
      }
    }
    return result;
  }
}

class FakeStudioStream extends FakePlayerStream {
  FakeStudioStream(this._player) : super(_player);
  final StudioFakePlayer _player;

  @override
  Stream<void> get seekCompleted => _player.opened.stream;

  @override
  Stream<MpvFileEndedEvent> get endFile => _player.ended.stream;

  @override
  dynamic noSuchMethod(Invocation invocation) => const Stream<Never>.empty();
}

/// The setting streams the Network and Output rows follow, from state.
class _LiveStudioStream extends FakeStudioStream {
  _LiveStudioStream(this._live) : super(_live);
  final LiveStudioPlayer _live;

  Stream<T> _set<T>(T Function(PlayerSettings s) pick) =>
      _live.watch((p) => pick(p.state.settings));

  @override
  Stream<Duration> get networkTimeout => _set((s) => s.networkTimeout);
  @override
  Stream<bool> get tlsVerify => _set((s) => s.tlsVerify);
  @override
  Stream<String> get httpProxy => _set((s) => s.httpProxy);
  @override
  Stream<bool> get cookies => _set((s) => s.cookies);
  @override
  Stream<HlsBitrate> get hlsBitrate => _set((s) => s.hlsBitrate);
  @override
  Stream<bool> get prefetchPlaylist => _set((s) => s.prefetchPlaylist);
  @override
  Stream<CacheSettings> get cache => _set((s) => s.cache);
  @override
  Stream<DemuxerSettings> get demuxer => _set((s) => s.demuxer);
  @override
  Stream<Duration> get audioBuffer => _set((s) => s.audioBuffer);
}

String _name(Symbol s) {
  final t = s.toString(); // Symbol("name")
  return t.substring(8, t.length - 2);
}

/// Fresh [AppSettings] on mock preferences holding [stored] (a settings
/// blob, as MPV Studio wrote it).
Future<AppSettings> loadSettings([Map<String, Object?>? stored]) async {
  SettingsStore.repairs = false;
  SharedPreferences.setMockInitialValues({
    if (stored != null) SettingsStore.key: jsonEncode(stored),
  });
  return AppSettings.load();
}

/// The Settings services on fakes, with every notice collected.
class SettingsHarness {
  SettingsHarness._(this.player, this.settings, this.normalizer);

  static Future<SettingsHarness> create({
    Map<String, Object?>? stored,
    PlayerConfiguration configuration = const PlayerConfiguration(),
    bool live = false,
    PlayerState? initial,
  }) async {
    final settings = await loadSettings(stored);
    final player = live
        ? LiveStudioPlayer(configuration: configuration, initial: initial)
        : StudioFakePlayer(configuration: configuration, initial: initial);
    if (live) await settings.applyTo(player);
    final normalizer = LoudnessNormalizer(player, settings)..restore();
    final h = SettingsHarness._(player, settings, normalizer);
    addTearDown(normalizer.dispose);
    return h;
  }

  final StudioFakePlayer player;
  final AppSettings settings;
  final LoudnessNormalizer normalizer;
  final List<Object> failures = [];
  int restarts = 0;
  int welcomes = 0;

  Future<T?> guard<T>(FutureOr<T> Function() call) async {
    try {
      return await call();
    } on Object catch (e) {
      failures.add(e);
      return null;
    }
  }

  /// [child] under a [SettingsScope] of these fakes.
  Widget wrap(Widget child) => SettingsScope(
    player: player,
    settings: settings,
    normalizer: normalizer,
    guard: guard,
    restart: () async => restarts++,
    showWelcome: (_) => welcomes++,
    child: child,
  );
}

/// [child] with the rows of Settings around it, every one shown.
Widget settingsRows(Widget child, {bool phone = false}) => SettingsBoardRows(
  revision: 0,
  query: '',
  phone: phone,
  modified: (_) => false,
  needsRestart: (_) => false,
  visible: (_) => true,
  firstVisible: (_) => null,
  lastVisible: (_) => null,
  isFirstSection: (_) => true,
  sectionKey: (s) => GlobalObjectKey(s),
  defaultText: (_) => null,
  reset: (_) => null,
  child: child,
);
