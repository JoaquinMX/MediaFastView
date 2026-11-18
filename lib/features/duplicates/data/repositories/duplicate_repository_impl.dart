import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import '../../../../core/models/media_lookup_mode.dart';
import '../../../../core/models/video_frame_lookup_precision.dart';
import '../../../media_library/domain/entities/media_entity.dart';
import '../../../media_library/domain/entities/directory_entity.dart';
import '../../../media_library/domain/repositories/directory_repository.dart';
import '../../../media_library/domain/repositories/media_repository.dart';
import '../../../../shared/utils/bookmark_resolver.dart';
import '../../domain/entities/duplicate_candidate.dart';
import '../../domain/entities/duplicate_group.dart';
import '../../domain/entities/duplicate_library_coverage.dart';
import '../../domain/entities/duplicate_scan_progress.dart';
import '../../domain/entities/duplicate_sensitivity.dart';
import '../../domain/entities/image_lookup_batch.dart';
import '../../domain/entities/image_lookup_match.dart';
import '../../domain/entities/image_lookup_progress.dart';
import '../../domain/entities/image_lookup_query.dart';
import '../../domain/entities/image_lookup_result.dart';
import '../../domain/entities/image_lookup_source.dart';
import '../../domain/entities/image_lookup_update.dart';
import '../../domain/entities/image_lookup_verification_summary.dart';
import '../../domain/entities/keeper_strategy.dart';
import '../../domain/entities/matched_video_frame.dart';
import '../../domain/entities/perceptual_hash.dart';
import '../../domain/entities/video_frame_hash.dart';
import '../../domain/entities/video_frame_index_coverage.dart';
import '../../domain/entities/maximum_video_frame_descriptor.dart';
import '../../domain/entities/video_frame_presentation_time.dart';
import '../../domain/entities/video_maximum_frame_index_chunk.dart';
import '../../domain/entities/video_maximum_frame_index_status.dart';
import '../../domain/entities/video_preparation_failure.dart';
import '../../domain/repositories/duplicate_repository.dart';
import '../data_sources/dismissed_group_data_source.dart';
import '../data_sources/perceptual_hash_data_source.dart';
import '../data_sources/video_frame_hash_data_source.dart';
import '../data_sources/video_maximum_frame_index_data_source.dart';
import '../isar/maximum_video_frame_descriptor_codec.dart';
import '../services/duplicate_clusterer.dart';
import '../services/hamming_hash_index.dart';
import '../services/perceptual_hasher.dart';
import '../services/video_thumbnail_hasher.dart';
import '../services/video_frame_hasher.dart';
import '../services/native_compact_descriptor_generator.dart';
import '../services/native_maximum_video_frame_indexer.dart';
import '../services/native_vision_frame_matcher.dart';
import '../services/preparation_failure_store.dart';
import '../services/video_preparation_progress.dart';

