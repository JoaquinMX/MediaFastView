import 'package:uuid/uuid.dart';

import '../../../thumbnails/domain/thumbnail_request.dart';
import '../../../thumbnails/domain/thumbnail_result.dart';
import '../../domain/entities/duplicate_scan_progress.dart';
import '../../domain/entities/video_frame_hash.dart';
import '../../domain/entities/video_preparation_failure.dart';
import 'native_video_frame_generator.dart';
import 'perceptual_hasher.dart';
import 'video_preparation_progress.dart';

abstract interface class VideoFrameHasher {
  Future<List<VideoFrameHash>?> hashVideo({
    required String mediaId,
    required String path,
    required int size,
    required DateTime lastModified,
    String? bookmarkData,
    DuplicateScanCancellation? cancellation,
  });
}

/// Optional progress capability that keeps older fakes source compatible.
abstract interface class VideoFramePreparationProgressSource {
  Future<List<VideoFrameHash>?> hashVideoWithProgress({
    required String mediaId,
    required String path,
    required int size,
    required DateTime lastModified,
    String? bookmarkData,
    DuplicateScanCancellation? cancellation,
    required VideoPreparationProgressCallback onProgress,
  });
}

/// Extracts and hashes all representative frames in one native video pass.
class NativeVideoFrameHasher
    implements VideoFrameHasher, VideoFramePreparationProgressSource {
  const NativeVideoFrameHasher({
    required VideoFrameGenerator generator,
    PerceptualHasher perceptualHasher = const PerceptualHasher(),
    Uuid uuid = const Uuid(),
  }) : _generator = generator,
       _perceptualHasher = perceptualHasher,
       _uuid = uuid;

  final VideoFrameGenerator _generator;
  final PerceptualHasher _perceptualHasher;
  final Uuid _uuid;

  @override
  Future<List<VideoFrameHash>?> hashVideo({
    required String mediaId,
    required String path,
    required int size,
    required DateTime lastModified,
    String? bookmarkData,
    DuplicateScanCancellation? cancellation,
  }) async {
    return _hashVideo(
      mediaId: mediaId,
      path: path,
      size: size,
      lastModified: lastModified,
      bookmarkData: bookmarkData,
      cancellation: cancellation,
    );
  }

  @override
  Future<List<VideoFrameHash>?> hashVideoWithProgress({
    required String mediaId,
    required String path,
    required int size,
    required DateTime lastModified,
    String? bookmarkData,
    DuplicateScanCancellation? cancellation,
    required VideoPreparationProgressCallback onProgress,
  }) {
    return _hashVideo(
      mediaId: mediaId,
      path: path,
      size: size,
      lastModified: lastModified,
      bookmarkData: bookmarkData,
      cancellation: cancellation,
      onProgress: onProgress,
    );
  }

  Future<List<VideoFrameHash>?> _hashVideo({
    required String mediaId,
    required String path,
    required int size,
    required DateTime lastModified,
    String? bookmarkData,
    DuplicateScanCancellation? cancellation,
    VideoPreparationProgressCallback? onProgress,
  }) async {
    final requestId = _uuid.v4();
    final removeCancellationListener = cancellation?.addListener(
      () => _generator.cancel(requestId),
    );
    try {
      final progressGenerator =
          _generator is VideoFrameGeneratorPreparationProgressSource
          ? _generator as VideoFrameGeneratorPreparationProgressSource
          : null;
      final List<NativeVideoFrame> frames;
      if (progressGenerator != null && onProgress != null) {
        // The native adapter listens before invoking AVFoundation. Its
        // opening/decoding events therefore describe the actual in-flight
        // operation rather than a callback emitted after frame extraction.
        frames = await progressGenerator.generateWithProgress(
          requestId: requestId,
          path: path,
          positionPercents: videoFrameSamplePercents,
          maximumPixelSize: ThumbnailSize.medium.maxPixelSize,
          bookmarkData: bookmarkData,
          onProgress: onProgress,
        );
      } else {
        // Keep progress useful for legacy generators and test fakes that do
        // not implement the optional native event capability.
        onProgress?.call(
          VideoPreparationProgress(
            requestId: requestId,
            stage: VideoPreparationStage.opening,
          ),
        );
        frames = await _generator.generate(
          requestId: requestId,
          path: path,
          positionPercents: videoFrameSamplePercents,
          maximumPixelSize: ThumbnailSize.medium.maxPixelSize,
          bookmarkData: bookmarkData,
        );
        onProgress?.call(
          VideoPreparationProgress(
            requestId: requestId,
            stage: VideoPreparationStage.decoding,
          ),
        );
      }
      if (cancellation?.isCancelled ?? false) {
        return null;
      }
      if (frames.length != videoFrameSamplePercents.length ||
          frames.map((frame) => frame.positionPercent).toSet().length !=
              videoFrameSamplePercents.length ||
          !frames.every(
            (frame) => videoFrameSamplePercents.contains(frame.positionPercent),
          )) {
        final lastFrame = frames.isEmpty ? null : frames.last;
        throw VideoPreparationException(
          message:
              'The video returned an incomplete set of representative frames.',
          stage: VideoPreparationStage.decoding,
          frameCount: frames.length,
          lastTimestamp: lastFrame?.timestamp,
          details: <String, Object?>{
            'expectedPositionPercents': videoFrameSamplePercents,
            'receivedPositionPercents': frames
                .map((frame) => frame.positionPercent)
                .toList(growable: false),
          },
        );
      }
      final fingerprint = videoFrameLookupFingerprint(
        size: size,
        lastModified: lastModified,
      );
      final hashes = <VideoFrameHash>[];
      onProgress?.call(
        VideoPreparationProgress(
          requestId: requestId,
          stage: VideoPreparationStage.descriptorGeneration,
          currentItemProcessed: 0,
          currentItemTotal: frames.length,
        ),
      );
      for (final frame in frames) {
        if (cancellation?.isCancelled ?? false) {
          return null;
        }
        final result = await _perceptualHasher.hashBytes(frame.bytes);
        if (result == null) {
          throw VideoPreparationException(
            message:
                'Could not generate a perceptual descriptor for a decoded video frame.',
            stage: VideoPreparationStage.descriptorGeneration,
            frameCount: hashes.length,
            lastTimestamp: frame.timestamp,
            details: <String, Object?>{
              'positionPercent': frame.positionPercent,
            },
          );
        }
        hashes.add(
          VideoFrameHash(
            mediaId: mediaId,
            positionPercent: frame.positionPercent,
            timestamp: frame.timestamp,
            hash: result.hash,
            width: result.width,
            height: result.height,
            fingerprint: fingerprint,
          ),
        );
      }
      hashes.sort(
        (first, second) =>
            first.positionPercent.compareTo(second.positionPercent),
      );
      return List<VideoFrameHash>.unmodifiable(hashes);
    } on ThumbnailCancelledException {
      return null;
    } finally {
      removeCancellationListener?.call();
    }
  }
}
