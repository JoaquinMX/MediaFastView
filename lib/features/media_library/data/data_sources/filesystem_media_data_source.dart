import 'dart:io';

import 'package:path/path.dart' as path;

import '../../../../core/constants/media_extensions.dart';
import '../../../../core/error/app_error.dart';
import '../../../../core/services/bookmark_service.dart';
import '../../../../core/services/permission_service.dart';
import '../../../../core/services/logging_service.dart';
import '../../../../core/utils/file_utils.dart';
import '../../../../shared/utils/bookmark_resolver.dart';
import '../../../../shared/utils/media_id_utils.dart';
import '../models/media_model.dart';
import '../../domain/entities/media_entity.dart';
import '../../domain/repositories/paged_media_repository.dart';
import '../isar/isar_media_data_source.dart';

/// Result of permission validation for directory access
class PermissionValidationResult {
  const PermissionValidationResult({
    required this.canAccess,
    required this.requiresRecovery,
    this.reason,
    this.renewedBookmarkData,
  });

  final bool canAccess;
  final bool requiresRecovery;
  final String? reason;
  final String? renewedBookmarkData;
}

/// Data source for scanning media files from the filesystem.
class FilesystemMediaDataSource {
  const FilesystemMediaDataSource(
    this._bookmarkService, [
    this._permissionService,
  ]);

  final BookmarkService _bookmarkService;
  final PermissionService? _permissionService;

  /// Gets the permission service, creating one if not provided
  PermissionService get _permissionSvc =>
      _permissionService ?? PermissionService();

  /// Supported image file extensions.
  ///
  /// Keep these in sync with [FileService.getMediaTypeFromExtension] to ensure
  /// consistent media detection across the app.
  /// Supported video file extensions.
  ///
  /// Keep these in sync with [FileService.getMediaTypeFromExtension].
  /// Supported text file extensions
  static const Set<String> _textExtensions = {'txt', 'md', 'log'};

  /// Supported audio file extensions.
  ///
  /// Keep these in sync with [FileService.getMediaTypeFromExtension].
  static const Set<String> _audioExtensions = {
    'mp3',
    'm4a',
    'aac',
    'wav',
    'aiff',
    'aif',
    'flac',
    'caf',
    'alac',
    'ogg',
    'oga',
    'opus',
  };

  /// Supported media file extensions across images, videos, text, and audio.
  static const Set<String> supportedMediaExtensions = {
    ...supportedImageExtensions,
    ...supportedVideoExtensions,
    ..._textExtensions,
    ..._audioExtensions,
  };

  /// Rows yielded per batch by [streamMediaForDirectory].
  ///
  /// Keeps any single in-memory batch bounded no matter how large the folder
  /// is; callers that merge tags or persist do so incrementally per batch.
  static const int scanBatchSize = 256;

  /// Maximum folder entries held while enumerating a rescan.
  ///
  /// Enumeration itself stays a path set (not media rows), so this is a
  /// sanity bound rather than a memory concern.
  static const int maxEnumeratedFolders = 100000;

  /// De-duplicates library [roots] for rescan enumeration.
  ///
  /// Normalizes every root, drops exact duplicates (case-insensitive, so two
  /// spellings of one folder never scan twice) and drops roots nested under
  /// a shallower root: the shallower walk already reaches them, and the
  /// nested root's own bookmark-scoped pass covers its subtree. Pure and
  /// synchronous so rescan planning stays testable without disk access.
  static List<String> deduplicateRoots(List<String> roots) {
    final normalized = <String>[];
    final seen = <String>{};
    for (final root in roots) {
      final candidate = path.normalize(root);
      final key = candidate.toLowerCase();
      if (seen.add(key)) {
        normalized.add(candidate);
      }
    }
    normalized.sort((a, b) => a.length.compareTo(b.length));
    final deduped = <String>[];
    for (final candidate in normalized) {
      var nested = false;
      for (final kept in deduped) {
        if (path.equals(candidate, kept) || path.isWithin(kept, candidate)) {
          nested = true;
          break;
        }
      }
      if (!nested) {
        deduped.add(candidate);
      }
    }
    return deduped;
  }

