import 'package:media_fast_view/features/media_library/domain/entities/directory_entity.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';
import 'package:media_fast_view/features/media_library/domain/repositories/directory_repository.dart';
import 'package:media_fast_view/features/media_library/domain/repositories/media_repository.dart';
import 'package:path/path.dart' as p;
import 'package:media_fast_view/features/thumbnails/data/thumbnail_coordinator.dart';
import 'package:media_fast_view/features/thumbnails/data/thumbnail_disk_cache.dart';
import 'package:media_fast_view/features/thumbnails/domain/thumbnail_batch_progress.dart';
import 'package:media_fast_view/features/thumbnails/domain/thumbnail_request.dart';
import 'package:media_fast_view/features/thumbnails/domain/thumbnail_result.dart';

typedef ThumbnailBatchProgressCallback =
    void Function(ThumbnailBatchProgress progress);

/// Pre-generates the standard thumbnail variant for the active library.
class GenerateThumbnailsUseCase {
  const GenerateThumbnailsUseCase({
    required MediaRepository mediaRepository,
    required DirectoryRepository directoryRepository,
    required ThumbnailCoordinator coordinator,
    required ThumbnailDiskCache cache,
  }) : _mediaRepository = mediaRepository,
       _directoryRepository = directoryRepository,
       _coordinator = coordinator,
       _cache = cache;

  final MediaRepository _mediaRepository;
  final DirectoryRepository _directoryRepository;
  final ThumbnailCoordinator _coordinator;
  final ThumbnailDiskCache _cache;

  Future<ThumbnailBatchProgress> call({
    required ThumbnailCancellationToken cancellationToken,
    ThumbnailBatchProgressCallback? onProgress,
  }) async {
    if (cancellationToken.isCancelled) {
      return _finishCancelled(total: 0, onProgress: onProgress);
    }

    final List<MediaEntity> allMedia;
    try {
      allMedia = await _mediaRepository.getAllMedia();
    } on ThumbnailCancelledException {
      return _finishCancelled(total: 0, onProgress: onProgress);
    }

    // The cancelled total is counted lazily without materializing the work
    // list, exactly as before: no double pass existed on the hot path, so
    // there is no filter saving to claim here — just the collection step.
    if (cancellationToken.isCancelled) {
      return _finishCancelled(
        total: allMedia.where(_supportsThumbnails).length,
        onProgress: onProgress,
      );
    }

    final media = <MediaEntity>[];
    for (final item in allMedia) {
      if (_supportsThumbnails(item)) {
        media.add(item);
      }
    }
    if (media.isEmpty) {
      return _finishEmpty(
        cancellationToken: cancellationToken,
        onProgress: onProgress,
      );
    }
    if (cancellationToken.isCancelled) {
      return _finishCancelled(total: media.length, onProgress: onProgress);
    }

    final List<DirectoryEntity> directories;
    try {
      directories = await _directoryRepository.getDirectories();
    } on ThumbnailCancelledException {
      return _finishCancelled(total: media.length, onProgress: onProgress);
    }
    if (cancellationToken.isCancelled) {
      return _finishCancelled(total: media.length, onProgress: onProgress);
    }

    var sawCancellationException = false;
    var attemptedAny = false;
    var progress = ThumbnailBatchProgress(
      status: ThumbnailBatchStatus.running,
      total: media.length,
      completed: 0,
      generated: 0,
      cacheHits: 0,
      failed: 0,
    );
    onProgress?.call(progress);

    // Index bookmarked roots once (deepest first, stable on ties) instead
    // of scanning every directory — including bookmark-less ones — per item.
    // Semantics match resolveBookmarkForPath: the longest covering root wins,
    // ties keep directory order, and the first covering root short-circuits.
    final bookmarkedRoots = <_BookmarkedRoot>[];
    for (var i = 0; i < directories.length; i++) {
      final bookmark = directories[i].bookmarkData;
      if (bookmark != null) {
        bookmarkedRoots.add(
          _BookmarkedRoot(
            path: directories[i].path,
            bookmarkData: bookmark,
            index: i,
          ),
        );
      }
    }
    bookmarkedRoots.sort((left, right) {
      final byLength = right.path.length.compareTo(left.path.length);
      return byLength != 0 ? byLength : left.index.compareTo(right.index);
    });
    String? resolveBookmark(String path) {
      for (final root in bookmarkedRoots) {
        if (path == root.path || p.isWithin(root.path, path)) {
          return root.bookmarkData;
        }
      }
      return null;
    }

    for (final item in media) {
      if (cancellationToken.isCancelled) {
        break;
      }
      progress = progress.copyWith(currentName: item.name);
      onProgress?.call(progress);

      try {
        final bookmark = item.bookmarkData ?? resolveBookmark(item.path);
        attemptedAny = true;
        final result = await _coordinator.load(
          ThumbnailRequest.fromMedia(
            item,
            thumbnailSize: ThumbnailSize.medium,
            diskCacheEnabled: true,
            bookmarkData: bookmark,
          ),
          priority: ThumbnailPriority.background,
          cancellationToken: cancellationToken,
        );
        if (result.payload is MemoryThumbnailPayload) {
          // Visible thumbnails may fall back to memory when a disk write fails,
          // but a batch item is only successful if it was actually persisted.
          progress = progress.copyWith(
            completed: progress.completed + 1,
            failed: progress.failed + 1,
          );
        } else {
          progress = progress.copyWith(
            completed: progress.completed + 1,
            generated: progress.generated + (result.isCacheHit ? 0 : 1),
            cacheHits: progress.cacheHits + (result.isCacheHit ? 1 : 0),
          );
        }
      } on ThumbnailCancelledException {
        sawCancellationException = true;
        break;
      } catch (_) {
        progress = progress.copyWith(
          completed: progress.completed + 1,
          failed: progress.failed + 1,
        );
      }
      onProgress?.call(progress);
    }

    // Only trim when this batch actually attempted work: pre-attempt
    // cancellation must report the cancelled summary immediately instead of
    // paying for unmetered filesystem work first.
    if (attemptedAny) {
      await _trimBestEffort();
    }
    final cancelled =
        cancellationToken.isCancelled || sawCancellationException;
    progress = progress.copyWith(
      status: cancelled
          ? ThumbnailBatchStatus.cancelled
          : ThumbnailBatchStatus.completed,
      clearCurrentName: true,
    );
    onProgress?.call(progress);
    return progress;
  }

