import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../../../shell/command_palette_host.dart' show KeyCap;
import '../../../ui/glyphs.dart';
import '../../../ui/tokens.dart';
import '../../../ui/widgets/focus_ring.dart';
import '../settings_catalog.dart';
import '../settings_filter.dart';
import '../settings_groups.dart';
import 'filter_chips.dart';
import 'settings_toolbar.dart';

/// The outline of Settings on a desktop: the search, the filters, and the
/// groups with the sections of the open one.
class SettingsOutline extends StatelessWidget {
  const SettingsOutline({
    super.key,
    required this.filter,
    required this.group,
    required this.current,
    required this.licenses,
    required this.searchFocus,
    required this.onFirstResult,
    required this.onGroup,
    required this.onSection,
  });

  final SettingsFilter filter;
  final SettingsGroupId group;

  /// The section shown.
  final String? current;

  /// The licenses show in the panel.
  final bool licenses;
  final FocusNode searchFocus;

  /// Enter in the search.
  final VoidCallback onFirstResult;
  final ValueChanged<SettingsGroupId> onGroup;
  final ValueChanged<String> onSection;

  /// Whether [g] is the open group, in its frame.
  bool _framed(SettingsGroupId g) => !filter.on && g == group;

  @override
  Widget build(BuildContext context) {
    // 12 on the right of the search and the chips; the list keeps the
    // same 12 in its own padding, so the scroll bar runs in it.
    const right = EdgeInsets.only(right: Tokens.scrollGutter);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 0, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: right,
            child: _SearchField(
              controller: filter.query,
              focus: searchFocus,
              onSubmit: onFirstResult,
              count: SettingsCatalog.all.length,
            ),
          ),
          const SizedBox(height: 10),
          // Two lines rather than past the edge, with larger text.
          Padding(
            padding: right,
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: settingsFilterChips(filter),
            ),
          ),
          const SizedBox(height: 14),
          Expanded(
            child: FocusTraversalGroup(
              child: ListView(
                key: const ValueKey('settings-outline'),
                padding: right,
                children: [
                  for (final (i, g) in SettingsGroupId.values.indexed) ...[
                    // Groups 4 apart, as the sidebar's items, the open
                    // group's frame too: its header keeps its place.
                    if (i > 0) const SizedBox(height: 4),
                    _OpenGroup(
                      open: _framed(g),
                      header: _GroupItem(
                        group: g,
                        framed: _framed(g),
                        current: !filter.on && g == group,
                        changed: filter.changedIn(g),
                        onTap: () => onGroup(g),
                      ),
                      children: [
                        // The open group's sections show under it, in
                        // place: what is below moves down.
                        if (_framed(g))
                          for (final s in settingsPageNames(g)) ...[
                            const SizedBox(height: 2),
                            _SectionItem(
                              key: ValueKey('section $s'),
                              label: s,
                              current: s == current,
                              changed: filter.sectionChanged(s),
                              onTap: () => onSection(s),
                            ),
                          ],
                      ],
                    ),
                  ],
                  const SizedBox(height: 4),
                ],
              ),
            ),
          ),
          // The licenses change nothing: no word on undo under them.
          if (!licenses)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
              child: Text.rich(
                TextSpan(
                  children: [
                    const TextSpan(text: 'Changes apply as you make them.\n'),
                    WidgetSpan(
                      alignment: PlaceholderAlignment.middle,
                      child: KeyCap(_apple(context) ? 'Cmd Z' : 'Ctrl Z'),
                    ),
                    const TextSpan(text: ' undoes the last one.'),
                  ],
                ),
                style: Tokens.body.copyWith(
                  fontSize: 12,
                  height: 1.5,
                  color: Tokens.fgFaint,
                ),
              ),
            ),
        ],
      ),
    );
  }

  static bool _apple(BuildContext context) {
    final p = Theme.of(context).platform;
    return p == TargetPlatform.macOS || p == TargetPlatform.iOS;
  }
}

/// How far a section's row sits in from the open group's frame.
const double _sectionInset = 4;

class _SearchField extends StatelessWidget {
  const _SearchField({
    required this.controller,
    required this.focus,
    required this.count,
    required this.onSubmit,
  });

  final TextEditingController controller;
  final FocusNode focus;
  final int count;

  /// Enter: the first result opens.
  final VoidCallback onSubmit;

  @override
  Widget build(BuildContext context) {
    final apple =
        Theme.of(context).platform == TargetPlatform.macOS ||
        Theme.of(context).platform == TargetPlatform.iOS;
    final style = Tokens.body.copyWith(fontSize: 13.5);
    return Container(
      height: 40,
      padding: const EdgeInsets.only(left: 12, right: 8),
      decoration: ShapeDecoration(
        color: Tokens.surface3,
        shape: Tokens.shape(Tokens.rSm),
      ),
      child: Row(
        spacing: 8,
        children: [
          GlyphIcon(Glyphs.search, size: 18, color: Tokens.fgFaint),
          Expanded(
            child: CallbackShortcuts(
              bindings: {
                const SingleActivator(LogicalKeyboardKey.escape): () {
                  controller.clear();
                  focus.unfocus();
                },
              },
              child: TextField(
                controller: controller,
                focusNode: focus,
                style: style,
                onSubmitted: (_) => onSubmit(),
                cursorColor: Tokens.accent,
                decoration: InputDecoration(
                  isCollapsed: true,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  contentPadding: EdgeInsets.zero,
                  hintText: 'Search settings',
                  hintStyle: style.copyWith(color: Tokens.fgFaint),
                ),
              ),
            ),
          ),
          ListenableBuilder(
            listenable: controller,
            builder: (context, _) => controller.text.isEmpty
                ? Padding(
                    // As far from the side as from the top and the foot.
                    padding: const EdgeInsets.only(right: 3),
                    child: ExcludeSemantics(
                      child: KeyCap(apple ? 'Cmd F' : 'Ctrl F'),
                    ),
                  )
                : SettingsIconButton(
                    glyph: Glyphs.close,
                    tooltip: 'Clear the search',
                    onTap: controller.clear,
                  ),
          ),
        ],
      ),
    );
  }
}

