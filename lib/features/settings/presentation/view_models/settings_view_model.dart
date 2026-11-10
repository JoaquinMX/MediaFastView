import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/models/media_lookup_mode.dart';
import '../../../../core/models/video_frame_lookup_precision.dart';
import '../../../duplicates/domain/entities/video_preparation_failure.dart';
import '../../domain/entities/app_settings.dart';
import '../../domain/entities/playback_settings.dart';
import '../../domain/use_cases/get_app_settings_use_case.dart';
import '../../domain/use_cases/update_auto_navigate_sibling_directories_use_case.dart';
import '../../domain/use_cases/update_delete_from_source_use_case.dart';
import '../../domain/use_cases/update_image_lookup_history_use_case.dart';
import '../../domain/use_cases/update_media_lookup_mode_use_case.dart';
import '../../domain/use_cases/update_navigate_to_sibling_after_directory_delete_use_case.dart';
import '../../domain/use_cases/update_playback_settings_use_case.dart';
import '../../domain/use_cases/update_show_directory_tagged_media_counts_use_case.dart';
import '../../domain/use_cases/update_slideshow_controls_hide_delay_use_case.dart';
import '../../domain/use_cases/update_theme_mode_use_case.dart';
import '../../domain/use_cases/update_thumbnail_disk_cache_use_case.dart';
import '../../domain/use_cases/update_video_frame_lookup_precision_use_case.dart';
import '../../../media_library/domain/use_cases/clear_media_cache_use_case.dart';
import '../../../media_library/domain/use_cases/rescan_library_use_case.dart';
import '../../../tagging/domain/use_cases/clear_tag_assignments_use_case.dart';
import '../../../tagging/domain/use_cases/clear_tags_use_case.dart';
import '../../../../shared/providers/repository_providers.dart';
import '../../../../shared/providers/duplicate_providers.dart';
import '../../../../shared/providers/sidecar_providers.dart';
import '../../../../shared/utils/tag_cache_refresher.dart';
import '../../../favorites/presentation/view_models/favorites_view_model.dart';
import '../../../media_library/presentation/view_models/directory_grid_view_model.dart';
import '../../../sidecar/domain/entities/sidecar_result.dart';
import '../../../sidecar/domain/entities/sidecar_import_preparation.dart';
import '../../../sidecar/data/sidecar_backup_file_service.dart';
import '../../../sidecar/data/sidecar_serializer.dart';
import '../../../sidecar/domain/use_cases/export_sidecars_use_case.dart';
import '../../../sidecar/domain/use_cases/import_sidecars_use_case.dart';
import '../../../../core/services/logging_service.dart';

final settingsViewModelProvider =
    AsyncNotifierProvider<SettingsViewModel, AppSettings>(
      SettingsViewModel.new,
    );

/// View model responsible for orchestrating settings interactions and
/// persistence via domain use cases.
class SettingsViewModel extends AsyncNotifier<AppSettings> {
  /// Serializes persistence work so concurrent updates apply in call order.
  Future<void> _writeQueue = Future.value();

  /// Mutations published optimistically but not yet confirmed by persistence.
  final List<_PendingSettingsMutation> _pendingMutations = [];

  /// The last settings snapshot known to be persisted (or freshly loaded).
  AppSettings? _confirmedSettings;