class DuplicateRepositoryImpl
    implements DuplicateRepository, IncrementalDuplicateRepository {
  DuplicateRepositoryImpl({
    required MediaRepository mediaRepository,
    required PerceptualHashDataSource hashDataSource,
    required DismissedGroupDataSource dismissedDataSource,
    DirectoryRepository? directoryRepository,
    VideoThumbnailHasher? videoThumbnailHasher,
    VideoFrameHashDataSource? videoFrameHashDataSource,
    VideoFrameHasher? videoFrameHasher,
    VideoMaximumFrameIndexDataSource? videoMaximumFrameIndexDataSource,
    MaximumVideoFrameIndexer? maximumVideoFrameIndexer,
    CompactImageDescriptorGenerator? compactDescriptorGenerator,
    VisionFrameMatcher? visionFrameMatcher,
    Future<bool> Function(List<MediaEntity> videos)?
    videoSourceSnapshotValidator,
    PreparationFailureStore? preparationFailureStore,
    String profileId = 'default',
    PerceptualHasher hasher = const PerceptualHasher(),
    DuplicateClusterer clusterer = const DuplicateClusterer(),
  }) : _mediaRepository = mediaRepository,
       _hashDataSource = hashDataSource,
       _dismissedDataSource = dismissedDataSource,
       _directoryRepository = directoryRepository,
       _videoThumbnailHasher = videoThumbnailHasher,
       _videoFrameHashDataSource = videoFrameHashDataSource,
       _videoFrameHasher = videoFrameHasher,
       _videoMaximumFrameIndexDataSource = videoMaximumFrameIndexDataSource,
       _maximumVideoFrameIndexer = maximumVideoFrameIndexer,
       _compactDescriptorGenerator = compactDescriptorGenerator,
       _visionFrameMatcher = visionFrameMatcher,
       _videoSourceSnapshotValidator = videoSourceSnapshotValidator,
       _preparationFailureStore = preparationFailureStore,
       _profileId = profileId,
       _hasher = hasher,
       _clusterer = clusterer;

  final MediaRepository _mediaRepository;
  final PerceptualHashDataSource _hashDataSource;
  final DismissedGroupDataSource _dismissedDataSource;
  final DirectoryRepository? _directoryRepository;
  final VideoThumbnailHasher? _videoThumbnailHasher;
  final VideoFrameHashDataSource? _videoFrameHashDataSource;
  final VideoFrameHasher? _videoFrameHasher;
  final VideoMaximumFrameIndexDataSource? _videoMaximumFrameIndexDataSource;
  final MaximumVideoFrameIndexer? _maximumVideoFrameIndexer;
  final CompactImageDescriptorGenerator? _compactDescriptorGenerator;
  final VisionFrameMatcher? _visionFrameMatcher;
  final Future<bool> Function(List<MediaEntity> videos)?
  _videoSourceSnapshotValidator;
  final PreparationFailureStore? _preparationFailureStore;
  final String _profileId;
  final PerceptualHasher _hasher;
  final DuplicateClusterer _clusterer;
  int _preparationOperation = 0;
  final Map<String, int> _maximumPreparationAttempts = <String, int>{};

  /// Versioned raw-score cache for sensitivity-only rematches.
  ///
  /// The repository is profile-scoped by the provider, and the signature also
  /// includes every indexed video marker. A rebuild or a profile replacement
  /// therefore cannot reuse scores from a different index generation.
  final Map<String, _MaximumQueryCache> _maximumQueryCache =
      <String, _MaximumQueryCache>{};

  /// Last exact-search lookup index over one ordered candidate snapshot.
  ///
  /// The index is a pure function of the ordered (id, path, type, hash,
  /// dimensions) snapshot, so retuning sensitivity re-queries without
  /// rebuilding; any library, hash, or ordering change misses and rebuilds.
  /// The snapshot is compared element-wise (exact), never via a lossy hash.
  _LookupIndexEntry? _lookupIndexCache;

  /// Raw cluster results for the default clusterer, keyed by threshold.
  ///
  /// Reused ONLY for an identical ordered candidate/hash snapshot: the cached
  /// values hold index positions, never candidates, so a hit still remaps
  /// onto the fresh candidate objects and reapplies the current keeper
  /// strategy and dismissal decisions. The map holds at most one snapshot
  /// with up to three thresholds (strict/balanced/loose share the snapshot),
  /// so sensitivity round trips and overlapping loads reuse instead of
  /// recomputing. Custom clusterers bypass this entirely and keep their
  /// exact call-through behavior.
  _GroupClusterCache? _groupClusterCache;

  static const int _maximumCandidatePolicyVersion = 1;
  static const int _maximumVerificationBatchSize = 8;
  static const int _maximumInitialVideoCount = 16;
  static int _nextMaximumPreparationAttempt = 0;

  _PreparationOperation _beginPreparationOperation() {
    final operation = _PreparationOperation(
      id: ++_preparationOperation,
      storeGeneration: _preparationFailureStore?.generationFor(_profileId),
    );
    return operation;
  }

  bool _isCurrentPreparationOperation(
    _PreparationOperation operation, {
    DuplicateScanCancellation? cancellation,
  }) {
    return (operation.isIndependent || operation.id == _preparationOperation) &&
        !(cancellation?.isCancelled ?? false);
  }

  @override
  Future<List<VideoPreparationFailure>> getVideoPreparationFailures({
    VideoPreparationPipeline? pipeline,
  }) async {
    final store = _preparationFailureStore;
    if (store == null) {
      return const <VideoPreparationFailure>[];
    }
    return store.getFailures(profileId: _profileId, pipeline: pipeline);
  }

  @override
  Future<void> clearVideoPreparationFailures({
    VideoPreparationPipeline? pipeline,
  }) async {
    final store = _preparationFailureStore;
    if (store == null) {
      return;
    }
    if (pipeline == null) {
      await store.clearProfile(_profileId);
      return;
    }
    if (pipeline == VideoPreparationPipeline.maximum) {
      await store.clearPipelineForAllProfiles(pipeline);
      return;
    }
    await store.clearPipeline(_profileId, pipeline);
  }

  /// How many hashed images to accumulate before flushing to the cache. Bounds
  /// memory and means a cancelled scan still banks the work it managed to do.
  static const int _persistBatchSize = 64;

  /// How often to surface progress and yield to the event loop. Emitting per
  /// image would flood the UI; never yielding on the cheap cache-reuse path
  /// would freeze the frame.
  static const int _emitEvery = 16;

  /// The active profile's images, from the persisted library index.
  ///
  /// Uses the media the app has already cached rather than re-walking disk: it is
  /// the app's own model of the library and keeps the scan bounded. Folders never
  /// browsed are therefore out of scope until they are indexed.
  Future<List<MediaEntity>> _libraryMedia(Set<MediaType> mediaTypes) async {
    final media = await _mediaRepository.getAllMedia();
    return media
        .where((item) => mediaTypes.contains(item.type))
        .toList(growable: false);
  }

  Future<List<MediaEntity>> _libraryImages() {
    return _libraryMedia(const <MediaType>{MediaType.image});
  }

  @override
  Stream<DuplicateScanProgress> hashLibrary({
    DuplicateScanCancellation? cancellation,
    Set<MediaType> mediaTypes = const <MediaType>{MediaType.image},
    bool retryFailed = false,
    bool trackVideoPreparation = false,
  }) {
    return _hashLibrary(
      cancellation: cancellation,
      mediaTypes: mediaTypes,
      retryFailed: retryFailed,
      trackVideoPreparation: trackVideoPreparation,
      incremental: false,
    );
  }

  @override
  Stream<DuplicateScanProgress> hashLibraryIncremental({
    DuplicateScanCancellation? cancellation,
    Set<MediaType> mediaTypes = const <MediaType>{MediaType.image},
    bool retryFailed = false,
    bool trackVideoPreparation = false,
  }) {
    return _hashLibrary(
      cancellation: cancellation,
      mediaTypes: mediaTypes,
      retryFailed: retryFailed,
      trackVideoPreparation: trackVideoPreparation,
      incremental: true,
    );
  }

  Stream<DuplicateScanProgress> _hashLibrary({
    DuplicateScanCancellation? cancellation,
    Set<MediaType> mediaTypes = const <MediaType>{MediaType.image},
    bool retryFailed = false,
    bool trackVideoPreparation = false,
    required bool incremental,
  }) async* {
    // A standalone duplicate scan has no preparation state to invalidate.
    // Keep the current operation token so it can coexist with background video
    // preparation on the same repository instance.
    final operation = trackVideoPreparation
        ? _beginPreparationOperation()
        : _PreparationOperation(
            id: _preparationOperation,
            isIndependent: true,
            storeGeneration: _preparationFailureStore?.generationFor(
              _profileId,
            ),
          );
    final media = await _libraryMedia(mediaTypes);
    if (!_isCurrentPreparationOperation(operation)) {
      return;
    }
    final total = media.length;
    if (total == 0) {
      yield const DuplicateScanProgress(
        processed: 0,
        total: 0,
        isComplete: true,
      );
      return;
    }

    final cached = await _hashDataSource.getByMediaIds(
      media.map((item) => item.id),
    );
    if (!_isCurrentPreparationOperation(operation)) {
      return;
    }
    final videoPipeline =
        trackVideoPreparation && mediaTypes.contains(MediaType.video)
        ? VideoPreparationPipeline.mediaMatches
        : null;
    if (videoPipeline != null) {
      await _pruneFailures(videoPipeline, media, operation: operation);
      if (!_isCurrentPreparationOperation(operation)) {
        return;
      }
    }
    final recordedFailures = videoPipeline == null
        ? <String, VideoPreparationFailure>{}
        : await _failureMap(videoPipeline);
    if (!_isCurrentPreparationOperation(operation)) {
      return;
    }
    final directories = mediaTypes.contains(MediaType.video)
        ? await _loadDirectories()
        : const <DirectoryEntity>[];
    if (!_isCurrentPreparationOperation(operation)) {
      return;
    }

    var processed = 0;
    var reused = 0;
    var failed = 0;
    var newFailureCount = 0;
    var previousFailureCount = 0;
    var excludedFailureCount = 0;
    final failures = <VideoPreparationFailure>[];
    final pending = <PerceptualHash>[];
    final successfullyPreparedVideoIds = <String>{};
    VideoPreparationOutcome? finalOutcome;

    for (var i = 0; i < media.length; i++) {
      if (!_isCurrentPreparationOperation(
        operation,
        cancellation: cancellation,
      )) {
        if (_isCurrentPreparationOperation(operation) &&
            (cancellation?.isCancelled ?? false)) {
          try {
            await _flush(pending, operation: operation);
          } catch (_) {
            if (!_isCurrentPreparationOperation(operation)) {
              return;
            }
          }
          if (!_isCurrentPreparationOperation(operation)) {
            return;
          }
          yield DuplicateScanProgress(
            processed: processed,
            total: total,
            reused: reused,
            failed: failed,
            isCancelled: true,
            outcome: const VideoPreparationCancelled(),
            pipeline: videoPipeline,
            failures: List<VideoPreparationFailure>.unmodifiable(failures),
            newFailureCount: newFailureCount,
            previousFailureCount: previousFailureCount,
            excludedFailureCount: excludedFailureCount,
            storageWarning: _storageWarning,
          );
        }
        return;
      }

      final item = media[i];
      final fingerprint = _fingerprint(item);
      final existing = cached[item.id];
      VideoPreparationOutcome? outcome;

      if (existing != null && existing.fingerprint == fingerprint) {
        reused++;
        if (videoPipeline != null && item.type == MediaType.video) {
          outcome = const VideoPreparationSucceeded();
        }
        if (videoPipeline != null && item.type == MediaType.video) {
          await _removeFailure(item, videoPipeline, operation: operation);
        }
      } else {
        final isVideo = videoPipeline != null && item.type == MediaType.video;
        final recorded = isVideo ? recordedFailures[item.id] : null;
        if (!retryFailed &&
            recorded != null &&
            recorded.sourceFingerprint == fingerprint) {
          failed++;
          excludedFailureCount++;
          failures.add(recorded.copyWith(previouslyFailed: true));
          outcome = VideoPreparationFailed(
            recorded.copyWith(previouslyFailed: true),
          );
        } else {
          if (isVideo) {
            yield DuplicateScanProgress(
              processed: processed,
              total: total,
              reused: reused,
              failed: failed,
              pipeline: videoPipeline,
              currentVideoId: item.id,
              currentVideoName: item.name,
              currentVideoPath: item.path,
              stage: VideoPreparationStage.opening,
              failures: List<VideoPreparationFailure>.unmodifiable(failures),
              newFailureCount: newFailureCount,
              previousFailureCount: previousFailureCount,
              excludedFailureCount: excludedFailureCount,
              storageWarning: _storageWarning,
            );
            yield DuplicateScanProgress(
              processed: processed,
              total: total,
              reused: reused,
              failed: failed,
              pipeline: videoPipeline,
              currentVideoId: item.id,
              currentVideoName: item.name,
              currentVideoPath: item.path,
              stage: VideoPreparationStage.decoding,
              failures: List<VideoPreparationFailure>.unmodifiable(failures),
              newFailureCount: newFailureCount,
              previousFailureCount: previousFailureCount,
              excludedFailureCount: excludedFailureCount,
              storageWarning: _storageWarning,
            );
          }
          ImageHashResult? result;
          Object? preparationError;
          if (item.type != MediaType.video) {
            // Image fast path: the root-isolate hasher needs no progress
            // forwarding. This avoids a StreamController, a then-closure, and
            // a stream drain per image while preserving the shared
            // error/cancellation/persistence semantics below.
            try {
              result = await _hasher.hashFile(item.path);
            } catch (error) {
              preparationError = error;
            }
          } else {
            try {
              final progressEvents =
                  StreamController<VideoPreparationProgress>();
              final resultFuture = _hashMedia(
                item,
                directories: directories,
                cancellation: cancellation,
                onProgress: progressEvents.add,
              );
              resultFuture.then<void>(
                (_) => progressEvents.close(),
                onError: (Object error, StackTrace stackTrace) {
                  progressEvents.addError(error, stackTrace);
                  return progressEvents.close();
                },
              );
              await for (final preparationProgress in progressEvents.stream) {
                if (!_isCurrentPreparationOperation(
                      operation,
                      cancellation: cancellation,
                    ) ||
                    !isVideo) {
                  continue;
                }
                yield DuplicateScanProgress(
                  processed: processed,
                  total: total,
                  reused: reused,
                  failed: failed,
                  pipeline: videoPipeline,
                  currentVideoId: item.id,
                  currentVideoName: item.name,
                  currentVideoPath: item.path,
                  stage: preparationProgress.stage,
                  currentItemProcessed:
                      preparationProgress.currentItemProcessed,
                  currentItemTotal: preparationProgress.currentItemTotal,
                  failures: List<VideoPreparationFailure>.unmodifiable(
                    failures,
                  ),
                  newFailureCount: newFailureCount,
                  previousFailureCount: previousFailureCount,
                  excludedFailureCount: excludedFailureCount,
                  storageWarning: _storageWarning,
                );
              }
              result = await resultFuture;
              await progressEvents.close();
            } catch (error) {
              preparationError = error;
            }
          }
          if (!_isCurrentPreparationOperation(
            operation,
            cancellation: cancellation,
          )) {
            if (_isCurrentPreparationOperation(operation) &&
                (cancellation?.isCancelled ?? false)) {
              try {
                await _flush(pending, operation: operation);
              } catch (_) {
                if (!_isCurrentPreparationOperation(operation)) {
                  return;
                }
              }
              if (!_isCurrentPreparationOperation(operation)) {
                return;
              }
              yield DuplicateScanProgress(
                processed: processed,
                total: total,
                reused: reused,
                failed: failed,
                isCancelled: true,
                outcome: const VideoPreparationCancelled(),
                pipeline: videoPipeline,
                failures: List<VideoPreparationFailure>.unmodifiable(failures),
                newFailureCount: newFailureCount,
                previousFailureCount: previousFailureCount,
                excludedFailureCount: excludedFailureCount,
                storageWarning: _storageWarning,
              );
            }
            return;
          }
          if (result == null) {
            failed++;
            if (isVideo) {
              final failure = preparationError == null
                  ? _nullResultFailure(
                      video: item,
                      pipeline: videoPipeline,
                      stage: VideoPreparationStage.decoding,
                      fingerprint: fingerprint,
                      previouslyFailed:
                          recorded?.sourceFingerprint == fingerprint,
                    )
                  : VideoPreparationFailure.fromError(
                      video: item,
                      pipeline: videoPipeline,
                      stage: VideoPreparationStage.decoding,
                      sourceFingerprint: fingerprint,
                      error: preparationError,
                      previouslyFailed:
                          recorded?.sourceFingerprint == fingerprint,
                    );
              failures.add(failure);
              if (failure.previouslyFailed) {
                previousFailureCount++;
              } else {
                newFailureCount++;
              }
              await _persistFailure(
                failure,
                operation: operation,
                cancellation: cancellation,
              );
              outcome = VideoPreparationFailed(failure);
            }
          } else {
            pending.add(
              PerceptualHash(
                mediaId: item.id,
                hash: result.hash,
                width: result.width,
                height: result.height,
                fingerprint: fingerprint,
              ),
            );
            if (incremental || pending.length >= _persistBatchSize) {
              if (isVideo) {
                yield DuplicateScanProgress(
                  processed: processed,
                  total: total,
                  reused: reused,
                  failed: failed,
                  pipeline: videoPipeline,
                  currentVideoId: item.id,
                  currentVideoName: item.name,
                  currentVideoPath: item.path,
                  stage: VideoPreparationStage.chunkPersistence,
                  failures: List<VideoPreparationFailure>.unmodifiable(
                    failures,
                  ),
                  newFailureCount: newFailureCount,
                  previousFailureCount: previousFailureCount,
                  excludedFailureCount: excludedFailureCount,
                  storageWarning: _storageWarning,
                );
              }
              try {
                await _flush(pending, operation: operation);
              } catch (error) {
                if (!_isCurrentPreparationOperation(operation)) {
                  return;
                }
                if (cancellation?.isCancelled ?? false) {
                  yield DuplicateScanProgress(
                    processed: processed,
                    total: total,
                    reused: reused,
                    failed: failed,
                    isCancelled: true,
                    outcome: const VideoPreparationCancelled(),
                    pipeline: videoPipeline,
                    failures: List<VideoPreparationFailure>.unmodifiable(
                      failures,
                    ),
                    newFailureCount: newFailureCount,
                    previousFailureCount: previousFailureCount,
                    excludedFailureCount: excludedFailureCount,
                    storageWarning: _storageWarning,
                  );
                  return;
                }
                if (isVideo) {
                  await _persistFailure(
                    VideoPreparationFailure.fromError(
                      video: item,
                      pipeline: videoPipeline,
                      stage: VideoPreparationStage.chunkPersistence,
                      sourceFingerprint: fingerprint,
                      error: error,
                    ),
                    operation: operation,
                    cancellation: cancellation,
                  );
                }
                if (!_isCurrentPreparationOperation(operation)) {
                  return;
                }
                if (cancellation?.isCancelled ?? false) {
                  yield DuplicateScanProgress(
                    processed: processed,
                    total: total,
                    reused: reused,
                    failed: failed,
                    isCancelled: true,
                    outcome: const VideoPreparationCancelled(),
                    pipeline: videoPipeline,
                    failures: List<VideoPreparationFailure>.unmodifiable(
                      failures,
                    ),
                    newFailureCount: newFailureCount,
                    previousFailureCount: previousFailureCount,
                    excludedFailureCount: excludedFailureCount,
                    storageWarning: _storageWarning,
                  );
                  return;
                }
                rethrow;
              }
              if (!_isCurrentPreparationOperation(operation)) {
                return;
              }
              if (cancellation?.isCancelled ?? false) {
                yield DuplicateScanProgress(
                  processed: processed,
                  total: total,
                  reused: reused,
                  failed: failed,
                  isCancelled: true,
                  outcome: const VideoPreparationCancelled(),
                  pipeline: videoPipeline,
                  failures: List<VideoPreparationFailure>.unmodifiable(
                    failures,
                  ),
                  newFailureCount: newFailureCount,
                  previousFailureCount: previousFailureCount,
                  excludedFailureCount: excludedFailureCount,
                  storageWarning: _storageWarning,
                );
                return;
              }
            }
            if (isVideo) {
              successfullyPreparedVideoIds.add(item.id);
              outcome = const VideoPreparationSucceeded();
            }
          }
        }
      }
      if (!_isCurrentPreparationOperation(operation)) {
        return;
      }
      if (cancellation?.isCancelled ?? false) {
        yield DuplicateScanProgress(
          processed: processed,
          total: total,
          reused: reused,
          failed: failed,
          isCancelled: true,
          outcome: const VideoPreparationCancelled(),
          pipeline: videoPipeline,
          failures: List<VideoPreparationFailure>.unmodifiable(failures),
          newFailureCount: newFailureCount,
          previousFailureCount: previousFailureCount,
          excludedFailureCount: excludedFailureCount,
          storageWarning: _storageWarning,
        );
        return;
      }
      processed++;

      final isLast = i == media.length - 1;
      if (incremental || processed % _emitEvery == 0 || isLast) {
        if (isLast) {
          finalOutcome = outcome;
        }
        yield DuplicateScanProgress(
          processed: processed,
          total: total,
          reused: reused,
          failed: failed,
          isComplete: false,
          pipeline: videoPipeline,
          failures: List<VideoPreparationFailure>.unmodifiable(failures),
          newFailureCount: newFailureCount,
          previousFailureCount: previousFailureCount,
          excludedFailureCount: excludedFailureCount,
          storageWarning: _storageWarning,
          outcome: outcome,
        );
        // Hand the frame back so the progress bar can paint and the decode does
        // not starve the UI.
        await Future<void>.delayed(Duration.zero);
      }
    }

    if (!_isCurrentPreparationOperation(operation)) {
      return;
    }
    if (cancellation?.isCancelled ?? false) {
      try {
        await _flush(pending, operation: operation);
      } catch (_) {
        if (!_isCurrentPreparationOperation(operation)) {
          return;
        }
      }
      if (!_isCurrentPreparationOperation(operation)) {
        return;
      }
      yield DuplicateScanProgress(
        processed: processed,
        total: total,
        reused: reused,
        failed: failed,
        isCancelled: true,
        outcome: const VideoPreparationCancelled(),
        pipeline: videoPipeline,
        failures: List<VideoPreparationFailure>.unmodifiable(failures),
        newFailureCount: newFailureCount,
        previousFailureCount: previousFailureCount,
        excludedFailureCount: excludedFailureCount,
        storageWarning: _storageWarning,
      );
      return;
    }
    if (pending.isNotEmpty) {
      MediaEntity? pendingVideo;
      if (videoPipeline != null) {
        for (final candidate in media) {
          if (candidate.type == MediaType.video &&
              pending.any((hash) => hash.mediaId == candidate.id)) {
            pendingVideo = candidate;
          }
        }
      }
      yield DuplicateScanProgress(
        processed: processed,
        total: total,
        reused: reused,
        failed: failed,
        pipeline: videoPipeline,
        currentVideoId: pendingVideo?.id,
        currentVideoName: pendingVideo?.name,
        currentVideoPath: pendingVideo?.path,
        stage: VideoPreparationStage.chunkPersistence,
        failures: List<VideoPreparationFailure>.unmodifiable(failures),
        newFailureCount: newFailureCount,
        previousFailureCount: previousFailureCount,
        excludedFailureCount: excludedFailureCount,
        storageWarning: _storageWarning,
      );
      try {
        await _flush(pending, operation: operation);
      } catch (error) {
        if (!_isCurrentPreparationOperation(operation)) {
          return;
        }
        if (cancellation?.isCancelled ?? false) {
          yield DuplicateScanProgress(
            processed: processed,
            total: total,
            reused: reused,
            failed: failed,
            isCancelled: true,
            outcome: const VideoPreparationCancelled(),
            pipeline: videoPipeline,
            failures: List<VideoPreparationFailure>.unmodifiable(failures),
            newFailureCount: newFailureCount,
            previousFailureCount: previousFailureCount,
            excludedFailureCount: excludedFailureCount,
            storageWarning: _storageWarning,
          );
          return;
        }
        if (pendingVideo != null && videoPipeline != null) {
          await _persistFailure(
            VideoPreparationFailure.fromError(
              video: pendingVideo,
              pipeline: videoPipeline,
              stage: VideoPreparationStage.chunkPersistence,
              sourceFingerprint: _fingerprint(pendingVideo),
              error: error,
            ),
            operation: operation,
            cancellation: cancellation,
          );
        }
        if (!_isCurrentPreparationOperation(operation)) {
          return;
        }
        if (cancellation?.isCancelled ?? false) {
          yield DuplicateScanProgress(
            processed: processed,
            total: total,
            reused: reused,
            failed: failed,
            isCancelled: true,
            outcome: const VideoPreparationCancelled(),
            pipeline: videoPipeline,
            failures: List<VideoPreparationFailure>.unmodifiable(failures),
            newFailureCount: newFailureCount,
            previousFailureCount: previousFailureCount,
            excludedFailureCount: excludedFailureCount,
            storageWarning: _storageWarning,
          );
          return;
        }
        rethrow;
      }
      if (!_isCurrentPreparationOperation(operation)) {
        return;
      }
      if (cancellation?.isCancelled ?? false) {
        yield DuplicateScanProgress(
          processed: processed,
          total: total,
          reused: reused,
          failed: failed,
          isCancelled: true,
          outcome: const VideoPreparationCancelled(),
          pipeline: videoPipeline,
          failures: List<VideoPreparationFailure>.unmodifiable(failures),
          newFailureCount: newFailureCount,
          previousFailureCount: previousFailureCount,
          excludedFailureCount: excludedFailureCount,
          storageWarning: _storageWarning,
        );
        return;
      }
    }
    if (videoPipeline != null) {
      for (final mediaId in successfullyPreparedVideoIds) {
        final video = media.firstWhere((item) => item.id == mediaId);
        await _removeFailure(video, videoPipeline, operation: operation);
      }
    }
    if (!_isCurrentPreparationOperation(operation)) {
      return;
    }
    if (cancellation?.isCancelled ?? false) {
      yield DuplicateScanProgress(
        processed: processed,
        total: total,
        reused: reused,
        failed: failed,
        isCancelled: true,
        outcome: const VideoPreparationCancelled(),
        pipeline: videoPipeline,
        failures: List<VideoPreparationFailure>.unmodifiable(failures),
        newFailureCount: newFailureCount,
        previousFailureCount: previousFailureCount,
        excludedFailureCount: excludedFailureCount,
        storageWarning: _storageWarning,
      );
      return;
    }
    yield DuplicateScanProgress(
      processed: processed,
      total: total,
      reused: reused,
      failed: failed,
      isComplete: true,
      pipeline: videoPipeline,
      failures: List<VideoPreparationFailure>.unmodifiable(failures),
      newFailureCount: newFailureCount,
      previousFailureCount: previousFailureCount,
      excludedFailureCount: excludedFailureCount,
      storageWarning: _storageWarning,
      outcome: finalOutcome,
    );
  }

  @override
  Future<DuplicateLibraryCoverage> getLibraryCoverage({
    Set<MediaType> mediaTypes = const <MediaType>{MediaType.image},
  }) async {
    final media = await _libraryMedia(mediaTypes);
    if (media.isEmpty) {
      return const DuplicateLibraryCoverage(totalImages: 0, readyImages: 0);
    }

    final cached = await _hashDataSource.getByMediaIds(
      media.map((item) => item.id),
    );
    var ready = 0;
    for (final item in media) {
      final hash = cached[item.id];
      if (hash != null && hash.fingerprint == _fingerprint(item)) {
        ready++;
        if (item.type == MediaType.video) {
          await _removeFailure(item, VideoPreparationPipeline.mediaMatches);
        }
      }
    }
    return DuplicateLibraryCoverage(
      totalImages: media.length,
      readyImages: ready,
    );
  }

  @override
  Future<VideoFrameIndexCoverage> getVideoFrameIndexCoverage({
    VideoFrameLookupPrecision lookupPrecision =
        VideoFrameLookupPrecision.standard,
  }) async {
    if (lookupPrecision == VideoFrameLookupPrecision.maximum) {
      return _getMaximumVideoFrameIndexCoverage();
    }
    final videos = await _libraryMedia(const <MediaType>{MediaType.video});
    if (videos.isEmpty) {
      return const VideoFrameIndexCoverage(totalVideos: 0, readyVideos: 0);
    }
    final cached = await _videoFrameHashDataSource?.getByMediaIds(
      videos.map((video) => video.id),
    );
    var ready = 0;
    for (final video in videos) {
      if (_hasCurrentVideoFrames(video, cached?[video.id])) {
        ready++;
        await _removeFailure(video, VideoPreparationPipeline.standard);
      }
    }
    return VideoFrameIndexCoverage(
      totalVideos: videos.length,
      readyVideos: ready,
    );
  }

  Future<VideoFrameIndexCoverage> _getMaximumVideoFrameIndexCoverage() async {
    final videos = await _libraryMedia(const <MediaType>{MediaType.video});
    final dataSource = _videoMaximumFrameIndexDataSource;
    if (videos.isEmpty) {
      return const VideoFrameIndexCoverage(
        totalVideos: 0,
        readyVideos: 0,
        precision: VideoFrameLookupPrecision.maximum,
      );
    }
    if (dataSource == null) {
      return VideoFrameIndexCoverage(
        totalVideos: videos.length,
        readyVideos: 0,
        precision: VideoFrameLookupPrecision.maximum,
      );
    }
    final statuses = await dataSource.getStatuses(
      videos.map((video) => video.id),
    );
    var ready = 0;
    var indexedFrames = 0;
    for (final video in videos) {
      final status = statuses[video.id];
      if (!await _hasReusableMaximumVideoIndex(dataSource, video, status)) {
        continue;
      }
      ready++;
      indexedFrames += status!.frameCount;
      await _removeFailure(video, VideoPreparationPipeline.maximum);
    }
    return VideoFrameIndexCoverage(
      totalVideos: videos.length,
      readyVideos: ready,
      precision: VideoFrameLookupPrecision.maximum,
      indexedFrameCount: indexedFrames,
    );
  }

  @override
  Stream<DuplicateScanProgress> hashVideoFrames({
    DuplicateScanCancellation? cancellation,
    VideoFrameLookupPrecision lookupPrecision =
        VideoFrameLookupPrecision.standard,
    bool retryFailed = false,
  }) async* {
    final operation = _beginPreparationOperation();
    if (lookupPrecision == VideoFrameLookupPrecision.maximum) {
      yield* _hashMaximumVideoFrames(
        cancellation: cancellation,
        retryFailed: retryFailed,
        operation: operation,
      );
      return;
    }
    final videos = await _libraryMedia(const <MediaType>{MediaType.video});
    if (!_isCurrentPreparationOperation(operation)) {
      return;
    }
    final total = videos.length;
    if (total == 0) {
      yield const DuplicateScanProgress(
        processed: 0,
        total: 0,
        isComplete: true,
      );
      return;
    }
    final cached = await _videoFrameHashDataSource?.getByMediaIds(
      videos.map((video) => video.id),
    );
    if (!_isCurrentPreparationOperation(operation)) {
      return;
    }
    const pipeline = VideoPreparationPipeline.standard;
    await _pruneFailures(pipeline, videos, operation: operation);
    if (!_isCurrentPreparationOperation(operation)) {
      return;
    }
    final recordedFailures = await _failureMap(pipeline);
    if (!_isCurrentPreparationOperation(operation)) {
      return;
    }
    final directories = await _loadDirectories();
    if (!_isCurrentPreparationOperation(operation)) {
      return;
    }
    var processed = 0;
    var reused = 0;
    var failed = 0;
    var newFailureCount = 0;
    var previousFailureCount = 0;
    var excludedFailureCount = 0;
    final failures = <VideoPreparationFailure>[];
    final pending = <String, List<VideoFrameHash>>{};
    final successfullyPreparedVideoIds = <String>{};
    VideoPreparationOutcome? finalOutcome;

    for (var index = 0; index < videos.length; index++) {
      if (!_isCurrentPreparationOperation(
        operation,
        cancellation: cancellation,
      )) {
        if (_isCurrentPreparationOperation(operation) &&
            (cancellation?.isCancelled ?? false)) {
          try {
            await _flushVideoFrames(pending, operation: operation);
          } catch (_) {
            if (!_isCurrentPreparationOperation(operation)) {
              return;
            }
          }
          if (!_isCurrentPreparationOperation(operation)) {
            return;
          }
          yield DuplicateScanProgress(
            processed: processed,
            total: total,
            reused: reused,
            failed: failed,
            isCancelled: true,
            outcome: const VideoPreparationCancelled(),
            pipeline: pipeline,
            failures: List<VideoPreparationFailure>.unmodifiable(failures),
            newFailureCount: newFailureCount,
            previousFailureCount: previousFailureCount,
            excludedFailureCount: excludedFailureCount,
            storageWarning: _storageWarning,
          );
        }
        return;
      }
      final video = videos[index];
      final fingerprint = _videoFingerprint(video, pipeline);
      VideoPreparationOutcome? outcome;
      if (_hasCurrentVideoFrames(video, cached?[video.id])) {
        reused++;
        outcome = const VideoPreparationSucceeded();
        await _removeFailure(video, pipeline, operation: operation);
      } else {
        final recorded = recordedFailures[video.id];
        if (!retryFailed &&
            recorded != null &&
            recorded.sourceFingerprint == fingerprint) {
          failed++;
          excludedFailureCount++;
          failures.add(recorded.copyWith(previouslyFailed: true));
          outcome = VideoPreparationFailed(
            recorded.copyWith(previouslyFailed: true),
          );
          if (!_isCurrentPreparationOperation(operation)) {
            return;
          }
          if (cancellation?.isCancelled ?? false) {
            yield DuplicateScanProgress(
              processed: processed,
              total: total,
              reused: reused,
              failed: failed,
              isCancelled: true,
              outcome: const VideoPreparationCancelled(),
              pipeline: pipeline,
              failures: List<VideoPreparationFailure>.unmodifiable(failures),
              newFailureCount: newFailureCount,
              previousFailureCount: previousFailureCount,
              excludedFailureCount: excludedFailureCount,
              storageWarning: _storageWarning,
            );
            return;
          }
          processed++;
          final isLast = index == videos.length - 1;
          if (processed % _emitEvery == 0 || isLast) {
            if (isLast) {
              finalOutcome = outcome;
            }
            yield DuplicateScanProgress(
              processed: processed,
              total: total,
              reused: reused,
              failed: failed,
              isComplete: false,
              pipeline: pipeline,
              failures: List<VideoPreparationFailure>.unmodifiable(failures),
              newFailureCount: newFailureCount,
              previousFailureCount: previousFailureCount,
              excludedFailureCount: excludedFailureCount,
              storageWarning: _storageWarning,
            );
            await Future<void>.delayed(Duration.zero);
          }
          continue;
        }
        yield DuplicateScanProgress(
          processed: processed,
          total: total,
          reused: reused,
          failed: failed,
          pipeline: pipeline,
          currentVideoId: video.id,
          currentVideoName: video.name,
          currentVideoPath: video.path,
          stage: VideoPreparationStage.opening,
          failures: List<VideoPreparationFailure>.unmodifiable(failures),
          newFailureCount: newFailureCount,
          previousFailureCount: previousFailureCount,
          excludedFailureCount: excludedFailureCount,
          storageWarning: _storageWarning,
        );
        yield DuplicateScanProgress(
          processed: processed,
          total: total,
          reused: reused,
          failed: failed,
          pipeline: pipeline,
          currentVideoId: video.id,
          currentVideoName: video.name,
          currentVideoPath: video.path,
          stage: VideoPreparationStage.decoding,
          failures: List<VideoPreparationFailure>.unmodifiable(failures),
          newFailureCount: newFailureCount,
          previousFailureCount: previousFailureCount,
          excludedFailureCount: excludedFailureCount,
          storageWarning: _storageWarning,
        );
        final bookmark =
            video.bookmarkData ??
            resolveBookmarkForPath(video.path, directories);
        List<VideoFrameHash>? hashes;
        Object? preparationError;
        try {
          final progressEvents = StreamController<VideoPreparationProgress>();
          final hashesFuture = _hashVideoFramesWithProgress(
            mediaId: video.id,
            path: video.path,
            size: video.size,
            lastModified: video.lastModified,
            bookmarkData: bookmark,
            cancellation: cancellation,
            onProgress: progressEvents.add,
          );
          hashesFuture.then<void>(
            (_) => progressEvents.close(),
            onError: (Object error, StackTrace stackTrace) {
              progressEvents.addError(error, stackTrace);
              return progressEvents.close();
            },
          );
          await for (final preparationProgress in progressEvents.stream) {
            if (!_isCurrentPreparationOperation(
              operation,
              cancellation: cancellation,
            )) {
              continue;
            }
            yield DuplicateScanProgress(
              processed: processed,
              total: total,
              reused: reused,
              failed: failed,
              pipeline: pipeline,
              currentVideoId: video.id,
              currentVideoName: video.name,
              currentVideoPath: video.path,
              stage: preparationProgress.stage,
              currentItemProcessed: preparationProgress.currentItemProcessed,
              currentItemTotal: preparationProgress.currentItemTotal,
              failures: List<VideoPreparationFailure>.unmodifiable(failures),
              newFailureCount: newFailureCount,
              previousFailureCount: previousFailureCount,
              excludedFailureCount: excludedFailureCount,
              storageWarning: _storageWarning,
            );
          }
          hashes = await hashesFuture;
          await progressEvents.close();
        } catch (error) {
          preparationError = error;
        }
        if (!_isCurrentPreparationOperation(
          operation,
          cancellation: cancellation,
        )) {
          if (_isCurrentPreparationOperation(operation) &&
              (cancellation?.isCancelled ?? false)) {
            try {
              await _flushVideoFrames(pending, operation: operation);
            } catch (_) {
              if (!_isCurrentPreparationOperation(operation)) {
                return;
              }
            }
            if (!_isCurrentPreparationOperation(operation)) {
              return;
            }
            yield DuplicateScanProgress(
              processed: processed,
              total: total,
              reused: reused,
              failed: failed,
              isCancelled: true,
              outcome: const VideoPreparationCancelled(),
              pipeline: pipeline,
              failures: List<VideoPreparationFailure>.unmodifiable(failures),
              newFailureCount: newFailureCount,
              previousFailureCount: previousFailureCount,
              excludedFailureCount: excludedFailureCount,
              storageWarning: _storageWarning,
            );
          }
          return;
        }
        if (hashes == null) {
          failed++;
          final failure = preparationError == null
              ? _nullResultFailure(
                  video: video,
                  pipeline: pipeline,
                  stage: VideoPreparationStage.decoding,
                  fingerprint: fingerprint,
                  previouslyFailed: recorded?.sourceFingerprint == fingerprint,
                )
              : VideoPreparationFailure.fromError(
                  video: video,
                  pipeline: pipeline,
                  stage: VideoPreparationStage.decoding,
                  sourceFingerprint: fingerprint,
                  error: preparationError,
                  previouslyFailed: recorded?.sourceFingerprint == fingerprint,
                );
          failures.add(failure);
          if (failure.previouslyFailed) {
            previousFailureCount++;
          } else {
            newFailureCount++;
          }
          await _persistFailure(
            failure,
            operation: operation,
            cancellation: cancellation,
          );
          outcome = VideoPreparationFailed(failure);
        } else {
          yield DuplicateScanProgress(
            processed: processed,
            total: total,
            reused: reused,
            failed: failed,
            pipeline: pipeline,
            currentVideoId: video.id,
            currentVideoName: video.name,
            currentVideoPath: video.path,
            stage: VideoPreparationStage.chunkPersistence,
            failures: List<VideoPreparationFailure>.unmodifiable(failures),
            newFailureCount: newFailureCount,
            previousFailureCount: previousFailureCount,
            excludedFailureCount: excludedFailureCount,
            storageWarning: _storageWarning,
          );
          pending[video.id] = hashes;
          if (pending.length >= _persistBatchSize) {
            try {
              await _flushVideoFrames(pending, operation: operation);
            } catch (error) {
              if (!_isCurrentPreparationOperation(operation)) {
                return;
              }
              if (cancellation?.isCancelled ?? false) {
                yield DuplicateScanProgress(
                  processed: processed,
                  total: total,
                  reused: reused,
                  failed: failed,
                  isCancelled: true,
                  outcome: const VideoPreparationCancelled(),
                  pipeline: pipeline,
                  failures: List<VideoPreparationFailure>.unmodifiable(
                    failures,
                  ),
                  newFailureCount: newFailureCount,
                  previousFailureCount: previousFailureCount,
                  excludedFailureCount: excludedFailureCount,
                  storageWarning: _storageWarning,
                );
                return;
              }
              await _persistFailure(
                VideoPreparationFailure.fromError(
                  video: video,
                  pipeline: pipeline,
                  stage: VideoPreparationStage.chunkPersistence,
                  sourceFingerprint: fingerprint,
                  error: error,
                ),
                operation: operation,
                cancellation: cancellation,
              );
              if (!_isCurrentPreparationOperation(operation)) {
                return;
              }
              if (cancellation?.isCancelled ?? false) {
                yield DuplicateScanProgress(
                  processed: processed,
                  total: total,
                  reused: reused,
                  failed: failed,
                  isCancelled: true,
                  outcome: const VideoPreparationCancelled(),
                  pipeline: pipeline,
                  failures: List<VideoPreparationFailure>.unmodifiable(
                    failures,
                  ),
                  newFailureCount: newFailureCount,
                  previousFailureCount: previousFailureCount,
                  excludedFailureCount: excludedFailureCount,
                  storageWarning: _storageWarning,
                );
                return;
              }
              rethrow;
            }
            if (!_isCurrentPreparationOperation(operation)) {
              return;
            }
            if (cancellation?.isCancelled ?? false) {
              yield DuplicateScanProgress(
                processed: processed,
                total: total,
                reused: reused,
                failed: failed,
                isCancelled: true,
                outcome: const VideoPreparationCancelled(),
                pipeline: pipeline,
                failures: List<VideoPreparationFailure>.unmodifiable(failures),
                newFailureCount: newFailureCount,
                previousFailureCount: previousFailureCount,
                excludedFailureCount: excludedFailureCount,
                storageWarning: _storageWarning,
              );
              return;
            }
          }
          successfullyPreparedVideoIds.add(video.id);
          outcome = const VideoPreparationSucceeded();
          yield DuplicateScanProgress(
            processed: processed,
            total: total,
            reused: reused,
            failed: failed,
            pipeline: pipeline,
            currentVideoId: video.id,
            currentVideoName: video.name,
            currentVideoPath: video.path,
            stage: VideoPreparationStage.finalValidation,
            failures: List<VideoPreparationFailure>.unmodifiable(failures),
            newFailureCount: newFailureCount,
            previousFailureCount: previousFailureCount,
            excludedFailureCount: excludedFailureCount,
            storageWarning: _storageWarning,
          );
        }
      }
      if (!_isCurrentPreparationOperation(operation)) {
        return;
      }
      if (cancellation?.isCancelled ?? false) {
        yield DuplicateScanProgress(
          processed: processed,
          total: total,
          reused: reused,
          failed: failed,
          isCancelled: true,
          outcome: const VideoPreparationCancelled(),
          pipeline: pipeline,
          failures: List<VideoPreparationFailure>.unmodifiable(failures),
          newFailureCount: newFailureCount,
          previousFailureCount: previousFailureCount,
          excludedFailureCount: excludedFailureCount,
          storageWarning: _storageWarning,
        );
        return;
      }
      processed++;
      final isLast = index == videos.length - 1;
      if (processed % _emitEvery == 0 || isLast) {
        if (isLast) {
          finalOutcome = outcome;
        }
        yield DuplicateScanProgress(
          processed: processed,
          total: total,
          reused: reused,
          failed: failed,
          isComplete: false,
          pipeline: pipeline,
          failures: List<VideoPreparationFailure>.unmodifiable(failures),
          newFailureCount: newFailureCount,
          previousFailureCount: previousFailureCount,
          excludedFailureCount: excludedFailureCount,
          storageWarning: _storageWarning,
          outcome: outcome,
        );
        await Future<void>.delayed(Duration.zero);
      }
    }
    if (!_isCurrentPreparationOperation(operation)) {
      return;
    }
    if (cancellation?.isCancelled ?? false) {
      try {
        await _flushVideoFrames(pending, operation: operation);
      } catch (_) {
        if (!_isCurrentPreparationOperation(operation)) {
          return;
        }
      }
      if (!_isCurrentPreparationOperation(operation)) {
        return;
      }
      yield DuplicateScanProgress(
        processed: processed,
        total: total,
        reused: reused,
        failed: failed,
        isCancelled: true,
        outcome: const VideoPreparationCancelled(),
        pipeline: pipeline,
        failures: List<VideoPreparationFailure>.unmodifiable(failures),
        newFailureCount: newFailureCount,
        previousFailureCount: previousFailureCount,
        excludedFailureCount: excludedFailureCount,
        storageWarning: _storageWarning,
      );
      return;
    }
    if (pending.isNotEmpty) {
      MediaEntity? pendingVideo;
      for (final candidate in videos) {
        if (pending.containsKey(candidate.id)) {
          pendingVideo = candidate;
        }
      }
      yield DuplicateScanProgress(
        processed: processed,
        total: total,
        reused: reused,
        failed: failed,
        pipeline: pipeline,
        currentVideoId: pendingVideo?.id,
        currentVideoName: pendingVideo?.name,
        currentVideoPath: pendingVideo?.path,
        stage: VideoPreparationStage.chunkPersistence,
        failures: List<VideoPreparationFailure>.unmodifiable(failures),
        newFailureCount: newFailureCount,
        previousFailureCount: previousFailureCount,
        excludedFailureCount: excludedFailureCount,
        storageWarning: _storageWarning,
      );
      try {
        await _flushVideoFrames(pending, operation: operation);
      } catch (error) {
        if (!_isCurrentPreparationOperation(operation)) {
          return;
        }
        if (cancellation?.isCancelled ?? false) {
          yield DuplicateScanProgress(
            processed: processed,
            total: total,
            reused: reused,
            failed: failed,
            isCancelled: true,
            outcome: const VideoPreparationCancelled(),
            pipeline: pipeline,
            failures: List<VideoPreparationFailure>.unmodifiable(failures),
            newFailureCount: newFailureCount,
            previousFailureCount: previousFailureCount,
            excludedFailureCount: excludedFailureCount,
            storageWarning: _storageWarning,
          );
          return;
        }
        if (pendingVideo != null) {
          await _persistFailure(
            VideoPreparationFailure.fromError(
              video: pendingVideo,
              pipeline: pipeline,
              stage: VideoPreparationStage.chunkPersistence,
              sourceFingerprint: _videoFingerprint(pendingVideo, pipeline),
              error: error,
            ),
            operation: operation,
            cancellation: cancellation,
          );
        }
        if (!_isCurrentPreparationOperation(operation)) {
          return;
        }
        if (cancellation?.isCancelled ?? false) {
          yield DuplicateScanProgress(
            processed: processed,
            total: total,
            reused: reused,
            failed: failed,
            isCancelled: true,
            outcome: const VideoPreparationCancelled(),
            pipeline: pipeline,
            failures: List<VideoPreparationFailure>.unmodifiable(failures),
            newFailureCount: newFailureCount,
            previousFailureCount: previousFailureCount,
            excludedFailureCount: excludedFailureCount,
            storageWarning: _storageWarning,
          );
          return;
        }
        rethrow;
      }
      if (!_isCurrentPreparationOperation(operation)) {
        return;
      }
      if (cancellation?.isCancelled ?? false) {
        yield DuplicateScanProgress(
          processed: processed,
          total: total,
          reused: reused,
          failed: failed,
          isCancelled: true,
          outcome: const VideoPreparationCancelled(),
          pipeline: pipeline,
          failures: List<VideoPreparationFailure>.unmodifiable(failures),
          newFailureCount: newFailureCount,
          previousFailureCount: previousFailureCount,
          excludedFailureCount: excludedFailureCount,
          storageWarning: _storageWarning,
        );
        return;
      }
    }
    for (final mediaId in successfullyPreparedVideoIds) {
      final video = videos.firstWhere((item) => item.id == mediaId);
      await _removeFailure(video, pipeline, operation: operation);
    }
    if (!_isCurrentPreparationOperation(operation)) {
      return;
    }
    if (cancellation?.isCancelled ?? false) {
      yield DuplicateScanProgress(
        processed: processed,
        total: total,
        reused: reused,
        failed: failed,
        isCancelled: true,
        outcome: const VideoPreparationCancelled(),
        pipeline: pipeline,
        failures: List<VideoPreparationFailure>.unmodifiable(failures),
        newFailureCount: newFailureCount,
        previousFailureCount: previousFailureCount,
        excludedFailureCount: excludedFailureCount,
        storageWarning: _storageWarning,
      );
      return;
    }
    yield DuplicateScanProgress(
      processed: processed,
      total: total,
      failed: failed,
      reused: reused,
      isComplete: true,
      pipeline: pipeline,
      failures: List<VideoPreparationFailure>.unmodifiable(failures),
      newFailureCount: newFailureCount,
      previousFailureCount: previousFailureCount,
      excludedFailureCount: excludedFailureCount,
      storageWarning: _storageWarning,
      outcome: finalOutcome,
    );
  }

  Stream<DuplicateScanProgress> _hashMaximumVideoFrames({
    DuplicateScanCancellation? cancellation,
    bool retryFailed = false,
    required _PreparationOperation operation,
  }) async* {
    final videos = await _libraryMedia(const <MediaType>{MediaType.video});
    if (!_isCurrentPreparationOperation(operation)) {
      return;
    }
    final dataSource = _videoMaximumFrameIndexDataSource;
    final indexer = _maximumVideoFrameIndexer;
    final total = videos.length;
    if (total == 0) {
      yield const DuplicateScanProgress(
        processed: 0,
        total: 0,
        isComplete: true,
      );
      return;
    }
    if (dataSource == null || indexer == null) {
      if (cancellation?.isCancelled ?? false) {
        yield DuplicateScanProgress(
          processed: 0,
          total: total,
          isCancelled: true,
          outcome: const VideoPreparationCancelled(),
          pipeline: VideoPreparationPipeline.maximum,
        );
        return;
      }
      yield DuplicateScanProgress(
        processed: 0,
        total: total,
        failed: total,
        isComplete: true,
        pipeline: VideoPreparationPipeline.maximum,
      );
      return;
    }

    final directories = await _loadDirectories();
    if (!_isCurrentPreparationOperation(operation)) {
      return;
    }
    final GenerationAwareVideoMaximumFrameIndexDataSource? generationAware =
        dataSource is GenerationAwareVideoMaximumFrameIndexDataSource
        ? dataSource as GenerationAwareVideoMaximumFrameIndexDataSource
        : null;
    final AttemptAwareVideoMaximumFrameIndexDataSource? attemptAware =
        dataSource is AttemptAwareVideoMaximumFrameIndexDataSource
        ? dataSource as AttemptAwareVideoMaximumFrameIndexDataSource
        : null;
    var processed = 0;
    var reused = 0;
    var failed = 0;
    var newFailureCount = 0;
    var previousFailureCount = 0;
    var excludedFailureCount = 0;
    final failures = <VideoPreparationFailure>[];
    VideoPreparationOutcome? finalOutcome;
    await _pruneFailures(
      VideoPreparationPipeline.maximum,
      videos,
      operation: operation,
    );
    final recordedFailures = await _failureMap(
      VideoPreparationPipeline.maximum,
    );
    if (!_isCurrentPreparationOperation(operation)) {
      return;
    }
    for (final video in videos) {
      if (!_isCurrentPreparationOperation(
        operation,
        cancellation: cancellation,
      )) {
        if (_isCurrentPreparationOperation(operation) &&
            (cancellation?.isCancelled ?? false)) {
          yield DuplicateScanProgress(
            processed: processed,
            total: total,
            reused: reused,
            failed: failed,
            isCancelled: true,
            outcome: const VideoPreparationCancelled(),
            pipeline: VideoPreparationPipeline.maximum,
            failures: List<VideoPreparationFailure>.unmodifiable(failures),
            newFailureCount: newFailureCount,
            previousFailureCount: previousFailureCount,
            excludedFailureCount: excludedFailureCount,
            storageWarning: _storageWarning,
          );
        }
        return;
      }
      if (cancellation?.isCancelled ?? false) {
        yield DuplicateScanProgress(
          processed: processed,
          total: total,
          reused: reused,
          failed: failed,
          isCancelled: true,
          outcome: const VideoPreparationCancelled(),
          pipeline: VideoPreparationPipeline.maximum,
          failures: List<VideoPreparationFailure>.unmodifiable(failures),
          newFailureCount: newFailureCount,
          previousFailureCount: previousFailureCount,
          excludedFailureCount: excludedFailureCount,
          storageWarning: _storageWarning,
        );
        return;
      }
      final fingerprint = _videoFingerprint(
        video,
        VideoPreparationPipeline.maximum,
      );
      VideoPreparationOutcome? outcome;
      final existing = (await dataSource.getStatuses(<String>[
        video.id,
      ]))[video.id];
      if (!_isCurrentPreparationOperation(
        operation,
        cancellation: cancellation,
      )) {
        return;
      }
      if (await _hasReusableMaximumVideoIndex(dataSource, video, existing)) {
        reused++;
        outcome = const VideoPreparationSucceeded();
        await _removeFailure(
          video,
          VideoPreparationPipeline.maximum,
          operation: operation,
        );
        if (!_isCurrentPreparationOperation(operation)) {
          return;
        }
        if (cancellation?.isCancelled ?? false) {
          yield DuplicateScanProgress(
            processed: processed,
            total: total,
            reused: reused,
            failed: failed,
            isCancelled: true,
            outcome: const VideoPreparationCancelled(),
            pipeline: VideoPreparationPipeline.maximum,
            failures: List<VideoPreparationFailure>.unmodifiable(failures),
            newFailureCount: newFailureCount,
            previousFailureCount: previousFailureCount,
            excludedFailureCount: excludedFailureCount,
            storageWarning: _storageWarning,
          );
          return;
        }
      } else {
        final recorded = recordedFailures[video.id];
        if (!retryFailed &&
            recorded != null &&
            recorded.sourceFingerprint == fingerprint) {
          failed++;
          excludedFailureCount++;
          final excluded = recorded.copyWith(previouslyFailed: true);
          failures.add(excluded);
          outcome = VideoPreparationFailed(excluded);
          if (!_isCurrentPreparationOperation(operation)) {
            return;
          }
          if (cancellation?.isCancelled ?? false) {
            yield DuplicateScanProgress(
              processed: processed,
              total: total,
              reused: reused,
              failed: failed,
              isCancelled: true,
              outcome: const VideoPreparationCancelled(),
              pipeline: VideoPreparationPipeline.maximum,
              failures: List<VideoPreparationFailure>.unmodifiable(failures),
              newFailureCount: newFailureCount,
              previousFailureCount: previousFailureCount,
              excludedFailureCount: excludedFailureCount,
              storageWarning: _storageWarning,
            );
            return;
          }
          processed++;
          if (processed == total) {
            finalOutcome = outcome;
          }
          yield DuplicateScanProgress(
            processed: processed,
            total: total,
            reused: reused,
            failed: failed,
            isComplete: false,
            pipeline: VideoPreparationPipeline.maximum,
            failures: List<VideoPreparationFailure>.unmodifiable(failures),
            newFailureCount: newFailureCount,
            previousFailureCount: previousFailureCount,
            excludedFailureCount: excludedFailureCount,
            storageWarning: _storageWarning,
            outcome: outcome,
          );
          await Future<void>.delayed(Duration.zero);
          continue;
        }
        final generation = generationAware?.generation;
        yield DuplicateScanProgress(
          processed: processed,
          total: total,
          reused: reused,
          failed: failed,
          pipeline: VideoPreparationPipeline.maximum,
          currentVideoId: video.id,
          currentVideoName: video.name,
          currentVideoPath: video.path,
          stage: VideoPreparationStage.opening,
          failures: List<VideoPreparationFailure>.unmodifiable(failures),
          newFailureCount: newFailureCount,
          previousFailureCount: previousFailureCount,
          excludedFailureCount: excludedFailureCount,
          storageWarning: _storageWarning,
        );
        var indexed = false;
        _MaximumIndexEvent? failureEvent;
        final attempt = ++_nextMaximumPreparationAttempt;
        _maximumPreparationAttempts[video.id] = attempt;
        await for (final event in _indexMaximumVideo(
          video,
          directories: directories,
          dataSource: dataSource,
          indexer: indexer,
          cancellation: cancellation,
          generation: generation,
          operation: operation,
          attempt: attempt,
        )) {
          failureEvent = event;
          if (event.isComplete) {
            indexed = event.succeeded;
          } else {
            yield DuplicateScanProgress(
              processed: processed,
              total: total,
              reused: reused,
              failed: failed,
              currentItemProcessed: event.frameCount,
              currentItemTotal: event.totalFrameCount,
              pipeline: VideoPreparationPipeline.maximum,
              currentVideoId: video.id,
              currentVideoName: video.name,
              currentVideoPath: video.path,
              stage: event.stage ?? VideoPreparationStage.decoding,
              failures: List<VideoPreparationFailure>.unmodifiable(failures),
              newFailureCount: newFailureCount,
              previousFailureCount: previousFailureCount,
              excludedFailureCount: excludedFailureCount,
              storageWarning: _storageWarning,
            );
          }
        }
        if (failureEvent?.operationError case final operationError?) {
          if (!_isCurrentPreparationOperation(operation)) {
            return;
          }
          if (cancellation?.isCancelled ?? false) {
            yield DuplicateScanProgress(
              processed: processed,
              total: total,
              reused: reused,
              failed: failed,
              isCancelled: true,
              outcome: const VideoPreparationCancelled(),
              pipeline: VideoPreparationPipeline.maximum,
              failures: List<VideoPreparationFailure>.unmodifiable(failures),
              newFailureCount: newFailureCount,
              previousFailureCount: previousFailureCount,
              excludedFailureCount: excludedFailureCount,
              storageWarning: _storageWarning,
            );
            return;
          }
          final failure = failureEvent?.failure;
          if (failure != null &&
              _isCurrentPreparationOperation(
                operation,
                cancellation: cancellation,
              ) &&
              !(cancellation?.isCancelled ?? false)) {
            // A persistence error aborts this pass, but its diagnostic must
            // reach the profile-local store before the exception escapes.
            await _persistFailure(
              failure,
              operation: operation,
              cancellation: cancellation,
            );
            if (!_isCurrentPreparationOperation(operation)) {
              return;
            }
            if (cancellation?.isCancelled ?? false) {
              yield DuplicateScanProgress(
                processed: processed,
                total: total,
                reused: reused,
                failed: failed,
                isCancelled: true,
                outcome: const VideoPreparationCancelled(),
                pipeline: VideoPreparationPipeline.maximum,
                failures: List<VideoPreparationFailure>.unmodifiable(failures),
                newFailureCount: newFailureCount,
                previousFailureCount: previousFailureCount,
                excludedFailureCount: excludedFailureCount,
                storageWarning: _storageWarning,
              );
              return;
            }
          }
          if (failure != null) {
            yield DuplicateScanProgress(
              processed: processed,
              total: total,
              reused: reused,
              failed: failed + 1,
              pipeline: VideoPreparationPipeline.maximum,
              currentVideoId: video.id,
              currentVideoName: video.name,
              currentVideoPath: video.path,
              stage: failure.stage,
              failures: <VideoPreparationFailure>[...failures, failure],
              newFailureCount: newFailureCount,
              previousFailureCount: previousFailureCount,
              excludedFailureCount: excludedFailureCount,
              storageWarning: _storageWarning,
            );
          }
          throw operationError;
        }
        if (failureEvent?.isStale ?? false) {
          yield DuplicateScanProgress(
            processed: processed,
            total: total,
            reused: reused,
            failed: failed,
            isCancelled: true,
            outcome: const VideoPreparationStale(),
            pipeline: VideoPreparationPipeline.maximum,
            failures: List<VideoPreparationFailure>.unmodifiable(failures),
            newFailureCount: newFailureCount,
            previousFailureCount: previousFailureCount,
            excludedFailureCount: excludedFailureCount,
            storageWarning: _storageWarning,
          );
          return;
        }
        if (!_isCurrentPreparationOperation(operation)) {
          return;
        }
        if (cancellation?.isCancelled ?? false) {
          yield DuplicateScanProgress(
            processed: processed,
            total: total,
            reused: reused,
            failed: failed,
            isCancelled: true,
            outcome: const VideoPreparationCancelled(),
            pipeline: VideoPreparationPipeline.maximum,
            failures: List<VideoPreparationFailure>.unmodifiable(failures),
            newFailureCount: newFailureCount,
            previousFailureCount: previousFailureCount,
            excludedFailureCount: excludedFailureCount,
            storageWarning: _storageWarning,
          );
          return;
        }
        if (failureEvent == null &&
            attemptAware != null &&
            !attemptAware.isCurrentAttempt(video.id, attempt)) {
          yield DuplicateScanProgress(
            processed: processed,
            total: total,
            reused: reused,
            failed: failed,
            isCancelled: true,
            outcome: const VideoPreparationStale(),
            pipeline: VideoPreparationPipeline.maximum,
            failures: List<VideoPreparationFailure>.unmodifiable(failures),
            newFailureCount: newFailureCount,
            previousFailureCount: previousFailureCount,
            excludedFailureCount: excludedFailureCount,
            storageWarning: _storageWarning,
          );
          return;
        }
        if (!indexed) {
          if (generationAware != null &&
              generationAware.generation != generation) {
            yield DuplicateScanProgress(
              processed: processed,
              total: total,
              reused: reused,
              failed: failed,
              isCancelled: true,
              outcome: const VideoPreparationStale(),
              pipeline: VideoPreparationPipeline.maximum,
              failures: List<VideoPreparationFailure>.unmodifiable(failures),
              newFailureCount: newFailureCount,
              previousFailureCount: previousFailureCount,
              excludedFailureCount: excludedFailureCount,
              storageWarning: _storageWarning,
            );
            return;
          }
          failed++;
          if (!(cancellation?.isCancelled ?? false) &&
              (generationAware == null ||
                  generationAware.generation == generation)) {
            var failure =
                failureEvent?.failure ??
                _nullResultFailure(
                  video: video,
                  pipeline: VideoPreparationPipeline.maximum,
                  stage: VideoPreparationStage.finalValidation,
                  fingerprint: fingerprint,
                  previouslyFailed: recorded?.sourceFingerprint == fingerprint,
                );
            if (recorded?.sourceFingerprint == fingerprint) {
              failure = failure.copyWith(previouslyFailed: true);
            }
            failures.add(failure);
            if (failure.previouslyFailed) {
              previousFailureCount++;
            } else {
              newFailureCount++;
            }
            await _persistFailure(
              failure,
              operation: operation,
              cancellation: cancellation,
            );
            outcome = VideoPreparationFailed(failure);
          }
        }
        if (indexed) {
          outcome = const VideoPreparationSucceeded();
          await _removeFailure(
            video,
            VideoPreparationPipeline.maximum,
            operation: operation,
          );
        }
      }
      if (!_isCurrentPreparationOperation(operation)) {
        return;
      }
      if (cancellation?.isCancelled ?? false) {
        yield DuplicateScanProgress(
          processed: processed,
          total: total,
          reused: reused,
          failed: failed,
          isCancelled: true,
          outcome: const VideoPreparationCancelled(),
          pipeline: VideoPreparationPipeline.maximum,
          failures: List<VideoPreparationFailure>.unmodifiable(failures),
          newFailureCount: newFailureCount,
          previousFailureCount: previousFailureCount,
          excludedFailureCount: excludedFailureCount,
          storageWarning: _storageWarning,
        );
        return;
      }
      processed++;
      finalOutcome = outcome;
      yield DuplicateScanProgress(
        processed: processed,
        total: total,
        reused: reused,
        failed: failed,
        isComplete: false,
        pipeline: VideoPreparationPipeline.maximum,
        failures: List<VideoPreparationFailure>.unmodifiable(failures),
        newFailureCount: newFailureCount,
        previousFailureCount: previousFailureCount,
        excludedFailureCount: excludedFailureCount,
        storageWarning: _storageWarning,
        outcome: outcome,
      );
      await Future<void>.delayed(Duration.zero);
    }
    if (!_isCurrentPreparationOperation(operation)) {
      return;
    }
    if (cancellation?.isCancelled ?? false) {
      yield DuplicateScanProgress(
        processed: processed,
        total: total,
        reused: reused,
        failed: failed,
        isCancelled: true,
        outcome: const VideoPreparationCancelled(),
        pipeline: VideoPreparationPipeline.maximum,
        failures: List<VideoPreparationFailure>.unmodifiable(failures),
        newFailureCount: newFailureCount,
        previousFailureCount: previousFailureCount,
        excludedFailureCount: excludedFailureCount,
        storageWarning: _storageWarning,
      );
      return;
    }
    yield DuplicateScanProgress(
      processed: processed,
      total: total,
      reused: reused,
      failed: failed,
      isComplete: true,
      pipeline: VideoPreparationPipeline.maximum,
      failures: List<VideoPreparationFailure>.unmodifiable(failures),
      newFailureCount: newFailureCount,
      previousFailureCount: previousFailureCount,
      excludedFailureCount: excludedFailureCount,
      storageWarning: _storageWarning,
      outcome: finalOutcome,
    );
  }

  Future<bool> _beginMaximumIndex(
    VideoMaximumFrameIndexDataSource dataSource,
    VideoMaximumFrameIndexStatus status,
  ) async {
    await dataSource.begin(status);
    return true;
  }

  Future<bool> _putMaximumIndexChunk(
    VideoMaximumFrameIndexDataSource dataSource,
    VideoMaximumFrameIndexChunk chunk,
  ) async {
    await dataSource.putChunk(chunk);
    return true;
  }

  Future<bool> _completeMaximumIndex(
    VideoMaximumFrameIndexDataSource dataSource,
    VideoMaximumFrameIndexStatus status,
  ) async {
    await dataSource.complete(status);
    return true;
  }

  Stream<_MaximumIndexEvent> _indexMaximumVideo(
    MediaEntity video, {
    required List<DirectoryEntity> directories,
    required VideoMaximumFrameIndexDataSource dataSource,
    required MaximumVideoFrameIndexer indexer,
    required int? generation,
    required _PreparationOperation operation,
    required int attempt,
    DuplicateScanCancellation? cancellation,
  }) async* {
    final GenerationAwareVideoMaximumFrameIndexDataSource? generationAware =
        dataSource is GenerationAwareVideoMaximumFrameIndexDataSource
        ? dataSource as GenerationAwareVideoMaximumFrameIndexDataSource
        : null;
    final AttemptAwareVideoMaximumFrameIndexDataSource? attemptAware =
        dataSource is AttemptAwareVideoMaximumFrameIndexDataSource
        ? dataSource as AttemptAwareVideoMaximumFrameIndexDataSource
        : null;
    bool isCurrentGeneration() {
      return generationAware == null ||
          generationAware.generation == generation;
    }

    var beganAttempt = false;
    bool isCurrentAttempt() {
      return _maximumPreparationAttempts[video.id] == attempt &&
          (!beganAttempt ||
              attemptAware == null ||
              attemptAware.isCurrentAttempt(video.id, attempt));
    }

    Future<bool> deleteIfCurrentAttempt() async {
      if (!_isCurrentPreparationOperation(operation) ||
          !isCurrentGeneration() ||
          !isCurrentAttempt()) {
        return false;
      }
      if (attemptAware != null) {
        try {
          return await attemptAware.deleteIfCurrentAttempt(
            video.id,
            generation!,
            attempt,
          );
        } catch (_) {
          return false;
        }
      }
      try {
        await dataSource.delete(video.id);
        return true;
      } catch (_) {
        return false;
      }
    }

    if (!_isCurrentPreparationOperation(
          operation,
          cancellation: cancellation,
        ) ||
        !isCurrentGeneration() ||
        !isCurrentAttempt()) {
      yield const _MaximumIndexEvent.stale();
      return;
    }
    final fingerprint = maximumVideoFrameLookupFingerprint(
      size: video.size,
      lastModified: video.lastModified,
    );
    final building = VideoMaximumFrameIndexStatus(
      mediaId: video.id,
      fingerprint: fingerprint,
      sourceSize: video.size,
      sourceLastModified: video.lastModified,
      descriptorVersion: maximumVideoFrameDescriptorVersion,
      visionRevision: maximumVideoFrameVisionRevision,
      frameCount: 0,
      chunkCount: 0,
      state: MaximumVideoFrameIndexState.building,
      computedAt: DateTime.now(),
    );
    bool began;
    try {
      began = generationAware == null
          ? await _beginMaximumIndex(dataSource, building)
          : attemptAware != null
          ? await attemptAware.beginIfCurrentAttempt(
              building,
              generation!,
              attempt,
            )
          : await generationAware.beginIfCurrent(building, generation!);
    } catch (error) {
      yield _MaximumIndexEvent.failure(
        failure: VideoPreparationFailure.fromError(
          video: video,
          pipeline: VideoPreparationPipeline.maximum,
          stage: VideoPreparationStage.chunkPersistence,
          sourceFingerprint: fingerprint,
          error: error,
        ),
        operationError: error,
      );
      return;
    }
    if (!began ||
        !_isCurrentPreparationOperation(
          operation,
          cancellation: cancellation,
        ) ||
        !isCurrentGeneration() ||
        !isCurrentAttempt()) {
      yield const _MaximumIndexEvent.stale();
      return;
    }
    beganAttempt = true;
    final bookmark =
        resolveBookmarkForPath(video.path, directories) ?? video.bookmarkData;
    final requestId =
        'maximum-${video.id}-${DateTime.now().microsecondsSinceEpoch}';
    var frameCount = 0;
    var chunkCount = 0;
    var sawComplete = false;
    var currentStage = VideoPreparationStage.opening;
    final mergedEvents = StreamController<_MaximumNativeIndexEvent>();
    final nativeChunks =
        indexer is MaximumVideoFrameIndexerPreparationProgressSource
        ? (indexer as MaximumVideoFrameIndexerPreparationProgressSource)
              .indexWithProgress(
                requestId: requestId,
                path: video.path,
                bookmarkData: bookmark,
                cancellation: cancellation,
                onProgress: (progress) {
                  if (!mergedEvents.isClosed) {
                    mergedEvents.add(
                      _MaximumNativeIndexEvent.progress(progress),
                    );
                  }
                },
              )
        : indexer.index(
            requestId: requestId,
            path: video.path,
            bookmarkData: bookmark,
            cancellation: cancellation,
          );
    late final StreamSubscription<NativeMaximumVideoFrameChunk>
    nativeSubscription;
    nativeSubscription = nativeChunks.listen(
      (chunk) {
        // Read the next native chunk only after this chunk has been saved.
        nativeSubscription.pause();
        if (!mergedEvents.isClosed) {
          mergedEvents.add(_MaximumNativeIndexEvent.chunk(chunk));
        }
      },
      onError: (Object error, StackTrace stackTrace) {
        if (!mergedEvents.isClosed) {
          mergedEvents.addError(error, stackTrace);
          unawaited(mergedEvents.close());
        }
      },
      onDone: mergedEvents.close,
      cancelOnError: true,
    );
    try {
      await for (final event in mergedEvents.stream) {
        if (!_isCurrentPreparationOperation(
              operation,
              cancellation: cancellation,
            ) ||
            !isCurrentGeneration() ||
            !isCurrentAttempt()) {
          await deleteIfCurrentAttempt();
          yield const _MaximumIndexEvent.stale();
          return;
        }
        if (event.progress case final progress?) {
          currentStage = progress.stage;
          yield _MaximumIndexEvent.progress(
            progress.currentItemProcessed,
            stage: progress.stage,
            totalFrameCount: progress.currentItemTotal,
          );
          continue;
        }
        final nativeChunk = event.chunk!;
        currentStage = VideoPreparationStage.descriptorGeneration;
        final descriptors = nativeChunk.frames
            .map((frame) {
              final presentationTime = frame.presentationTime;
              if (presentationTime == null || presentationTime.timescale <= 0) {
                throw const FormatException(
                  'Maximum-precision frame is missing its exact timestamp',
                );
              }
              return MaximumVideoFrameDescriptor(
                mediaId: video.id,
                frameIndex: frame.frameIndex,
                timestamp: frame.timestamp,
                fullFrameHash: frame.fullFrameHash,
                centerCropHash: frame.centerCropHash,
                width: frame.width,
                height: frame.height,
                presentationTime: presentationTime,
              );
            })
            .toList(growable: false);
        if (descriptors.isNotEmpty) {
          final chunk = VideoMaximumFrameIndexChunk(
            mediaId: video.id,
            chunkIndex: chunkCount,
            fingerprint: fingerprint,
            descriptors: descriptors,
            computedAt: DateTime.now(),
          );
          currentStage = VideoPreparationStage.chunkPersistence;
          final persisted = generationAware == null
              ? await _putMaximumIndexChunk(dataSource, chunk)
              : attemptAware != null
              ? await attemptAware.putChunkIfCurrentAttempt(
                  chunk,
                  generation!,
                  attempt,
                )
              : await generationAware.putChunkIfCurrent(chunk, generation!);
          if (!persisted) {
            if (!_isCurrentPreparationOperation(
                  operation,
                  cancellation: cancellation,
                ) ||
                !isCurrentGeneration() ||
                !isCurrentAttempt()) {
              yield const _MaximumIndexEvent.stale();
              return;
            }
            yield _MaximumIndexEvent.failure(
              failure: VideoPreparationFailure.fromError(
                video: video,
                pipeline: VideoPreparationPipeline.maximum,
                stage: VideoPreparationStage.chunkPersistence,
                sourceFingerprint: fingerprint,
                error: const VideoPreparationException(
                  message: 'The index write was superseded by a newer scan.',
                ),
              ),
            );
            return;
          }
          frameCount += descriptors.length;
          chunkCount++;
          yield _MaximumIndexEvent.progress(
            frameCount,
            stage: VideoPreparationStage.chunkPersistence,
          );
        }
        if (nativeChunk.isComplete) {
          sawComplete = true;
          break;
        }
        currentStage = VideoPreparationStage.decoding;
        nativeSubscription.resume();
      }
      if (!_isCurrentPreparationOperation(
            operation,
            cancellation: cancellation,
          ) ||
          !isCurrentGeneration() ||
          !isCurrentAttempt() ||
          !sawComplete ||
          frameCount == 0) {
        await deleteIfCurrentAttempt();
        if ((cancellation?.isCancelled ?? false) ||
            !_isCurrentPreparationOperation(
              operation,
              cancellation: cancellation,
            ) ||
            !isCurrentGeneration() ||
            !isCurrentAttempt()) {
          yield const _MaximumIndexEvent.stale();
          return;
        }
        final reason = !sawComplete
            ? 'The native reader ended before completing the video index.'
            : 'The video produced no indexable frames.';
        yield _MaximumIndexEvent.failure(
          failure: VideoPreparationFailure.fromError(
            video: video,
            pipeline: VideoPreparationPipeline.maximum,
            stage: VideoPreparationStage.finalValidation,
            sourceFingerprint: fingerprint,
            error: VideoPreparationException(
              message: reason,
              frameCount: frameCount,
            ),
            frameCount: frameCount,
          ),
        );
        return;
      }
      if (!_isCurrentPreparationOperation(
            operation,
            cancellation: cancellation,
          ) ||
          !isCurrentGeneration() ||
          !isCurrentAttempt()) {
        yield const _MaximumIndexEvent.stale();
        return;
      }
      currentStage = VideoPreparationStage.finalValidation;
      yield _MaximumIndexEvent.progress(
        frameCount,
        stage: VideoPreparationStage.finalValidation,
      );
      final completed = building.copyWith(
        frameCount: frameCount,
        chunkCount: chunkCount,
        state: MaximumVideoFrameIndexState.complete,
      );
      final completedSuccessfully = generationAware == null
          ? await _completeMaximumIndex(dataSource, completed)
          : attemptAware != null
          ? await attemptAware.completeIfCurrentAttempt(
              completed,
              generation!,
              attempt,
            )
          : await generationAware.completeIfCurrent(completed, generation!);
      if (!completedSuccessfully) {
        if (!_isCurrentPreparationOperation(
              operation,
              cancellation: cancellation,
            ) ||
            !isCurrentGeneration() ||
            !isCurrentAttempt()) {
          yield const _MaximumIndexEvent.stale();
          return;
        }
        yield _MaximumIndexEvent.failure(
          failure: VideoPreparationFailure.fromError(
            video: video,
            pipeline: VideoPreparationPipeline.maximum,
            stage: VideoPreparationStage.finalValidation,
            sourceFingerprint: fingerprint,
            error: const VideoPreparationException(
              message: 'The completed index could not be saved.',
            ),
          ),
        );
        return;
      }
      if (!_isCurrentPreparationOperation(
            operation,
            cancellation: cancellation,
          ) ||
          !isCurrentGeneration() ||
          !isCurrentAttempt()) {
        yield const _MaximumIndexEvent.stale();
        return;
      }
      yield _MaximumIndexEvent.complete(frameCount);
    } on MaximumVideoFrameIndexCancelledException {
      if (_isCurrentPreparationOperation(operation) &&
          isCurrentGeneration() &&
          isCurrentAttempt()) {
        await deleteIfCurrentAttempt();
      }
      yield const _MaximumIndexEvent.failure();
    } catch (error) {
      if (!_isCurrentPreparationOperation(
            operation,
            cancellation: cancellation,
          ) ||
          !isCurrentGeneration() ||
          !isCurrentAttempt()) {
        yield const _MaximumIndexEvent.stale();
        return;
      }
      await deleteIfCurrentAttempt();
      yield _MaximumIndexEvent.failure(
        failure: VideoPreparationFailure.fromError(
          video: video,
          pipeline: VideoPreparationPipeline.maximum,
          stage: currentStage,
          sourceFingerprint: fingerprint,
          error: error,
          frameCount: frameCount,
        ),
        operationError:
            error is! MaximumVideoFrameIndexValidationException &&
                (currentStage == VideoPreparationStage.chunkPersistence ||
                    currentStage == VideoPreparationStage.finalValidation)
            ? error
            : null,
      );
    } finally {
      await nativeSubscription.cancel();
      await mergedEvents.close();
      if (!sawComplete || (cancellation?.isCancelled ?? false)) {
        try {
          await indexer.cancel(requestId);
        } catch (_) {
          // Native cleanup is best effort when the platform channel is gone.
        }
      }
    }
  }

  @override
  Future<ImageLookupBatch> findImageMatches({
    required List<ImageLookupSource> sources,
    required DuplicateSensitivity sensitivity,
    MediaLookupMode lookupMode = MediaLookupMode.mediaMatches,
    VideoFrameLookupPrecision lookupPrecision =
        VideoFrameLookupPrecision.standard,
    DuplicateScanCancellation? cancellation,
    void Function(ImageLookupProgress progress)? onProgress,
    void Function(ImageLookupUpdate update)? onUpdate,
  }) async {
    // A new search must never inherit authoritative scores from a previous
    // query set, even when a source path happens to be reused.
    _maximumQueryCache.clear();
    final queries = <ImageLookupQuery>[];
    final failedByPath = <String, ImageLookupResult>{};
    for (var index = 0; index < sources.length; index++) {
      if (cancellation?.isCancelled ?? false) {
        break;
      }
      final source = sources[index];
      if (lookupMode == MediaLookupMode.videoFromFrame &&
          source.mediaType != MediaType.image) {
        failedByPath[source.path] = ImageLookupResult(
          source: source,
          matches: const <ImageLookupMatch>[],
          errorMessage: 'Video-from-frame lookup requires an image query.',
        );
        onProgress?.call(
          ImageLookupProgress.preparingQueries(
            processed: index + 1,
            total: sources.length,
          ),
        );
        continue;
      }
      final hash = await _hashSource(source, cancellation: cancellation);
      if (cancellation?.isCancelled ?? false) {
        break;
      }
      if (hash == null) {
        failedByPath[source.path] = ImageLookupResult(
          source: source,
          matches: const <ImageLookupMatch>[],
          errorMessage: 'The image could not be read or decoded.',
        );
      } else {
        queries.add(
          ImageLookupQuery(
            source: source,
            hash: hash.hash,
            width: hash.width,
            height: hash.height,
          ),
        );
      }
      onProgress?.call(
        ImageLookupProgress.preparingQueries(
          processed: index + 1,
          total: sources.length,
        ),
      );
      await Future<void>.delayed(Duration.zero);
    }

    if (cancellation?.isCancelled ?? false) {
      return const ImageLookupBatch(
        results: <ImageLookupResult>[],
        searchedLibraryImages: 0,
      );
    }

    void emitUpdate(ImageLookupUpdate update) {
      if (failedByPath.isEmpty) {
        onUpdate?.call(update);
        return;
      }
      final matchedByPath = <String, ImageLookupResult>{
        for (final result in update.results) result.source.path: result,
      };
      final ordered = <ImageLookupResult>[
        for (final source in sources)
          if (failedByPath[source.path] case final failed?)
            failed
          else if (matchedByPath[source.path] case final matched?)
            matched,
      ];
      onUpdate?.call(
        ImageLookupUpdate(
          progress: update.progress,
          results: List<ImageLookupResult>.unmodifiable(ordered),
          verificationSummary: update.verificationSummary,
        ),
      );
    }

    final matched = await rematchImageQueries(
      queries: queries,
      sensitivity: sensitivity,
      lookupMode: lookupMode,
      lookupPrecision: lookupPrecision,
      cancellation: cancellation,
      onProgress: onProgress,
      onUpdate: emitUpdate,
    );
    final matchedByPath = <String, ImageLookupResult>{
      for (final result in matched.results) result.source.path: result,
    };
    final orderedResults = <ImageLookupResult>[
      for (final source in sources)
        if (failedByPath[source.path] case final failed?)
          failed
        else if (matchedByPath[source.path] case final matched?)
          matched,
    ];

    return ImageLookupBatch(
      results: List<ImageLookupResult>.unmodifiable(orderedResults),
      searchedLibraryImages: matched.searchedLibraryImages,
      verificationSummary: matched.verificationSummary,
    );
  }

  @override
  Future<ImageLookupBatch> rematchImageQueries({
    required List<ImageLookupQuery> queries,
    required DuplicateSensitivity sensitivity,
    MediaLookupMode lookupMode = MediaLookupMode.mediaMatches,
    VideoFrameLookupPrecision lookupPrecision =
        VideoFrameLookupPrecision.standard,
    DuplicateScanCancellation? cancellation,
    void Function(ImageLookupProgress progress)? onProgress,
    void Function(ImageLookupUpdate update)? onUpdate,
  }) async {
    if (lookupMode == MediaLookupMode.videoFromFrame) {
      return _rematchVideoFrames(
        queries: queries,
        sensitivity: sensitivity,
        cancellation: cancellation,
        onProgress: onProgress,
        onUpdate: onUpdate,
        lookupPrecision: lookupPrecision,
      );
    }
    final mediaTypes = queries.map((query) => query.source.mediaType).toSet();
    final candidates = await _loadLookupCandidates(mediaTypes);
    return _matchImageCandidates(
      queries: queries,
      candidates: candidates,
      threshold: sensitivity.threshold,
      cancellation: cancellation,
      onProgress: onProgress,
      onUpdate: onUpdate,
    );
  }

  /// Exact indexed search of [candidates] for [queries].
  ///
  /// One [HammingHashIndex] per media type answers every query with exactly
  /// the rows a brute-force scan finds (ascending input order, then
  /// re-sorted by distance and path), partitioned so an image query never
  /// sees video miniatures and vice versa. The index is rebuilt only when the
  /// ordered candidate snapshot changes, so retuning sensitivity re-queries
  /// without rebuilding. Each per-query slice is a bounded millisecond-scale
  /// probe followed by a yield, keeping large multi-query matching off the
  /// event loop in chunks instead of one blocking scan.
  ///
  /// Image-only progress overhead is terminal-only: one opening event, then
  /// one closing progress/update pair. A cancelled match stops early, emits
  /// nothing further, and returns only the queries completed before the
  /// cancel, so later results are never published after cancellation.
  Future<ImageLookupBatch> _matchImageCandidates({
    required List<ImageLookupQuery> queries,
    required List<DuplicateCandidate> candidates,
    required int threshold,
    DuplicateScanCancellation? cancellation,
    void Function(ImageLookupProgress progress)? onProgress,
    void Function(ImageLookupUpdate update)? onUpdate,
  }) async {
    final total = queries.length;
    onProgress?.call(
      ImageLookupProgress(
        stage: ImageLookupProgressStage.searchingIndexedMedia,
        processed: 0,
        total: total,
      ),
    );
    final index = _lookupIndexFor(candidates);
    final results = <ImageLookupResult>[];
    for (var queryIndex = 0; queryIndex < queries.length; queryIndex++) {
      if (cancellation?.isCancelled ?? false) {
        break;
      }
      final query = queries[queryIndex];
      results.add(
        ImageLookupResult(
          source: query.source,
          query: query,
          matches: index.matchesFor(query, threshold),
        ),
      );
      // Hand the frame back between queries so a large multi-query rematch
      // never holds the event loop; each per-query slice is bounded.
      await Future<void>.delayed(Duration.zero);
    }
    if (!(cancellation?.isCancelled ?? false)) {
      final progress = ImageLookupProgress(
        stage: ImageLookupProgressStage.searchingIndexedMedia,
        processed: results.length,
        total: total,
      );
      onProgress?.call(progress);
      onUpdate?.call(
        ImageLookupUpdate(
          progress: progress,
          results: List<ImageLookupResult>.unmodifiable(results),
          verificationSummary: const ImageLookupVerificationSummary(),
        ),
      );
    }
    return ImageLookupBatch(
      results: List<ImageLookupResult>.unmodifiable(results),
      searchedLibraryImages: candidates.length,
    );
  }

  /// Returns the cached per-type lookup index for this exact ordered
  /// candidate snapshot, rebuilding it when anything changed.
  ///
  /// The snapshot is compared element-wise (exact): order, identity, path,
  /// media type, hash, and dimensions all participate, so no lossy digest
  /// can alias two different libraries onto one index.
  _CandidateLookupIndex _lookupIndexFor(List<DuplicateCandidate> candidates) {
    final cached = _lookupIndexCache;
    if (cached != null && cached.key.matches(candidates)) {
      return cached.index.remapped(candidates);
    }
    final snapshot = _CandidateSnapshot.capture(candidates);
    final hashesByType = <String, List<int>>{};
    final positionsByType = <String, List<int>>{};
    for (var i = 0; i < candidates.length; i++) {
      final typeName = snapshot.typeNames[i];
      (hashesByType[typeName] ??= <int>[]).add(snapshot.hashes[i]);
      (positionsByType[typeName] ??= <int>[]).add(i);
    }
    final index = _CandidateLookupIndex(
      candidates,
      <String, _TypeLookupIndex>{
        for (final typeName in hashesByType.keys)
          typeName: _TypeLookupIndex(
            HammingHashIndex(hashesByType[typeName]!),
            List<int>.unmodifiable(positionsByType[typeName]!),
          ),
      },
    );
    _lookupIndexCache = _LookupIndexEntry(snapshot, index);
    return index;
  }

  Future<List<DuplicateCandidate>> _loadLookupCandidates(
    Set<MediaType> mediaTypes,
  ) async {
    final images = await _libraryMedia(mediaTypes);
    final cached = await _hashDataSource.getByMediaIds(
      images.map((image) => image.id),
    );
    final candidates = <DuplicateCandidate>[];
    for (final image in images) {
      final hash = cached[image.id];
      if (hash == null || hash.fingerprint != _fingerprint(image)) {
        continue;
      }
      candidates.add(
        DuplicateCandidate(
          media: image,
          width: hash.width,
          height: hash.height,
          hash: hash.hash,
        ),
      );
    }
    return candidates;
  }

  Future<ImageLookupBatch> _rematchVideoFrames({
    required List<ImageLookupQuery> queries,
    required DuplicateSensitivity sensitivity,
    required VideoFrameLookupPrecision lookupPrecision,
    DuplicateScanCancellation? cancellation,
    void Function(ImageLookupProgress progress)? onProgress,
    void Function(ImageLookupUpdate update)? onUpdate,
  }) async {
    if (lookupPrecision == VideoFrameLookupPrecision.maximum) {
      return _rematchMaximumVideoFrames(
        queries: queries,
        sensitivity: sensitivity,
        cancellation: cancellation,
        onProgress: onProgress,
        onUpdate: onUpdate,
      );
    }
    final videos = await _libraryMedia(const <MediaType>{MediaType.video});
    final cached = await _videoFrameHashDataSource?.getByMediaIds(
      videos.map((video) => video.id),
    );
    final readyVideos = <({MediaEntity video, List<VideoFrameHash> frames})>[
      for (final video in videos)
        if (_hasCurrentVideoFrames(video, cached?[video.id]))
          (video: video, frames: cached![video.id]!),
    ];
    final results = <ImageLookupResult>[];
    onProgress?.call(
      ImageLookupProgress(
        stage: ImageLookupProgressStage.searchingIndexedMedia,
        processed: 0,
        total: queries.length,
      ),
    );
    for (var index = 0; index < queries.length; index++) {
      if (cancellation?.isCancelled ?? false) {
        break;
      }
      final query = queries[index];
      final matches = <ImageLookupMatch>[];
      for (final readyVideo in readyVideos) {
        VideoFrameHash? bestFrame;
        var bestDistance = 65;
        for (final frame in readyVideo.frames) {
          final distance = hammingDistance(query.hash, frame.hash);
          if (distance < bestDistance ||
              (distance == bestDistance &&
                  (bestFrame == null ||
                      frame.timestamp < bestFrame.timestamp))) {
            bestFrame = frame;
            bestDistance = distance;
          }
        }
        if (bestFrame != null && bestDistance <= sensitivity.threshold) {
          matches.add(
            ImageLookupMatch(
              candidate: DuplicateCandidate(
                media: readyVideo.video,
                width: bestFrame.width,
                height: bestFrame.height,
                hash: bestFrame.hash,
              ),
              distance: bestDistance,
              matchedVideoFrame: MatchedVideoFrame(
                positionPercent: bestFrame.positionPercent,
                timestamp: bestFrame.timestamp,
              ),
            ),
          );
        }
      }
      matches.sort((first, second) {
        final byDistance = first.distance.compareTo(second.distance);
        if (byDistance != 0) {
          return byDistance;
        }
        return first.candidate.media.path.compareTo(
          second.candidate.media.path,
        );
      });
      results.add(
        ImageLookupResult(
          source: query.source,
          query: query,
          matches: List<ImageLookupMatch>.unmodifiable(matches),
        ),
      );
      onProgress?.call(
        ImageLookupProgress(
          stage: ImageLookupProgressStage.searchingIndexedMedia,
          processed: index + 1,
          total: queries.length,
        ),
      );
      onUpdate?.call(
        ImageLookupUpdate(
          progress: ImageLookupProgress(
            stage: ImageLookupProgressStage.searchingIndexedMedia,
            processed: index + 1,
            total: queries.length,
          ),
          results: List<ImageLookupResult>.unmodifiable(results),
          verificationSummary: ImageLookupVerificationSummary(
            eligibleVideoCount: readyVideos.length,
            verifiedVideoCount: readyVideos.length,
            candidatePolicyVersion: _maximumCandidatePolicyVersion,
          ),
        ),
      );
      await Future<void>.delayed(Duration.zero);
    }
    return ImageLookupBatch(
      results: List<ImageLookupResult>.unmodifiable(results),
      searchedLibraryImages: readyVideos.length,
    );
  }

  Future<ImageLookupBatch> _rematchMaximumVideoFrames({
    required List<ImageLookupQuery> queries,
    required DuplicateSensitivity sensitivity,
    DuplicateScanCancellation? cancellation,
    void Function(ImageLookupProgress progress)? onProgress,
    void Function(ImageLookupUpdate update)? onUpdate,
  }) async {
    final videos = await _libraryMedia(const <MediaType>{MediaType.video});
    final dataSource = _videoMaximumFrameIndexDataSource;
    if (dataSource == null) {
      return ImageLookupBatch(
        results: <ImageLookupResult>[
          for (final query in queries)
            ImageLookupResult(
              source: query.source,
              query: query,
              matches: const <ImageLookupMatch>[],
            ),
        ],
        searchedLibraryImages: 0,
      );
    }
    final statuses = await dataSource.getStatuses(
      videos.map((video) => video.id),
    );
    final readyVideos = <MediaEntity>[];
    for (final video in videos) {
      if (await _hasReusableMaximumVideoIndex(
        dataSource,
        video,
        statuses[video.id],
      )) {
        readyVideos.add(video);
      }
    }
    final cacheSignature = _maximumIndexSignature(
      videos: videos,
      statuses: statuses,
      generation: dataSource is GenerationAwareVideoMaximumFrameIndexDataSource
          ? (dataSource as GenerationAwareVideoMaximumFrameIndexDataSource)
                .generation
          : null,
    );
    // Check the in-memory signature first. A cold search has no reusable
    // entry, so it should not stat every eligible video merely to discover
    // that fact. Live source validation is required only for a cache hit.
    final cacheCandidate = _readMaximumCache(
      queries: queries,
      sensitivity: sensitivity,
      signature: cacheSignature,
      eligibleVideoCount: readyVideos.length,
    );
    final cached =
        cacheCandidate != null &&
            await _videoSourceSnapshotsMatch(readyVideos) &&
            await _querySourceSnapshotsMatch(queries)
        ? cacheCandidate
        : null;
    if (cached != null) {
      final progress = ImageLookupProgress(
        stage: ImageLookupProgressStage.verifyingVideoFrames,
        processed: readyVideos.length,
        total: readyVideos.length,
      );
      onProgress?.call(progress);
      onUpdate?.call(
        ImageLookupUpdate(
          progress: progress,
          results: cached.results,
          verificationSummary: cached.summary,
        ),
      );
      return ImageLookupBatch(
        results: cached.results,
        searchedLibraryImages: readyVideos.length,
        verificationSummary: cached.summary,
      );
    }
    final queryDescriptors = <NativeCompactImageDescriptor?>[];
    onProgress?.call(
      ImageLookupProgress(
        stage: ImageLookupProgressStage.preparingDescriptors,
        processed: 0,
        total: queries.length,
      ),
    );
    for (var queryIndex = 0; queryIndex < queries.length; queryIndex++) {
      if (cancellation?.isCancelled ?? false) {
        return ImageLookupBatch(
          results: const <ImageLookupResult>[],
          searchedLibraryImages: readyVideos.length,
        );
      }
      queryDescriptors.add(await _queryDescriptor(queries[queryIndex]));
      onProgress?.call(
        ImageLookupProgress(
          stage: ImageLookupProgressStage.preparingDescriptors,
          processed: queryIndex + 1,
          total: queries.length,
        ),
      );
    }

    // Every eligible video is scanned exactly once. Native verification starts
    // with one best window for the first 16 videos, then continues through
    // additional windows for every eligible video in bounded batches.
    final searchShortlists = <_MaximumSearchShortlist>[
      for (var index = 0; index < queries.length; index++)
        _MaximumSearchShortlist(),
    ];
    onProgress?.call(
      ImageLookupProgress(
        stage: ImageLookupProgressStage.scanningVideoFrames,
        processed: 0,
        total: readyVideos.length,
      ),
    );
    final directories = await _loadDirectories();
    var cancelled = false;
    var invalidIndexVideoCount = 0;
    for (var videoIndex = 0; videoIndex < readyVideos.length; videoIndex++) {
      if (cancellation?.isCancelled ?? false) {
        cancelled = true;
        break;
      }
      final video = readyVideos[videoIndex];
      final status = statuses[video.id]!;
      onProgress?.call(
        ImageLookupProgress(
          stage: ImageLookupProgressStage.scanningVideoFrames,
          processed: videoIndex,
          total: readyVideos.length,
          currentItemTotal: status.frameCount,
        ),
      );
      final scan = await _scanMaximumVideo(
        dataSource: dataSource,
        video: video,
        status: status,
        queryDescriptors: queryDescriptors,
        cancellation: cancellation,
        onProgress: (processed) {
          onProgress?.call(
            ImageLookupProgress(
              stage: ImageLookupProgressStage.scanningVideoFrames,
              processed: videoIndex,
              total: readyVideos.length,
              currentItemProcessed: processed,
              currentItemTotal: status.frameCount,
            ),
          );
        },
      );
      if (scan.cancelled) {
        cancelled = true;
        break;
      }
      if (!scan.isValid) {
        // A completion marker without exactly the recorded chunks is stale or
        // corrupt and must never be treated as searchable coverage.
        invalidIndexVideoCount++;
        continue;
      }

      for (var queryIndex = 0; queryIndex < queries.length; queryIndex++) {
        final shortlist = scan.shortlists[queryIndex];
        if (shortlist == null || shortlist.candidates.isEmpty) {
          continue;
        }
        searchShortlists[queryIndex].add(shortlist);
      }
      onProgress?.call(
        ImageLookupProgress(
          stage: ImageLookupProgressStage.scanningVideoFrames,
          processed: videoIndex + 1,
          total: readyVideos.length,
          currentItemProcessed: scan.frameCount,
          currentItemTotal: status.frameCount,
        ),
      );
    }

    if (cancelled) {
      return ImageLookupBatch(
        results: const <ImageLookupResult>[],
        searchedLibraryImages: readyVideos.length,
      );
    }

    final verifiedByQuery = <Map<String, ImageLookupMatch>>[
      for (var index = 0; index < queries.length; index++)
        <String, ImageLookupMatch>{},
    ];

    void mergeVerifiedMatches(
      int queryIndex,
      Map<String, ImageLookupMatch> incoming,
    ) {
      final target = verifiedByQuery[queryIndex];
      for (final entry in incoming.entries) {
        final previous = target[entry.key];
        if (previous == null ||
            _compareVisionMatches(entry.value, previous) < 0) {
          target[entry.key] = entry.value;
        }
      }
    }

    final initialShortlistsByQuery = <List<_MaximumFrameShortlist>>[
      for (var index = 0; index < searchShortlists.length; index++)
        <_MaximumFrameShortlist>[],
    ];
    final remainingShortlistsByQuery = <List<_MaximumFrameShortlist>>[
      for (var index = 0; index < searchShortlists.length; index++)
        <_MaximumFrameShortlist>[],
    ];
    for (
      var queryIndex = 0;
      queryIndex < searchShortlists.length;
      queryIndex++
    ) {
      final ranked = searchShortlists[queryIndex].shortlists;
      for (var rank = 0; rank < ranked.length; rank++) {
        final shortlist = ranked[rank];
        if (rank < _maximumInitialVideoCount) {
          initialShortlistsByQuery[queryIndex].add(
            shortlist.withCandidates(shortlist.candidates.take(1)),
          );
          if (shortlist.candidates.length > 1) {
            remainingShortlistsByQuery[queryIndex].add(
              shortlist.withCandidates(shortlist.candidates.skip(1)),
            );
          }
        } else {
          remainingShortlistsByQuery[queryIndex].add(shortlist);
        }
      }
    }

    List<String> verificationVideoOrder(
      List<List<_MaximumFrameShortlist>> shortlistsByQuery,
    ) {
      final result = <String>[];
      final seen = <String>{};
      final maximumShortlistCount = shortlistsByQuery.fold<int>(
        0,
        (maximum, shortlists) =>
            shortlists.length > maximum ? shortlists.length : maximum,
      );
      for (var rank = 0; rank < maximumShortlistCount; rank++) {
        for (final shortlists in shortlistsByQuery) {
          if (rank >= shortlists.length) {
            continue;
          }
          final videoId = shortlists[rank].video.id;
          if (seen.add(videoId)) {
            result.add(videoId);
          }
        }
      }
      return result;
    }

    final phases =
        <
          ({
            ImageLookupVerificationPhase phase,
            List<List<_MaximumFrameShortlist>> shortlistsByQuery,
            List<String> videoOrder,
          })
        >[
          (
            phase: ImageLookupVerificationPhase.initial,
            shortlistsByQuery: initialShortlistsByQuery,
            videoOrder: verificationVideoOrder(initialShortlistsByQuery),
          ),
          (
            phase: ImageLookupVerificationPhase.remaining,
            shortlistsByQuery: remainingShortlistsByQuery,
            videoOrder: verificationVideoOrder(remainingShortlistsByQuery),
          ),
        ];
    final verifiedVideoIds = <String>{};
    final failedVideoIds = <String>{};

    List<ImageLookupResult> buildVerificationResults() {
      final results = <ImageLookupResult>[];
      for (var index = 0; index < queries.length; index++) {
        final query = queries[index];
        final queryDescriptor = queryDescriptors[index];
        final matches =
            verifiedByQuery[index].values
                .where(
                  (match) =>
                      (match.visionDistance ?? double.infinity) <=
                      sensitivity.visionThreshold,
                )
                .toList(growable: false)
              ..sort(_compareVisionMatches);
        results.add(
          ImageLookupResult(
            source: query.source,
            query: query,
            matches: List<ImageLookupMatch>.unmodifiable(matches),
            errorMessage: queryDescriptor == null
                ? 'The image could not be read or decoded.'
                : null,
          ),
        );
      }
      return results;
    }

    void publishVerificationUpdate({
      required ImageLookupProgress progress,
      required List<ImageLookupResult> results,
    }) {
      onProgress?.call(progress);
      onUpdate?.call(
        ImageLookupUpdate(
          progress: progress,
          results: List<ImageLookupResult>.unmodifiable(results),
          verificationSummary: ImageLookupVerificationSummary(
            eligibleVideoCount: readyVideos.length,
            verifiedVideoCount: verifiedVideoIds.length,
            failedVideoCount: failedVideoIds.length,
            invalidIndexVideoCount: invalidIndexVideoCount,
            candidatePolicyVersion: _maximumCandidatePolicyVersion,
          ),
        ),
      );
    }

    if (phases.every((phase) => phase.videoOrder.isEmpty)) {
      publishVerificationUpdate(
        progress: const ImageLookupProgress(
          stage: ImageLookupProgressStage.verifyingVideoFrames,
          processed: 0,
          total: 0,
          verificationPhase: ImageLookupVerificationPhase.remaining,
        ),
        results: buildVerificationResults(),
      );
    }

    final sessionMatcher = _visionFrameMatcher is SessionVisionFrameMatcher
        ? _visionFrameMatcher as SessionVisionFrameMatcher
        : null;
    final sessionId =
        'lookup-${DateTime.now().microsecondsSinceEpoch}-${queries.length}';
    var sessionStarted = false;
    if (sessionMatcher != null &&
        phases.any((phase) => phase.videoOrder.isNotEmpty) &&
        queryDescriptors.any((descriptor) => descriptor != null)) {
      try {
        await sessionMatcher.startSession(
          sessionId: sessionId,
          queries: [
            for (var index = 0; index < queries.length; index++)
              if (queryDescriptors[index] != null)
                VisionSessionQuery(
                  queryId: _maximumQueryKey(queries[index]),
                  path: queries[index].source.path,
                  bookmarkData: queries[index].source.bookmarkData,
                  sourceFingerprint: _maximumQueryKey(queries[index]),
                ),
          ],
          cancellation: cancellation,
        );
        sessionStarted = true;
      } on VisionFrameMatchingCancelledException {
        cancelled = true;
      } catch (_) {
        // Older native revisions may not support sessions. Fall back to the
        // established per-query matcher while retaining the same candidates.
      }
    }
    try {
      for (final phase in phases) {
        for (
          var batchStart = 0;
          batchStart < phase.videoOrder.length;
          batchStart += _maximumVerificationBatchSize
        ) {
          if (cancellation?.isCancelled ?? false) {
            cancelled = true;
            break;
          }
          final batchEnd = (batchStart + _maximumVerificationBatchSize).clamp(
            0,
            phase.videoOrder.length,
          );
          final batchVideoIds = phase.videoOrder
              .sublist(batchStart, batchEnd)
              .toSet();
          final selectedByQuery = <List<_MaximumFrameShortlist>>[
            for (var index = 0; index < queries.length; index++)
              <_MaximumFrameShortlist>[],
          ];
          for (var index = 0; index < queries.length; index++) {
            final selectedInBatch = phase.shortlistsByQuery[index]
                .where(
                  (shortlist) => batchVideoIds.contains(shortlist.video.id),
                )
                .toList(growable: false);
            if (selectedInBatch.isEmpty || queryDescriptors[index] == null) {
              continue;
            }
            selectedByQuery[index].addAll(selectedInBatch);
          }
          if (sessionMatcher != null && sessionStarted) {
            try {
              final verified = await _verifyMaximumSessionBatch(
                matcher: sessionMatcher,
                sessionId: sessionId,
                requestId: '$sessionId-${phase.phase.name}-$batchStart',
                queries: queries,
                shortlistsByQuery: selectedByQuery,
                directories: directories,
                cancellation: cancellation,
                onPartial: (update, partialMatchesByQuery) {
                  for (
                    var index = 0;
                    index < partialMatchesByQuery.length;
                    index++
                  ) {
                    mergeVerifiedMatches(index, partialMatchesByQuery[index]);
                  }
                  if (update.failureMessage != null) {
                    failedVideoIds.add(update.mediaId);
                    verifiedVideoIds.remove(update.mediaId);
                  } else {
                    if (!failedVideoIds.contains(update.mediaId)) {
                      verifiedVideoIds.add(update.mediaId);
                    }
                  }
                  final processed = (batchStart + update.completedVideoCount)
                      .clamp(0, phase.videoOrder.length);
                  publishVerificationUpdate(
                    progress: ImageLookupProgress(
                      stage: ImageLookupProgressStage.verifyingVideoFrames,
                      processed: processed,
                      total: phase.videoOrder.length,
                      currentItemProcessed: update.completedVideoCount,
                      currentItemTotal: batchVideoIds.length,
                      verificationPhase: phase.phase,
                    ),
                    results: buildVerificationResults(),
                  );
                },
              );
              for (
                var index = 0;
                index < verified.matchesByQuery.length;
                index++
              ) {
                mergeVerifiedMatches(index, verified.matchesByQuery[index]);
              }
              failedVideoIds.addAll(verified.failedVideoIds);
              verifiedVideoIds.removeAll(failedVideoIds);
              verifiedVideoIds.addAll(
                verified.verifiedVideoIds.where(
                  (mediaId) => !failedVideoIds.contains(mediaId),
                ),
              );
            } catch (_) {
              failedVideoIds.addAll(batchVideoIds);
              verifiedVideoIds.removeAll(batchVideoIds);
            }
          } else {
            for (var index = 0; index < queries.length; index++) {
              final selected = selectedByQuery[index];
              if (selected.isEmpty) {
                continue;
              }
              try {
                final verified = await _verifyMaximumShortlists(
                  query: queries[index],
                  shortlists: selected,
                  directories: directories,
                  cancellation: cancellation,
                );
                mergeVerifiedMatches(index, verified);
                verifiedVideoIds.addAll(
                  selected
                      .map((shortlist) => shortlist.video.id)
                      .where((mediaId) => !failedVideoIds.contains(mediaId)),
                );
              } catch (_) {
                final failed = selected.map((shortlist) => shortlist.video.id);
                failedVideoIds.addAll(failed);
                verifiedVideoIds.removeAll(failed);
              }
            }
          }
          if (cancellation?.isCancelled ?? false) {
            cancelled = true;
            break;
          }
          final progress = ImageLookupProgress(
            stage: ImageLookupProgressStage.verifyingVideoFrames,
            processed: batchEnd,
            total: phase.videoOrder.length,
            currentItemProcessed: batchVideoIds.length,
            currentItemTotal: readyVideos.length,
            verificationPhase: phase.phase,
          );
          publishVerificationUpdate(
            progress: progress,
            results: buildVerificationResults(),
          );
          await Future<void>.delayed(Duration.zero);
        }
        if (cancelled) {
          break;
        }
      }
    } finally {
      if (cancellation?.isCancelled ?? false) {
        cancelled = true;
      }
      if (sessionMatcher != null && sessionStarted) {
        try {
          if (cancelled) {
            await sessionMatcher.cancelSession(sessionId);
          } else {
            await sessionMatcher.endSession(sessionId);
          }
        } catch (_) {
          // Session cleanup is best effort after a completed or cancelled batch.
        }
      }
    }

    final results = <ImageLookupResult>[];
    for (var index = 0; index < queries.length; index++) {
      final query = queries[index];
      final queryDescriptor = queryDescriptors[index];
      final matches =
          verifiedByQuery[index].values
              .where(
                (match) =>
                    (match.visionDistance ?? double.infinity) <=
                    sensitivity.visionThreshold,
              )
              .toList(growable: false)
            ..sort(_compareVisionMatches);
      results.add(
        ImageLookupResult(
          source: query.source,
          query: query,
          matches: List<ImageLookupMatch>.unmodifiable(matches),
          errorMessage: queryDescriptor == null
              ? 'The image could not be read or decoded.'
              : null,
        ),
      );
    }
    if (cancelled) {
      return ImageLookupBatch(
        results: List<ImageLookupResult>.unmodifiable(results),
        searchedLibraryImages: readyVideos.length,
        verificationSummary: ImageLookupVerificationSummary(
          eligibleVideoCount: readyVideos.length,
          verifiedVideoCount: verifiedVideoIds.length,
          failedVideoCount: failedVideoIds.length,
          invalidIndexVideoCount: invalidIndexVideoCount,
          stopped: true,
          candidatePolicyVersion: _maximumCandidatePolicyVersion,
        ),
      );
    }
    final summary = ImageLookupVerificationSummary(
      eligibleVideoCount: readyVideos.length,
      verifiedVideoCount: verifiedVideoIds.length,
      failedVideoCount: failedVideoIds.length,
      invalidIndexVideoCount: invalidIndexVideoCount,
      candidatePolicyVersion: _maximumCandidatePolicyVersion,
    );
    for (var index = 0; index < queries.length; index++) {
      if (queryDescriptors[index] == null ||
          failedVideoIds.isNotEmpty ||
          invalidIndexVideoCount != 0) {
        continue;
      }
      _maximumQueryCache[_maximumQueryKey(queries[index])] = _MaximumQueryCache(
        signature: cacheSignature,
        rawMatches: Map<String, ImageLookupMatch>.unmodifiable(
          verifiedByQuery[index],
        ),
        summary: summary,
      );
    }
    return ImageLookupBatch(
      results: List<ImageLookupResult>.unmodifiable(results),
      searchedLibraryImages: readyVideos.length,
      verificationSummary: summary,
    );
  }

  Future<_MaximumVideoScanResult> _scanMaximumVideo({
    required VideoMaximumFrameIndexDataSource dataSource,
    required MediaEntity video,
    required VideoMaximumFrameIndexStatus status,
    required List<NativeCompactImageDescriptor?> queryDescriptors,
    required void Function(int processed) onProgress,
    DuplicateScanCancellation? cancellation,
  }) async {
    final shortlists = <_MaximumFrameShortlist?>[
      for (final queryDescriptor in queryDescriptors)
        queryDescriptor == null ? null : _MaximumFrameShortlist(video: video),
    ];
    var expectedChunkIndex = 0;
    var frameCount = 0;
    var cancelled = false;
    var valid = true;
    MaximumVideoFrameDescriptor? previousDescriptor;
    final shouldMaterialize = List<bool>.filled(queryDescriptors.length, false);

    void consumeDescriptor(MaximumVideoFrameDescriptor descriptor) {
      if (cancelled || !valid) {
        return;
      }
      if (descriptor.mediaId != video.id ||
          descriptor.frameIndex != frameCount) {
        valid = false;
        return;
      }
      for (
        var queryIndex = 0;
        queryIndex < queryDescriptors.length;
        queryIndex++
      ) {
        final queryDescriptor = queryDescriptors[queryIndex];
        final shortlist = shortlists[queryIndex];
        if (queryDescriptor == null || shortlist == null) {
          continue;
        }
        shortlist.updateSuccessor(
          predecessorFrameIndex: descriptor.frameIndex - 1,
          successor: descriptor,
        );
        shortlist.addAllPairings(
          queryDescriptor,
          descriptor,
          predecessor: previousDescriptor,
        );
      }
      previousDescriptor = descriptor;
      frameCount++;
      if (cancellation?.isCancelled ?? false) {
        cancelled = true;
      }
    }

    void consumePackedRecord(
      MaximumVideoFramePackedRecords records,
      int recordIndex,
    ) {
      if (cancelled || !valid) {
        return;
      }
      final frameIndex = records.frameIndexAt(recordIndex);
      if (frameIndex != frameCount) {
        valid = false;
        return;
      }
      final fullFrameHash = records.fullFrameHashAt(recordIndex);
      final centerCropHash = records.centerCropHashAt(recordIndex);
      final timestampMilliseconds = records.timestampMillisecondsAt(
        recordIndex,
      );
      var needsCurrentDescriptor = false;
      var needsPredecessorDescriptor = false;
      for (
        var queryIndex = 0;
        queryIndex < queryDescriptors.length;
        queryIndex++
      ) {
        final query = queryDescriptors[queryIndex];
        final shortlist = shortlists[queryIndex];
        if (query == null || shortlist == null) {
          shouldMaterialize[queryIndex] = false;
          continue;
        }
        final fullFullDistance = hammingDistance(
          query.fullFrameHash,
          fullFrameHash,
        );
        final centerCenterDistance = hammingDistance(
          query.centerCropHash,
          centerCropHash,
        );
        final fullCenterDistance = hammingDistance(
          query.fullFrameHash,
          centerCropHash,
        );
        final centerFullDistance = hammingDistance(
          query.centerCropHash,
          fullFrameHash,
        );
        var bestDistance = fullFullDistance;
        if (centerCenterDistance < bestDistance) {
          bestDistance = centerCenterDistance;
        }
        if (fullCenterDistance < bestDistance) {
          bestDistance = fullCenterDistance;
        }
        if (centerFullDistance < bestDistance) {
          bestDistance = centerFullDistance;
        }
        final shouldAdd = shortlist.shouldConsiderPacked(
          timestampMilliseconds: timestampMilliseconds,
          legacyDistance: fullFullDistance < centerCenterDistance
              ? fullFullDistance
              : centerCenterDistance,
          bestDistance: bestDistance,
        );
        shouldMaterialize[queryIndex] = shouldAdd;
        needsCurrentDescriptor =
            needsCurrentDescriptor ||
            shouldAdd ||
            shortlist.hasCandidateFrameIndex(frameIndex - 1);
        needsPredecessorDescriptor = needsPredecessorDescriptor || shouldAdd;
      }
      if (needsCurrentDescriptor) {
        final descriptor = records.descriptorAt(recordIndex);
        final predecessor = needsPredecessorDescriptor
            ? recordIndex > 0
                  ? records.descriptorAt(recordIndex - 1)
                  : previousDescriptor
            : null;
        for (
          var queryIndex = 0;
          queryIndex < queryDescriptors.length;
          queryIndex++
        ) {
          final shortlist = shortlists[queryIndex];
          if (shortlist == null) {
            continue;
          }
          shortlist.updateSuccessor(
            predecessorFrameIndex: frameIndex - 1,
            successor: descriptor,
          );
          if (shouldMaterialize[queryIndex]) {
            final query = queryDescriptors[queryIndex];
            if (query != null) {
              shortlist.addAllPairings(
                query,
                descriptor,
                predecessor: predecessor,
              );
            }
          }
        }
      }
      frameCount++;
      if (cancellation?.isCancelled ?? false) {
        cancelled = true;
      }
    }

    void consumeChunk({
      required String mediaId,
      required int chunkIndex,
      required String fingerprint,
      required void Function() consumeRecords,
    }) {
      if (cancelled || !valid) {
        return;
      }
      if (mediaId != video.id ||
          chunkIndex != expectedChunkIndex ||
          fingerprint != status.fingerprint) {
        valid = false;
        return;
      }
      expectedChunkIndex++;
      consumeRecords();
      if (expectedChunkIndex % _emitEvery == 0 ||
          frameCount >= status.frameCount) {
        onProgress(frameCount);
      }
    }

    final packed = dataSource is PackedVideoMaximumFrameIndexDataSource
        ? dataSource as PackedVideoMaximumFrameIndexDataSource
        : null;
    try {
      if (packed != null) {
        await for (final chunk in packed.streamEncodedChunks(video.id)) {
          if (cancellation?.isCancelled ?? false) {
            cancelled = true;
            break;
          }
          try {
            consumeChunk(
              mediaId: chunk.mediaId,
              chunkIndex: chunk.chunkIndex,
              fingerprint: chunk.fingerprint,
              consumeRecords: () {
                final records = const MaximumVideoFrameDescriptorCodec()
                    .readPacked(
                      mediaId: chunk.mediaId,
                      bytes: chunk.descriptorBytes,
                    );
                for (var index = 0; index < records.count; index++) {
                  consumePackedRecord(records, index);
                  if (!valid || cancelled) {
                    break;
                  }
                }
                if (records.count > 0 && valid && !cancelled) {
                  // Retain one boundary descriptor so a candidate at record
                  // zero of the next chunk still receives its true temporal
                  // predecessor without materializing every record.
                  previousDescriptor = records.descriptorAt(records.count - 1);
                }
              },
            );
          } on FormatException {
            valid = false;
          }
          if (!valid || cancelled) {
            break;
          }
        }
      } else {
        await for (final chunk in dataSource.streamChunks(video.id)) {
          if (cancellation?.isCancelled ?? false) {
            cancelled = true;
            break;
          }
          consumeChunk(
            mediaId: chunk.mediaId,
            chunkIndex: chunk.chunkIndex,
            fingerprint: chunk.fingerprint,
            consumeRecords: () {
              for (final descriptor in chunk.descriptors) {
                consumeDescriptor(descriptor);
                if (!valid || cancelled) {
                  break;
                }
              }
            },
          );
          if (!valid || cancelled) {
            break;
          }
        }
      }
    } catch (_) {
      valid = false;
    }
    if (cancellation?.isCancelled ?? false) {
      cancelled = true;
    }
    valid =
        valid &&
        expectedChunkIndex == status.chunkCount &&
        frameCount == status.frameCount;
    return _MaximumVideoScanResult(
      shortlists: shortlists,
      frameCount: frameCount,
      isValid: valid,
      cancelled: cancelled,
    );
  }

  String _maximumQueryKey(ImageLookupQuery query) {
    final source = query.source;
    return '${source.path}|${source.size}|'
        '${source.lastModified.microsecondsSinceEpoch}|'
        '${source.mediaType.name}|${source.bookmarkData ?? '-'}|'
        '${query.hash}|${query.width}x${query.height}';
  }

  String _maximumVideoSourceFingerprint(MediaEntity video) {
    return '${video.id}|${video.path}|${video.size}|'
        '${video.lastModified.microsecondsSinceEpoch}';
  }

  String _maximumIndexSignature({
    required List<MediaEntity> videos,
    required Map<String, VideoMaximumFrameIndexStatus> statuses,
    required int? generation,
  }) {
    final entries = <String>[
      'policy=$_maximumCandidatePolicyVersion',
      'generation=${generation ?? -1}',
      for (final video in videos)
        '${video.id}:${video.path}:${video.size}:'
            '${video.lastModified.microsecondsSinceEpoch}:'
            '${statuses[video.id]?.fingerprint ?? '-'}:'
            '${statuses[video.id]?.computedAt.microsecondsSinceEpoch ?? -1}:'
            '${statuses[video.id]?.frameCount ?? -1}:'
            '${statuses[video.id]?.chunkCount ?? -1}:'
            '${statuses[video.id]?.state.name ?? '-'}:'
            '${statuses[video.id]?.sourceSize ?? -1}:'
            '${statuses[video.id]?.sourceLastModified.microsecondsSinceEpoch ?? -1}:'
            '${statuses[video.id]?.descriptorVersion ?? -1}:'
            '${statuses[video.id]?.visionRevision ?? -1}',
    ]..sort();
    return entries.join('|');
  }

  _CachedMaximumResults? _readMaximumCache({
    required List<ImageLookupQuery> queries,
    required DuplicateSensitivity sensitivity,
    required String signature,
    required int eligibleVideoCount,
  }) {
    if (queries.isEmpty) {
      return const _CachedMaximumResults(
        results: <ImageLookupResult>[],
        summary: ImageLookupVerificationSummary(),
      );
    }
    final entries = <_MaximumQueryCache>[];
    for (final query in queries) {
      final entry = _maximumQueryCache[_maximumQueryKey(query)];
      if (entry == null ||
          entry.signature != signature ||
          entry.summary.stopped ||
          entry.summary.failedVideoCount != 0 ||
          entry.summary.invalidIndexVideoCount != 0) {
        return null;
      }
      entries.add(entry);
    }
    final results = <ImageLookupResult>[];
    for (var index = 0; index < queries.length; index++) {
      final query = queries[index];
      final matches =
          entries[index].rawMatches.values
              .where(
                (match) =>
                    (match.visionDistance ?? double.infinity) <=
                    sensitivity.visionThreshold,
              )
              .toList(growable: false)
            ..sort(_compareVisionMatches);
      results.add(
        ImageLookupResult(
          source: query.source,
          query: query,
          matches: List<ImageLookupMatch>.unmodifiable(matches),
        ),
      );
    }
    final summary = entries.first.summary.copyWith(
      eligibleVideoCount: eligibleVideoCount,
    );
    return _CachedMaximumResults(
      results: List<ImageLookupResult>.unmodifiable(results),
      summary: summary,
    );
  }

  Future<NativeCompactImageDescriptor?> _queryDescriptor(
    ImageLookupQuery query,
  ) async {
    final generator = _compactDescriptorGenerator;
    if (generator == null) {
      // This fallback keeps the model usable in pure-Dart tests. Production
      // macOS providers always inject the native descriptor generator.
      return NativeCompactImageDescriptor(
        fullFrameHash: query.hash,
        centerCropHash: query.hash,
        width: query.width,
        height: query.height,
      );
    }
    return generator.generate(
      path: query.source.path,
      bookmarkData: query.source.bookmarkData,
    );
  }

  /// Avoids reusing Vision scores when a query file changed after selection.
  ///
  /// Query paths restored from a security-scoped history entry may not be
  /// stat-able until native code reopens their bookmark. In that case cache
  /// reuse is rejected until the source can be validated again.
  Future<bool> _videoSourceSnapshotsMatch(List<MediaEntity> videos) async {
    final validator = _videoSourceSnapshotValidator;
    if (validator != null) {
      return validator(videos);
    }
    for (final video in videos) {
      try {
        final stat = await File(video.path).stat();
        if (stat.type != FileSystemEntityType.file ||
            stat.size != video.size ||
            !stat.modified.isAtSameMomentAs(video.lastModified)) {
          return false;
        }
      } on FileSystemException {
        return false;
      }
    }
    return true;
  }

  /// Query paths restored from a security-scoped history entry may not be
  /// stat-able until native code reopens their bookmark. In that case cache
  /// reuse is rejected until the source can be validated again.
  Future<bool> _querySourceSnapshotsMatch(
    List<ImageLookupQuery> queries,
  ) async {
    for (final query in queries) {
      try {
        final stat = await File(query.source.path).stat();
        if (stat.type != FileSystemEntityType.file) {
          return false;
        }
        if (stat.size != query.source.size ||
            !stat.modified.isAtSameMomentAs(query.source.lastModified)) {
          return false;
        }
      } on FileSystemException {
        // A missing or inaccessible query cannot be proven unchanged.
        return false;
      }
    }
    return true;
  }

  Future<Map<String, ImageLookupMatch>> _verifyMaximumShortlists({
    required ImageLookupQuery query,
    required List<_MaximumFrameShortlist> shortlists,
    required List<DirectoryEntity> directories,
    DuplicateScanCancellation? cancellation,
  }) async {
    final matcher = _visionFrameMatcher;
    if (matcher == null || shortlists.isEmpty) {
      return const <String, ImageLookupMatch>{};
    }
    final requests = <VisionFrameCandidateRequest>[];
    for (final shortlist in shortlists) {
      for (final candidate in shortlist.candidates) {
        if (cancellation?.isCancelled ?? false) {
          return const <String, ImageLookupMatch>{};
        }
        requests.add(
          VisionFrameCandidateRequest(
            mediaId: shortlist.video.id,
            path: shortlist.video.path,
            timestamp: candidate.descriptor.timestamp,
            queryId: _maximumQueryKey(query),
            sourceFingerprint: _maximumQueryKey(query),
            verificationTimestamps: candidate.verificationTimestamps,
            presentationTime: candidate.descriptor.presentationTime,
            verificationPresentationTimes:
                candidate.verificationPresentationTimes,
            bookmarkData:
                resolveBookmarkForPath(shortlist.video.path, directories) ??
                shortlist.video.bookmarkData,
          ),
        );
      }
    }
    final nativeMatches = await _runVisionMatch(
      matcher: matcher,
      query: query,
      candidates: requests,
      cancellation: cancellation,
    );
    final matches = <String, ImageLookupMatch>{};
    for (final nativeMatch in nativeMatches) {
      // Keep the raw Vision score. Sensitivity is applied only when building
      // the result snapshot so rematching a completed search never rescans
      // the index or invokes Vision again.
      MediaEntity? video;
      _MaximumFrameShortlist? matchingShortlist;
      for (final shortlist in shortlists) {
        if (shortlist.video.id == nativeMatch.mediaId) {
          video = shortlist.video;
          matchingShortlist = shortlist;
          break;
        }
      }
      if (video == null) {
        continue;
      }
      final candidate = _closestDescriptor(
        matchingShortlist!.verificationDescriptors,
        nativeMatch.timestamp,
        presentationTime: nativeMatch.presentationTime,
      );
      if (candidate == null) {
        continue;
      }
      final imageMatch = ImageLookupMatch(
        candidate: DuplicateCandidate(
          media: video,
          width: candidate.width,
          height: candidate.height,
          hash: candidate.fullFrameHash,
        ),
        distance: _compactDistanceFromQuery(candidate, query),
        visionDistance: nativeMatch.distance,
        matchedVideoFrame: MatchedVideoFrame(
          positionPercent: nativeMatch.positionPercent,
          timestamp: nativeMatch.timestamp,
          presentationTime: nativeMatch.presentationTime,
        ),
      );
      final previous = matches[video.id];
      if (previous == null || _compareVisionMatches(imageMatch, previous) < 0) {
        matches[video.id] = imageMatch;
      }
    }
    return matches;
  }

  Future<_MaximumSessionVerificationBatch> _verifyMaximumSessionBatch({
    required SessionVisionFrameMatcher matcher,
    required String sessionId,
    required String requestId,
    required List<ImageLookupQuery> queries,
    required List<List<_MaximumFrameShortlist>> shortlistsByQuery,
    required List<DirectoryEntity> directories,
    DuplicateScanCancellation? cancellation,
    void Function(
      VisionSessionBatchUpdate update,
      List<Map<String, ImageLookupMatch>> partial,
    )?
    onPartial,
  }) async {
    final requests = <VisionFrameCandidateRequest>[];
    for (var queryIndex = 0; queryIndex < queries.length; queryIndex++) {
      final query = queries[queryIndex];
      for (final shortlist in shortlistsByQuery[queryIndex]) {
        for (final candidate in shortlist.candidates) {
          requests.add(
            VisionFrameCandidateRequest(
              mediaId: shortlist.video.id,
              path: shortlist.video.path,
              timestamp: candidate.descriptor.timestamp,
              queryId: _maximumQueryKey(query),
              sourceFingerprint: _maximumVideoSourceFingerprint(
                shortlist.video,
              ),
              verificationTimestamps: candidate.verificationTimestamps,
              presentationTime: candidate.descriptor.presentationTime,
              verificationPresentationTimes:
                  candidate.verificationPresentationTimes,
              bookmarkData:
                  resolveBookmarkForPath(shortlist.video.path, directories) ??
                  shortlist.video.bookmarkData,
            ),
          );
        }
      }
    }
    final matchesByQuery = <Map<String, ImageLookupMatch>>[
      for (var index = 0; index < queries.length; index++)
        <String, ImageLookupMatch>{},
    ];
    final queryIndexes = <String, int>{
      for (var index = 0; index < queries.length; index++)
        _maximumQueryKey(queries[index]): index,
    };
    void mergeMatches(Iterable<VisionFrameMatch> nativeMatches) {
      for (final nativeMatch in nativeMatches) {
        final queryIndex = queryIndexes[nativeMatch.queryId];
        if (queryIndex == null) {
          continue;
        }
        final shortlists = shortlistsByQuery[queryIndex];
        _MaximumFrameShortlist? matchingShortlist;
        for (final shortlist in shortlists) {
          if (shortlist.video.id == nativeMatch.mediaId) {
            matchingShortlist = shortlist;
            break;
          }
        }
        if (matchingShortlist == null) {
          continue;
        }
        final candidate = _closestDescriptor(
          matchingShortlist.verificationDescriptors,
          nativeMatch.timestamp,
          presentationTime: nativeMatch.presentationTime,
        );
        if (candidate == null) {
          continue;
        }
        final query = queries[queryIndex];
        final imageMatch = ImageLookupMatch(
          candidate: DuplicateCandidate(
            media: matchingShortlist.video,
            width: candidate.width,
            height: candidate.height,
            hash: candidate.fullFrameHash,
          ),
          distance: _compactDistanceFromQuery(candidate, query),
          visionDistance: nativeMatch.distance,
          matchedVideoFrame: MatchedVideoFrame(
            positionPercent: nativeMatch.positionPercent,
            timestamp: nativeMatch.timestamp,
            presentationTime: nativeMatch.presentationTime,
          ),
        );
        final previous = matchesByQuery[queryIndex][nativeMatch.mediaId];
        if (previous == null ||
            _compareVisionMatches(imageMatch, previous) < 0) {
          matchesByQuery[queryIndex][nativeMatch.mediaId] = imageMatch;
        }
      }
    }

    final result = await matcher.verifyBatch(
      sessionId: sessionId,
      requestId: requestId,
      candidates: requests,
      cancellation: cancellation,
      onUpdate: (update) {
        mergeMatches(update.matches);
        onPartial?.call(update, [
          for (final matches in matchesByQuery)
            Map<String, ImageLookupMatch>.unmodifiable(matches),
        ]);
      },
    );
    mergeMatches(result.matches);
    final failedVideoIds = result.failures
        .map((failure) => failure.mediaId)
        .toSet();
    final verifiedVideoIds = requests
        .map((candidate) => candidate.mediaId)
        .where((mediaId) => !failedVideoIds.contains(mediaId))
        .toSet();
    return _MaximumSessionVerificationBatch(
      matchesByQuery: matchesByQuery,
      failedVideoIds: failedVideoIds,
      verifiedVideoIds: verifiedVideoIds,
    );
  }

  Future<List<VisionFrameMatch>> _runVisionMatch({
    required VisionFrameMatcher matcher,
    required ImageLookupQuery query,
    required List<VisionFrameCandidateRequest> candidates,
    DuplicateScanCancellation? cancellation,
  }) async {
    final cancellable = matcher is CancellableVisionFrameMatcher
        ? matcher
        : null;
    final requestId =
        'vision-${DateTime.now().microsecondsSinceEpoch}-${query.source.path}';
    var completed = false;
    try {
      final matches = cancellable == null
          ? await matcher.match(
              queryPath: query.source.path,
              queryBookmarkData: query.source.bookmarkData,
              candidates: candidates,
              cancellation: cancellation,
            )
          : await cancellable.matchCancellable(
              requestId: requestId,
              queryPath: query.source.path,
              queryBookmarkData: query.source.bookmarkData,
              candidates: candidates,
              cancellation: cancellation,
            );
      if (cancellation?.isCancelled ?? false) {
        return const <VisionFrameMatch>[];
      }
      completed = true;
      return matches;
    } on VisionFrameMatchingCancelledException {
      return const <VisionFrameMatch>[];
    } finally {
      if (cancellable != null && !completed) {
        try {
          await cancellable.cancel(requestId);
        } catch (_) {
          // Native cleanup is best effort when the platform channel is gone.
        }
      }
    }
  }

  int _compareVisionMatches(ImageLookupMatch first, ImageLookupMatch second) {
    final firstVision = first.visionDistance ?? double.infinity;
    final secondVision = second.visionDistance ?? double.infinity;
    final byVision = firstVision.compareTo(secondVision);
    if (byVision != 0) {
      return byVision;
    }
    final byPath = first.candidate.media.path.compareTo(
      second.candidate.media.path,
    );
    if (byPath != 0) {
      return byPath;
    }
    final byPresentationTime = _comparePresentationTimes(
      first.matchedVideoFrame?.presentationTime,
      second.matchedVideoFrame?.presentationTime,
    );
    if (byPresentationTime != 0) {
      return byPresentationTime;
    }
    final firstTimestamp = first.matchedVideoFrame?.timestamp;
    final secondTimestamp = second.matchedVideoFrame?.timestamp;
    if (firstTimestamp != null && secondTimestamp != null) {
      final byTimestamp = firstTimestamp.compareTo(secondTimestamp);
      if (byTimestamp != 0) {
        return byTimestamp;
      }
    } else if (firstTimestamp != null) {
      return -1;
    } else if (secondTimestamp != null) {
      return 1;
    }
    return 0;
  }

  int _comparePresentationTimes(
    VideoFramePresentationTime? first,
    VideoFramePresentationTime? second,
  ) {
    if (first == null && second == null) {
      return 0;
    }
    if (first == null) {
      return 1;
    }
    if (second == null) {
      return -1;
    }
    final left = BigInt.from(first.value) * BigInt.from(second.timescale);
    final right = BigInt.from(second.value) * BigInt.from(first.timescale);
    return left.compareTo(right);
  }

  int _compactDistanceFromQuery(
    MaximumVideoFrameDescriptor descriptor,
    ImageLookupQuery query,
  ) {
    final full = hammingDistance(query.hash, descriptor.fullFrameHash);
    final center = hammingDistance(query.hash, descriptor.centerCropHash);
    return full < center ? full : center;
  }

  MaximumVideoFrameDescriptor? _closestDescriptor(
    List<MaximumVideoFrameDescriptor> descriptors,
    Duration timestamp, {
    VideoFramePresentationTime? presentationTime,
  }) {
    if (descriptors.isEmpty) {
      return null;
    }
    if (presentationTime != null) {
      for (final descriptor in descriptors) {
        if (descriptor.presentationTime == presentationTime) {
          return descriptor;
        }
      }
    }
    return descriptors.reduce(
      (first, second) =>
          (first.timestamp - timestamp).abs() <=
              (second.timestamp - timestamp).abs()
          ? first
          : second,
    );
  }

  bool _hasCurrentVideoFrames(MediaEntity video, List<VideoFrameHash>? frames) {
    if (frames == null || frames.length != videoFrameSamplePercents.length) {
      return false;
    }
    final expectedFingerprint = videoFrameLookupFingerprint(
      size: video.size,
      lastModified: video.lastModified,
    );
    return frames.every((frame) => frame.fingerprint == expectedFingerprint) &&
        frames
            .map((frame) => frame.positionPercent)
            .toSet()
            .containsAll(videoFrameSamplePercents);
  }

  bool _hasCurrentMaximumVideoIndex(
    MediaEntity video,
    VideoMaximumFrameIndexStatus? status,
  ) {
    if (status == null || !status.isComplete) {
      return false;
    }
    return status.fingerprint ==
            maximumVideoFrameLookupFingerprint(
              size: video.size,
              lastModified: video.lastModified,
              descriptorVersion: maximumVideoFrameDescriptorVersion,
              visionRevision: maximumVideoFrameVisionRevision,
            ) &&
        status.sourceSize == video.size &&
        status.sourceLastModified.isAtSameMomentAs(video.lastModified) &&
        status.descriptorVersion == maximumVideoFrameDescriptorVersion &&
        status.visionRevision == maximumVideoFrameVisionRevision &&
        status.frameCount > 0 &&
        status.chunkCount > 0;
  }

  Future<bool> _hasReusableMaximumVideoIndex(
    VideoMaximumFrameIndexDataSource dataSource,
    MediaEntity video,
    VideoMaximumFrameIndexStatus? status,
  ) async {
    if (!_hasCurrentMaximumVideoIndex(video, status)) {
      return false;
    }
    final integrity = dataSource is MaximumVideoFrameIndexIntegrityDataSource
        ? dataSource as MaximumVideoFrameIndexIntegrityDataSource
        : null;
    if (integrity == null) {
      return true;
    }
    try {
      return await integrity.hasCompleteChunks(status!);
    } catch (_) {
      return false;
    }
  }

  Future<ImageHashResult?> _hashSource(
    ImageLookupSource source, {
    DuplicateScanCancellation? cancellation,
  }) {
    if (source.mediaType == MediaType.video) {
      return _videoThumbnailHasher?.hashVideo(
            path: source.path,
            size: source.size,
            lastModified: source.lastModified,
            bookmarkData: source.bookmarkData,
            cancellation: cancellation,
          ) ??
          Future<ImageHashResult?>.value();
    }
    return _hasher.hashFile(source.path);
  }

  Future<ImageHashResult?> _hashMedia(
    MediaEntity media, {
    required List<DirectoryEntity> directories,
    DuplicateScanCancellation? cancellation,
    VideoPreparationProgressCallback? onProgress,
  }) {
    if (media.type == MediaType.video) {
      final bookmark =
          media.bookmarkData ?? resolveBookmarkForPath(media.path, directories);
      final hasher = _videoThumbnailHasher;
      if (hasher is VideoThumbnailPreparationProgressSource &&
          onProgress != null) {
        return (hasher as VideoThumbnailPreparationProgressSource)
            .hashVideoWithProgress(
              path: media.path,
              size: media.size,
              lastModified: media.lastModified,
              bookmarkData: bookmark,
              cancellation: cancellation,
              onProgress: onProgress,
            );
      }
      return hasher?.hashVideo(
            path: media.path,
            size: media.size,
            lastModified: media.lastModified,
            bookmarkData: bookmark,
            cancellation: cancellation,
          ) ??
          Future<ImageHashResult?>.value();
    }
    return _hasher.hashFile(media.path);
  }

  Future<List<VideoFrameHash>?> _hashVideoFramesWithProgress({
    required String mediaId,
    required String path,
    required int size,
    required DateTime lastModified,
    String? bookmarkData,
    DuplicateScanCancellation? cancellation,
    required VideoPreparationProgressCallback onProgress,
  }) {
    final hasher = _videoFrameHasher;
    if (hasher is VideoFramePreparationProgressSource) {
      return (hasher as VideoFramePreparationProgressSource)
          .hashVideoWithProgress(
            mediaId: mediaId,
            path: path,
            size: size,
            lastModified: lastModified,
            bookmarkData: bookmarkData,
            cancellation: cancellation,
            onProgress: onProgress,
          );
    }
    return hasher?.hashVideo(
          mediaId: mediaId,
          path: path,
          size: size,
          lastModified: lastModified,
          bookmarkData: bookmarkData,
          cancellation: cancellation,
        ) ??
        Future<List<VideoFrameHash>?>.value();
  }

  Future<List<DirectoryEntity>> _loadDirectories() async {
    final repository = _directoryRepository;
    if (repository == null) {
      return const <DirectoryEntity>[];
    }
    return repository.getDirectories();
  }

  String _fingerprint(MediaEntity media) {
    return visualPerceptualFingerprint(
      mediaType: media.type,
      size: media.size,
      lastModified: media.lastModified,
    );
  }

  String _videoFingerprint(
    MediaEntity video,
    VideoPreparationPipeline pipeline,
  ) {
    return switch (pipeline) {
      VideoPreparationPipeline.mediaMatches => _fingerprint(video),
      VideoPreparationPipeline.standard => videoFrameLookupFingerprint(
        size: video.size,
        lastModified: video.lastModified,
      ),
      VideoPreparationPipeline.maximum => maximumVideoFrameLookupFingerprint(
        size: video.size,
        lastModified: video.lastModified,
        descriptorVersion: maximumVideoFrameDescriptorVersion,
        visionRevision: maximumVideoFrameVisionRevision,
      ),
    };
  }

  Future<Map<String, VideoPreparationFailure>> _failureMap(
    VideoPreparationPipeline pipeline,
  ) async {
    final store = _preparationFailureStore;
    if (store == null) {
      return <String, VideoPreparationFailure>{};
    }
    final failures = await store.getFailures(
      profileId: _profileId,
      pipeline: pipeline,
    );
    return <String, VideoPreparationFailure>{
      for (final failure in failures) failure.mediaId: failure,
    };
  }

  Future<void> _pruneFailures(
    VideoPreparationPipeline pipeline,
    Iterable<MediaEntity> videos, {
    _PreparationOperation? operation,
  }) async {
    final store = _preparationFailureStore;
    if (store == null) {
      return;
    }
    try {
      await store.prune(
        profileId: _profileId,
        currentVideos: [
          for (final video in videos)
            (id: video.id, fingerprint: _videoFingerprint(video, pipeline)),
        ],
        pipelines: <VideoPreparationPipeline>{pipeline},
        expectedGeneration: operation?.storeGeneration,
      );
    } catch (_) {
      // A diagnostics outage is surfaced through the store warning while the
      // actual preparation remains usable for this operation.
    }
  }

  Future<void> _saveFailure(
    VideoPreparationFailure failure, {
    _PreparationOperation? operation,
    DuplicateScanCancellation? cancellation,
  }) async {
    final store = _preparationFailureStore;
    if (store == null) {
      return;
    }
    await store.saveFailure(
      profileId: _profileId,
      failure: failure,
      expectedGeneration: operation?.storeGeneration,
      isStillValid: operation == null && cancellation == null
          ? null
          : () =>
                (operation == null ||
                    _isCurrentPreparationOperation(operation)) &&
                !(cancellation?.isCancelled ?? false),
    );
  }

  Future<void> _removeFailure(
    MediaEntity video,
    VideoPreparationPipeline pipeline, {
    _PreparationOperation? operation,
  }) async {
    final store = _preparationFailureStore;
    if (store == null) {
      return;
    }
    if (operation != null && !_isCurrentPreparationOperation(operation)) {
      return;
    }
    await store.removeFailure(
      profileId: _profileId,
      mediaId: video.id,
      pipeline: pipeline,
      expectedGeneration: operation?.storeGeneration,
    );
  }

  Future<void> _persistFailure(
    VideoPreparationFailure failure, {
    _PreparationOperation? operation,
    DuplicateScanCancellation? cancellation,
  }) async {
    try {
      if ((operation != null && !_isCurrentPreparationOperation(operation)) ||
          (cancellation?.isCancelled ?? false)) {
        return;
      }
      await _saveFailure(
        failure,
        operation: operation,
        cancellation: cancellation,
      );
    } catch (_) {
      // Diagnostics must not turn a video-specific decode failure into an
      // operation-wide search failure. The store retains its memory fallback.
    }
  }

  String? get _storageWarning => _preparationFailureStore?.storageWarning;

  VideoPreparationFailure _nullResultFailure({
    required MediaEntity video,
    required VideoPreparationPipeline pipeline,
    required VideoPreparationStage stage,
    required String fingerprint,
    required bool previouslyFailed,
  }) {
    return VideoPreparationFailure.fromError(
      video: video,
      pipeline: pipeline,
      stage: stage,
      sourceFingerprint: fingerprint,
      error: const VideoPreparationException(
        message: 'The video reader returned no usable frames.',
      ),
      previouslyFailed: previouslyFailed,
    );
  }

  Future<void> _flush(
    List<PerceptualHash> pending, {
    _PreparationOperation? operation,
  }) async {
    if (pending.isEmpty) {
      return;
    }
    if (operation != null && !_isCurrentPreparationOperation(operation)) {
      return;
    }
    await _hashDataSource.putAll(List<PerceptualHash>.from(pending));
    pending.clear();
  }

  Future<void> _flushVideoFrames(
    Map<String, List<VideoFrameHash>> pending, {
    _PreparationOperation? operation,
  }) async {
    if (pending.isEmpty) {
      return;
    }
    if (operation != null && !_isCurrentPreparationOperation(operation)) {
      return;
    }
    final dataSource = _videoFrameHashDataSource;
    if (dataSource != null) {
      await dataSource.replaceAll(
        Map<String, List<VideoFrameHash>>.from(pending),
      );
    }
    pending.clear();
  }

  @override
  Future<List<DuplicateGroup>> loadGroups({
    required DuplicateSensitivity sensitivity,
    required KeeperStrategy keeperStrategy,
  }) async {
    final images = await _libraryImages();
    if (images.length < 2) {
      return const [];
    }

    final cached = await _hashDataSource.getByMediaIds(
      images.map((image) => image.id),
    );

    final candidates = <DuplicateCandidate>[];
    for (final image in images) {
      final hash = cached[image.id];
      if (hash == null || hash.fingerprint != _fingerprint(image)) {
        continue; // Not hashed yet, or undecodable — cannot be compared.
      }
      candidates.add(
        DuplicateCandidate(
          media: image,
          width: hash.width,
          height: hash.height,
          hash: hash.hash,
        ),
      );
    }

    final clusters = await _clusterCandidates(
      candidates,
      sensitivity.threshold,
    );
    if (clusters.isEmpty) {
      return const [];
    }

    final groups = <DuplicateGroup>[
      for (final cluster in clusters)
        DuplicateGroup.fromCandidates(cluster, keeperStrategy),
    ];
    // Resolve only the signatures that actually clustered: scoped
    // primary-key reads instead of hydrating the whole dismissal table.
    // Data sources without the lookup capability keep the legacy full read.
    // Each signature and reclaimable key is computed exactly once per load;
    // the sort carries the original cluster order as a tiebreaker so ties
    // keep their previous order.
    final signatures = List<String>.generate(
      groups.length,
      (index) => groups[index].signature,
      growable: false,
    );
    final dismissed = await _matchingDismissals(signatures.toSet());
    final scored = <({DuplicateGroup group, int reclaimable, int index})>[];
    for (var index = 0; index < groups.length; index++) {
      if (!dismissed.contains(signatures[index])) {
        scored.add((
          group: groups[index],
          reclaimable: groups[index].reclaimableBytes,
          index: index,
        ));
      }
    }

    scored.sort((a, b) {
      final byReclaimable = b.reclaimable.compareTo(a.reclaimable);
      if (byReclaimable != 0) {
        return byReclaimable;
      }
      return a.index.compareTo(b.index);
    });
    return <DuplicateGroup>[for (final entry in scored) entry.group];
  }

  /// Scoped dismissal read with a legacy fallback.
  ///
  /// [IsarDismissedGroupDataSource] answers bounded primary-key lookups for
  /// exactly [signatures]; any other [DismissedGroupDataSource]
  /// implementation (including test fakes) keeps the historical full-table
  /// read so its existing behavior is unchanged.
  Future<Set<String>> _matchingDismissals(Set<String> signatures) {
    // The lookup capability is an unrelated interface by design (not a
    // subtype of the data-source contract), so `is` cannot promote a local.
    // The switch type pattern binds it without an explicit cast instead.
    switch (_dismissedDataSource) {
      case DismissedGroupLookupDataSource lookup:
        if (signatures.isEmpty) {
          return Future<Set<String>>.value(<String>{});
        }
        return lookup.getMatchingSignatures(signatures);
      default:
        return _dismissedDataSource.getSignatures();
    }
  }

  /// Runs the stateless default clusterer away from the UI isolate. Custom
  /// clusterers remain synchronous so test and extension implementations keep
  /// their exact behavior and dependency injection contract.
  ///
  /// The default path reuses raw cluster results for an identical ordered
  /// candidate/hash snapshot across all sensitivity thresholds (at most one
  /// snapshot with up to three threshold entries): the cache holds index
  /// positions only, so a hit still remaps onto the fresh candidate objects
  /// and the caller reapplies the current keeper strategy and dismissal
  /// decisions on top. Dismissals are never cached.
  Future<List<List<DuplicateCandidate>>> _clusterCandidates(
    List<DuplicateCandidate> candidates,
    int threshold,
  ) async {
    if (_clusterer.runtimeType != DuplicateClusterer || candidates.length < 2) {
      return _clusterer.cluster(candidates, threshold);
    }

    final cached = _groupClusterCache;
    if (cached != null && cached.snapshot.matches(candidates)) {
      final hit = cached.clustersByThreshold[threshold];
      if (hit != null) {
        return <List<DuplicateCandidate>>[
          for (final group in hit)
            <DuplicateCandidate>[for (final index in group) candidates[index]],
        ];
      }
      final hashes = cached.snapshot.hashes;
      final indexes = await Isolate.run(
        () => clusterHashIndexes(hashes, threshold),
      );
      cached.clustersByThreshold[threshold] = indexes;
      if (cached.clustersByThreshold.length > 3) {
        cached.clustersByThreshold.remove(
          cached.clustersByThreshold.keys.first,
        );
      }
      return [
        for (final group in indexes)
          [for (final index in group) candidates[index]],
      ];
    }

    final snapshot = _CandidateSnapshot.capture(candidates);
    final indexes = await Isolate.run(
      () => clusterHashIndexes(snapshot.hashes, threshold),
    );
    _groupClusterCache = _GroupClusterCache(
      snapshot,
      <int, List<List<int>>>{threshold: indexes},
    );
    return [
      for (final group in indexes)
        [for (final index in group) candidates[index]],
    ];
  }

  @override
  Future<void> dismissGroup(String signature) {
    return _dismissedDataSource.add(signature);
  }
}