  /// Whether [directoryPath] must be skipped during rescan enumeration.
  ///
  /// Hidden folders (`.git`, caches, ...) are skipped by the scanner too, so
  /// walking into them would only cost time. Uses the same predicate as the
  /// scanner's subdirectory pass and the repository's rescan enumeration:
  /// dot-directories plus the shared excluded-name prefixes.
  static bool isSkippedEnumerationDirectory(String directoryPath) {
    final base = path.basename(directoryPath);
    if (base.startsWith('.')) {
      return true;
    }
    return excludedMediaFileNamePrefixes.contains(base);
  }

  /// Validates permissions for directory access before scanning
  Future<PermissionValidationResult> validateDirectoryAccess(
    String directoryPath, {
    String? bookmarkData,
  }) async {
    _permissionSvc.logPermissionEvent(
      'validate_directory_access',
      path: directoryPath,
      details: 'bookmark_present=${bookmarkData != null}',
    );

    // First check if bookmark is valid if provided
    if (bookmarkData != null && bookmarkData.isNotEmpty) {
      final bookmarkResult = await _permissionSvc.validateBookmark(
        bookmarkData,
      );
      if (!bookmarkResult.isValid) {
        _permissionSvc.logPermissionEvent(
          'bookmark_validation_failed_attempting_renewal',
          path: directoryPath,
          error: bookmarkResult.reason,
        );

        // Attempt to renew the bookmark
        final renewedBookmark = await _permissionSvc.renewBookmark(
          bookmarkData,
          directoryPath,
        );
        if (renewedBookmark != null) {
          _permissionSvc.logPermissionEvent(
            'bookmark_renewal_success_in_validation',
            path: directoryPath,
          );
          // Validate the renewed bookmark
          final renewedValidation = await _permissionSvc.validateBookmark(
            renewedBookmark,
          );
          if (renewedValidation.isValid) {
            // Check directory access with renewed bookmark
            final accessStatus = await _permissionSvc.checkDirectoryAccess(
              directoryPath,
              bookmarkData: renewedBookmark,
            );
            final canAccess = accessStatus == PermissionStatus.granted;
            return PermissionValidationResult(
              canAccess: canAccess,
              requiresRecovery: !canAccess,
              reason: canAccess
                  ? null
                  : 'Access ${accessStatus.name} after renewal',
              renewedBookmarkData: renewedBookmark,
            );
          }
        }

        // Renewal failed, require recovery
        return PermissionValidationResult(
          canAccess: false,
          requiresRecovery: true,
          reason:
              'Invalid bookmark and renewal failed: ${bookmarkResult.reason}',
        );
      }
    }

    // Check directory access
    final accessStatus = await _permissionSvc.checkDirectoryAccess(
      directoryPath,
      bookmarkData: bookmarkData,
    );
    final canAccess = accessStatus == PermissionStatus.granted;

    _permissionSvc.logPermissionEvent(
      'directory_access_check',
      path: directoryPath,
      details: 'status=$accessStatus',
    );

    return PermissionValidationResult(
      canAccess: canAccess,
      requiresRecovery: !canAccess && accessStatus == PermissionStatus.denied,
      reason: canAccess ? null : 'Access ${accessStatus.name}',
    );
  }