  late final GetAppSettingsUseCase _getAppSettingsUseCase = ref.read(
    getAppSettingsUseCaseProvider,
  );
  late final UpdateThemeModeUseCase _updateThemeModeUseCase = ref.read(
    updateThemeModeUseCaseProvider,
  );
  late final UpdateThumbnailDiskCacheUseCase _updateThumbnailDiskCacheUseCase =
      ref.read(updateThumbnailDiskCacheUseCaseProvider);
  late final UpdateDeleteFromSourceUseCase _updateDeleteFromSourceUseCase = ref
      .read(updateDeleteFromSourceUseCaseProvider);
  late final UpdateImageLookupHistoryUseCase _updateImageLookupHistoryUseCase =
      ref.read(updateImageLookupHistoryUseCaseProvider);
  late final UpdateMediaLookupModeUseCase _updateMediaLookupModeUseCase = ref
      .read(updateMediaLookupModeUseCaseProvider);
  late final UpdateVideoFrameLookupPrecisionUseCase
  _updateVideoFrameLookupPrecisionUseCase = ref.read(
    updateVideoFrameLookupPrecisionUseCaseProvider,
  );
  late final UpdatePlaybackSettingsUseCase _updatePlaybackSettingsUseCase = ref
      .read(updatePlaybackSettingsUseCaseProvider);
  late final UpdateAutoNavigateSiblingDirectoriesUseCase
  _updateAutoNavigateSiblingDirectoriesUseCase = ref.read(
    updateAutoNavigateSiblingDirectoriesUseCaseProvider,
  );
  late final UpdateNavigateToSiblingAfterDirectoryDeleteUseCase
  _updateNavigateToSiblingAfterDirectoryDeleteUseCase = ref.read(
    updateNavigateToSiblingAfterDirectoryDeleteUseCaseProvider,
  );
  late final UpdateShowDirectoryTaggedMediaCountsUseCase
  _updateShowDirectoryTaggedMediaCountsUseCase = ref.read(
    updateShowDirectoryTaggedMediaCountsUseCaseProvider,
  );
  late final UpdateSlideshowControlsHideDelayUseCase
  _updateSlideshowControlsHideDelayUseCase = ref.read(
    updateSlideshowControlsHideDelayUseCaseProvider,
  );
  late final ClearMediaCacheUseCase _clearMediaCacheUseCase = ref.read(
    clearMediaCacheUseCaseProvider,
  );
  late final RescanLibraryUseCase _rescanLibraryUseCase = ref.read(
    rescanLibraryUseCaseProvider,
  );
  late final ClearTagAssignmentsUseCase _clearTagAssignmentsUseCase = ref.read(
    clearTagAssignmentsUseCaseProvider,
  );
  late final ClearTagsUseCase _clearTagsUseCase = ref.read(
    clearTagsUseCaseProvider,
  );
  late final TagCacheRefresher _tagCacheRefresher = ref.read(
    tagCacheRefresherProvider,
  );
  late final ExportSidecarsUseCase _exportSidecarsUseCase = ref.read(
    exportSidecarsUseCaseProvider,
  );
  late final ImportSidecarsUseCase _importSidecarsUseCase = ref.read(
    importSidecarsUseCaseProvider,
  );
  late final SidecarBackupFileService _sidecarBackupFileService = ref.read(
    sidecarBackupFileServiceProvider,
  );
  late final SidecarSerializer _sidecarSerializer = ref.read(
    sidecarSerializerProvider,
  );

  @override
  Future<AppSettings> build() async {
    final settings = await _getAppSettingsUseCase();
    _confirmedSettings = settings;
    return settings;
  }

  Future<void> refreshSettings() {
    // Settle in-flight mutations first so the reload observes them, but bound
    // the wait so a never-settling write cannot make Retry inert.
    // When the bound elapses with mutations still pending, the loaded
    // snapshot may be a torn mid-write triple, so it is not adopted as the
    // confirmed baseline; the user retries after the queue settles.
    var writesSettled = true;
    Future<void> settledWrites() =>
        _writeQueue.then<void>((_) {}, onError: (_) {}).timeout(
          const Duration(seconds: 5),
          onTimeout: () {
            writesSettled = false;
            LoggingService.instance.error(
              'Refresh proceeding with unsettled writes.',
            );
          },
        );
    final task = settledWrites().then((_) async {
      if (!writesSettled && _pendingMutations.isNotEmpty) {
        return;
      }
      await _reloadSettings();
    });
    _writeQueue = task.then<void>((_) {}, onError: (_) {});
    return task;
  }

  Future<void> _reloadSettings() async {
    state = const AsyncValue.loading();
    state = await AsyncValue.guard(_getAppSettingsUseCase.call);
    final loaded = state.valueOrNull;
    if (loaded != null) {
      _confirmedSettings = loaded;
      if (_pendingMutations.isNotEmpty) {
        _rebasePublished();
      }
    }
  }

  Future<void> updateThemeMode(ThemeMode themeMode) async {
    await _updateSetting(
      () => _updateThemeModeUseCase(themeMode),
      (settings) => settings.copyWith(themeMode: themeMode),
    );
  }

  Future<void> updateThumbnailDiskCache(bool enabled) async {
    await _updateSetting(
      () => _updateThumbnailDiskCacheUseCase(enabled),
      (settings) => settings.copyWith(thumbnailDiskCacheEnabled: enabled),
    );
  }