final class _MaximumNativeIndexEvent {
  const _MaximumNativeIndexEvent.progress(this.progress) : chunk = null;

  const _MaximumNativeIndexEvent.chunk(this.chunk) : progress = null;

  final VideoPreparationProgress? progress;
  final NativeMaximumVideoFrameChunk? chunk;
}

class _MaximumIndexEvent {
  const _MaximumIndexEvent.progress(
    this.frameCount, {
    this.stage = VideoPreparationStage.decoding,
    this.totalFrameCount = 0,
  }) : isComplete = false,
       succeeded = false,
       failure = null,
       operationError = null,
       isStale = false;

  const _MaximumIndexEvent.complete(this.frameCount)
    : isComplete = true,
      succeeded = true,
      totalFrameCount = 0,
      stage = null,
      failure = null,
      operationError = null,
      isStale = false;

  const _MaximumIndexEvent.failure({this.failure, this.operationError})
    : frameCount = 0,
      isComplete = true,
      succeeded = false,
      totalFrameCount = 0,
      stage = null,
      isStale = false;

  const _MaximumIndexEvent.stale()
    : frameCount = 0,
      isComplete = true,
      succeeded = false,
      totalFrameCount = 0,
      stage = null,
      failure = null,
      operationError = null,
      isStale = true;

