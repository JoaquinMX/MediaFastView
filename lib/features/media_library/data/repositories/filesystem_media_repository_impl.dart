import 'dart:io';

import 'package:path/path.dart' as p;

import '../../../../core/error/app_error.dart';
import '../../../../core/services/bookmark_service.dart';
import '../../../../core/services/logging_service.dart';
import '../../../../core/services/permission_service.dart';
import '../../../../core/utils/batch_update_result.dart';
import '../../../../core/utils/file_utils.dart';
import '../../../../shared/utils/bookmark_resolver.dart';
import '../../../../shared/utils/directory_id_utils.dart';
import '../../../../shared/utils/media_cache_pruning.dart';
import '../../domain/entities/directory_entity.dart';
import '../../domain/entities/directory_media_counts.dart';
import '../../domain/entities/media_entity.dart';
import '../../domain/entities/media_query.dart';
import '../../domain/repositories/directory_repository.dart';
import '../../domain/repositories/media_repository.dart';
import '../../domain/repositories/paged_media_repository.dart';
import '../data_sources/filesystem_media_data_source.dart';
import '../isar/isar_media_data_source.dart';
import '../models/media_model.dart';

/// Implementation of MediaRepository using filesystem scanning.
class FilesystemMediaRepositoryImpl
    implements MediaRepository, PagedMediaRepository {
  FilesystemMediaRepositoryImpl(
    BookmarkService bookmarkService,
    this._directoryRepository,
    IsarMediaDataSource isarMediaDataSource, {
    PermissionService? permissionService,
    FilesystemMediaDataSource? filesystemDataSource,
  }) : _mediaDataSource = isarMediaDataSource,
       _bookmarkService = bookmarkService,
       _filesystemDataSource =
           filesystemDataSource ??
           FilesystemMediaDataSource(bookmarkService, permissionService),
       _permissionService = permissionService ?? PermissionService();
  final DirectoryRepository _directoryRepository;
  final IsarMediaDataSource _mediaDataSource;
  final BookmarkService _bookmarkService;
  final FilesystemMediaDataSource _filesystemDataSource;
  final PermissionService _permissionService;

  MediaModel _entityToModel(MediaEntity entity) {
    return MediaModel(
      id: entity.id,
      path: entity.path,
      name: entity.name,
      type: entity.type,
      size: entity.size,
      lastModified: entity.lastModified,
      tagIds: entity.tagIds,
      directoryId: entity.directoryId,
      bookmarkData: entity.bookmarkData,
    );
  }

  @override
  Future<List<MediaEntity>> getMediaForDirectory(String directoryId) async {
    final directory = await _directoryRepository.getDirectoryById(directoryId);
    if (directory == null) {
      return [];
    }

    try {
      return await getMediaForDirectoryPath(
        directory.path,
        bookmarkData: directory.bookmarkData,
      );
    } on DirectoryError catch (error) {
      _permissionService.logPermissionEvent(
        'repository_get_media_cached_fallback',
        path: directory.path,
        error: error.message,
      );
      final cachedMedia = await _mediaDataSource.getMediaForDirectory(directoryId);
      return cachedMedia.map(_modelToEntity).toList();
    } on PermissionError catch (error) {
      _permissionService.logPermissionEvent(
        'repository_get_media_cached_fallback',
        path: directory.path,
        error: error.message,
      );
      final cachedMedia = await _mediaDataSource.getMediaForDirectory(directoryId);
      return cachedMedia.map(_modelToEntity).toList();
    }
  }

  @override
  Future<List<MediaEntity>> getMediaForDirectoryPath(
    String directoryPath, {
    String? bookmarkData,
  }) async {
    final directoryId = generateDirectoryId(directoryPath);
    _permissionService.logPermissionEvent(
      'repository_get_media_start',
      path: directoryPath,
      details:
          'directoryId=$directoryId, bookmark_present=${bookmarkData != null}',
    );

    // Validate permissions before attempting to scan
    final validationResult = await _filesystemDataSource
        .validateDirectoryAccess(directoryPath, bookmarkData: bookmarkData);

    if (!validationResult.canAccess) {
      _permissionService.logPermissionEvent(
        'repository_access_denied',
        path: directoryPath,
        error: validationResult.reason,
      );

      if (validationResult.requiresRecovery) {
        throw PermissionError(
          'Directory access denied: ${validationResult.reason}. Recovery required.',
        );
      } else {
        throw DirectoryAccessDeniedError(
          'Directory access denied: ${validationResult.reason}',
        );
      }
    }

    String? effectiveBookmarkData = bookmarkData;
    if (validationResult.renewedBookmarkData != null) {
      effectiveBookmarkData = validationResult.renewedBookmarkData;
      await _directoryRepository.updateDirectoryBookmark(
        directoryId,
        validationResult.renewedBookmarkData,
      );
    }

    try {
      final models = await _filesystemDataSource.scanMediaForDirectory(
        directoryPath,
        directoryId,
        bookmarkData: effectiveBookmarkData,
      );

      final mergedModels = await _replaceDirectoryCacheWithMergedScan(
        directoryId,
        models,
      );

      _permissionService.logPermissionEvent(
        'repository_get_media_success',
        path: directoryPath,
        details: 'found=${mergedModels.length} items',
      );

      return mergedModels.map(_modelToEntity).toList();
    } catch (e) {
      _permissionService.logPermissionEvent(
        'repository_get_media_failed',
        path: directoryPath,
        error: e.toString(),
      );
      throw DirectoryScanError('Failed to get media for directory: $e');
    }
  }

  @override
  Future<MediaEntity?> getMediaById(String id) async {
    // Bounded primary-key lookup: never loads the whole profile library,
    // and rows invisible to this profile resolve to nothing.
    final localMedia = await _mediaDataSource.getMediaById(id);

    if (localMedia == null) {
      return _scanDirectoriesForMedia(id);
    }

    final directory = await _directoryRepository.getDirectoryById(
      localMedia.directoryId,
    );
    if (directory == null) {
      return _modelToEntity(localMedia);
    }

    final refreshedMedia = await getMediaByIdFromDirectory(
      id,
      directory.path,
      bookmarkData: directory.bookmarkData,
      persistedTagIds: localMedia.tagIds,
    );

    if (refreshedMedia != null) {
      return refreshedMedia;
    }

    return _modelToEntity(localMedia);
  }

  @override
  Future<List<MediaEntity>> getAllMedia() async {
    final models = await _mediaDataSource.getMedia();
    return models.map(_modelToEntity).toList();
  }

  @override
  Future<Map<String, DirectoryMediaCounts>> getDirectoryMediaCounts() async {
    // Streams the cache in bounded batches so counting a large library never
    // holds every row materialized twice; unverifiable rows are counted, not
    // dropped — pruning is `pruneMissingMedia`'s job, not the counter's.
    final countsByDirectory = <String, DirectoryMediaCounts>{};
    await for (final batch in _mediaDataSource.streamMediaBatches()) {
      for (final item in batch) {
        final previous = countsByDirectory[item.directoryId] ??
            const DirectoryMediaCounts();
        countsByDirectory[item.directoryId] = DirectoryMediaCounts(
          totalMediaCount: previous.totalMediaCount + 1,
          taggedMediaCount: previous.taggedMediaCount +
              (item.tagIds.isNotEmpty ? 1 : 0),
        );
      }
    }
    return countsByDirectory;
  }

  @override
  Future<MediaPage> queryMediaPage(MediaQuery query) {
    // Paged reads serve the verified cache; refreshing from disk stays an
    // explicit `getMediaForDirectoryPath`/`rescanLibrary` decision.
    return _mediaDataSource.queryMediaPage(query);
  }

  @override
  Future<int> countMedia(MediaQuery query) {
    return _mediaDataSource.countMedia(query);
  }

  @override
  Future<List<MediaEntity>> resolveMediaByIds(List<String> ids) async {
    final models = await _mediaDataSource.resolveMediaByIds(ids);
    return <MediaEntity>[for (final model in models) _modelToEntity(model)];
  }

  /// Gets media by ID from a specific directory.
  Future<MediaEntity?> getMediaByIdFromDirectory(
    String id,
    String directoryPath, {
    String? bookmarkData,
    List<String>? persistedTagIds,
  }) async {
    final directoryId = generateDirectoryId(directoryPath);
    final model = await _filesystemDataSource.getMediaById(
      id,
      directoryPath,
      directoryId,
      bookmarkData: bookmarkData,
    );
    if (model == null) {
      return null;
    }

    final mergedModel = persistedTagIds != null
        ? model.copyWith(tagIds: persistedTagIds)
        : model;

    return _modelToEntity(mergedModel);
  }

  @override
  Future<List<MediaEntity>> filterMediaByTags(List<String> tagIds) async {
    if (tagIds.isEmpty) {
      // If no tags specified, return all media from all directories
      final directories = await _directoryRepository.getDirectories();
      final allMedia = <MediaEntity>[];
      for (final directory in directories) {
        final media = await getMediaForDirectoryPath(
          directory.path,
          bookmarkData: directory.bookmarkData,
        );
        allMedia.addAll(media);
      }
      return allMedia;
    }

    // Get media from local storage that have the specified tags
    final allLocalMedia = await _mediaDataSource.getMedia();
    final requestedTags = tagIds.toSet();
    final filteredLocalMedia = allLocalMedia
        .where((media) => media.tagIds.any(requestedTags.contains))
        .toList();

    // Group by directoryId to avoid scanning the same directory multiple times
    final mediaByDirectory = <String, List<String>>{};
    for (final media in filteredLocalMedia) {
      mediaByDirectory.putIfAbsent(media.directoryId, () => []).add(media.id);
    }

    final result = <MediaEntity>[];
    for (final entry in mediaByDirectory.entries) {
      final directoryId = entry.key;
      final idSet = entry.value.toSet();

      final directory = await _directoryRepository.getDirectoryById(
        directoryId,
      );
      if (directory == null) continue;

      final directoryMedia = await getMediaForDirectoryPath(
        directory.path,
        bookmarkData: directory.bookmarkData,
      );

      // Filter to only include media with matching IDs
      result.addAll(
        directoryMedia.where((media) => idSet.contains(media.id)),
      );
    }

    return result;
  }

  @override
  Future<List<MediaEntity>> filterMediaByTagsForDirectory(
    List<String> tagIds,
    String directoryPath, {
    String? bookmarkData,
  }) async {
    final directoryId = generateDirectoryId(directoryPath);
    final models = await _filesystemDataSource.filterMediaByTags(
      directoryPath,
      directoryId,
      tagIds,
      bookmarkData: bookmarkData,
      mediaPersistence: _mediaDataSource,
    );
    final mergedModels = await _replaceDirectoryCacheWithMergedScan(
      directoryId,
      models,
    );
    return mergedModels.map(_modelToEntity).toList();
  }

  /// Filters media by tags from a specific directory.
  Future<List<MediaEntity>> filterMediaByTagsFromDirectory(
    List<String> tagIds,
    String directoryPath,
    String directoryId, {
    String? bookmarkData,
  }) async {
    final models = await _filesystemDataSource.filterMediaByTags(
      directoryPath,
      directoryId,
      tagIds,
      bookmarkData: bookmarkData,
      mediaPersistence: _mediaDataSource,
    );
    final mergedModels = await _replaceDirectoryCacheWithMergedScan(
      directoryId,
      models,
    );
    return mergedModels.map(_modelToEntity).toList();
  }

  @override
  Future<void> updateMediaTags(String mediaId, List<String> tagIds) async {
    await _mediaDataSource.updateMediaTags(mediaId, tagIds);
  }

  @override
  Future<BatchUpdateResult> updateMediaTagsBatch(
    Map<String, List<String>> mediaTags,
  ) async {
    return _mediaDataSource.updateMediaTagsBatch(mediaTags);
  }

  /// Replaces a directory cache with a merged filesystem scan result.
  ///
  /// Tags merge incrementally per row: rows that survived the scan keep every
  /// cached tag id alongside the scanned ones. Stale rows are removed only
  /// after the scan enumerated successfully — a scan that throws leaves the
  /// previous cache untouched. The write itself goes through
  /// [IsarMediaDataSource.replaceDirectoryCache]: the common small-directory
  /// case is a single atomic transaction (clear + write together), while
  /// larger refreshes write new rows before deleting stale ones so a failure
  /// between batches can never leave deleted-but-not-rewritten rows (and
  /// their merged tags) behind. A mid-refresh failure therefore surfaces as
  /// a loud error with the old rows still present or the new rows already
  /// present — never as silent tag loss — and the documented recovery is to
  /// re-run the refresh.
  Future<List<MediaModel>> _replaceDirectoryCacheWithMergedScan(
    String directoryId,
    List<MediaModel> scannedMedia,
  ) async {
    final existingMedia = await _mediaDataSource.getMediaForDirectory(
      directoryId,
    );
    final existingMediaMap = {for (final m in existingMedia) m.id: m};

    // Convert entities back to models for persistence, merging tagIds from persisted data
    final mergedModels = scannedMedia.map((entity) {
      final existing = existingMediaMap[entity.id];
      final mergedTagIds = <String>{...entity.tagIds};

      if (existing != null) {
        mergedTagIds.addAll(existing.tagIds);
      }

      return MediaModel(
        id: entity.id,
        path: entity.path,
        name: entity.name,
        type: entity.type,
        size: entity.size,
        lastModified: entity.lastModified,
        tagIds: mergedTagIds.toList(growable: false),
        directoryId: entity.directoryId,
        bookmarkData: entity.bookmarkData,
      );
    }).toList();
    await _mediaDataSource.replaceDirectoryCache(directoryId, mergedModels);
    return mergedModels;
  }

  /// Converts MediaModel to MediaEntity.
  MediaEntity _modelToEntity(MediaModel model) {
    return MediaEntity(
      id: model.id,
      path: model.path,
      name: model.name,
      type: model.type,
      size: model.size,
      lastModified: model.lastModified,
      tagIds: model.tagIds,
      directoryId: model.directoryId,
      bookmarkData: model.bookmarkData,
    );
  }

  @override
  Future<void> removeMediaForDirectory(String directoryId) async {
    await _mediaDataSource.removeMediaForDirectory(directoryId);
  }

  @override
  Future<void> removeMediaNotInDirectories(List<String> directoryIds) {
    return _mediaDataSource.removeMediaNotInDirectories(directoryIds);
  }

  /// Removes cached entries whose file or folder is confirmed gone from disk.
  ///
  /// This is deliberately conservative: an entry is pruned **only** when its
  /// path was checked under valid security-scoped access and found missing.
  /// Anything that could not be verified — no bookmark covers it, or access
  /// could not be started — is treated as still present, because pruning on the
  /// strength of a check that never ran would delete a live file's tags.
  ///
  /// Existence is checked per enclosing library root so the root's scope is
  /// opened once for the whole batch rather than per file, and the checks
  /// themselves run in bounded chunks so a large library never blocks on one
  /// giant round of filesystem stats.
  @override
  Future<int> pruneMissingMedia() async {
    final directories = await _directoryRepository.getDirectories();
    if (directories.isEmpty) {
      return 0;
    }
    var total = 0;
    await for (final batch in _mediaDataSource.streamMediaBatches()) {
      total += await _pruneBatch(batch, directories);
    }
    return total;
  }

  /// Checks one bounded batch of cached rows against disk, retaining every
  /// row that cannot be positively verified. Returns the pruned count.
  Future<int> _pruneBatch(
    List<MediaModel> batch,
    List<DirectoryEntity> directories,
  ) async {
    if (batch.isEmpty) {
      return 0;
    }
    final models = <MediaEntity>[
      for (final model in batch) _modelToEntity(model),
    ];
    final byBookmark = <String?, List<MediaEntity>>{};
    for (final item in models) {
      final bookmark = resolveBookmarkForPath(
        p.dirname(item.path),
        directories,
      );
      byBookmark.putIfAbsent(bookmark, () => <MediaEntity>[]).add(item);
    }

    final existingPaths = <String>{};
    for (final entry in byBookmark.entries) {
      await _collectExistingPaths(entry.key, entry.value, existingPaths);
    }

    final missing = missingMediaIds(models, existingPaths);
    if (missing.isEmpty) {
      return 0;
    }

    await _mediaDataSource.removeMediaByIds(missing);
    LoggingService.instance.info(
      '[MediaCache] Pruned ${missing.length} stale media entries',
    );
    return missing.length;
  }

  /// Confirms one bookmark group's paths in bounded existence chunks.
  ///
  /// Unverifiable groups (no covering bookmark, or scoped access that cannot
  /// start) keep every path: retention is the default, pruning the exception.
  Future<void> _collectExistingPaths(
    String? bookmark,
    List<MediaEntity> group,
    Set<String> existingPaths,
  ) async {
    if (bookmark == null) {
      // Outside every bookmarked root: unverifiable, so keep it.
      existingPaths.addAll(group.map((item) => item.path));
      return;
    }

    try {
      await _bookmarkService.startAccessingBookmark(bookmark);
    } catch (error) {
      LoggingService.instance.warning(
        '[MediaCache] Skipping prune for a group; could not start scoped '
        'access: $error',
      );
      existingPaths.addAll(group.map((item) => item.path));
      return;
    }

    try {
      for (var index = 0; index < group.length; index += 256) {
        final end = (index + 256).clamp(0, group.length);
        for (final item in group.sublist(index, end)) {
          final exists = item.type == MediaType.directory
              ? await Directory(item.path).exists()
              : await File(item.path).exists();
          if (exists) {
            existingPaths.add(item.path);
          }
        }
      }
    } finally {
      try {
        await _bookmarkService.stopAccessingBookmark(bookmark);
      } catch (error) {
        LoggingService.instance.warning(
          '[MediaCache] Failed to release prune scope: $error',
        );
      }
    }
  }

  /// Re-reads every folder under every library root from disk.
  ///
  /// Two passes: enumerate the folders while holding each root's scope, then
  /// scan them. Scanning a folder replaces that folder's cached rows with what
  /// is actually on disk while merging tag assignments back onto the files that
  /// survived — so this picks up additions and removals without costing tags.
  ///
  /// Enumeration de-duplicates overlapping roots (a nested root is scanned
  /// once under its own bookmark instead of twice) and skips hidden subtrees
  /// the scanner would ignore anyway. Progress still reports `(done, total)`
  /// over the final folder set, so one skipped subtree never shifts the
  /// remaining callbacks.
  @override
  Future<int> rescanLibrary({
    void Function(int done, int total)? onProgress,
  }) async {
    final directories = await _directoryRepository.getDirectories();
    if (directories.isEmpty) {
      return 0;
    }

    // Folder path -> the bookmark that grants access to scan it.
    final folders = await _enumerateRescanFolders(directories);

    final total = folders.length;
    var done = 0;
    for (final entry in folders.entries) {
      try {
        await getMediaForDirectoryPath(entry.key, bookmarkData: entry.value);
      } catch (error) {
        // One unreadable folder must not abort the whole rescan.
        LoggingService.instance.warning(
          '[MediaCache] Rescan skipped "${entry.key}": $error',
        );
      }
      done++;
      onProgress?.call(done, total);
    }

    LoggingService.instance.info('[MediaCache] Rescanned $total folders');
    return total;
  }

  /// Enumerates every folder the rescan must visit.
  ///
  /// Each library root is walked with an explicit stack while holding its own
  /// bookmark scope. Hidden directories are skipped, and a subtree that is
  /// itself a tracked library root is not descended into — that root's own
  /// pass covers it with the bookmark that reliably grants access there.
  /// Duplicate spellings of one folder collapse to a single entry.
  Future<Map<String, String?>> _enumerateRescanFolders(
    List<DirectoryEntity> directories,
  ) async {
    final byNormalizedPath = <String, DirectoryEntity>{};
    for (final directory in directories) {
      byNormalizedPath[p.normalize(directory.path)] = directory;
    }
    // Every tracked root gets its own bookmark-scoped pass — including
    // roots nested inside another root (A/B layout). Deduplicating nested
    // roots away would drop B's subtree below its first level entirely: the
    // parent walk refuses to descend into tracked nested dirs, so only B's
    // own pass enumerates below B. Exact-duplicate spellings still collapse
    // to one entry via the normalized map.
    final rootPaths = byNormalizedPath.keys.toList(growable: false)
      ..sort((a, b) => a.length.compareTo(b.length));

    final folders = <String, String?>{};
    for (final rootPath in rootPaths) {
      final root = byNormalizedPath[p.normalize(rootPath)]!;
      folders[root.path] = root.bookmarkData;
      final bookmark = root.bookmarkData;
      if (bookmark == null) {
        continue;
      }

      try {
        await _bookmarkService.startAccessingBookmark(bookmark);
      } catch (error) {
        LoggingService.instance.warning(
          '[MediaCache] Cannot enumerate "${root.path}" for rescan: $error',
        );
        continue;
      }

      try {
        final stack = <String>[root.path];
        while (stack.isNotEmpty) {
          final current = stack.removeLast();
          if (folders.length >
              FilesystemMediaDataSource.maxEnumeratedFolders) {
            LoggingService.instance.warning(
              '[MediaCache] Stopped enumerating "${root.path}" early: '
              'folder bound reached',
            );
            break;
          }
          late final List<FileSystemEntity> children;
          try {
            children = await Directory(current)
                .list(recursive: false, followLinks: false)
                .toList();
          } on FileSystemException catch (error) {
            LoggingService.instance.warning(
              '[MediaCache] Stopped enumerating "$current" early: '
              '${error.message}',
            );
            continue;
          }
          for (final entity in children) {
            if (entity is! Directory) {
              continue;
            }
            // Same exclusion as the scanner's subdirectory pass (dot-dirs
            // plus excludedMediaFileNamePrefixes): enumeration must never
            // visit a subtree the scan would ignore.
            if (_isSkippedRescanDirectory(entity.path)) {
              continue;
            }
            final normalized = p.normalize(entity.path);
            if (byNormalizedPath.containsKey(normalized) &&
                !p.equals(normalized, p.normalize(root.path))) {
              // A tracked nested root: its own pass covers this subtree with
              // its own bookmark, so neither walk descends nor rescans it here.
              final nested = byNormalizedPath[normalized]!;
              folders.putIfAbsent(nested.path, () => nested.bookmarkData);
              continue;
            }
            if (folders.containsKey(entity.path)) {
              continue;
            }
            folders[entity.path] = bookmark;
            stack.add(entity.path);
          }
        }
      } finally {
        try {
          await _bookmarkService.stopAccessingBookmark(bookmark);
        } catch (error) {
          LoggingService.instance.warning(
            '[MediaCache] Failed to release enumerate scope '
            'for "${root.path}": $error',
          );
        }
      }
    }
    return folders;
  }

  /// Mirrors the scanner's subdirectory exclusion: dot-directories plus the
  /// shared excluded-name prefixes. Kept here (rather than reusing the data
  /// source helper) so enumeration and scanning stay in step even though the
  /// scanner lives outside this partition.
  bool _isSkippedRescanDirectory(String directoryPath) {
    final base = p.basename(directoryPath);
    if (base.startsWith('.')) {
      return true;
    }
    return excludedMediaFileNamePrefixes.contains(base);
  }

  @override
  Future<void> clearAllMedia() {
    return _mediaDataSource.clearMedia();
  }

  @override
  Future<void> upsertMedia(List<MediaEntity> media) async {
    if (media.isEmpty) {
      return;
    }

    await _mediaDataSource.upsertMedia(
      media.map(_entityToModel).toList(growable: false),
    );
  }

  Future<MediaEntity?> _scanDirectoriesForMedia(String id) async {
    final directories = await _directoryRepository.getDirectories();
    for (final directory in directories) {
      final directoryId = generateDirectoryId(directory.path);
      final model = await _filesystemDataSource.getMediaById(
        id,
        directory.path,
        directoryId,
        bookmarkData: directory.bookmarkData,
      );

      if (model != null) {
        return _modelToEntity(model);
      }
    }

    return null;
  }
}
