import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_studio/features/settings/settings_catalog.dart';
import 'package:mpv_studio/features/settings/settings_filter.dart';

/// The search and the filters of Settings, without the page.
void main() {
  late TextEditingController query;
  late Set<String> modified;
  late List<String> pending;
  late SettingsFilter filter;
  late int told;

  setUp(() {
    query = TextEditingController();
    modified = {};
    pending = [];
    told = 0;
    filter = SettingsFilter(
      query,
      modified: (id) => modified.contains(id),
      pending: () => pending,
    )..addListener(() => told++);
  });
  tearDown(() {
    filter.dispose();
    query.dispose();
  });

  test('off, a group shows its sections and every row', () {
    const group = SettingsGroupId.playback;
    expect(filter.on, isFalse);
    expect(filter.sections(group), group.sections);
    expect(filter.count, SettingsCatalog.all.length);
    expect(filter.visible('no such row'), isTrue);
  });

  test('the search keeps what matches, across the groups', () {
    query.text = '  speed ';
    expect(filter.text, 'speed');
    expect(filter.on, isTrue);
    expect(filter.visible('speed'), isTrue);
    expect(filter.visible('shuffle'), isFalse);
    expect(
      filter.sections(SettingsGroupId.advanced),
      contains(SettingsSections.playback),
    );
    expect(filter.firstVisible(SettingsSections.playback), 'speed');
    expect(filter.firstVisible(SettingsSections.coverArt), isNull);
  });

  test('the filters add up with the search', () {
    modified = {'speed', 'pitch'};
    pending = ['resume'];
    filter.toggleModified();
    expect(filter.count, 2);
    expect(filter.sections(SettingsGroupId.output), [
      SettingsSections.playback,
    ]);
    query.text = 'speed';
    expect(filter.firstVisible(SettingsSections.playback), 'speed');
    filter.toggleRestart();
    expect(filter.count, 0);
    filter.clear();
    expect((filter.on, query.text), (false, ''));
    filter.showPending();
    expect(filter.firstVisible(SettingsSections.resume), 'resume');
    expect(filter.count, 1);
  });

  test('the counts of what changed', () {
    modified = {'speed', 'pitch', 'resume'};
    expect(filter.changed, 3);
    expect(filter.changedIn(SettingsGroupId.playback), 2);
    expect(filter.sectionChanged(SettingsSections.playback), isTrue);
    expect(filter.sectionChanged(SettingsSections.volume), isFalse);
  });

  test('clearing nothing tells nobody', () {
    filter.clearChips();
    expect(told, 0);
    filter.toggleModified();
    expect(told, 1);
  });
}