  /// Scans a directory for media files and subdirectories.
  ///
  /// Collects [streamMediaForDirectory]: the union of the streamed batches,
  /// in the same order. Prefer the stream when the folder may be large.
  Future<List<MediaModel>> scanMediaForDirectory(
    String directoryPath,
    String directoryId, {
    String? bookmarkData,
  }) async {
    final scanStartTime = DateTime.now();
    final session = await _beginScan(directoryPath, bookmarkData: bookmarkData);
    LoggingService.instance.info(
      'Starting scan for directory: $directoryPath, bookmarkData present: ${session.effectiveBookmarkData?.isNotEmpty ?? false}',
    );
    try {
      final mediaItems = <MediaModel>[];
      await for (final batch in _streamBatches(
        session.resolvedPath,
        directoryId,
      )) {
        mediaItems.addAll(batch);
      }

      final totalScanDuration = DateTime.now().difference(scanStartTime);
      LoggingService.instance.info(
        'Scan completed, found ${mediaItems.where((m) => m.type != MediaType.directory).length} media files, '
        'total scan duration: ${totalScanDuration.inMilliseconds}ms for ${mediaItems.length} items',
      );

      return mediaItems;
    } catch (e) {
      _throwScanError(
        e,
        session.resolvedPath,
        startedAccess: session.startedAccess,
      );
    } finally {
      await _endScan(
        directoryPath,
        session.effectiveBookmarkData,
        startedAccess: session.startedAccess,
      );
    }
  }

  /// Streams one directory's scan in bounded batches.
  ///
  /// The scan itself is incremental: subdirectories are yielded in batches of
  /// at most [scanBatchSize] as the OS enumerates them, then media files are
  /// yielded the same way while their stats resolve with bounded concurrency.
  /// Memory stays O([scanBatchSize]) no matter how large the folder is — at
  /// no point is the whole listing, the whole stat set, or the whole result
  /// materialized. The union of all batches equals [scanMediaForDirectory];
  /// failures surface the same [DirectoryError]s.
  Stream<List<MediaModel>> streamMediaForDirectory(
    String directoryPath,
    String directoryId, {
    String? bookmarkData,
  }) async* {
    final session = await _beginScan(directoryPath, bookmarkData: bookmarkData);
    try {
      yield* _streamBatches(session.resolvedPath, directoryId);
    } catch (e) {
      _throwScanError(
        e,
        session.resolvedPath,
        startedAccess: session.startedAccess,
      );
    } finally {
      await _endScan(
        directoryPath,
        session.effectiveBookmarkData,
        startedAccess: session.startedAccess,
      );
    }
  }

  /// Validates access and opens the bookmark scope for a scan.
  ///
  /// Throws [DirectoryAccessDeniedError] before touching the filesystem when
  /// validation fails, so both entry points share one gate.
  Future<
    ({String resolvedPath, String? effectiveBookmarkData, bool startedAccess})
  >
  _beginScan(String directoryPath, {String? bookmarkData}) async {
    _permissionSvc.logPermissionEvent(
      'scan_media_start',
      path: directoryPath,
      details: 'bookmark_present=${bookmarkData != null}',
    );

    // Validate permissions proactively
    final validationResult = await validateDirectoryAccess(
      directoryPath,
      bookmarkData: bookmarkData,
    );
    if (!validationResult.canAccess) {
      _permissionSvc.logPermissionEvent(
        'scan_cancelled_permission_denied',
        path: directoryPath,
        error: validationResult.reason,
      );
      throw DirectoryAccessDeniedError(
        'Permission denied: ${validationResult.reason}',
      );
    }

    // Use renewed bookmark data if available
    final effectiveBookmarkData =
        validationResult.renewedBookmarkData ?? bookmarkData;

    LoggingService.instance.debug(
      'Bookmark data provided, checking validity...',
    );
    String resolvedPath = directoryPath;
    var startedAccess = false;
    if (effectiveBookmarkData != null && effectiveBookmarkData.isNotEmpty) {
      try {
        final isValid = await _bookmarkService.isBookmarkValid(
          effectiveBookmarkData,
        );
        LoggingService.instance.debug(
          'Bookmark validity check result: $isValid',
        );
        if (isValid) {
          final scopePath = await _bookmarkService.startAccessingBookmark(
            effectiveBookmarkData,
          );
          startedAccess = true;
          resolvedPath = resolveScanTarget(directoryPath, scopePath);
          LoggingService.instance.info(
            'Started accessing bookmark scope $scopePath for directory: $directoryPath -> scanning $resolvedPath',
          );
        } else {
          LoggingService.instance.error(
            'CRITICAL: Bookmark validation failed during scan for directory: $directoryPath - bookmark has expired. Falling back to stored path: $directoryPath',
          );
        }
      } catch (e) {
        LoggingService.instance.error(
          'Failed to start accessing bookmark for directory $directoryPath: $e',
        );
        // Fall back to original path
      }
    } else {
      LoggingService.instance.debug(
        'No bookmark data provided, using original path: $directoryPath',
      );
    }
    return (
      resolvedPath: resolvedPath,
      effectiveBookmarkData: effectiveBookmarkData,
      startedAccess: startedAccess,
    );
  }