  final int frameCount;
  final int totalFrameCount;
  final VideoPreparationStage? stage;
  final bool isComplete;
  final bool succeeded;
  final VideoPreparationFailure? failure;
  final Object? operationError;
  final bool isStale;
}

final class _PreparationOperation {
  const _PreparationOperation({
    required this.id,
    required this.storeGeneration,
    this.isIndependent = false,
  });

  final int id;
  final int? storeGeneration;
  final bool isIndependent;
}

/// Keeps the shortlist bounded and avoids repeatedly verifying adjacent frames
/// from the same temporal neighborhood.
class _MaximumFrameShortlist {
  _MaximumFrameShortlist({
    required this.video,
    List<_MaximumFrameCandidate>? candidates,
    _MaximumFrameCandidate? legacyCandidate,
  }) : _candidates = candidates == null
           ? <_MaximumFrameCandidate>[]
           : List<_MaximumFrameCandidate>.from(candidates),
       _legacyCandidate = legacyCandidate;

  static const int maximumCandidates = 4;
  static const int _minimumSeparationMilliseconds = 250;

  final MediaEntity video;
  final List<_MaximumFrameCandidate> _candidates;
  _MaximumFrameCandidate? _legacyCandidate;

  int get bestDistance => _candidates.isEmpty ? 64 : _candidates.first.distance;