  Future<void> updateDeleteFromSource(bool enabled) async {
    await _updateSetting(
      () => _updateDeleteFromSourceUseCase(enabled),
      (settings) => settings.copyWith(deleteFromSourceEnabled: enabled),
    );
  }

  Future<void> updateImageLookupHistory(bool enabled) async {
    await _updateSetting(
      () => _updateImageLookupHistoryUseCase(enabled),
      (settings) => settings.copyWith(imageLookupHistoryEnabled: enabled),
    );
  }

  Future<void> updateMediaLookupMode(MediaLookupMode mode) async {
    await _updateSetting(
      () => _updateMediaLookupModeUseCase(mode),
      (settings) => settings.copyWith(mediaLookupMode: mode),
    );
  }

  Future<void> updateVideoFrameLookupPrecision(
    VideoFrameLookupPrecision precision,
  ) async {
    await _updateSetting(
      () => _updateVideoFrameLookupPrecisionUseCase(precision),
      (settings) => settings.copyWith(videoFrameLookupPrecision: precision),
    );
  }

  Future<void> clearMaximumPrecisionIndex() async {
    await ref.read(videoMaximumFrameIndexDataSourceProvider).clear();
    await ref
        .read(duplicateRepositoryProvider)
        .clearVideoPreparationFailures(
          pipeline: VideoPreparationPipeline.maximum,
        );
    ref.invalidate(maximumPrecisionCacheSizeProvider);
  }

  Future<void> updateAutoplayVideos(bool enabled) async {
    await _updatePlayback(
      (playback) => playback.copyWith(autoplayVideos: enabled),
    );
  }

  Future<void> updateLoopVideos(bool enabled) async {
    await _updatePlayback((playback) => playback.copyWith(loopVideos: enabled));
  }

  Future<void> updateStartMuted(bool enabled) async {
    await _updatePlayback((playback) => playback.copyWith(startMuted: enabled));
  }

  Future<void> updateAutoNavigateSiblingDirectories(bool enabled) async {
    await _updateSetting(
      () => _updateAutoNavigateSiblingDirectoriesUseCase(enabled),
      (settings) => settings.copyWith(autoNavigateSiblingDirectories: enabled),
    );
  }

  Future<void> updateNavigateToSiblingAfterDirectoryDelete(bool enabled) async {
    await _updateSetting(
      () => _updateNavigateToSiblingAfterDirectoryDeleteUseCase(enabled),
      (settings) =>
          settings.copyWith(navigateToSiblingAfterDirectoryDelete: enabled),
    );
  }

  Future<void> updateShowDirectoryTaggedMediaCounts(bool enabled) async {
    await _updateSetting(
      () => _updateShowDirectoryTaggedMediaCountsUseCase(enabled),
      (settings) => settings.copyWith(showDirectoryTaggedMediaCounts: enabled),
    );
  }

  Future<void> updateSlideshowControlsHideDelay(Duration delay) async {
    final clampedDelay = Duration(
      seconds: delay.inSeconds
          .clamp(
            slideshowControlsHideDelayMinSeconds,
            slideshowControlsHideDelayMaxSeconds,
          )
          .toInt(),
    );
    await _updateSetting(
      () => _updateSlideshowControlsHideDelayUseCase(clampedDelay),
      (settings) => settings.copyWith(slideshowControlsHideDelay: clampedDelay),
    );
  }

  /// Removes cache entries whose file or folder is gone from disk, keeping tags
  /// and favorites for everything still present. Returns how many entries were
  /// removed, or null when the operation failed outright.
  Future<int?> clearMediaCache() async {
    try {
      final removed = await _clearMediaCacheUseCase();
      await _tagCacheRefresher.refresh();
      return removed;
    } catch (error, stackTrace) {
      LoggingService.instance.error('Failed to clean media cache: $error');
      LoggingService.instance.debug('$stackTrace');
      return null;
    }
  }

  /// Re-reads every folder in the library from disk, picking up files added,
  /// changed, or removed outside the app. Tags survive for everything still
  /// present. Returns the number of folders rescanned, or null on failure.
  Future<int?> rescanLibrary({
    void Function(int done, int total)? onProgress,
  }) async {
    try {
      final folders = await _rescanLibraryUseCase(onProgress: onProgress);
      await _tagCacheRefresher.refresh();
      return folders;
    } catch (error, stackTrace) {
      LoggingService.instance.error('Failed to rescan library: $error');
      LoggingService.instance.debug('$stackTrace');
      return null;
    }
  }