  /// Stops the bookmark scope opened by [_beginScan]. Cleanup failures never
  /// break the scan itself.
  Future<void> _endScan(
    String directoryPath,
    String? effectiveBookmarkData, {
    required bool startedAccess,
  }) async {
    if (startedAccess && effectiveBookmarkData != null) {
      try {
        await _bookmarkService.stopAccessingBookmark(effectiveBookmarkData);
        LoggingService.instance.debug(
          'Stopped accessing bookmark for directory: $directoryPath',
        );
      } catch (e) {
        LoggingService.instance.warning(
          'Failed to stop accessing bookmark for directory $directoryPath: $e',
        );
      }
    }
  }

  /// Maps a scan failure to the same [DirectoryError]s [scanMediaForDirectory]
  /// has always surfaced, with the same permission-event logging.
  Never _throwScanError(
    Object error,
    String resolvedPath, {
    required bool startedAccess,
  }) {
    final errorMessage = error.toString();
    _permissionSvc.logPermissionEvent(
      'scan_failed',
      path: resolvedPath,
      error: errorMessage,
      details: 'started_access=$startedAccess',
    );

    LoggingService.instance.error(
      'Failed to scan directory $resolvedPath: $error',
    );
    if (error is DirectoryNotFoundError) {
      throw error;
    }
    if (errorMessage.contains('Operation not permitted') ||
        errorMessage.contains('errno = 1')) {
      _permissionSvc.logPermissionEvent(
        'permission_denied_detected',
        path: resolvedPath,
        error: errorMessage,
      );
      LoggingService.instance.warning(
        'Permission denied - security-scoped bookmark may have expired for directory: $resolvedPath',
      );
      throw DirectoryAccessDeniedError(
        'Permission denied scanning directory: $resolvedPath',
      );
    }
    throw DirectoryScanError('Failed to scan directory: $error');
  }

  /// Enumerates one directory incrementally, yielding bounded batches.
  ///
  /// Subdirectory entries stream first in batches of at most
  /// [scanBatchSize], then media files stream the same way while stats
  /// resolve in small concurrent groups. Two sequential non-recursive
  /// listings — the same two passes the collecting scan always made — so
  /// the union and order match [scanMediaForDirectory] exactly.
  Stream<List<MediaModel>> _streamBatches(
    String resolvedPath,
    String directoryId,
  ) async* {
    final directory = Directory(resolvedPath);
    LoggingService.instance.debug(
      'Checking if directory exists: $resolvedPath',
    );
    if (!await directory.exists()) {
      LoggingService.instance.error(
        'CRITICAL: Directory does not exist at resolved path: $resolvedPath. This indicates the directory was moved/renamed after bookmark creation.',
      );
      throw DirectoryNotFoundError('Directory does not exist: $resolvedPath');
    }
    LoggingService.instance.info(
      'Directory exists at resolved path, starting scan',
    );

    var subdirectories = <MediaModel>[];
    await for (final entity in directory.list(
      recursive: false,
      followLinks: false,
    )) {
      if (entity is! Directory) {
        continue;
      }
      final dirName = path.basename(entity.path);
      if (dirName.startsWith('.') ||
          excludedMediaFileNamePrefixes.contains(dirName)) {
        continue;
      }
      final dirStat = await entity.stat();
      subdirectories.add(
        MediaModel(
          id: _generateId(entity.path),
          path: entity.path,
          name: dirName,
          type: MediaType.directory,
          size: 0, // Directories don't have a size in the same way
          lastModified: dirStat.modified,
          directoryId: directoryId,
          tagIds: const [],
          bookmarkData:
              null, // Subdirectories inherit access from parent directory
        ),
      );
      if (subdirectories.length >= scanBatchSize) {
        yield subdirectories;
        subdirectories = <MediaModel>[];
      }
    }
    if (subdirectories.isNotEmpty) {
      yield subdirectories;
    }

    var batch = <MediaModel>[];
    var pending = <File>[];
    await for (final entity in directory.list(
      recursive: false,
      followLinks: false,
    )) {
      if (entity is! File) {
        continue;
      }
      pending.add(entity);
      if (pending.length >= _statGroupSize) {
        batch.addAll(await _processFiles(pending, directoryId));
        pending = <File>[];
        while (batch.length >= scanBatchSize) {
          yield batch.sublist(0, scanBatchSize);
          batch = batch.sublist(scanBatchSize);
        }
      }
    }
    if (pending.isNotEmpty) {
      batch.addAll(await _processFiles(pending, directoryId));
    }
    while (batch.isNotEmpty) {
      if (batch.length <= scanBatchSize) {
        yield batch;
        break;
      }
      yield batch.sublist(0, scanBatchSize);
      batch = batch.sublist(scanBatchSize);
    }
  }