  List<_MaximumFrameCandidate> get candidates =>
      List<_MaximumFrameCandidate>.unmodifiable(_candidates);

  _MaximumFrameShortlist withCandidates(
    Iterable<_MaximumFrameCandidate> candidates,
  ) {
    final selected = candidates.toList(growable: false);
    return _MaximumFrameShortlist(
      video: video,
      candidates: selected,
      legacyCandidate: selected.contains(_legacyCandidate)
          ? _legacyCandidate
          : null,
    );
  }

  bool hasCandidateFrameIndex(int frameIndex) {
    return _candidates.any(
      (candidate) => candidate.descriptor.frameIndex == frameIndex,
    );
  }

  bool shouldConsiderPacked({
    required int timestampMilliseconds,
    required int legacyDistance,
    required int bestDistance,
  }) {
    if (_candidates.length < maximumCandidates) {
      return true;
    }
    final currentLegacyDistance = _legacyCandidate?.distance ?? 64;
    if (legacyDistance < currentLegacyDistance) {
      return true;
    }
    for (final candidate in _candidates) {
      if ((candidate.descriptor.timestamp.inMilliseconds -
                  timestampMilliseconds)
              .abs() <
          _minimumSeparationMilliseconds) {
        return true;
      }
    }
    return bestDistance < _candidates.last.distance;
  }