  Future<bool> clearDirectoryCache() async {
    try {
      final directoryViewModel = ref.read(directoryViewModelProvider.notifier);
      await directoryViewModel.clearDirectories();
      return true;
    } catch (error, stackTrace) {
      LoggingService.instance.error('Failed to clear directory cache: $error');
      LoggingService.instance.debug('$stackTrace');
      return false;
    }
  }

  Future<bool> clearFavorites() async {
    try {
      final favoritesViewModel = ref.read(favoritesViewModelProvider.notifier);
      await favoritesViewModel.clearAllFavorites();
      return true;
    } catch (error, stackTrace) {
      LoggingService.instance.error('Failed to clear favorites: $error');
      LoggingService.instance.debug('$stackTrace');
      return false;
    }
  }

  Future<bool> clearTagAssignments() async {
    try {
      await _clearTagAssignmentsUseCase();
      return true;
    } catch (error, stackTrace) {
      LoggingService.instance.error('Failed to clear tag assignments: $error');
      LoggingService.instance.debug('$stackTrace');
      return false;
    }
  }

  Future<bool> clearTags() async {
    try {
      await _clearTagsUseCase();
      return true;
    } catch (error, stackTrace) {
      LoggingService.instance.error('Failed to clear tags: $error');
      LoggingService.instance.debug('$stackTrace');
      return false;
    }
  }

  /// Builds a portable backup and lets the user choose where to save it.
  ///
  /// Returns null when the native picker is cancelled. Failures are rethrown so
  /// the presentation layer can distinguish them from cancellation.
  Future<SidecarExportResult?> exportSidecars({
    void Function(int done, int total)? onProgress,
  }) async {
    try {
      final preparation = await _exportSidecarsUseCase(onProgress: onProgress);
      if (preparation.backup.isEmpty) {
        return preparation.result;
      }
      final saved = await _sidecarBackupFileService.saveBackup(
        _sidecarSerializer.encodeBackup(preparation.backup),
        suggestedName: _sidecarBackupFileName(DateTime.now()),
      );
      return saved ? preparation.result : null;
    } catch (error, stackTrace) {
      LoggingService.instance.error('Failed to export sidecars: $error');
      LoggingService.instance.debug('$stackTrace');
      rethrow;
    }
  }

  /// Selects and parses a backup, then computes automatic root mappings.
  ///
  /// Returns null when the native picker is cancelled.
  Future<SidecarImportPreparation?> prepareSidecarImport() async {
    try {
      final contents = await _sidecarBackupFileService.pickBackup();
      if (contents == null) {
        return null;
      }
      final backup = _sidecarSerializer.decodeBackup(contents);
      if (backup == null) {
        throw const FormatException(
          'This is not a supported Media Fast View backup.',
        );
      }
      return await _importSidecarsUseCase.prepare(backup);
    } catch (error, stackTrace) {
      LoggingService.instance.error('Failed to prepare sidecar import: $error');
      LoggingService.instance.debug('$stackTrace');
      rethrow;
    }
  }

  /// Applies a prepared backup using saved-root to current-root mappings.
  Future<SidecarImportResult> importSidecars({
    required SidecarImportPreparation preparation,
    required Map<String, String?> rootMappings,
    void Function(int done, int total)? onProgress,
  }) async {
    try {
      final result = await _importSidecarsUseCase(
        backup: preparation.backup,
        rootMappings: rootMappings,
        onProgress: onProgress,
      );
      await _tagCacheRefresher.refresh();
      await ref.read(favoritesViewModelProvider.notifier).loadFavorites();
      return result;
    } catch (error, stackTrace) {
      LoggingService.instance.error('Failed to import sidecars: $error');
      LoggingService.instance.debug('$stackTrace');
      rethrow;
    }
  }