  /// Scans a directory for subdirectories (for navigation).
  Future<List<String>> scanSubdirectories(String directoryPath) async {
    try {
      final directory = Directory(directoryPath);
      if (!await directory.exists()) {
        return [];
      }

      final subdirectories = <String>[];
      await for (final entity in directory.list(
        recursive: false,
        followLinks: false,
      )) {
        if (entity is Directory) {
          // Skip hidden directories
          final dirName = path.basename(entity.path);
          if (!dirName.startsWith('.')) {
            subdirectories.add(entity.path);
          }
        }
      }
      return subdirectories;
    } catch (e) {
      return [];
    }
  }

  /// Files statted per group while a scan streams.
  ///
  /// Bounds stat concurrency and keeps the pending set small; batches still
  /// yield at [scanBatchSize] regardless of this grouping.
  static const int _statGroupSize = 64;

  /// Stats one group of files with the same bounded concurrency the old
  /// collecting scan used, preserving result order.
  Future<List<MediaModel>> _processFiles(
    List<File> files,
    String directoryId,
  ) async {
    final mediaFiles = <MediaModel>[];
    for (var i = 0; i < files.length; i += 10) {
      final end = (i + 10 < files.length) ? i + 10 : files.length;
      final batchResults = await Future.wait(
        files.sublist(i, end).map((file) => _processFile(file, directoryId)),
      );
      for (final media in batchResults) {
        if (media != null) {
          mediaFiles.add(media);
        }
      }
    }
    return mediaFiles;
  }

  /// Processes a single file to determine if it's media and create a MediaModel.
  Future<MediaModel?> _processFile(File file, String directoryId) async {
    final fileName = path.basename(file.path);
    final extension = path
        .extension(file.path)
        .toLowerCase()
        .replaceFirst('.', '');

    // Skip excluded files
    if (isExcludedMediaFileName(fileName)) {
      return null;
    }

    // Determine media type
    final mediaType = _getMediaType(extension);
    if (mediaType == null) {
      return null;
    }

    try {
      // Get file stats - this is the potential bottleneck
      final statStart = DateTime.now();
      final stat = await file.stat();
      final statDuration = DateTime.now().difference(statStart);
      final size = stat.size;
      final lastModified = stat.modified;

      // Log slow file.stat() calls (over 10ms)
      if (statDuration.inMilliseconds > 10) {
        LoggingService.instance.warning(
          'Slow file.stat() for ${file.path}: ${statDuration.inMilliseconds}ms',
        );
      }

      // Generate ID from file system metadata for consistency across different access paths
      final id = _generateIdFromMetadata(stat, file.path);

      return MediaModel(
        id: id,
        path: file.path,
        name: fileName,
        type: mediaType,
        size: size,
        lastModified: lastModified,
        directoryId: directoryId,
        tagIds: const [],
      );
    } catch (e) {
      // Skip files we can't process
      LoggingService.instance.debug('Failed to process file ${file.path}: $e');
      return null;
    }
  }