  List<MaximumVideoFrameDescriptor> get verificationDescriptors => [
    for (final candidate in candidates) ...candidate.verificationDescriptors,
  ];

  void updateSuccessor({
    required int predecessorFrameIndex,
    required MaximumVideoFrameDescriptor successor,
  }) {
    for (final candidate in _candidates) {
      if (candidate.descriptor.frameIndex == predecessorFrameIndex) {
        candidate.successor = successor;
      }
    }
  }

  void addAllPairings(
    NativeCompactImageDescriptor query,
    MaximumVideoFrameDescriptor descriptor, {
    MaximumVideoFrameDescriptor? predecessor,
  }) {
    final pairings = <int>[
      hammingDistance(query.fullFrameHash, descriptor.fullFrameHash),
      hammingDistance(query.centerCropHash, descriptor.centerCropHash),
      hammingDistance(query.fullFrameHash, descriptor.centerCropHash),
      hammingDistance(query.centerCropHash, descriptor.fullFrameHash),
    ];
    // Pairings 0 and 1 are the original maximum-precision selection policy.
    // Keep its best window pinned while the three additional windows are
    // filled from all four pairings below.
    _considerLegacyCandidate(
      descriptor,
      pairings[0],
      pairing: 0,
      predecessor: predecessor,
    );
    _considerLegacyCandidate(
      descriptor,
      pairings[1],
      pairing: 1,
      predecessor: predecessor,
    );
    for (var pairing = 0; pairing < pairings.length; pairing++) {
      _add(
        descriptor,
        pairings[pairing],
        pairing: pairing,
        predecessor: predecessor,
      );
    }
  }