/// The mark of a group.
Glyph settingsGroupGlyph(SettingsGroupId g) => switch (g) {
  SettingsGroupId.general => Glyphs.toggle,
  SettingsGroupId.playback => Glyphs.playCircle,
  SettingsGroupId.loudness => Glyphs.loudBars,
  SettingsGroupId.output => Glyphs.speaker,
  SettingsGroupId.network => Glyphs.cloud,
  SettingsGroupId.visuals => Glyphs.visuals,
  SettingsGroupId.advanced => Glyphs.wrench,
};

class _GroupItem extends StatelessWidget {
  const _GroupItem({
    required this.group,
    this.framed = false,
    required this.current,
    required this.changed,
    required this.onTap,
  });

  final SettingsGroupId group;

  /// The header of the open group's frame: the frame lights up as the
  /// pointer is on it, not the row ([_OpenGroup]), so its hover never
  /// runs into a section's.
  final bool framed;
  final bool current;
  final int changed;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final shape = Tokens.shape(Tokens.rSm);
    final fg = current ? Tokens.fg : Tokens.fgDim;
    return Semantics(
      container: true,
      button: true,
      selected: current,
      label: changed == 0 ? group.title : '${group.title}, $changed changed',
      excludeSemantics: true,
      onTap: onTap,
      child: FocusRing(
        shape: shape,
        child: Material(
          type: MaterialType.transparency,
          shape: shape,
          child: InkWell(
            onTap: onTap,
            customBorder: shape,
            hoverColor: framed ? Colors.transparent : null,
            child: Container(
              height: 40,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                spacing: 12,
                children: [
                  GlyphIcon(settingsGroupGlyph(group), size: 18, color: fg),
                  Expanded(
                    child: Text(
                      group.title,
                      style: Tokens.body.copyWith(
                        // One weight: the name does not widen as it opens.
                        fontWeight: FontWeight.w500,
                        color: fg,
                      ),
                    ),
                  ),
                  if (changed > 0) ...[
                    const AmberDot(6),
                    Text(
                      '$changed',
                      style: Tokens.numeric.copyWith(
                        fontSize: 11.5,
                        color: Tokens.fgFaint,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The open group in the outline: its row and its sections held in a
/// light box, so they read as one place; a closed group is its row.
class _OpenGroup extends StatefulWidget {
  const _OpenGroup({
    required this.open,
    required this.header,
    required this.children,
  });

  final bool open;
  final Widget header;
  final List<Widget> children;

  @override
  State<_OpenGroup> createState() => _OpenGroupState();
}

class _OpenGroupState extends State<_OpenGroup> {
  /// The pointer on the header: the whole frame lights up.
  bool _hot = false;

  @override
  void didUpdateWidget(_OpenGroup old) {
    super.didUpdateWidget(old);
    if (!widget.open) _hot = false;
  }

  @override
  Widget build(BuildContext context) {
    final header = widget.open
        ? MouseRegion(
            onEnter: (_) => setState(() => _hot = true),
            onExit: (_) => setState(() => _hot = false),
            child: widget.header,
          )
        : widget.header;
    final column = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [header, ...widget.children],
    );
    if (!widget.open) return column;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(14),
    );
    return AnimatedContainer(
      key: const ValueKey('open-group'),
      duration: Tokens.motion(context, Tokens.motionShort),
      // Nothing at the top and sides: the header and its icon stay where
      // they are as the group opens, the sections hang under them.
      padding: const EdgeInsets.only(bottom: 4),
      // Lit, the frame steps up a tone: a
      // section's own hover (a pill inside it) stays apart.
      decoration: ShapeDecoration(
        color: Tokens.fg.withValues(alpha: _hot ? 0.10 : 0.06),
        shape: shape,
      ),
      child: column,
    );
  }
}

class _SectionItem extends StatelessWidget {
  const _SectionItem({
    super.key,
    required this.label,
    required this.current,
    required this.changed,
    required this.onTap,
  });

  final String label;
  final bool current, changed;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final shape = Tokens.shape(10);
    // 4 in from the open group's frame, as the frame is from its rows'
    // ends below: the fill never meets the frame. The label is 42
    // from the outline's edge.
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: _sectionInset),
      child: Semantics(
        container: true,
        button: true,
        selected: current,
        label: label,
        excludeSemantics: true,
        onTap: onTap,
        child: FocusRing(
          shape: shape,
          child: Material(
            color: current ? Tokens.accentWash : Colors.transparent,
            shape: shape,
            child: InkWell(
              onTap: onTap,
              customBorder: shape,
              child: SizedBox(
                height: 32,
                child: Padding(
                  padding: const EdgeInsets.only(
                    left: 42 - _sectionInset,
                    right: 12 - _sectionInset,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Tokens.body.copyWith(
                            fontSize: 13,
                            // One weight, the current one too: a
                            // bolder face would widen the label as
                            // it is picked; colour and wash
                            // say it.
                            fontWeight: FontWeight.w500,
                            color: current ? Tokens.fg : Tokens.fgFaint,
                          ),
                        ),
                      ),
                      if (changed) const AmberDot(6),
                    ],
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
