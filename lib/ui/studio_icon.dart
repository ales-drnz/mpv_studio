import 'package:material_ui/material_ui.dart';

import 'glyphs.dart';

/// The app's own drawing of each Material icon it has one for, so a menu,
/// a toolbar and a phone's button show the same picture for the same thing.
final Map<IconData, Glyph> _own = {
  Icons.search_rounded: Glyphs.search,
  Icons.play_arrow_rounded: Glyphs.play,
  Icons.pause_rounded: Glyphs.pause,
  Icons.stop_rounded: Glyphs.stop,
  Icons.volume_down_rounded: Glyphs.volume,
  Icons.volume_mute_rounded: Glyphs.volume,
  Icons.settings_backup_restore_rounded: Glyphs.reset,
  Icons.error_outline_rounded: Glyphs.lineError,
  Icons.save_alt_rounded: Glyphs.save,
  Icons.skip_previous_rounded: Glyphs.prev,
  Icons.skip_next_rounded: Glyphs.next,
  Icons.shuffle_rounded: Glyphs.shuffle,
  Icons.repeat_rounded: Glyphs.repeat,
  Icons.repeat_one_rounded: Glyphs.repeatOne,
  Icons.queue_music_rounded: Glyphs.queue,
  Icons.playlist_play_rounded: Glyphs.queue,
  Icons.library_music_outlined: Glyphs.library,
  Icons.library_music_rounded: Glyphs.library,
  Icons.album_outlined: Glyphs.disc,
  Icons.album_rounded: Glyphs.disc,
  Icons.memory_rounded: Glyphs.engine,
  Icons.terminal_rounded: Glyphs.console,
  Icons.science_outlined: Glyphs.lab,
  Icons.science_rounded: Glyphs.lab,
  Icons.settings_outlined: Glyphs.settings,
  Icons.chevron_left_rounded: Glyphs.chevronLeft,
  Icons.chevron_right_rounded: Glyphs.chevronRight,
  Icons.expand_more_rounded: Glyphs.chevronDown,
  Icons.keyboard_arrow_down_rounded: Glyphs.chevronDown,
  Icons.expand_less_rounded: Glyphs.chevronUp,
  Icons.volume_up_rounded: Glyphs.volume,
  Icons.volume_off_rounded: Glyphs.volumeOff,
  Icons.arrow_back_rounded: Glyphs.back,
  Icons.close_rounded: Glyphs.close,
  Icons.add_rounded: Glyphs.plus,
  Icons.more_vert_rounded: Glyphs.moreV,
  Icons.more_horiz_rounded: Glyphs.more,
  Icons.star_rounded: Glyphs.heartFilled,
  Icons.star_border_rounded: Glyphs.heart,
  Icons.folder_outlined: Glyphs.folder,
  Icons.folder_rounded: Glyphs.folder,
  Icons.folder_open_rounded: Glyphs.folder,
  Icons.folder_open_outlined: Glyphs.folder,
  Icons.folder_shared_outlined: Glyphs.folder,
  Icons.folder_shared_rounded: Glyphs.folder,
  Icons.lan_outlined: Glyphs.folder,
  Icons.dns_outlined: Glyphs.server,
  Icons.dns_rounded: Glyphs.server,
  Icons.link_rounded: Glyphs.link,
  Icons.check_rounded: Glyphs.check,
  Icons.undo_rounded: Glyphs.undo,
  Icons.redo_rounded: Glyphs.redo,
  Icons.zoom_in_rounded: Glyphs.zoomIn,
  Icons.zoom_out_rounded: Glyphs.zoomOut,
  Icons.drag_indicator_rounded: Glyphs.drag,
  Icons.queue_play_next_rounded: Glyphs.playnext,
  Icons.playlist_add_rounded: Glyphs.addToQueue,
  Icons.delete_outline_rounded: Glyphs.trash,
  Icons.copy_rounded: Glyphs.copy,
  Icons.warning_amber_rounded: Glyphs.warn,
  Icons.logout_rounded: Glyphs.signout,
  Icons.public_rounded: Glyphs.globe,
  Icons.speed_rounded: Glyphs.speed,
  Icons.light_mode_outlined: Glyphs.sun,
  Icons.dark_mode_outlined: Glyphs.moon,
  Icons.brightness_auto_outlined: Glyphs.themeSystem,
  Icons.filter_list_rounded: Glyphs.filter,
  Icons.graphic_eq_rounded: Glyphs.eq,
  Icons.tune_rounded: Glyphs.tune,
  Icons.tune_outlined: Glyphs.effects,
  Icons.power_settings_new_rounded: Glyphs.power,
  Icons.restart_alt_rounded: Glyphs.reset,
  Icons.refresh_rounded: Glyphs.restart,
  Icons.replay_rounded: Glyphs.restart,
  Icons.compress_rounded: Glyphs.compressor,
  Icons.headphones_rounded: Glyphs.headphones,
  Icons.speaker_rounded: Glyphs.speaker,
  Icons.cloud_outlined: Glyphs.cloud,
  Icons.build_outlined: Glyphs.wrench,
  Icons.lock_outline_rounded: Glyphs.lock,
  Icons.audio_file_outlined: Glyphs.audioFile,
  Icons.podcasts_rounded: Glyphs.radio,
  Icons.info_outline_rounded: Glyphs.notice,
  Icons.view_sidebar_outlined: Glyphs.dock,
};

/// An [Icon] drawn with the app's own [Glyph] where there is one, as every
/// icon of the app is: the same on a desktop and on a phone.
class StudioIcon extends Icon {
  const StudioIcon(
    super.icon, {
    super.key,
    super.size,
    super.color,
    super.semanticLabel,
  });

  @override
  Widget build(BuildContext context) {
    final glyph = _own[icon];
    if (glyph == null) return super.build(context);
    final side = size ?? IconTheme.of(context).size ?? 24;
    return SizedBox.square(
      dimension: side,
      child: Center(
        child: GlyphIcon(
          glyph,
          // The drawings fill their grid more than Material's do.
          size: side * 0.92,
          color: color,
          semanticLabel: semanticLabel,
        ),
      ),
    );
  }
}