  /// Determines the media type from file extension.
  MediaType? _getMediaType(String extension) {
    if (supportedImageExtensions.contains(extension)) {
      return MediaType.image;
    } else if (supportedVideoExtensions.contains(extension)) {
      return MediaType.video;
    } else if (_textExtensions.contains(extension)) {
      return MediaType.text;
    } else if (_audioExtensions.contains(extension)) {
      return MediaType.audio;
    }
    return null;
  }

  /// Generates a unique ID from file metadata for consistency across different access paths.
  String _generateIdFromMetadata(FileStat stat, String filePath) {
    return generateMediaIdFromMetadata(
      size: stat.size,
      lastModified: stat.modified,
      fileName: path.basename(filePath),
    );
  }

  /// Generates a unique ID from file path using SHA-256.
  /// Normalizes the path to ensure consistent IDs regardless of how the path was resolved.
  String _generateId(String filePath) {
    return generateMediaIdFromPath(filePath);
  }

  /// Gets media file by ID (requires rescanning the directory).
  Future<MediaModel?> getMediaById(
    String mediaId,
    String directoryPath,
    String directoryId, {
    String? bookmarkData,
  }) async {
    // Note: scanMediaForDirectory already handles bookmark access lifecycle
    final allMedia = await scanMediaForDirectory(
      directoryPath,
      directoryId,
      bookmarkData: bookmarkData,
    );
    return allMedia.where((media) => media.id == mediaId).firstOrNull;
  }

  /// Filters media by tag IDs (requires rescanning and filtering).
  Future<List<MediaModel>> filterMediaByTags(
    String directoryPath,
    String directoryId,
    List<String> tagIds, {
    String? bookmarkData,
    IsarMediaDataSource? mediaPersistence,
  }) async {
    // Note: scanMediaForDirectory already handles bookmark access lifecycle
    final allMedia = await scanMediaForDirectory(
      directoryPath,
      directoryId,
      bookmarkData: bookmarkData,
    );

    // If we have a shared preferences data source, merge tagIds from persisted data
    // through bounded primary-key lookups: one resolve per 256 scanned ids,
    // merged back in scan order. Never loads the whole profile library.
    List<MediaModel> mediaWithTags = allMedia;
    if (mediaPersistence != null && allMedia.isNotEmpty) {
      final scannedIds = <String>[for (final m in allMedia) m.id];
      final persistedById = <String, MediaModel>{};
      for (
        var index = 0;
        index < scannedIds.length;
        index += PagedMediaRepository.maxResolvedIds
      ) {
        final end = (index + PagedMediaRepository.maxResolvedIds).clamp(
          0,
          scannedIds.length,
        );
        final chunk = scannedIds.sublist(index, end);
        final resolved = await mediaPersistence.resolveMediaByIds(chunk);
        for (final m in resolved) {
          persistedById[m.id] = m;
        }
      }

      // Convert entities back to models for persistence, merging tagIds from persisted data
      mediaWithTags = allMedia.map((entity) {
        final existing = persistedById[entity.id];
        return MediaModel(
          id: entity.id,
          path: entity.path,
          name: entity.name,
          type: entity.type,
          size: entity.size,
          lastModified: entity.lastModified,
          tagIds:
              existing?.tagIds ??
              entity.tagIds, // Merge tagIds from persisted data
          directoryId: entity.directoryId,
          bookmarkData: entity.bookmarkData,
        );
      }).toList();
    }

    final requestedTags = tagIds.toSet();
    if (requestedTags.isEmpty) return mediaWithTags;
    return mediaWithTags
        .where((media) => media.tagIds.any(requestedTags.contains))
        .toList();
  }
}
