import 'dart:async';
import 'dart:ffi';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar/isar.dart';
import 'package:media_fast_view/core/models/media_lookup_mode.dart';
import 'package:media_fast_view/core/models/video_frame_lookup_precision.dart';
import 'package:media_fast_view/core/services/isar_database.dart';
import 'package:media_fast_view/core/services/isar_schemas.dart';
import 'package:media_fast_view/features/duplicates/data/data_sources/dismissed_group_data_source.dart';
import 'package:media_fast_view/features/duplicates/data/data_sources/perceptual_hash_data_source.dart';
import 'package:media_fast_view/features/duplicates/data/data_sources/video_maximum_frame_index_data_source.dart';
import 'package:media_fast_view/features/duplicates/data/repositories/duplicate_repository_impl.dart';
import 'package:media_fast_view/features/duplicates/data/services/native_compact_descriptor_generator.dart';
import 'package:media_fast_view/features/duplicates/data/services/native_maximum_video_frame_indexer.dart';
import 'package:media_fast_view/features/duplicates/data/services/native_vision_frame_matcher.dart';
import 'package:media_fast_view/features/duplicates/data/services/preparation_failure_store.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/duplicate_scan_progress.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/duplicate_sensitivity.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/image_lookup_query.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/image_lookup_source.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/perceptual_hash.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/video_maximum_frame_index_chunk.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/video_maximum_frame_index_status.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/video_frame_presentation_time.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/maximum_video_frame_descriptor.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/video_preparation_failure.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';
import 'package:media_fast_view/features/media_library/domain/repositories/media_repository.dart';

class _FakeMediaRepository implements MediaRepository {
  _FakeMediaRepository(this.media);

  final List<MediaEntity> media;

  @override
  Future<List<MediaEntity>> getAllMedia() async => media;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

class _FakeHashDataSource implements PerceptualHashDataSource {
  @override
  Future<Map<String, PerceptualHash>> getByMediaIds(
    Iterable<String> mediaIds,
  ) async => <String, PerceptualHash>{};

  @override
  Future<void> putAll(List<PerceptualHash> hashes) async {}
}

class _FakeDismissedDataSource implements DismissedGroupDataSource {
  @override
  Future<Set<String>> getSignatures() async => <String>{};

  @override
  Future<void> add(String signature) async {}
}

class _RestartableMaximumIndexer implements MaximumVideoFrameIndexer {
  _RestartableMaximumIndexer({required this.failFirstAttempt});

  final bool failFirstAttempt;
  var calls = 0;

  @override
  Stream<NativeMaximumVideoFrameChunk> index({
    required String requestId,
    required String path,
    String? bookmarkData,
    DuplicateScanCancellation? cancellation,
  }) async* {
    calls++;
    if (failFirstAttempt) {
      throw PlatformException(
        code: '-11829',
        message: 'The media could not be opened.',
        details: <String, Object?>{
          'nativeErrorDomain': 'AVFoundationErrorDomain',
          'nativeErrorCode': -11829,
          'underlyingErrorDomain': 'NSOSStatusErrorDomain',
          'underlyingErrorCode': -12848,
          'underlyingError': 'The media could not be opened.',
          'diagnosis': 'The video could not be opened for frame indexing.',
        },
      );
    }
    yield NativeMaximumVideoFrameChunk(
      frames: <NativeMaximumVideoFrame>[
        NativeMaximumVideoFrame(
          frameIndex: 0,
          timestamp: Duration.zero,
          presentationTime: const VideoFramePresentationTime(
            value: 0,
            timescale: 600,
          ),
          fullFrameHash: 0,
          centerCropHash: 0,
          width: 1920,
          height: 1080,
        ),
      ],
      isComplete: true,
    );
  }

  @override
  Future<void> cancel(String requestId) async {}
}

class _FixedCompactDescriptorGenerator
    implements CompactImageDescriptorGenerator {
  @override
  Future<NativeCompactImageDescriptor?> generate({
    required String path,
    String? bookmarkData,
  }) async => const NativeCompactImageDescriptor(
    fullFrameHash: 0,
    centerCropHash: 0,
    width: 800,
    height: 600,
  );
}

class _MatchingVisionFrameMatcher implements CancellableVisionFrameMatcher {
  @override
  Future<List<VisionFrameMatch>> match({
    required String queryPath,
    String? queryBookmarkData,
    required List<VisionFrameCandidateRequest> candidates,
    DuplicateScanCancellation? cancellation,
  }) async {
    return <VisionFrameMatch>[
      for (final candidate in candidates)
        VisionFrameMatch(
          mediaId: candidate.mediaId,
          queryId: candidate.queryId,
          distance: 0,
          timestamp: candidate.timestamp,
          positionPercent: 50,
          presentationTime: candidate.presentationTime,
        ),
    ];
  }

