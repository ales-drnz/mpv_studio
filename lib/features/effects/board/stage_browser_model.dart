import 'package:material_ui/material_ui.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../generated/filter_catalog.dart';
import '../filter_blurbs.dart';
import '../rack_catalog.dart';
import '../stage_presets.dart';

/// The filters added lately, newest first, for the browser's "Recent".
final ValueNotifier<List<String>> recentStages = ValueNotifier(const []);

/// Records [d] as added.
void noteRecent(FilterDescriptor d) {
  recentStages.value = [
    d.name,
    for (final n in recentStages.value)
      if (n != d.name) n,
  ].take(6).toList();
}

/// A new stage of [d]: off while a mandatory option waits to be filled.
AudioEffect stageOf(FilterDescriptor d) {
  final e = d.create();
  return stageReady(e) ? e : d.setEnabled(e, false);
}

/// Whether [d] is one of the board's own picks.
bool isFeatured(FilterDescriptor d) => kFeaturedCatalog.contains(d);

/// The name [d] goes by in the browser: its own when featured, else the
/// one FFmpeg gives it.
String browserName(FilterDescriptor d) => isFeatured(d) ? d.title : d.name;

/// The short name of [d]'s category on a chip.
String categoryOf(FilterDescriptor d) {
  if (isFeatured(d)) return 'Featured';
  if (d.advanced) return 'Advanced';
  return switch (d.category) {
    'dynamics' => 'Dynamics',
    'eq' => 'Equalization',
    'cut_pass' => 'Filters',
    'pitch_time' => 'Pitch',
    'stereo' => 'Stereo',
    'modulation' => 'Modulation',
    'denoise' => 'Restoration',
    'utility' => 'Utility',
    final other => other,
  };
}

/// The long name of [d]'s category, under the preview's title.
String categoryTitle(FilterDescriptor d) =>
    kFilterCategories
        .where((c) => c.slug == d.category)
        .map((c) => c.title)
        .firstOrNull ??
    categoryOf(d);

/// One sentence on what [d] does.
String blurbOf(FilterDescriptor d) =>
    kFilterBlurbs[d.name] ??
    kFeaturedSubtitles[d.filter] ??
    'The lavfi ${d.name} filter.';

/// What the browser is showing: the search, the category picked, the
/// result with the focus.
class StageBrowserModel extends ChangeNotifier {
  StageBrowserModel() {
    query.addListener(() {
      focus = 0;
      category = null;
      notifyListeners();
    });
  }

  final query = TextEditingController();

  /// The focus of the search. Asked for as the browser opens: the page
  /// holds it by then, and a field's autofocus takes it from no one.
  final searchFocus = FocusNode(debugLabel: 'stage search');

  /// The category the results keep to; null for all.
  String? category;

  /// Every category shows on a chip, not only the first.
  bool allCategories = false;
  int focus = 0;

  /// The stages the browser can add, the raw one aside.
  static int get total => kRackCatalog.length + 1;

  String get q => query.text.trim().toLowerCase();

  bool _matches(FilterDescriptor d) {
    final s = q;
    if (s.isEmpty) return true;
    return d.name.contains(s) ||
        d.title.toLowerCase().contains(s) ||
        (kFeaturedSubtitles[d.filter]?.toLowerCase().contains(s) ?? false);
  }

  /// Every stage the search finds, featured first.
  List<FilterDescriptor> get matches => [
    for (final d in kFeaturedCatalog)
      if (_matches(d)) d,
    for (final d in kRackFilters)
      if (_matches(d)) d,
  ];

  /// The category of the stages added lately (the phone's chip).
  static const recent = 'Recent';

  List<FilterDescriptor> get results {
    final c = category;
    final m = matches;
    if (c == recent) {
      final names = recentStages.value;
      return [
        for (final d in m)
          if (names.contains(d.name)) d,
      ];
    }
    return c == null
        ? m
        : [
            for (final d in m)
              if (categoryOf(d) == c) d,
          ];
  }

  FilterDescriptor? get focused {
    final r = results;
    return r.isEmpty ? null : r[focus.clamp(0, r.length - 1)];
  }

  /// The categories of the matches, with how many each holds, largest
  /// first.
  List<(String, int)> get categories {
    final counts = <String, int>{};
    for (final d in matches) {
      counts.update(categoryOf(d), (n) => n + 1, ifAbsent: () => 1);
    }
    final out = counts.entries.map((e) => (e.key, e.value)).toList()
      ..sort((a, b) => b.$2.compareTo(a.$2));
    return out;
  }

  void pick(String? c) {
    category = c;
    focus = 0;
    notifyListeners();
  }

  void showAllCategories() {
    allCategories = true;
    notifyListeners();
  }

  void move(int by) {
    final n = results.length;
    if (n == 0) return;
    focus = (focus + by).clamp(0, n - 1);
    notifyListeners();
  }

  void focusOn(FilterDescriptor d) {
    final i = results.indexOf(d);
    if (i < 0 || i == focus) return;
    focus = i;
    notifyListeners();
  }

  @override
  void dispose() {
    query.dispose();
    searchFocus.dispose();
    super.dispose();
  }
}
