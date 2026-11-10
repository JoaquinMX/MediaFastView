import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../core/models/media_lookup_mode.dart';
import '../../../../core/models/video_frame_lookup_precision.dart';
import '../../domain/entities/app_settings.dart';
import '../../domain/entities/playback_settings.dart';
import '../../domain/repositories/settings_repository.dart';

/// Implementation of [SettingsRepository] using [SharedPreferences].
class SettingsRepositoryImpl implements SettingsRepository {
  const SettingsRepositoryImpl();

  static const String _themeKey = 'theme_mode';
  static const String _thumbnailDiskCacheKey =
      'thumbnail_disk_cache_enabled_v2';
  static const String _legacyThumbnailCachingKey = 'thumbnail_caching_enabled';
  static const String _deleteFromSourceKey = 'delete_from_source_enabled';
  static const String _imageLookupHistoryKey = 'image_lookup_history_enabled';
  static const String _mediaLookupModeKey = 'media_lookup_mode';
  static const String _videoFrameLookupPrecisionKey =
      'video_frame_lookup_precision';
  static const String _autoplayKey = 'video_autoplay_enabled';
  static const String _loopKey = 'video_loop_enabled';
  static const String _startMutedKey = 'video_start_muted';
  static const String _autoNavigateKey = 'auto_navigate_sibling_directories';
  static const String _navigateToSiblingAfterDirectoryDeleteKey =
      'navigate_to_sibling_after_directory_delete';
  static const String _showDirectoryTaggedMediaCountsKey =
      'show_directory_tagged_media_counts';
  static const String _slideshowControlsHideDelayKey =
      'slideshowControlsHideDelay';

  @override
  Future<AppSettings> loadSettings() async {
    final prefs = await SharedPreferences.getInstance();
    final storedThemeIndex = _typed<int>(prefs, _themeKey);
    final ThemeMode themeMode;
    if (storedThemeIndex == null ||
        storedThemeIndex < 0 ||
        storedThemeIndex >= ThemeMode.values.length) {
      themeMode = ThemeMode.system;
    } else {
      themeMode = ThemeMode.values[storedThemeIndex];
    }
    final autoplay = _typed<bool>(prefs, _autoplayKey) ?? false;
    final loop = _typed<bool>(prefs, _loopKey) ?? false;
    final startMuted = _typed<bool>(prefs, _startMutedKey) ?? false;
    final thumbnailDiskCacheEnabled =
        _typed<bool>(prefs, _thumbnailDiskCacheKey) ?? true;
    if (prefs.containsKey(_legacyThumbnailCachingKey)) {
      await prefs.remove(_legacyThumbnailCachingKey);
    }
    final deleteFromSourceEnabled =
        _typed<bool>(prefs, _deleteFromSourceKey) ?? false;
    final imageLookupHistoryEnabled =
        _typed<bool>(prefs, _imageLookupHistoryKey) ?? false;
    final storedMediaLookupMode = _typed<String>(prefs, _mediaLookupModeKey);
    final mediaLookupMode = MediaLookupMode.values.firstWhere(
      (mode) => mode.name == storedMediaLookupMode,
      orElse: () => MediaLookupMode.mediaMatches,
    );
    final storedVideoFrameLookupPrecision = _typed<String>(
      prefs,
      _videoFrameLookupPrecisionKey,
    );
    final videoFrameLookupPrecision = VideoFrameLookupPrecision.values
        .firstWhere(
          (precision) => precision.name == storedVideoFrameLookupPrecision,
          orElse: () => VideoFrameLookupPrecision.standard,
        );
    final autoNavigateSiblingDirectories =
        _typed<bool>(prefs, _autoNavigateKey) ?? false;
    final navigateToSiblingAfterDirectoryDelete =
        _typed<bool>(prefs, _navigateToSiblingAfterDirectoryDeleteKey) ??
        false;
    final showDirectoryTaggedMediaCounts =
        _typed<bool>(prefs, _showDirectoryTaggedMediaCountsKey) ?? false;
    final storedHideDelay = _typed<int>(prefs, _slideshowControlsHideDelayKey);
    final hideDelaySeconds =
        (storedHideDelay ??
                const AppSettings.initial()
                    .slideshowControlsHideDelay
                    .inSeconds)
            .clamp(
              slideshowControlsHideDelayMinSeconds,
              slideshowControlsHideDelayMaxSeconds,
            )
            .toInt();

    return AppSettings(
      themeMode: themeMode,
      thumbnailDiskCacheEnabled: thumbnailDiskCacheEnabled,
      imageLookupHistoryEnabled: imageLookupHistoryEnabled,
      mediaLookupMode: mediaLookupMode,
      videoFrameLookupPrecision: videoFrameLookupPrecision,
      deleteFromSourceEnabled: deleteFromSourceEnabled,
      playbackSettings: PlaybackSettings(
        autoplayVideos: autoplay,
        loopVideos: loop,
        startMuted: startMuted,
      ),
      autoNavigateSiblingDirectories: autoNavigateSiblingDirectories,
      navigateToSiblingAfterDirectoryDelete:
          navigateToSiblingAfterDirectoryDelete,
      showDirectoryTaggedMediaCounts: showDirectoryTaggedMediaCounts,
      slideshowControlsHideDelay: Duration(seconds: hideDelaySeconds),
    );
  }

