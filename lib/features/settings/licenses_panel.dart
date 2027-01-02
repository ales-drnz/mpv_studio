import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../../shell/command_palette_host.dart' show KeyCap;
import '../../ui/glyphs.dart';
import '../../ui/tokens.dart';
import '../../ui/widgets/controls/board_rows.dart';
import '../../ui/widgets/empty_state.dart';
import '../../ui/widgets/focus_ring.dart';
import '../../ui/widgets/studio_spinner.dart';
import 'licenses.dart';
import 'sections/engine_options_editor.dart' show saySetting;

export 'licenses.dart';

/// The open source licenses as a page inside Settings, as the design
/// board draws them: the filterable list (the native libraries first,
/// then the Dart packages) and the text of the one picked, with Copy and
/// its source.
class LicensesPanel extends StatefulWidget {
  const LicensesPanel({
    super.key,
    this.load = loadLicensedPackages,
    this.versions = const {},
  });

  final Future<List<LicensedPackage>> Function() load;

  /// The versions the app knows, by package (the engine's).
  final Map<String, String> versions;

  @override
  State<LicensesPanel> createState() => _LicensesPanelState();
}

class _LicensesPanelState extends State<LicensesPanel> {
  final _filter = TextEditingController();
  final _text = ScrollController();
  List<LicensedPackage>? _all;
  String? _picked;

  /// Why the licenses could not be read; null while they load or once
  /// they have.
  Object? _error;

  @override
  void initState() {
    super.initState();
    _filter.addListener(() => setState(() {}));
    _load();
  }

  void _load() {
    unawaited(
      widget.load().then(
        (all) {
          if (!mounted) return;
          setState(() {
            _all = all;
            _picked = all
                .where((p) => p.name == 'FFmpeg')
                .followedBy(all)
                .firstOrNull
                ?.name;
          });
        },
        onError: (Object e) {
          if (mounted) setState(() => _error = e);
        },
      ),
    );
  }

  void _retry() {
    setState(() => _error = null);
    _load();
  }