  void _considerLegacyCandidate(
    MaximumVideoFrameDescriptor descriptor,
    int distance, {
    required int pairing,
    required MaximumVideoFrameDescriptor? predecessor,
  }) {
    final improvesLegacy =
        _legacyCandidate == null || distance < _legacyCandidate!.distance;
    if (!improvesLegacy) {
      // Extra-window maintenance, including cross-pairing replacements, is
      // handled by [_add]. This path must not evict a better existing window.
      return;
    }
    _candidates.removeWhere(
      (entry) =>
          (entry.descriptor.timestamp - descriptor.timestamp)
              .abs()
              .inMilliseconds <
          _minimumSeparationMilliseconds,
    );
    final candidate = _MaximumFrameCandidate(
      descriptor: descriptor,
      distance: distance,
      pairing: pairing,
      predecessor: predecessor,
    );
    _candidates.add(candidate);
    _legacyCandidate = candidate;
    _trimCandidates();
  }

  void _add(
    MaximumVideoFrameDescriptor descriptor,
    int distance, {
    required int pairing,
    MaximumVideoFrameDescriptor? predecessor,
  }) {
    for (var index = 0; index < _candidates.length; index++) {
      final entry = _candidates[index];
      if ((entry.descriptor.timestamp - descriptor.timestamp)
              .abs()
              .inMilliseconds <
          _minimumSeparationMilliseconds) {
        if (identical(entry, _legacyCandidate)) {
          return;
        }
        if (distance < entry.distance) {
          _candidates[index] = _MaximumFrameCandidate(
            descriptor: descriptor,
            distance: distance,
            pairing: pairing,
            predecessor: predecessor,
          );
          break;
        }
        return;
      }
    }
    if (!_candidates.any(
      (entry) => entry.descriptor.frameIndex == descriptor.frameIndex,
    )) {
      _candidates.add(
        _MaximumFrameCandidate(
          descriptor: descriptor,
          distance: distance,
          pairing: pairing,
          predecessor: predecessor,
        ),
      );
    }
    _candidates.sort(_compareCandidates);
    _trimCandidates();
  }

