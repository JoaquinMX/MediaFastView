import 'package:uuid/uuid.dart';

import '../../../media_library/domain/entities/media_entity.dart';
import '../../../thumbnails/data/thumbnail_coordinator.dart';
import '../../../thumbnails/data/thumbnail_progress.dart';
import '../../../thumbnails/domain/thumbnail_request.dart';
import '../../../thumbnails/domain/thumbnail_result.dart';
import '../../domain/entities/duplicate_scan_progress.dart';
import '../../domain/entities/video_preparation_failure.dart';
import 'perceptual_hasher.dart';
import 'video_preparation_progress.dart';

/// Produces the perceptual hash used to compare a video's generated miniature.
abstract interface class VideoThumbnailHasher {
  Future<ImageHashResult?> hashVideo({
    required String path,
    required int size,
    required DateTime lastModified,
    String? bookmarkData,
    DuplicateScanCancellation? cancellation,
  });
}

/// Optional progress capability that keeps older fakes source compatible.
abstract interface class VideoThumbnailPreparationProgressSource {
  Future<ImageHashResult?> hashVideoWithProgress({
    required String path,
    required int size,
    required DateTime lastModified,
    String? bookmarkData,
    DuplicateScanCancellation? cancellation,
    required VideoPreparationProgressCallback onProgress,
  });
}

/// Reuses the shared AVFoundation thumbnail pipeline and its disk cache.
class CachedVideoThumbnailHasher
    implements VideoThumbnailHasher, VideoThumbnailPreparationProgressSource {
  const CachedVideoThumbnailHasher({
    required ThumbnailCoordinator coordinator,
    PerceptualHasher perceptualHasher = const PerceptualHasher(),
    bool diskCacheEnabled = true,
    Uuid uuid = const Uuid(),
  }) : _coordinator = coordinator,
       _perceptualHasher = perceptualHasher,
       _diskCacheEnabled = diskCacheEnabled,
       _uuid = uuid;

  final ThumbnailCoordinator _coordinator;
  final PerceptualHasher _perceptualHasher;
  final bool _diskCacheEnabled;
  final Uuid _uuid;

  @override
  Future<ImageHashResult?> hashVideo({
    required String path,
    required int size,
    required DateTime lastModified,
    String? bookmarkData,
    DuplicateScanCancellation? cancellation,
  }) async {
    return _hashVideo(
      path: path,
      size: size,
      lastModified: lastModified,
      bookmarkData: bookmarkData,
      cancellation: cancellation,
    );
  }

  @override
  Future<ImageHashResult?> hashVideoWithProgress({
    required String path,
    required int size,
    required DateTime lastModified,
    String? bookmarkData,
    DuplicateScanCancellation? cancellation,
    required VideoPreparationProgressCallback onProgress,
  }) {
    return _hashVideo(
      path: path,
      size: size,
      lastModified: lastModified,
      bookmarkData: bookmarkData,
      cancellation: cancellation,
      onProgress: onProgress,
    );
  }

  Future<ImageHashResult?> _hashVideo({
    required String path,
    required int size,
    required DateTime lastModified,
    String? bookmarkData,
    DuplicateScanCancellation? cancellation,
    VideoPreparationProgressCallback? onProgress,
  }) async {
    final thumbnailCancellation = ThumbnailCancellationToken();
    var progressRequestId = onProgress == null ? null : _uuid.v4();
    final removeCancellationListener = cancellation?.addListener(
      thumbnailCancellation.cancel,
    );
    try {
      final thumbnailProgress = onProgress == null
          ? null
          : (ThumbnailPreparationProgress progress) {
              onProgress(
                VideoPreparationProgress(
                  requestId: progress.requestId,
                  stage: switch (progress.stage) {
                    ThumbnailPreparationStage.opening =>
                      VideoPreparationStage.opening,
                    ThumbnailPreparationStage.decoding =>
                      VideoPreparationStage.decoding,
                  },
                ),
              );
              progressRequestId = progress.requestId;
            };
      final result = onProgress == null
          ? await _coordinator.load(
              ThumbnailRequest(
                path: path,
                mediaType: MediaType.video,
                sourceSize: size,
                sourceLastModified: lastModified,
                thumbnailSize: ThumbnailSize.medium,
                diskCacheEnabled: _diskCacheEnabled,
                bookmarkData: bookmarkData,
              ),
              priority: ThumbnailPriority.background,
              cancellationToken: thumbnailCancellation,
            )
          : await _coordinator.loadWithProgress(
              ThumbnailRequest(
                path: path,
                mediaType: MediaType.video,
                sourceSize: size,
                sourceLastModified: lastModified,
                thumbnailSize: ThumbnailSize.medium,
                diskCacheEnabled: _diskCacheEnabled,
                bookmarkData: bookmarkData,
              ),
              priority: ThumbnailPriority.background,
              cancellationToken: thumbnailCancellation,
              onProgress: thumbnailProgress!,
            );
      if (cancellation?.isCancelled ?? false) {
        return null;
      }
      if (onProgress != null) {
        onProgress(
          VideoPreparationProgress(
            requestId: progressRequestId!,
            stage: VideoPreparationStage.descriptorGeneration,
            currentItemProcessed: 0,
            currentItemTotal: 1,
          ),
        );
      }
      final hash = switch (result.payload) {
        FileThumbnailPayload(:final path) => _perceptualHasher.hashFile(path),
        MemoryThumbnailPayload(:final bytes) => _perceptualHasher.hashBytes(
          bytes,
        ),
      };
      final resolvedHash = await hash;
      if (resolvedHash == null) {
        throw VideoPreparationException(
          message:
              'Could not generate a perceptual descriptor for the video thumbnail.',
          stage: VideoPreparationStage.descriptorGeneration,
          frameCount: 1,
          details: <String, Object?>{'path': path},
        );
      }
      return resolvedHash;
    } on ThumbnailCancelledException {
      return null;
    } finally {
      removeCancellationListener?.call();
    }
  }
}