  Future<void> _updatePlayback(
    PlaybackSettings Function(PlaybackSettings) builder,
  ) {
    final current = state.valueOrNull;
    if (current == null) {
      LoggingService.instance.debug(
        'Skipping playback update: settings not yet loaded.',
      );
      return Future.value();
    }
    AppSettings mapper(AppSettings settings) => settings.copyWith(
      playbackSettings: builder(settings.playbackSettings),
    );
    // The payload is derived once from this transaction's persist base, never
    // from the mutable published state, so a concurrent failure cannot leak
    // a rolled-back value into this write.
    final mutation = _PendingSettingsMutation(
      mapper: mapper,
      persist: (persistBase) =>
          _updatePlaybackSettingsUseCase(builder(persistBase.playbackSettings)),
      repair: (persistBase) =>
          _updatePlaybackSettingsUseCase(persistBase.playbackSettings),
      candidate: mapper(current),
    );
    return _enqueueMutation(mutation);
  }

  Future<void> _updateSetting(
    Future<void> Function() persist,
    AppSettings Function(AppSettings) mapper,
  ) {
    final current = state.valueOrNull;
    if (current == null) {
      return Future.value();
    }
    final mutation = _PendingSettingsMutation(
      mapper: mapper,
      persist: (_) => persist(),
      candidate: mapper(current),
    );
    return _enqueueMutation(mutation);
  }

  /// Publishes [mutation] optimistically and persists mutations strictly in
  /// enqueue order.
  Future<void> _enqueueMutation(_PendingSettingsMutation mutation) {
    _pendingMutations.add(mutation);
    state = AsyncValue.data(mutation.candidate);
    final task = _writeQueue.then((_) => _persistMutation(mutation));
    // A failed write is reported through the published state; keep the queue
    // itself usable for the mutations behind it.
    _writeQueue = task.then<void>((_) {}, onError: (_) {});
    return task;
  }

  Future<void> _persistMutation(_PendingSettingsMutation mutation) async {
    final persistBase = _confirmedSettings ?? mutation.candidate;
    try {
      await mutation.persist(persistBase);
    } catch (error, stackTrace) {
      LoggingService.instance.error(
        'Failed to persist settings change: $error',
      );
      LoggingService.instance.debug('$stackTrace');
      // A partial multi-key write (playback uses Future.wait with
      // eagerError: false) can leave surviving keys on disk while the save
      // throws. Best-effort re-persist the confirmed snapshot so disk
      // matches the reverted UI instead of resurfacing the mix on restart.
      final repair = mutation.repair;
      if (repair != null) {
        try {
          await repair(persistBase);
        } catch (repairError, repairStack) {
          LoggingService.instance.error(
            'Failed to repair settings after failed write: $repairError',
          );
          LoggingService.instance.debug('$repairStack');
        }
      }
      _pendingMutations.remove(mutation);
      _rebasePublished();
      return;
    }
    _confirmedSettings = mutation.candidate;
    _pendingMutations.remove(mutation);
  }

  /// Re-publishes the confirmed settings with every still-pending mutation
  /// re-applied, so a failed write drops only its own delta instead of
  /// erasing newer intentions.
  void _rebasePublished() {
    final confirmed = _confirmedSettings;
    if (confirmed == null) {
      return;
    }
    if (_pendingMutations.isEmpty) {
      state = AsyncValue.data(confirmed);
    } else {
      var rebased = confirmed;
      for (final mutation in _pendingMutations) {
        rebased = mutation.mapper(rebased);
        mutation.candidate = rebased;
      }
      state = AsyncValue.data(rebased);
    }
  }
}

class _PendingSettingsMutation {
  _PendingSettingsMutation({
    required this.mapper,
    required this.persist,
    required this.candidate,
    this.repair,
  });

  /// Re-applied over the confirmed settings when an older write fails.
  final AppSettings Function(AppSettings) mapper;

  /// Persists this transaction. [persistBase] is the confirmed settings at
  /// execution time, never the mutable published state.
  final Future<void> Function(AppSettings persistBase) persist;

  /// Best-effort repair run after [persist] throws, re-persisting the
  /// confirmed snapshot so a partial multi-key write cannot diverge disk
  /// from the reverted UI. Null when the write is atomic.
  final Future<void> Function(AppSettings persistBase)? repair;

  /// The latest optimistic value for this transaction (updated on rebase).
  AppSettings candidate;
}

String _sidecarBackupFileName(DateTime date) {
  final year = date.year.toString().padLeft(4, '0');
  final month = date.month.toString().padLeft(2, '0');
  final day = date.day.toString().padLeft(2, '0');
  return 'media-fast-view-backup-$year-$month-$day.json';
}