  void _trimCandidates() {
    _candidates.sort(_compareCandidates);
    while (_candidates.length > maximumCandidates) {
      final removableIndex = _candidates.lastIndexWhere(
        (candidate) => !identical(candidate, _legacyCandidate),
      );
      if (removableIndex < 0) {
        break;
      }
      _candidates.removeAt(removableIndex);
    }
  }

  int _compareCandidates(
    _MaximumFrameCandidate first,
    _MaximumFrameCandidate second,
  ) {
    if (identical(first, _legacyCandidate)) {
      return identical(second, _legacyCandidate) ? 0 : -1;
    }
    if (identical(second, _legacyCandidate)) {
      return 1;
    }
    final byDistance = first.distance.compareTo(second.distance);
    if (byDistance != 0) {
      return byDistance;
    }
    return first.descriptor.timestamp.compareTo(second.descriptor.timestamp);
  }
}

/// Retains every valid video's bounded candidate windows for one query.
///
/// Candidate selection is deliberately independent of sensitivity. Vision is
/// the only authoritative acceptance filter, so changing sensitivity cannot
/// make a valid coarse candidate disappear before verification.
class _MaximumSearchShortlist {
  final List<_MaximumFrameShortlist> _shortlists = <_MaximumFrameShortlist>[];

  List<_MaximumFrameShortlist> get shortlists {
    final result = List<_MaximumFrameShortlist>.from(_shortlists)
      ..sort(_compareShortlists);
    return List<_MaximumFrameShortlist>.unmodifiable(result);
  }

  void add(_MaximumFrameShortlist shortlist) {
    if (shortlist.candidates.isEmpty) {
      return;
    }
    _shortlists.add(shortlist);
  }

  int _compareShortlists(
    _MaximumFrameShortlist first,
    _MaximumFrameShortlist second,
  ) {
    final byDistance = first.bestDistance.compareTo(second.bestDistance);
    if (byDistance != 0) {
      return byDistance;
    }
    return first.video.path.compareTo(second.video.path);
  }
}

class _MaximumFrameCandidate {
  _MaximumFrameCandidate({
    required this.descriptor,
    required this.distance,
    required this.pairing,
    this.predecessor,
  });

  final MaximumVideoFrameDescriptor descriptor;
  final int distance;
  final int pairing;
  final MaximumVideoFrameDescriptor? predecessor;
  MaximumVideoFrameDescriptor? successor;

  List<MaximumVideoFrameDescriptor> get verificationDescriptors {
    final result = <MaximumVideoFrameDescriptor>[];
    if (predecessor != null) {
      result.add(predecessor!);
    }
    result.add(descriptor);
    if (successor != null) {
      result.add(successor!);
    }
    final seen = <int>{};
    return result
        .where((value) => seen.add(value.frameIndex))
        .toList(growable: false);
  }

  List<Duration> get verificationTimestamps => verificationDescriptors
      .map((descriptor) => descriptor.timestamp)
      .toList(growable: false);

  List<VideoFramePresentationTime> get verificationPresentationTimes =>
      verificationDescriptors
          .map((descriptor) => descriptor.presentationTime)
          .whereType<VideoFramePresentationTime>()
          .toList(growable: false);
}

final class _MaximumQueryCache {
  const _MaximumQueryCache({
    required this.signature,
    required this.rawMatches,
    required this.summary,
  });

  final String signature;
  final Map<String, ImageLookupMatch> rawMatches;
  final ImageLookupVerificationSummary summary;
}

final class _CachedMaximumResults {
  const _CachedMaximumResults({required this.results, required this.summary});

  final List<ImageLookupResult> results;
  final ImageLookupVerificationSummary summary;
}

final class _MaximumVideoScanResult {
  const _MaximumVideoScanResult({
    required this.shortlists,
    required this.frameCount,
    required this.isValid,
    required this.cancelled,
  });

  final List<_MaximumFrameShortlist?> shortlists;
  final int frameCount;
  final bool isValid;
  final bool cancelled;
}

final class _MaximumSessionVerificationBatch {
  const _MaximumSessionVerificationBatch({
    required this.matchesByQuery,
    required this.failedVideoIds,
    required this.verifiedVideoIds,
  });

  final List<Map<String, ImageLookupMatch>> matchesByQuery;
  final Set<String> failedVideoIds;
  final Set<String> verifiedVideoIds;
}

/// One media type's slice of a candidate snapshot: the exact-search index
/// over that type's hashes plus the positions mapping index rows back onto
/// the full ordered candidate list.
final class _TypeLookupIndex {
  const _TypeLookupIndex(this.index, this.positions);

  final HammingHashIndex index;
  final List<int> positions;
}

/// Exact per-type search over one ordered candidate snapshot.
///
/// The index answers with exactly the rows a brute-force scan finds; matches
/// are re-sorted by (distance, path) so ordering is identical to the legacy
/// scan. [remapped] rebinds a cached index onto fresh candidate objects for
/// the same snapshot without rebuilding.
final class _CandidateLookupIndex {
  const _CandidateLookupIndex(this._candidates, this._byType);

  final List<DuplicateCandidate> _candidates;
  final Map<String, _TypeLookupIndex> _byType;

  _CandidateLookupIndex remapped(List<DuplicateCandidate> candidates) {
    return _CandidateLookupIndex(candidates, _byType);
  }

  List<ImageLookupMatch> matchesFor(
    ImageLookupQuery query,
    int threshold,
  ) {
    final typeIndex = _byType[query.source.mediaType.name];
    if (typeIndex == null) {
      return const <ImageLookupMatch>[];
    }
    final rows = typeIndex.index.within(query.hash, threshold);
    if (rows.isEmpty) {
      return const <ImageLookupMatch>[];
    }
    final matches = <ImageLookupMatch>[
      for (final row in rows)
        ImageLookupMatch(
          candidate: _candidates[typeIndex.positions[row]],
          distance: hammingDistance(
            query.hash,
            _candidates[typeIndex.positions[row]].hash,
          ),
        ),
    ];
    matches.sort((first, second) {
      final byDistance = first.distance.compareTo(second.distance);
      if (byDistance != 0) {
        return byDistance;
      }
      return first.candidate.media.path.compareTo(
        second.candidate.media.path,
      );
    });
    return List<ImageLookupMatch>.unmodifiable(matches);
  }
}

/// Ordered candidate/hash snapshot: the exact primitive vectors for one
/// ordered candidate list (order, identity, path, media type, hash, keeper
/// dimensions). Compared element-wise, so no lossy digest can alias two
/// different libraries onto one cached index or cluster result.
final class _CandidateSnapshot {
  const _CandidateSnapshot({
    required this.ids,
    required this.paths,
    required this.typeNames,
    required this.hashes,
    required this.widths,
    required this.heights,
  });

  /// Captures the snapshot vectors in a single pass over [candidates].
  factory _CandidateSnapshot.capture(List<DuplicateCandidate> candidates) {
    final ids = List<String>.filled(candidates.length, '', growable: false);
    final paths = List<String>.filled(candidates.length, '', growable: false);
    final typeNames = List<String>.filled(
      candidates.length,
      '',
      growable: false,
    );
    final hashes = List<int>.filled(candidates.length, 0, growable: false);
    final widths = List<int>.filled(candidates.length, 0, growable: false);
    final heights = List<int>.filled(candidates.length, 0, growable: false);
    for (var i = 0; i < candidates.length; i++) {
      final candidate = candidates[i];
      ids[i] = candidate.id;
      paths[i] = candidate.media.path;
      typeNames[i] = candidate.media.type.name;
      hashes[i] = candidate.hash;
      widths[i] = candidate.width;
      heights[i] = candidate.height;
    }
    return _CandidateSnapshot(
      ids: List<String>.unmodifiable(ids),
      paths: List<String>.unmodifiable(paths),
      typeNames: List<String>.unmodifiable(typeNames),
      hashes: List<int>.unmodifiable(hashes),
      widths: List<int>.unmodifiable(widths),
      heights: List<int>.unmodifiable(heights),
    );
  }

  final List<String> ids;
  final List<String> paths;
  final List<String> typeNames;
  final List<int> hashes;
  final List<int> widths;
  final List<int> heights;

  /// Exact element-wise comparison against a fresh candidate list, with an
  /// early exit on the first difference.
  bool matches(List<DuplicateCandidate> candidates) {
    if (candidates.length != ids.length) {
      return false;
    }
    for (var i = 0; i < candidates.length; i++) {
      final candidate = candidates[i];
      if (candidate.id != ids[i] ||
          candidate.media.path != paths[i] ||
          candidate.media.type.name != typeNames[i] ||
          candidate.hash != hashes[i] ||
          candidate.width != widths[i] ||
          candidate.height != heights[i]) {
        return false;
      }
    }
    return true;
  }
}

final class _LookupIndexEntry {
  const _LookupIndexEntry(this.key, this.index);

  final _CandidateSnapshot key;
  final _CandidateLookupIndex index;
}

final class _GroupClusterCache {
  _GroupClusterCache(this.snapshot, Map<int, List<List<int>>> clusters)
    : clustersByThreshold = Map<int, List<List<int>>>.from(clusters);

  /// Exact ordered snapshot the cached index positions were computed from.
  final _CandidateSnapshot snapshot;

  /// Raw index-position groups by sensitivity threshold (at most three
  /// entries: one snapshot shared by strict/balanced/loose). Remapped onto
  /// fresh candidates on every hit; dismissals are never cached.
  final Map<int, List<List<int>>> clustersByThreshold;
}
