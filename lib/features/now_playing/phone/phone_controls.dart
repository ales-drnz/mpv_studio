part of 'phone_now_playing.dart';

/// Previous and next as tonal circles of 64, play between them a rounded
/// square of 112 by 80 that morphs into an 80 circle in pause.
class _Transport extends StatelessWidget {
  const _Transport({required this.player, required this.guard});

  final PlayerApi player;
  final CallGuard guard;

  @override
  Widget build(BuildContext context) {
    Widget side(Glyph glyph, String label, {required bool forward}) =>
        Semantics(
          button: true,
          label: label,
          excludeSemantics: true,
          onTap: () => skipTrack(
            player,
            guard,
            forward: forward,
            notify: feedbackFor(context),
          ),
          child: Tooltip(
            message: label,
            child: FocusRing(
              shape: const CircleBorder(),
              child: Material(
                color: Tokens.tonal,
                shape: const CircleBorder(),
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: () => skipTrack(
                    player,
                    guard,
                    forward: forward,
                    notify: feedbackFor(context),
                  ),
                  child: SizedBox.square(
                    dimension: 64,
                    child: Center(
                      child: GlyphIcon(glyph, size: 20, color: Tokens.onTonal),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      spacing: 16,
      children: [
        side(Glyphs.prev, 'Previous track', forward: false),
        MorphingPlay(player: player, guard: guard),
        side(Glyphs.next, 'Next track', forward: true),
      ],
    );
  }
}

/// The play button that changes shape with the state: a rounded square
/// 112 by 80 (radius 28) while it plays, an 80 circle in pause.
class MorphingPlay extends StatelessWidget {
  const MorphingPlay({super.key, required this.player, required this.guard});

  final PlayerApi player;
  final CallGuard guard;

  @override
  Widget build(BuildContext context) => PlaybackBusy(
    player: player,
    builder: (context, wait) => Live<bool>(
      stream: player.stream.playWhenReady,
      initial: player.state.playback.playWhenReady,
      builder: (context, playing) {
        final label = playing ? 'Pause' : 'Play';
        return Semantics(
          button: true,
          label: label,
          value: wait?.label,
          excludeSemantics: true,
          onTap: () => togglePlay(player, guard),
          child: Tooltip(
            message: wait == null ? label : '$label (${wait.label})',
            child: TweenAnimationBuilder<double>(
              tween: Tween(end: playing ? 1 : 0),
              duration: Tokens.motion(context, Tokens.motionLong),
              curve: Curves.easeOutBack,
              builder: (context, t, _) {
                final width = 80 + 32 * t;
                final shape = RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(40 - 12 * t),
                );
                return FocusRing(
                  shape: shape,
                  child: Material(
                    color: Tokens.accent,
                    shape: shape,
                    child: InkWell(
                      customBorder: shape,
                      onTap: () => togglePlay(player, guard),
                      child: SizedBox(
                        width: width,
                        height: 80,
                        child: Center(
                          child: wait != null && wait.spins
                              ? const StudioSpinner(
                                  key: ValueKey('play-busy'),
                                  size: 24,
                                  onAccent: true,
                                )
                              : GlyphIcon(
                                  playing ? Glyphs.pause : Glyphs.play,
                                  size: 20,
                                  color: Tokens.onAccent,
                                ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        );
      },
    ),
  );
}

/// The modes as a connected group of four, labels under the icons:
/// Shuffle, Repeat, Speed (open: in the accent, its foot squared to meet
/// the panel under it) and A-B.
class _Modes extends StatelessWidget {
  const _Modes({
    required this.player,
    required this.guard,
    required this.speedOpen,
    required this.onSpeed,
  });

  final PlayerApi player;
  final CallGuard guard;
  final bool speedOpen;
  final VoidCallback onSpeed;

  @override
  Widget build(BuildContext context) => Live<bool>(
    stream: player.stream.shuffle,
    initial: player.state.playback.shuffle,
    builder: (context, shuffle) => Live<Loop>(
      stream: player.stream.loop,
      initial: player.state.playback.loop,
      builder: (context, loop) => Live<double>(
        stream: player.stream.rate,
        initial: player.state.settings.rate,
        builder: (context, rate) => Live<Duration?>(
          stream: player.stream.abLoopA,
          initial: player.state.playback.abLoopA,
          builder: (context, a) => Live<Duration?>(
            stream: player.stream.abLoopB,
            initial: player.state.playback.abLoopB,
            builder: (context, b) => Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              spacing: 3,
              children: [
                _ModeSegment(
                  position: _Position.first,
                  glyph: Glyphs.shuffle,
                  label: 'Shuffle',
                  on: shuffle,
                  semanticsValue: shuffle ? 'on' : 'off',
                  onTap: () => guard(() => player.setShuffle(!shuffle)),
                ),
                _ModeSegment(
                  position: _Position.middle,
                  glyph: loop == Loop.file ? Glyphs.repeatOne : Glyphs.repeat,
                  label: 'Repeat',
                  on: loop != Loop.off,
                  semanticsValue: switch (loop) {
                    Loop.off => 'off',
                    Loop.file => 'this track',
                    Loop.playlist => 'the queue',
                  },
                  onTap: () => guard(() => player.setLoop(nextLoop(loop))),
                ),
                _ModeSegment(
                  position: _Position.middle,
                  glyph: Glyphs.speed,
                  label: phoneRate(rate),
                  mono: true,
                  open: speedOpen,
                  on: (rate - 1).abs() > 0.001,
                  semanticsLabel: 'Speed and pitch',
                  semanticsValue: phoneRate(rate),
                  onTap: onSpeed,
                ),
                _ModeSegment(
                  position: _Position.last,
                  glyph: Glyphs.range,
                  label: 'A-B',
                  // On once A is set, as it says.
                  on: a != null,
                  semanticsLabel: 'A-B loop',
                  semanticsValue: a == null
                      ? 'off'
                      : b == null
                      ? 'A set'
                      : 'on',
                  onTap: () =>
                      cycleAbLoop(player, guard, notify: feedbackFor(context)),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

enum _Position { first, middle, last }

class _ModeSegment extends StatelessWidget {
  const _ModeSegment({
    required this.position,
    required this.glyph,
    required this.label,
    required this.on,
    required this.onTap,
    this.open = false,
    this.mono = false,
    this.semanticsLabel,
    this.semanticsValue,
  });

  final _Position position;
  final Glyph glyph;
  final String label;
  final bool on;
  final bool open;
  final bool mono;
  final VoidCallback onTap;
  final String? semanticsLabel;
  final String? semanticsValue;

  @override
  Widget build(BuildContext context) {
    final ShapeBorder shape = open
        ? stackedSegmentShape(top: 26, bottom: 8)
        : connectedSegmentShape(
            first: position == _Position.first,
            last: position == _Position.last,
            outer: 26,
            inner: 8,
          );
    final fg = open
        ? Tokens.onAccent
        : on
        ? Tokens.onAccentContainer
        : Tokens.onTonal;
    final text = (mono && open ? Tokens.numeric : Tokens.label).copyWith(
      fontSize: mono && open ? 13 : 11.5,
      fontWeight: mono && open ? FontWeight.w500 : FontWeight.w600,
      color: fg,
    );
    final content = open
        ? Row(
            mainAxisAlignment: MainAxisAlignment.center,
            spacing: 6,
            children: [
              GlyphIcon(glyph, size: 20, color: fg),
              Text(label, maxLines: 1, softWrap: false, style: text),
              GlyphIcon(Glyphs.chevronUp, size: 20, color: fg),
            ],
          )
        : Column(
            mainAxisAlignment: MainAxisAlignment.center,
            spacing: 2,
            children: [
              GlyphIcon(glyph, size: 20, color: fg),
              Text(label, maxLines: 1, softWrap: false, style: text),
            ],
          );
    return Expanded(
      child: Semantics(
        button: true,
        toggled: open ? null : on,
        expanded: semanticsLabel == 'Speed and pitch' ? open : null,
        label: semanticsLabel ?? label,
        value: semanticsValue,
        excludeSemantics: true,
        onTap: onTap,
        child: FocusRing(
          shape: shape,
          child: Material(
            color: open
                ? Tokens.accent
                : on
                ? Tokens.accentContainer
                : Tokens.tonal,
            shape: shape,
            child: InkWell(
              customBorder: shape,
              onTap: onTap,
              child: SizedBox(
                height: 52,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: content,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The speed and pitch, opened in place under the modes: the usual
/// speeds as a connected group, the speed on a log track with its value,
/// the pitch in semitones from the centre, and Keep pitch.
class PhoneSpeedPanel extends StatelessWidget {
  const PhoneSpeedPanel({super.key, required this.player, required this.guard});

  final PlayerApi player;
  final CallGuard guard;

  /// The speeds one tap away, as the board lists them.
  static const presets = [0.75, 1.0, 1.25, 1.5, 2.0];

  static const double _minRate = 0.25, _maxRate = 4;

  static double _rateAt(double t) =>
      _minRate * math.pow(_maxRate / _minRate, t.clamp(0.0, 1.0));
  static double _rateShare(double r) =>
      math.log(r.clamp(_minRate, _maxRate) / _minRate) /
      math.log(_maxRate / _minRate);

  /// The speed at share [t] of the track, to the hundredth.
  static double _snapRate(double t) => (_rateAt(t) * 100).roundToDouble() / 100;

  /// The pitch at share [t] of the track, to the semitone.
  static double _snapPitch(double t) => (t * 24 - 12).roundToDouble();

  static String _preset(double p) =>
      p == p.roundToDouble() ? p.toStringAsFixed(1) : '$p';

  @override
  Widget build(BuildContext context) => Live<double>(
    stream: player.stream.rate,
    initial: player.state.settings.rate,
    builder: (context, rate) => Live<double>(
      stream: player.stream.pitch,
      initial: player.state.settings.pitch,
      builder: (context, pitch) => Live<bool>(
        stream: player.stream.pitchCorrection,
        initial: player.state.settings.pitchCorrection,
        builder: (context, keep) {
          final st = semitonesOf(pitch);
          void flipKeep() => guard(() => player.setPitchCorrection(!keep));
          return Container(
            padding: const EdgeInsets.all(16),
            decoration: ShapeDecoration(
              color: Tokens.surface,
              shape: stackedSegmentShape(top: 16, bottom: 28),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  spacing: 2,
                  children: [
                    for (final (i, p) in presets.indexed)
                      _Preset(
                        label: _preset(p),
                        selected: (rate - p).abs() < 0.001,
                        first: i == 0,
                        last: i == presets.length - 1,
                        onTap: () => guard(() => player.setRate(p)),
                      ),
                  ],
                ),
                const SizedBox(height: 14),
                _ValueRow(label: 'Speed', value: phoneRate(rate)),
                PhoneTrack(
                  label: 'Speed',
                  format: (t) => phoneRate(_snapRate(t)),
                  step: 1 / 48,
                  share: _rateShare(rate),
                  onChanged: (t) {
                    final r = _snapRate(t);
                    guard(() => player.setRate(r));
                  },
                ),
                const SizedBox(height: 8),
                _ValueRow(label: 'Pitch', value: formatSemitones(st)),
                PhoneTrack(
                  label: 'Pitch',
                  format: (t) => formatSemitones(_snapPitch(t)),
                  share: (st + 12) / 24,
                  centred: true,
                  onChanged: (t) {
                    final s = _snapPitch(t);
                    guard(() => player.setPitch(pitchOf(s)));
                  },
                ),
                const SizedBox(height: 8),
                Semantics(
                  toggled: keep,
                  label: 'Keep pitch',
                  excludeSemantics: true,
                  onTap: flipKeep,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: flipKeep,
                    child: SizedBox(
                      height: 24,
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Keep pitch',
                              style: Tokens.body.copyWith(
                                fontSize: 14,
                                color: Tokens.fg,
                              ),
                            ),
                          ),
                          BoardSwitch(value: keep),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    ),
  );
}

/// One speed of the presets: 40 high, mono, the selected one a pill in
/// the accent.
class _Preset extends StatelessWidget {
  const _Preset({
    required this.label,
    required this.selected,
    required this.first,
    required this.last,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final bool first, last;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final shape = selected
        ? Tokens.pill
        : connectedSegmentShape(first: first, last: last, outer: 20, inner: 6);
    return Expanded(
      child: Semantics(
        button: true,
        selected: selected,
        label: '${label}x',
        excludeSemantics: true,
        onTap: onTap,
        child: FocusRing(
          shape: shape,
          child: Material(
            color: selected ? Tokens.accent : Tokens.tonal,
            shape: shape,
            child: InkWell(
              customBorder: shape,
              onTap: onTap,
              child: SizedBox(
                height: 40,
                child: Center(
                  child: Text(
                    label,
                    style: Tokens.numeric.copyWith(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      color: selected ? Tokens.onAccent : Tokens.onTonal,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A label and its value in the inset box, right-aligned.
class _ValueRow extends StatelessWidget {
  const _ValueRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Row(
      children: [
        Text(
          label,
          style: Tokens.label.copyWith(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: Tokens.fg,
          ),
        ),
        const Spacer(),
        Container(
          constraints: const BoxConstraints(minWidth: 64),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: ShapeDecoration(
            color: Tokens.inset,
            shape: Tokens.shape(Tokens.rXs),
          ),
          child: Text(
            value,
            textAlign: TextAlign.right,
            style: Tokens.numeric.copyWith(
              fontSize: 13,
              fontWeight: FontWeight.w500,
              color: Tokens.fg,
            ),
          ),
        ),
      ],
    ),
  );
}

/// The board's track at phone size: 32 high, a 4 rail, the handle an
/// upright bar 24 high; [centred] marks the middle and fills from it.
/// A tap or a drag sets it; [onChanged] takes the share of the track.
class PhoneTrack extends StatelessWidget {
  const PhoneTrack({
    super.key,
    required this.label,
    required this.format,
    required this.share,
    required this.onChanged,
    this.step = 1 / 24,
    this.centred = false,
  });

  final String label;

  /// What the track says at a share of it.
  final String Function(double share) format;

  /// How far the screen reader's increase and decrease move it.
  final double step;
  final double share;
  final bool centred;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      double at(Offset p) => (p.dx / c.maxWidth).clamp(0.0, 1.0);
      final up = (share + step).clamp(0.0, 1.0);
      final down = (share - step).clamp(0.0, 1.0);
      return Semantics(
        slider: true,
        label: label,
        value: format(share),
        increasedValue: format(up),
        decreasedValue: format(down),
        excludeSemantics: true,
        onIncrease: () => onChanged(up),
        onDecrease: () => onChanged(down),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: (d) => onChanged(at(d.localPosition)),
          onHorizontalDragUpdate: (d) => onChanged(at(d.localPosition)),
          child: CustomPaint(
            size: Size(c.maxWidth, 32),
            painter: _TrackPainter(
              share: share.clamp(0.0, 1.0),
              centred: centred,
              accent: Tokens.accent,
              rail: Tokens.surface4,
              mark: Tokens.fgFaint,
            ),
          ),
        ),
      );
    },
  );
}

class _TrackPainter extends CustomPainter {
  _TrackPainter({
    required this.share,
    required this.centred,
    required this.accent,
    required this.rail,
    required this.mark,
  });

  final double share;
  final bool centred;
  final Color accent, rail, mark;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final x = share * w;
    RRect bar(double l, double t, double r, double b) =>
        RRect.fromLTRBR(l, t, r, b, const Radius.circular(2));
    canvas.drawRRect(bar(0, 14, w, 18), Paint()..color = rail);
    final from = centred ? w / 2 : 0.0;
    if ((x - from).abs() > 0) {
      canvas.drawRRect(
        bar(math.min(from, x), 14, math.max(from, x), 18),
        Paint()..color = accent,
      );
    }
    if (centred) {
      canvas.drawRRect(
        RRect.fromLTRBR(w / 2 - 1, 10, w / 2 + 1, 22, const Radius.circular(1)),
        Paint()..color = mark,
      );
    }
    canvas.drawRRect(bar(x - 2, 4, x + 2, 28), Paint()..color = accent);
  }

  @override
  bool shouldRebuildSemantics(_TrackPainter oldDelegate) => false;

  @override
  bool shouldRepaint(_TrackPainter old) =>
      old.share != share ||
      old.centred != centred ||
      old.accent != accent ||
      old.rail != rail ||
      old.mark != mark;
}