  @override
  Future<List<VisionFrameMatch>> matchCancellable({
    required String requestId,
    required String queryPath,
    String? queryBookmarkData,
    required List<VisionFrameCandidateRequest> candidates,
    DuplicateScanCancellation? cancellation,
  }) {
    return match(
      queryPath: queryPath,
      queryBookmarkData: queryBookmarkData,
      candidates: candidates,
      cancellation: cancellation,
    );
  }

  @override
  Future<void> cancel(String requestId) async {}
}

MediaEntity _video() {
  return MediaEntity(
    id: 'video',
    path: '/library/video.mp4',
    name: 'video.mp4',
    type: MediaType.video,
    size: 1000,
    lastModified: DateTime(2024),
    tagIds: const <String>[],
    directoryId: 'directory',
  );
}

VideoMaximumFrameIndexStatus _status(
  MediaEntity video, {
  required int frameCount,
  required int chunkCount,
  MaximumVideoFrameIndexState state = MaximumVideoFrameIndexState.building,
}) {
  return VideoMaximumFrameIndexStatus(
    mediaId: video.id,
    fingerprint: maximumVideoFrameLookupFingerprint(
      size: video.size,
      lastModified: video.lastModified,
    ),
    sourceSize: video.size,
    sourceLastModified: video.lastModified,
    descriptorVersion: maximumVideoFrameDescriptorVersion,
    visionRevision: maximumVideoFrameVisionRevision,
    frameCount: frameCount,
    chunkCount: chunkCount,
    state: state,
    computedAt: DateTime(2024),
  );
}

MaximumVideoFrameDescriptor _descriptor(
  MediaEntity video, {
  required int frameIndex,
}) {
  return MaximumVideoFrameDescriptor(
    mediaId: video.id,
    frameIndex: frameIndex,
    timestamp: Duration(seconds: frameIndex),
    fullFrameHash: 0,
    centerCropHash: 0,
    width: 1920,
    height: 1080,
    presentationTime: VideoFramePresentationTime(
      value: frameIndex * 600,
      timescale: 600,
    ),
  );
}

VideoMaximumFrameIndexChunk _chunk(
  MediaEntity video, {
  required int chunkIndex,
  required List<int> frameIndexes,
}) {
  final status = _status(video, frameCount: 2, chunkCount: 2);
  return VideoMaximumFrameIndexChunk(
    mediaId: video.id,
    chunkIndex: chunkIndex,
    fingerprint: status.fingerprint,
    descriptors: <MaximumVideoFrameDescriptor>[
      for (final frameIndex in frameIndexes)
        _descriptor(video, frameIndex: frameIndex),
    ],
    computedAt: DateTime(2024),
  );
}

Future<IsarDatabase> _openDatabase(Directory directory) async {
  final database = IsarDatabase(
    schemas: isarCollectionSchemas,
    name: 'video_preparation_persistence_integration',
    directoryResolver: () async => directory,
  );
  await database.open();
  return database;
}

DuplicateRepositoryImpl _repository({
  required MediaEntity video,
  required VideoMaximumFrameIndexDataSource dataSource,
  required MaximumVideoFrameIndexer indexer,
  required PreparationFailureStore failureStore,
}) {
  return DuplicateRepositoryImpl(
    mediaRepository: _FakeMediaRepository(<MediaEntity>[video]),
    hashDataSource: _FakeHashDataSource(),
    dismissedDataSource: _FakeDismissedDataSource(),
    videoMaximumFrameIndexDataSource: dataSource,
    maximumVideoFrameIndexer: indexer,
    compactDescriptorGenerator: _FixedCompactDescriptorGenerator(),
    visionFrameMatcher: _MatchingVisionFrameMatcher(),
    preparationFailureStore: failureStore,
  );
}

ImageLookupQuery _query() {
  return ImageLookupQuery(
    source: ImageLookupSource(
      path: '/queries/query.jpg',
      name: 'query.jpg',
      size: 10,
      lastModified: DateTime(2024),
    ),
    hash: 0,
    width: 800,
    height: 600,
  );
}

const _corePath =
    'macos/Flutter/ephemeral/.symlinks/plugins/'
    'isar_flutter_libs/macos/libisar.dylib';

void main() {
  final canRun = Platform.isMacOS && File(_corePath).existsSync();
  setUpAll(() async {
    if (!canRun) {
      return;
    }
    await Isar.initializeIsarCore(
      libraries: <Abi, String>{
        Abi.macosArm64: File(_corePath).absolute.path,
        Abi.macosX64: File(_corePath).absolute.path,
      },
    );
  });

  test(
    'persists opening failure across restart and retries the same metadata',
    () async {
      final video = _video();
      final databaseDirectory = await Directory.systemTemp.createTemp(
        'video-index-database-',
      );
      final failureDirectory = await Directory.systemTemp.createTemp(
        'video-index-failures-',
      );
      addTearDown(() async {
        if (await databaseDirectory.exists()) {
          await databaseDirectory.delete(recursive: true);
        }
        if (await failureDirectory.exists()) {
          await failureDirectory.delete(recursive: true);
        }
      });

      final firstDatabase = await _openDatabase(databaseDirectory);
      addTearDown(firstDatabase.close);
      final firstDataSource = IsarVideoMaximumFrameIndexDataSource(
        firstDatabase,
      );
      final firstFailureStore = PreparationFailureStore(
        rootDirectory: failureDirectory,
      );
      final firstIndexer = _RestartableMaximumIndexer(failFirstAttempt: true);
      final firstRepository = _repository(
        video: video,
        dataSource: firstDataSource,
        indexer: firstIndexer,
        failureStore: firstFailureStore,
      );

      final firstEvents = await firstRepository
          .hashVideoFrames(lookupPrecision: VideoFrameLookupPrecision.maximum)
          .toList();

      expect(firstIndexer.calls, 1);
      expect(firstEvents.last.failed, 1);
      expect(firstEvents.last.outcome, isA<VideoPreparationFailed>());
      expect(
        (firstEvents.last.outcome! as VideoPreparationFailed)
            .failure!
            .nativeErrorDomain,
        'AVFoundationErrorDomain',
      );
      expect(
        (firstEvents.last.outcome! as VideoPreparationFailed)
            .failure!
            .nativeErrorCode,
        -11829,
      );
      expect(
        (firstEvents.last.outcome! as VideoPreparationFailed)
            .failure!
            .underlyingErrorCode,
        -12848,
      );
      expect(await firstDataSource.getStatuses(<String>[video.id]), isEmpty);
      await firstDatabase.close();

      final restartedDatabase = await _openDatabase(databaseDirectory);
      addTearDown(restartedDatabase.close);
      final restartedDataSource = IsarVideoMaximumFrameIndexDataSource(
        restartedDatabase,
      );
      final restartedFailureStore = PreparationFailureStore(
        rootDirectory: failureDirectory,
      );
      final retryIndexer = _RestartableMaximumIndexer(failFirstAttempt: false);
      final restartedRepository = _repository(
        video: video,
        dataSource: restartedDataSource,
        indexer: retryIndexer,
        failureStore: restartedFailureStore,
      );

      final suppressedEvents = await restartedRepository
          .hashVideoFrames(lookupPrecision: VideoFrameLookupPrecision.maximum)
          .toList();

      expect(retryIndexer.calls, 0);
      expect(suppressedEvents.last.failed, 1);
      expect(suppressedEvents.last.excludedFailureCount, 1);
      expect(
        (suppressedEvents.last.outcome! as VideoPreparationFailed)
            .failure!
            .previouslyFailed,
        isTrue,
      );
      final persistedFailure = await restartedFailureStore.getFailure(
        profileId: 'default',
        mediaId: video.id,
        pipeline: VideoPreparationPipeline.maximum,
      );
      expect(persistedFailure, isNotNull);
      expect(persistedFailure!.nativeErrorCode, -11829);
      expect(persistedFailure.underlyingErrorCode, -12848);

      final retryEvents = await restartedRepository
          .hashVideoFrames(
            lookupPrecision: VideoFrameLookupPrecision.maximum,
            retryFailed: true,
          )
          .toList();

      expect(retryIndexer.calls, 1);
      expect(retryEvents.last.failed, 0);
      expect(retryEvents.last.outcome, isA<VideoPreparationSucceeded>());
      final completeStatus = (await restartedDataSource.getStatuses(<String>[
        video.id,
      ]))[video.id];
      expect(completeStatus, isNotNull);
      expect(completeStatus!.isComplete, isTrue);
      expect(
        await restartedDataSource.hasCompleteChunks(completeStatus),
        isTrue,
      );
      expect(
        await restartedFailureStore.getFailures(
          profileId: 'default',
          pipeline: VideoPreparationPipeline.maximum,
        ),
        isEmpty,
      );

      final search = await restartedRepository.rematchImageQueries(
        queries: <ImageLookupQuery>[_query()],
        sensitivity: DuplicateSensitivity.strict,
        lookupMode: MediaLookupMode.videoFromFrame,
        lookupPrecision: VideoFrameLookupPrecision.maximum,
      );
      expect(search.searchedLibraryImages, 1);
      expect(search.results.single.matches.single.candidate.id, video.id);

      await restartedDatabase.close();
    },
    skip: canRun ? false : 'Requires the bundled macOS Isar core.',
  );

  test(
    'real Isar validation keeps missing and noncontiguous indexes unsearchable',
    () async {
      final video = _video();
      final databaseDirectory = await Directory.systemTemp.createTemp(
        'video-index-validation-',
      );
      final failureDirectory = await Directory.systemTemp.createTemp(
        'video-index-validation-failures-',
      );
      addTearDown(() async {
        if (await databaseDirectory.exists()) {
          await databaseDirectory.delete(recursive: true);
        }
        if (await failureDirectory.exists()) {
          await failureDirectory.delete(recursive: true);
        }
      });

      final database = await _openDatabase(databaseDirectory);
      addTearDown(database.close);
      final dataSource = IsarVideoMaximumFrameIndexDataSource(database);
      final generation = dataSource.generation;

      final missingStatus = _status(video, frameCount: 2, chunkCount: 2);
      expect(
        await dataSource.beginIfCurrentAttempt(missingStatus, generation, 1),
        isTrue,
      );
      expect(
        await dataSource.putChunkIfCurrentAttempt(
          _chunk(video, chunkIndex: 0, frameIndexes: <int>[0]),
          generation,
          1,
        ),
        isTrue,
      );
      await expectLater(
        dataSource.completeIfCurrentAttempt(
          missingStatus.copyWith(state: MaximumVideoFrameIndexState.complete),
          generation,
          1,
        ),
        throwsA(
          isA<MaximumVideoFrameIndexValidationException>().having(
            (error) => error.message,
            'message',
            allOf(contains('expected 2 chunks'), contains('found 1 chunks')),
          ),
        ),
      );

      final noncontiguousStatus = _status(video, frameCount: 2, chunkCount: 2);
      expect(
        await dataSource.beginIfCurrentAttempt(
          noncontiguousStatus,
          generation,
          2,
        ),
        isTrue,
      );
      expect(
        await dataSource.putChunkIfCurrentAttempt(
          _chunk(video, chunkIndex: 1, frameIndexes: <int>[1]),
          generation,
          2,
        ),
        isTrue,
      );
      await expectLater(
        dataSource.completeIfCurrentAttempt(
          noncontiguousStatus.copyWith(
            state: MaximumVideoFrameIndexState.complete,
          ),
          generation,
          2,
        ),
        throwsA(
          isA<MaximumVideoFrameIndexValidationException>().having(
            (error) => error.message,
            'message',
            contains('expected chunk 0 but found 1'),
          ),
        ),
      );

      final status = (await dataSource.getStatuses(<String>[
        video.id,
      ]))[video.id];
      expect(status, isNotNull);
      expect(status!.isComplete, isFalse);
      expect(await dataSource.hasCompleteChunks(status), isFalse);

      final repository = _repository(
        video: video,
        dataSource: dataSource,
        indexer: _RestartableMaximumIndexer(failFirstAttempt: false),
        failureStore: PreparationFailureStore(rootDirectory: failureDirectory),
      );
      final search = await repository.rematchImageQueries(
        queries: <ImageLookupQuery>[_query()],
        sensitivity: DuplicateSensitivity.strict,
        lookupMode: MediaLookupMode.videoFromFrame,
        lookupPrecision: VideoFrameLookupPrecision.maximum,
      );
      expect(search.searchedLibraryImages, 0);
      expect(search.results.single.matches, isEmpty);

      await database.close();
    },
    skip: canRun ? false : 'Requires the bundled macOS Isar core.',
  );
}
