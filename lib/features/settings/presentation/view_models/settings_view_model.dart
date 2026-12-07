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

  /// Keys whose platform store may hold a value rejected by a failed write.
  ///
  /// A key is added only when its persist fails and both repair attempts
  /// fail, meaning the store could still surface the rejected value on the
  /// next load. Tracked per key (see [_PendingSettingsMutation.keys]): a
  /// successful persist of one key must not clear the divergence of another
  /// key that was never repaired. While a key is present, same-value updates
  /// for it are not skipped: re-persisting the confirmed value is the only
  /// in-scope path that can reconverge the store. Cleared per key by a
  /// successful persist or repair, and wholesale by a successful reload.
  final Set<String> _divergedKeys = <String>{};

  /// The last settings snapshot known to be persisted (or freshly loaded).
  AppSettings? _confirmedSettings;

  /// Bound for a caller waiting on [refreshSettings]. The timeout only bounds
  /// what the caller waits for; the reload itself stays chained on the real
  /// write queue. Test-visible so tests do not wait real seconds.
  Duration refreshSettleTimeout = const Duration(seconds: 5);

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

  /// Reloads settings from the repository behind any in-flight writes.
  ///
  /// The reload is serialized on the write queue, so it never runs
  /// concurrently with a persist. May be a no-op when writes are pending:
  /// if a mutation is enqueued ahead of (or while) the reload, the disk
  /// snapshot cannot include it, so the reload refuses to adopt anything and
  /// leaves the optimistic UI as-is; the pending write advances the confirmed
  /// baseline when it persists. The returned future still completes normally
  /// in that case.
  Future<void> refreshSettings() {
    // Enqueue the reload on the real chain so it stays serialized behind any
    // in-flight write and can never run concurrently with one. The timeout
    // below only bounds what the caller waits for: on timeout a warning is
    // logged and the caller returns, while the already-queued reload still
    // runs (deferred) once the writes settle. The queue itself is never
    // replaced by the timed-out wait, so later mutations still persist in
    // order behind the slow write.
    final reload = _writeQueue.then((_) => _reloadSettings());
    _writeQueue = reload.then<void>((_) {}, onError: (_) {});
    return reload.timeout(
      refreshSettleTimeout,
      onTimeout: () {
        LoggingService.instance.warning(
          'Refresh timed out waiting for pending writes; '
          'the reload stays queued and will run once they settle.',
        );
      },
    );
  }

  Future<void> _reloadSettings() async {
    if (_pendingMutations.isNotEmpty) {
      // A mutation was enqueued behind this reload, so the disk snapshot
      // cannot include it. Refuse to adopt anything: the confirmed baseline
      // stays untouched and the optimistic UI is left as-is. The pending
      // write advances the baseline when it persists.
      return;
    }
    state = const AsyncLoading<AppSettings>().copyWithPrevious(state);
    state = await AsyncValue.guard(_getAppSettingsUseCase.call);
    final loaded = state.valueOrNull;
    if (loaded == null) {
      return;
    }
    if (_pendingMutations.isNotEmpty) {
      // Enqueued while the load was in flight: the snapshot predates it, so
      // it must not become the confirmed baseline. Re-publish over the
      // still-current baseline to restore any optimistic UI the load
      // clobbered.
      _rebasePublished();
      return;
    }
    _divergedKeys.clear();
    _confirmedSettings = loaded;
  }

  Future<void> updateThemeMode(ThemeMode themeMode) async {
    await _updateSetting(
      () => _updateThemeModeUseCase(themeMode),
      (settings) => settings.copyWith(themeMode: themeMode),
      keys: 'themeMode',
      readValue: (s) => s.themeMode,
      repair: (confirmed) => _updateThemeModeUseCase(confirmed.themeMode),
    );
  }

  Future<void> updateThumbnailDiskCache(bool enabled) async {
    await _updateSetting(
      () => _updateThumbnailDiskCacheUseCase(enabled),
      (settings) => settings.copyWith(thumbnailDiskCacheEnabled: enabled),
      keys: 'thumbnailDiskCacheEnabled',
      readValue: (s) => s.thumbnailDiskCacheEnabled,
      repair: (confirmed) =>
          _updateThumbnailDiskCacheUseCase(confirmed.thumbnailDiskCacheEnabled),
    );
  }

  Future<void> updateDeleteFromSource(bool enabled) async {
    await _updateSetting(
      () => _updateDeleteFromSourceUseCase(enabled),
      (settings) => settings.copyWith(deleteFromSourceEnabled: enabled),
      keys: 'deleteFromSourceEnabled',
      readValue: (s) => s.deleteFromSourceEnabled,
      repair: (confirmed) =>
          _updateDeleteFromSourceUseCase(confirmed.deleteFromSourceEnabled),
    );
  }

  Future<void> updateImageLookupHistory(bool enabled) async {
    await _updateSetting(
      () => _updateImageLookupHistoryUseCase(enabled),
      (settings) => settings.copyWith(imageLookupHistoryEnabled: enabled),
      keys: 'imageLookupHistoryEnabled',
      readValue: (s) => s.imageLookupHistoryEnabled,
      repair: (confirmed) =>
          _updateImageLookupHistoryUseCase(confirmed.imageLookupHistoryEnabled),
    );
  }

  Future<void> updateMediaLookupMode(MediaLookupMode mode) async {
    await _updateSetting(
      () => _updateMediaLookupModeUseCase(mode),
      (settings) => settings.copyWith(mediaLookupMode: mode),
      keys: 'mediaLookupMode',
      readValue: (s) => s.mediaLookupMode,
      repair: (confirmed) =>
          _updateMediaLookupModeUseCase(confirmed.mediaLookupMode),
    );
  }

  Future<void> updateVideoFrameLookupPrecision(
    VideoFrameLookupPrecision precision,
  ) async {
    await _updateSetting(
      () => _updateVideoFrameLookupPrecisionUseCase(precision),
      (settings) => settings.copyWith(videoFrameLookupPrecision: precision),
      keys: 'videoFrameLookupPrecision',
      readValue: (s) => s.videoFrameLookupPrecision,
      repair: (confirmed) => _updateVideoFrameLookupPrecisionUseCase(
        confirmed.videoFrameLookupPrecision,
      ),
    );
  }

  /// Points at [maximumPrecisionCacheSizeProvider] for the cache size.
  Future<int> maximumPrecisionIndexCacheSize() {
    return ref.read(videoMaximumFrameIndexDataSourceProvider).getCacheSize();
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
      keys: 'autoNavigateSiblingDirectories',
      readValue: (s) => s.autoNavigateSiblingDirectories,
      repair: (confirmed) => _updateAutoNavigateSiblingDirectoriesUseCase(
        confirmed.autoNavigateSiblingDirectories,
      ),
    );
  }

  Future<void> updateNavigateToSiblingAfterDirectoryDelete(bool enabled) async {
    await _updateSetting(
      () => _updateNavigateToSiblingAfterDirectoryDeleteUseCase(enabled),
      (settings) =>
          settings.copyWith(navigateToSiblingAfterDirectoryDelete: enabled),
      keys: 'navigateToSiblingAfterDirectoryDelete',
      readValue: (s) => s.navigateToSiblingAfterDirectoryDelete,
      repair: (confirmed) =>
          _updateNavigateToSiblingAfterDirectoryDeleteUseCase(
            confirmed.navigateToSiblingAfterDirectoryDelete,
          ),
    );
  }

  Future<void> updateShowDirectoryTaggedMediaCounts(bool enabled) async {
    await _updateSetting(
      () => _updateShowDirectoryTaggedMediaCountsUseCase(enabled),
      (settings) => settings.copyWith(showDirectoryTaggedMediaCounts: enabled),
      keys: 'showDirectoryTaggedMediaCounts',
      readValue: (s) => s.showDirectoryTaggedMediaCounts,
      repair: (confirmed) => _updateShowDirectoryTaggedMediaCountsUseCase(
        confirmed.showDirectoryTaggedMediaCounts,
      ),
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
      keys: 'slideshowControlsHideDelay',
      readValue: (s) => s.slideshowControlsHideDelay,
      repair: (confirmed) => _updateSlideshowControlsHideDelayUseCase(
        confirmed.slideshowControlsHideDelay,
      ),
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
    // Fall back to the last confirmed snapshot so a mutation issued while a
    // reload is in flight (state is loading-with-previous) is still enqueued
    // against confirmed instead of being silently dropped; the post-load
    // rebase guard restores the optimistic UI.
    final current = state.valueOrNull ?? _confirmedSettings;
    if (current == null) {
      LoggingService.instance.debug(
        'Skipping playback update: settings not yet loaded.',
      );
      return Future.value();
    }
    final candidate = builder(current.playbackSettings);
    if (_pendingMutations.isEmpty &&
        !_divergedKeys.contains(_playbackSettingsKeys) &&
        candidate == current.playbackSettings) {
      // No-op (e.g. a redundant programmatic call): skip the queue and the
      // platform write entirely instead of persisting an identical value.
      // Pending mutations disable the skip: an in-flight write for the same
      // key may still fail and roll back, so the seemingly redundant update
      // must stay queued to converge the store.
      return Future.value();
    }
    AppSettings mapper(AppSettings settings) =>
        settings.copyWith(playbackSettings: builder(settings.playbackSettings));
    // The payload is derived once from this transaction's persist base, never
    // from the mutable published state, so a concurrent failure cannot leak
    // a rolled-back value into this write.
    final mutation = _PendingSettingsMutation(
      keys: _playbackSettingsKeys,
      mapper: mapper,
      persist: (persistBase) =>
          _updatePlaybackSettingsUseCase(builder(persistBase.playbackSettings)),
      repair: (persistBase) =>
          _updatePlaybackSettingsUseCase(persistBase.playbackSettings),
      candidate: current.copyWith(playbackSettings: candidate),
    );
    return _enqueueMutation(mutation);
  }

  Future<void> _updateSetting(
    Future<void> Function() persist,
    AppSettings Function(AppSettings) mapper, {
    required String keys,
    required Object? Function(AppSettings settings) readValue,
    required Future<void> Function(AppSettings confirmed) repair,
  }) {
    // Same confirmed-fallback as [_updatePlayback]: never drop a mutation
    // just because a reload flattened the published snapshot in flight.
    final current = state.valueOrNull ?? _confirmedSettings;
    if (current == null) {
      LoggingService.instance.debug(
        'Skipping settings update: settings not yet loaded.',
      );
      return Future.value();
    }
    final candidate = mapper(current);
    if (_pendingMutations.isEmpty &&
        !_divergedKeys.contains(keys) &&
        readValue(candidate) == readValue(current)) {
      // No-op commit (e.g. a slider released on its starting value): the
      // confirmed snapshot already holds this value, so skip the queue and
      // the platform write entirely. Pending mutations disable the skip:
      // an in-flight write for the same key may still fail and roll back,
      // so the seemingly redundant update must stay queued to converge
      // the store.
      return Future.value();
    }
    final mutation = _PendingSettingsMutation(
      keys: keys,
      mapper: mapper,
      persist: (_) => persist(),
      repair: (confirmed) async {
        // Restore agreement only when the store actually diverges from
        // confirmed (e.g. a false-acked write left the rejected value in the
        // platform cache). A clean failure needs no extra write.
        final stored = await _getAppSettingsUseCase();
        if (readValue(stored) == readValue(confirmed)) {
          return;
        }
        await repair(confirmed);
      },
      candidate: candidate,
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
        'Failed to persist settings change (${mutation.keys}): $error',
      );
      LoggingService.instance.debug('$stackTrace');
      // A partial multi-key write (playback uses Future.wait with
      // eagerError: false) can leave surviving keys on disk while the save
      // throws, and a false-acked single-key write leaves the platform
      // cache holding the rejected value. Best-effort re-persist the
      // confirmed snapshot so disk/cache matches the reverted UI instead of
      // resurfacing the mix on restart or on the next same-process load.
      // Every mutation carries a repair (required by the constructor), so a
      // failed persist always gets a reconverge attempt.
      try {
        await mutation.repair(persistBase);
        // Repair re-persisted the confirmed snapshot (or verified the
        // store already agrees), so this key is reconverged.
        _divergedKeys.remove(mutation.keys);
      } catch (firstRepairError, firstRepairStack) {
        LoggingService.instance.debug(
          'Settings repair attempt failed (${mutation.keys}): '
          '$firstRepairError',
        );
        LoggingService.instance.debug('$firstRepairStack');
        // ONE bounded retry of the repair, still inside this queued persist
        // task so it stays serialized behind other writes and never adopts
        // torn state. Log-and-continue if the retry also fails.
        try {
          await mutation.repair(persistBase);
          _divergedKeys.remove(mutation.keys);
        } catch (repairError, repairStack) {
          LoggingService.instance.error(
            'Failed to repair settings after failed write '
            '(${mutation.keys}); disk/cache may still hold the rejected '
            'value: $repairError',
          );
          LoggingService.instance.debug('$repairStack');
          // Both repair attempts failed: the store may resurface the
          // rejected value, so same-value updates for this key must not
          // be skipped until a persist, repair, or reload reconverges it.
          _divergedKeys.add(mutation.keys);
        }
      }
      _pendingMutations.remove(mutation);
      _rebasePublished();
      return;
    }
    _confirmedSettings = mutation.candidate;
    _divergedKeys.remove(mutation.keys);
    _pendingMutations.remove(mutation);
    if (state.hasError ||
        (state.valueOrNull == null && _confirmedSettings != null)) {
      _rebasePublished();
    }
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
    required this.keys,
    required this.mapper,
    required this.persist,
    required this.candidate,
    required this.repair,
  });

  /// Affected keys, used in persist/repair failure logs so a divergence
  /// between disk/cache and the reverted UI names what to inspect.
  final String keys;

  /// Re-applied over the confirmed settings when an older write fails.
  final AppSettings Function(AppSettings) mapper;

  /// Persists this transaction. [persistBase] is the confirmed settings at
  /// execution time, never the mutable published state.
  final Future<void> Function(AppSettings persistBase) persist;

  /// Best-effort repair run after [persist] throws, re-persisting the
  /// confirmed snapshot so a partial multi-key write cannot diverge disk
  /// from the reverted UI.
  final Future<void> Function(AppSettings persistBase) repair;

  /// The latest optimistic value for this transaction (updated on rebase).
  AppSettings candidate;
}

/// Key identifying playback-setting writes in [_PendingSettingsMutation.keys]
/// and divergence tracking. Shared by the skip gate and the mutation so the
/// two can never drift apart.
const String _playbackSettingsKeys = 'playbackSettings';

String _sidecarBackupFileName(DateTime date) {
  final year = date.year.toString().padLeft(4, '0');
  final month = date.month.toString().padLeft(2, '0');
  final day = date.day.toString().padLeft(2, '0');
  return 'media-fast-view-backup-$year-$month-$day.json';
}