  /// Emits a zero-work batch without touching the directory repository or
  /// the disk cache: nothing was attempted, so there is no work to trim.
  Future<ThumbnailBatchProgress> _finishEmpty({
    required ThumbnailCancellationToken cancellationToken,
    ThumbnailBatchProgressCallback? onProgress,
  }) async {
    var progress = const ThumbnailBatchProgress(
      status: ThumbnailBatchStatus.running,
      total: 0,
      completed: 0,
      generated: 0,
      cacheHits: 0,
      failed: 0,
    );
    onProgress?.call(progress);
    progress = progress.copyWith(
      status: cancellationToken.isCancelled
          ? ThumbnailBatchStatus.cancelled
          : ThumbnailBatchStatus.completed,
      clearCurrentName: true,
    );
    onProgress?.call(progress);
    return progress;
  }

  /// Reports a batch cancelled before any item was attempted. Skips the
  /// trim so the terminal state is reported without unmetered filesystem
  /// work delaying it.
  Future<ThumbnailBatchProgress> _finishCancelled({
    required int total,
    ThumbnailBatchProgressCallback? onProgress,
  }) async {
    final progress = ThumbnailBatchProgress(
      status: ThumbnailBatchStatus.cancelled,
      total: total,
      completed: 0,
      generated: 0,
      cacheHits: 0,
      failed: 0,
    );
    onProgress?.call(progress);
    return progress;
  }

  Future<void> _trimBestEffort() async {
    try {
      await _cache.trim();
    } catch (_) {
      // Trimming is best-effort and should not discard an otherwise accurate
      // batch summary.
    }
  }

  bool _supportsThumbnails(MediaEntity media) {
    return media.type == MediaType.image || media.type == MediaType.video;
  }
}

/// A library root carrying a security-scoped bookmark, with its original
/// directory order for stable tie-breaking between equal-length paths.
class _BookmarkedRoot {
  const _BookmarkedRoot({
    required this.path,
    required this.bookmarkData,
    required this.index,
  });

  final String path;
  final String bookmarkData;
  final int index;
}