  @override
  Future<void> saveThemeMode(ThemeMode themeMode) async {
    final prefs = await SharedPreferences.getInstance();
    final acknowledged = await prefs.setInt(_themeKey, themeMode.index);
    if (!acknowledged) {
      throw StateError('Failed to persist theme mode.');
    }
  }

  @override
  Future<void> saveThumbnailDiskCacheEnabled(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    final acknowledged = await prefs.setBool(
      _thumbnailDiskCacheKey,
      enabled,
    );
    if (!acknowledged) {
      throw StateError('Failed to persist thumbnail disk cache setting.');
    }
  }

  @override
  Future<void> saveDeleteFromSourceEnabled(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    final acknowledged = await prefs.setBool(
      _deleteFromSourceKey,
      enabled,
    );
    if (!acknowledged) {
      throw StateError('Failed to persist delete-from-source setting.');
    }
  }

  @override
  Future<void> saveImageLookupHistoryEnabled(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    final acknowledged = await prefs.setBool(
      _imageLookupHistoryKey,
      enabled,
    );
    if (!acknowledged) {
      throw StateError('Failed to persist image lookup history setting.');
    }
  }

  @override
  Future<void> saveMediaLookupMode(MediaLookupMode mode) async {
    final prefs = await SharedPreferences.getInstance();
    final acknowledged = await prefs.setString(
      _mediaLookupModeKey,
      mode.name,
    );
    if (!acknowledged) {
      throw StateError('Failed to persist media lookup mode.');
    }
  }

  @override
  Future<void> saveVideoFrameLookupPrecision(
    VideoFrameLookupPrecision precision,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final acknowledged = await prefs.setString(
      _videoFrameLookupPrecisionKey,
      precision.name,
    );
    if (!acknowledged) {
      throw StateError('Failed to persist video frame lookup precision.');
    }
  }

  @override
  Future<void> savePlaybackSettings(PlaybackSettings settings) async {
    final prefs = await SharedPreferences.getInstance();
    final autoplayWrite = prefs.setBool(
      _autoplayKey,
      settings.autoplayVideos,
    );
    final loopWrite = prefs.setBool(_loopKey, settings.loopVideos);
    final startMutedWrite = prefs.setBool(
      _startMutedKey,
      settings.startMuted,
    );
    final acknowledgements = await Future.wait<bool>(
      <Future<bool>>[autoplayWrite, loopWrite, startMutedWrite],
      eagerError: false,
    );
    if (acknowledgements.any((acknowledged) => !acknowledged)) {
      throw StateError('Failed to persist playback settings.');
    }
  }

  @override
  Future<void> saveAutoNavigateSiblingDirectories(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    final acknowledged = await prefs.setBool(_autoNavigateKey, enabled);
    if (!acknowledged) {
      throw StateError(
        'Failed to persist auto-navigate sibling directories setting.',
      );
    }
  }

  @override
  Future<void> saveNavigateToSiblingAfterDirectoryDelete(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    final acknowledged = await prefs.setBool(
      _navigateToSiblingAfterDirectoryDeleteKey,
      enabled,
    );
    if (!acknowledged) {
      throw StateError(
        'Failed to persist navigate-to-sibling-after-delete setting.',
      );
    }
  }

  @override
  Future<void> saveShowDirectoryTaggedMediaCounts(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    final acknowledged = await prefs.setBool(
      _showDirectoryTaggedMediaCountsKey,
      enabled,
    );
    if (!acknowledged) {
      throw StateError(
        'Failed to persist show-directory-tagged-media-counts setting.',
      );
    }
  }

  @override
  Future<void> saveSlideshowControlsHideDelay(Duration delay) async {
    final prefs = await SharedPreferences.getInstance();
    final clampedSeconds = delay.inSeconds
        .clamp(
          slideshowControlsHideDelayMinSeconds,
          slideshowControlsHideDelayMaxSeconds,
        )
        .toInt();
    final acknowledged = await prefs.setInt(
      _slideshowControlsHideDelayKey,
      clampedSeconds,
    );
    if (!acknowledged) {
      throw StateError('Failed to persist slideshow controls hide delay.');
    }
  }
}

/// Type-tolerant read: returns the stored value only when it has the
/// expected type, otherwise null so each field falls back independently
/// instead of failing the whole load on a wrong-typed entry.
T? _typed<T extends Object>(SharedPreferences prefs, String key) {
  final value = prefs.get(key);
  return value is T ? value : null;
}