  /// In place of the text: why there is none.
  Widget? _state() {
    if (_error case final e?) {
      return EmptyState(
        compact: true,
        tone: EmptyTone.error,
        icon: Icons.error_outline_rounded,
        title: "Couldn't read the licenses",
        details: '$e',
        actions: [BoardTextButton(label: 'Try again', onTap: _retry)],
      );
    }
    final all = _all;
    if (all == null) {
      // Waiting in the middle of the viewer, as its other states.
      return Semantics(
        liveRegion: true,
        child: Center(
          key: const ValueKey('licenses-loading'),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const StudioSpinner(size: 24),
              const SizedBox(height: Tokens.s12),
              Text('Reading the licenses…', style: Tokens.caption),
            ],
          ),
        ),
      );
    }
    if (all.isEmpty) {
      return const EmptyState(
        compact: true,
        icon: Icons.description_outlined,
        title: 'No licenses found',
      );
    }
    return null;
  }

  @override
  void dispose() {
    _filter.dispose();
    _text.dispose();
    super.dispose();
  }

  List<LicensedPackage> get _shown {
    final q = _filter.text.trim().toLowerCase();
    return [
      for (final p in _all ?? const <LicensedPackage>[])
        if (q.isEmpty || p.name.toLowerCase().contains(q)) p,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final all = _all;
    final shown = _shown;
    final native = shown.where((p) => p.native).toList();
    final dart = shown.where((p) => !p.native).toList();
    final picked = all?.where((p) => p.name == _picked).firstOrNull;
    return Align(
      alignment: Alignment.topLeft,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 880, maxHeight: 620),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 16,
          children: [
            SizedBox(
              width: 300,
              child: _Card(
                // The right 8 is the list's, which keeps the scroll bar's
                // gutter; the field keeps it too.
                padding: const EdgeInsets.fromLTRB(8, 8, 0, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(4, 4, 12, 8),
                      child: _FilterField(
                        controller: _filter,
                        count: all?.length ?? 0,
                      ),
                    ),
                    Expanded(
                      child: ListView(
                        padding: const EdgeInsets.only(
                          right: Tokens.scrollGutter,
                        ),
                        children: [
                          if (native.isNotEmpty) ...[
                            _GroupHead('Engine, native', native.length),
                            for (final p in native) _item(p),
                          ],
                          if (dart.isNotEmpty) ...[
                            _GroupHead('Dart packages', dart.length),
                            for (final p in dart) _item(p),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Expanded(
              child: _Card(
                padding: const EdgeInsets.fromLTRB(24, 20, 24, 20),
                child: picked == null
                    ? _state() ?? const SizedBox.shrink()
                    : _viewer(context, picked),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _item(LicensedPackage p) => _PackageItem(
    package: p,
    version: widget.versions[p.name],
    selected: p.name == _picked,
    onTap: () => setState(() {
      _picked = p.name;
      if (_text.hasClients) _text.jumpTo(0);
    }),
  );

  Widget _viewer(BuildContext context, LicensedPackage p) {
    final version = widget.versions[p.name];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          spacing: 10,
          children: [
            Expanded(
              child: Row(
                spacing: 10,
                children: [
                  Flexible(
                    child: Semantics(
                      header: true,
                      child: Text(
                        version == null ? p.name : '${p.name} $version',
                        overflow: TextOverflow.ellipsis,
                        style: Tokens.heading.copyWith(fontSize: 18),
                      ),
                    ),
                  ),
                  _MonoTag(p.license),
                ],
              ),
            ),
            BoardTextButton(
              label: 'Copy',
              glyph: Glyphs.copySys,
              onTap: () async {
                await Clipboard.setData(ClipboardData(text: p.text));
                if (context.mounted) {
                  saySetting(context, 'License of ${p.name} copied');
                }
              },
            ),
            BoardTextButton(
              label: 'Source',
              glyph: Glyphs.external,
              onTap: () async {
                await Clipboard.setData(ClipboardData(text: p.source));
                if (context.mounted) {
                  saySetting(context, 'Link to the source of ${p.name} copied');
                }
              },
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.only(top: 4, bottom: 16),
          child: Text(
            p.role,
            style: Tokens.body.copyWith(fontSize: 12.5, color: Tokens.fgDim),
          ),
        ),
        Expanded(
          child: Container(
            decoration: ShapeDecoration(
              color: Tokens.inset,
              shape: Tokens.shape(Tokens.rSm),
            ),
            // Its own bar on every platform, the scroll behaviour's off.
            child: Scrollbar(
              controller: _text,
              child: ScrollConfiguration(
                behavior: ScrollConfiguration.of(
                  context,
                ).copyWith(scrollbars: false),
                child: SingleChildScrollView(
                  controller: _text,
                  padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
                  child: SelectableText(
                    p.text,
                    style: TextStyle(
                      fontFamily: Tokens.mono,
                      fontSize: 12.5,
                      height: 1.65,
                      color: Tokens.fgDim,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.child, required this.padding});

  final Widget child;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => Container(
    padding: padding,
    clipBehavior: Clip.antiAlias,
    decoration: ShapeDecoration(
      color: Tokens.surface,
      shape: Tokens.shape(Tokens.rMd),
    ),
    child: child,
  );
}

class _FilterField extends StatelessWidget {
  const _FilterField({required this.controller, required this.count});

  final TextEditingController controller;
  final int count;

  @override
  Widget build(BuildContext context) {
    final style = Tokens.body.copyWith(fontSize: 13.5);
    return Container(
      height: 36,
      padding: const EdgeInsets.only(left: 12, right: 8),
      decoration: ShapeDecoration(
        color: Tokens.surface3,
        shape: Tokens.shape(Tokens.rSm),
      ),
      child: Row(
        spacing: 10,
        children: [
          GlyphIcon(Glyphs.search, size: 18, color: Tokens.fgFaint),
          Expanded(
            child: TextField(
              controller: controller,
              style: style,
              cursorColor: Tokens.accent,
              decoration: InputDecoration(
                isCollapsed: true,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                contentPadding: EdgeInsets.zero,
                hintText: count == 0
                    ? 'Filter packages'
                    : 'Filter $count packages',
                hintStyle: style.copyWith(color: Tokens.fgFaint),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _GroupHead extends StatelessWidget {
  const _GroupHead(this.title, this.count);

  final String title;
  final int count;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(10, 8, 10, 4),
    child: Semantics(
      header: true,
      child: Row(
        children: [
          Text(
            title,
            style: Tokens.body.copyWith(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: Tokens.fgFaint,
            ),
          ),
          const Spacer(),
          Text(
            '$count',
            style: Tokens.numeric.copyWith(fontSize: 11, color: Tokens.fgFaint),
          ),
        ],
      ),
    ),
  );
}

class _PackageItem extends StatelessWidget {
  const _PackageItem({
    required this.package,
    required this.version,
    required this.selected,
    required this.onTap,
  });

  final LicensedPackage package;
  final String? version;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(10),
    );
    return Semantics(
      button: true,
      selected: selected,
      label: package.name,
      excludeSemantics: true,
      onTap: onTap,
      child: FocusRing(
        child: Material(
          color: selected ? Tokens.accentWash : Colors.transparent,
          shape: shape,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            customBorder: shape,
            child: SizedBox(
              height: 40,
              child: Row(
                children: [
                  const SizedBox(width: 10),
                  Expanded(
                    child: Row(
                      children: [
                        Flexible(
                          child: Text(
                            package.name,
                            overflow: TextOverflow.ellipsis,
                            style: Tokens.body.copyWith(
                              fontSize: 13.5,
                              fontWeight: selected
                                  ? FontWeight.w600
                                  : FontWeight.w400,
                              color: Tokens.fg,
                            ),
                          ),
                        ),
                        if (version != null) ...[
                          const SizedBox(width: 8),
                          Text(
                            version!,
                            style: TextStyle(
                              fontFamily: Tokens.mono,
                              fontSize: 12,
                              color: Tokens.fgFaint,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: ShapeDecoration(
                      color: selected
                          ? Tokens.surface.withValues(alpha: 0.5)
                          : Tokens.inset,
                      shape: Tokens.shape(6),
                    ),
                    child: Text(
                      package.licenseShort,
                      style: Tokens.numeric.copyWith(
                        fontSize: 11,
                        color: selected ? Tokens.fg : Tokens.fgDim,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _MonoTag extends StatelessWidget {
  const _MonoTag(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Container(
    height: 20,
    padding: const EdgeInsets.symmetric(horizontal: 7),
    alignment: Alignment.center,
    decoration: ShapeDecoration(color: Tokens.surface3, shape: Tokens.shape(6)),
    child: Text(
      text,
      style: Tokens.numeric.copyWith(fontSize: 11, color: Tokens.fgFaint),
    ),
  );
}

/// The heading of the licenses page: back, the way there, and Esc.
class LicensesCrumb extends StatelessWidget {
  const LicensesCrumb({super.key, required this.onBack});

  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Transform.translate(
        offset: const Offset(-8, 0),
        child: Semantics(
          button: true,
          label: 'Back to Advanced',
          excludeSemantics: true,
          onTap: onBack,
          child: FocusRing(
            child: Material(
              color: Tokens.surface3,
              shape: const CircleBorder(),
              child: InkWell(
                onTap: onBack,
                customBorder: const CircleBorder(),
                child: SizedBox(
                  width: 36,
                  height: 36,
                  child: Center(
                    child: GlyphIcon(
                      Glyphs.backSys,
                      size: 18,
                      color: Tokens.fg,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
      const SizedBox(width: 4),
      Text(
        'Advanced',
        style: Tokens.body.copyWith(
          fontSize: 14,
          fontWeight: FontWeight.w500,
          color: Tokens.fgDim,
        ),
      ),
      const SizedBox(width: 6),
      GlyphIcon(Glyphs.chevronRight, size: 16, color: Tokens.fgFaint),
      const SizedBox(width: 6),
      Semantics(
        header: true,
        child: Text(
          'Open source licenses',
          style: Tokens.heading.copyWith(fontSize: 18),
        ),
      ),
      const Spacer(),
      const ExcludeSemantics(child: KeyCap('Esc')),
      const SizedBox(width: 8),
      Text(
        'back',
        style: Tokens.body.copyWith(fontSize: 12.5, color: Tokens.fgFaint),
      ),
    ],
  );
}

/// Opens the licenses inside Settings, where the page can (the board).
class OpenLicenses extends InheritedWidget {
  const OpenLicenses({super.key, required this.open, required super.child});

  final VoidCallback open;

  static VoidCallback? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<OpenLicenses>()?.open;

  @override
  bool updateShouldNotify(OpenLicenses old) => false;
}
