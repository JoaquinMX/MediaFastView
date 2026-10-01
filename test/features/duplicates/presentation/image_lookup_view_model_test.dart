import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/core/models/media_lookup_mode.dart';
import 'package:media_fast_view/core/models/video_frame_lookup_precision.dart';
import 'package:media_fast_view/core/services/bookmark_service.dart';
import 'package:media_fast_view/features/duplicates/data/services/image_lookup_file_picker.dart';
import 'package:media_fast_view/features/duplicates/data/services/image_lookup_asset_store.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/duplicate_library_coverage.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/duplicate_candidate.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/duplicate_scan_progress.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/duplicate_sensitivity.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/image_lookup_batch.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/image_lookup_match.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/image_lookup_progress.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/image_lookup_query.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/image_lookup_result.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/image_lookup_session.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/image_lookup_source.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/image_lookup_update.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/image_lookup_verification_summary.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/video_frame_index_coverage.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/video_preparation_failure.dart';
import 'package:media_fast_view/features/duplicates/domain/repositories/duplicate_repository.dart';
import 'package:media_fast_view/features/duplicates/domain/repositories/image_lookup_history_repository.dart';
import 'package:media_fast_view/features/duplicates/domain/use_cases/find_image_matches_use_case.dart';
import 'package:media_fast_view/features/duplicates/domain/use_cases/get_duplicate_library_coverage_use_case.dart';
import 'package:media_fast_view/features/duplicates/domain/use_cases/get_video_frame_index_coverage_use_case.dart';
import 'package:media_fast_view/features/duplicates/domain/use_cases/prepare_video_frame_index_use_case.dart';
import 'package:media_fast_view/features/duplicates/domain/use_cases/scan_for_duplicates_use_case.dart';
import 'package:media_fast_view/features/duplicates/presentation/view_models/image_lookup_view_model.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';

class _FakeDuplicateRepository implements DuplicateRepository {
  DuplicateLibraryCoverage coverage = const DuplicateLibraryCoverage(
    totalImages: 1,
    readyImages: 1,
  );
  VideoFrameIndexCoverage videoFrameCoverage = const VideoFrameIndexCoverage(
    totalVideos: 0,
    readyVideos: 0,
  );
  late ImageLookupBatch batch;
  ImageLookupBatch? rematchedBatch;
  final Completer<void> scanGate = Completer<void>();
  final Completer<void> findStarted = Completer<void>();
  Completer<void>? videoPreparationGate;
  Completer<void>? findGate;
  Completer<void>? rematchGate;
  void Function(ImageLookupUpdate update)? findUpdate;
  var rematchCalls = 0;
  Set<MediaType>? coverageMediaTypes;
  Set<MediaType>? scanMediaTypes;
  final List<bool> scanRetryFlags = <bool>[];
  final List<bool> videoRetryFlags = <bool>[];
  final List<bool> trackVideoPreparationFlags = <bool>[];
  MediaLookupMode? lookupMode;
  VideoFrameLookupPrecision? lookupPrecision;
  List<ImageLookupSource>? lookupSources;
  bool failVideoPreparation = false;
  var scanCalls = 0;
  int videoPreparationFailedCount = 0;
  DuplicateScanProgress? videoPreparationInitialProgress;
  DuplicateScanProgress? videoPreparationProgress;
  Object? videoPreparationError;
  DuplicateScanProgress? scanProgress;
  Object? scanError;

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
    lookupSources = List<ImageLookupSource>.unmodifiable(sources);
    this.lookupMode = lookupMode;
    this.lookupPrecision = lookupPrecision;
    findUpdate = onUpdate;
    if (!findStarted.isCompleted) {
      findStarted.complete();
    }
    onProgress?.call(
      ImageLookupProgress(
        stage: ImageLookupProgressStage.searchingIndexedMedia,
        processed: sources.length,
        total: sources.length,
      ),
    );
    final gate = findGate;
    if (gate != null) {
      await gate.future;
    }
    final summary =
        batch.verificationSummary ?? const ImageLookupVerificationSummary();
    onUpdate?.call(
      ImageLookupUpdate(
        progress: ImageLookupProgress(
          stage: ImageLookupProgressStage.verifyingVideoFrames,
          processed: summary.verifiedVideoCount,
          total: summary.eligibleVideoCount,
        ),
        results: batch.results,
        verificationSummary: summary,
      ),
    );
    return batch;
  }

  @override
  Future<VideoFrameIndexCoverage> getVideoFrameIndexCoverage({
    VideoFrameLookupPrecision lookupPrecision =
        VideoFrameLookupPrecision.standard,
  }) async {
    return videoFrameCoverage;
  }

  @override
  Future<DuplicateLibraryCoverage> getLibraryCoverage({
    Set<MediaType> mediaTypes = const <MediaType>{MediaType.image},
  }) async {
    coverageMediaTypes = mediaTypes;
    return coverage;
  }

  @override
  Stream<DuplicateScanProgress> hashVideoFrames({
    DuplicateScanCancellation? cancellation,
    VideoFrameLookupPrecision lookupPrecision =
        VideoFrameLookupPrecision.standard,
    bool retryFailed = false,
  }) async* {
    this.lookupPrecision = lookupPrecision;
    videoRetryFlags.add(retryFailed);
    yield videoPreparationInitialProgress ??
        const DuplicateScanProgress(processed: 0, total: 1);
    final gate = videoPreparationGate;
    if (gate != null) {
      await gate.future;
    }
    final preparationError = videoPreparationError;
    if (preparationError != null) {
      throw preparationError;
    }
    final prepared = videoPreparationProgress;
    if (prepared != null) {
      yield prepared;
      return;
    }
    yield DuplicateScanProgress(
      processed: 1,
      total: 1,
      failed: failVideoPreparation ? 1 : videoPreparationFailedCount,
      isComplete: !(cancellation?.isCancelled ?? false),
      isCancelled: cancellation?.isCancelled ?? false,
    );
  }

  @override
  Stream<DuplicateScanProgress> hashLibrary({
    DuplicateScanCancellation? cancellation,
    Set<MediaType> mediaTypes = const <MediaType>{MediaType.image},
    bool retryFailed = false,
    bool trackVideoPreparation = false,
  }) async* {
    scanCalls++;
    scanMediaTypes = mediaTypes;
    scanRetryFlags.add(retryFailed);
    trackVideoPreparationFlags.add(trackVideoPreparation);
    yield const DuplicateScanProgress(processed: 0, total: 1);
    await scanGate.future;
    final preparationError = scanError;
    if (preparationError != null) {
      throw preparationError;
    }
    final prepared = scanProgress;
    if (prepared != null) {
      yield prepared;
      return;
    }
    yield DuplicateScanProgress(
      processed: 0,
      total: 1,
      isCancelled: cancellation?.isCancelled ?? false,
      isComplete: !(cancellation?.isCancelled ?? false),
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
    rematchCalls++;
    onProgress?.call(
      ImageLookupProgress(
        stage: ImageLookupProgressStage.searchingIndexedMedia,
        processed: queries.length,
        total: queries.length,
      ),
    );
    onUpdate?.call(
      ImageLookupUpdate(
        progress: ImageLookupProgress(
          stage: ImageLookupProgressStage.searchingIndexedMedia,
          processed: queries.length,
          total: queries.length,
        ),
        results: (rematchedBatch ?? batch).results,
        verificationSummary:
            (rematchedBatch ?? batch).verificationSummary ??
            const ImageLookupVerificationSummary(),
      ),
    );
    final gate = rematchGate;
    if (gate != null) {
      await gate.future;
    }
    return rematchedBatch ?? batch;
  }

  @override
  Future<List<VideoPreparationFailure>> getVideoPreparationFailures({
    VideoPreparationPipeline? pipeline,
  }) async => const <VideoPreparationFailure>[];

  @override
  Future<void> clearVideoPreparationFailures({
    VideoPreparationPipeline? pipeline,
  }) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

class _FakeFilePicker implements MediaLookupFilePicker {
  _FakeFilePicker(this.sources);

  final List<ImageLookupSource> sources;
  Set<MediaType>? allowedMediaTypes;

  @override
  Future<List<ImageLookupSource>> pickMedia({
    Set<MediaType> allowedMediaTypes = const <MediaType>{
      MediaType.image,
      MediaType.video,
    },
  }) async {
    this.allowedMediaTypes = allowedMediaTypes;
    return sources;
  }

  @override
  Future<List<ImageLookupSource>> sourcesFromPaths(
    Iterable<String> paths, {
    Set<MediaType> allowedMediaTypes = const <MediaType>{
      MediaType.image,
      MediaType.video,
    },
  }) async {
    this.allowedMediaTypes = allowedMediaTypes;
    return sources;
  }
}

class _FakeHistoryRepository implements ImageLookupHistoryRepository {
  final List<ImageLookupSession> sessions = <ImageLookupSession>[];

  @override
  Future<void> clear(String profileId) async {
    sessions.removeWhere((session) => session.profileId == profileId);
  }

  @override
  Future<void> delete(String sessionId) async {
    sessions.removeWhere((session) => session.id == sessionId);
  }

  @override
  Future<List<ImageLookupSession>> load(String profileId) async => sessions
      .where((session) => session.profileId == profileId)
      .toList(growable: false);

  @override
  Future<void> save(ImageLookupSession session) async {
    sessions.removeWhere((existing) => existing.id == session.id);
    sessions.add(session);
  }
}

class _TrackingAssetStore implements ImageLookupAssetStore {
  int acquireCalls = 0;
  int releaseCalls = 0;
  int delayedReleases = 0;
  Completer<void>? releaseGate;
  final List<ImageLookupAssetLease> activeLeases = <ImageLookupAssetLease>[];

  @override
  Future<void> initialize({
    Map<String, Iterable<String>> historyReferences =
        const <String, Iterable<String>>{},
  }) async {}

  @override
  Future<ImageLookupManagedAsset> saveAsset({
    required String profileId,
    required String originalUrl,
    required Uint8List bytes,
    String? assetId,
  }) => throw UnimplementedError();

  @override
  Future<ImageLookupAssetStaging> beginAsset({
    required String profileId,
    required String originalUrl,
    String? assetId,
  }) => throw UnimplementedError();

  @override
  Future<ImageLookupManagedAsset> commitAsset(
    ImageLookupAssetStaging staging,
  ) => throw UnimplementedError();

  @override
  Future<void> discardAsset(ImageLookupAssetStaging staging) async {}

  @override
  Future<void> discardCommittedAsset({
    required String profileId,
    required String assetId,
  }) async {}

  @override
  Future<ImageLookupAssetLease> acquire({
    required String profileId,
    required String assetId,
    required String ownerId,
  }) async {
    final token = 'lease-${acquireCalls++}';
    final lease = ImageLookupAssetLease(
      profileId: profileId,
      assetId: assetId,
      ownerId: ownerId,
      token: token,
    );
    activeLeases.add(lease);
    return lease;
  }

  @override
  Future<ImageLookupAssetLease> transfer(
    ImageLookupAssetLease lease, {
    required String ownerId,
  }) => throw UnimplementedError();

  @override
  Future<void> release(ImageLookupAssetLease lease) async {
    releaseCalls++;
    activeLeases.removeWhere((candidate) => identical(candidate, lease));
    if (delayedReleases <= 0) {
      return;
    }
    delayedReleases--;
    final gate = releaseGate;
    if (gate != null) {
      await gate.future;
    }
  }

  @override
  Future<void> retainHistoryReferences(
    String profileId,
    Iterable<String> assetIds,
  ) async {}

  @override
  Future<void> releaseHistoryReferences(
    String profileId,
    Iterable<String> assetIds,
  ) async {}

  @override
  Future<String?> resolvePath({
    required String profileId,
    required String assetId,
  }) async => null;

  @override
  Future<void> clearProfile(String profileId) async {}

  @override
  Future<void> deleteProfile(String profileId) async {}
}

ImageLookupSource _source({MediaType mediaType = MediaType.image}) =>
    ImageLookupSource(
      path: mediaType == MediaType.video ? '/query.mov' : '/query.jpg',
      name: mediaType == MediaType.video ? 'query.mov' : 'query.jpg',
      size: 100,
      lastModified: DateTime(2024),
      mediaType: mediaType,
    );

ImageLookupSource _managedSource() => _source().copyWith(
  originalUrl: 'https://cdn.example/query.jpg',
  cachedAssetId: 'asset-query',
);

ImageLookupBatch _batch(
  ImageLookupSource source, {
  int searchedLibraryImages = 4,
  List<ImageLookupMatch> matches = const <ImageLookupMatch>[],
  ImageLookupVerificationSummary? verificationSummary,
}) => ImageLookupBatch(
  searchedLibraryImages: searchedLibraryImages,
  verificationSummary: verificationSummary,
  results: <ImageLookupResult>[
    ImageLookupResult(
      source: source,
      query: ImageLookupQuery(source: source, hash: 0, width: 800, height: 600),
      matches: matches,
    ),
  ],
);

ImageLookupBatch _batchForSources(
  List<ImageLookupSource> sources, {
  int searchedLibraryImages = 4,
}) => ImageLookupBatch(
  searchedLibraryImages: searchedLibraryImages,
  results: <ImageLookupResult>[
    for (final source in sources)
      ImageLookupResult(
        source: source,
        query: ImageLookupQuery(
          source: source,
          hash: 0,
          width: 800,
          height: 600,
        ),
        matches: const <ImageLookupMatch>[],
      ),
  ],
);

ImageLookupMatch _testMatch() => ImageLookupMatch(
  candidate: DuplicateCandidate(
    media: MediaEntity(
      id: 'matched-media',
      path: '/library/matched.jpg',
      name: 'matched.jpg',
      type: MediaType.image,
      size: 200,
      lastModified: DateTime(2024),
      tagIds: const <String>[],
      directoryId: 'directory',
    ),
    width: 800,
    height: 600,
    hash: 1,
  ),
  distance: 0,
);

ImageLookupViewModel _viewModel({
  required _FakeDuplicateRepository duplicateRepository,
  required _FakeHistoryRepository historyRepository,
  bool historyEnabled = true,
  MediaLookupMode initialLookupMode = MediaLookupMode.mediaMatches,
  Future<void> Function(MediaLookupMode mode)? saveLookupMode,
  _FakeFilePicker? filePicker,
  ImageLookupAssetStore? imageLinkAssetStore,
  Future<ImageLookupAssetStore>? imageLinkAssetStoreFuture,
  VideoFrameLookupPrecision initialLookupPrecision =
      VideoFrameLookupPrecision.standard,
  Future<void> Function(VideoFrameLookupPrecision precision)?
  saveLookupPrecision,
}) {
  final source = _source();
  return ImageLookupViewModel(
    profileId: 'profile-a',
    scanUseCase: ScanForDuplicatesUseCase(duplicateRepository),
    coverageUseCase: GetDuplicateLibraryCoverageUseCase(duplicateRepository),
    videoFrameCoverageUseCase: GetVideoFrameIndexCoverageUseCase(
      duplicateRepository,
    ),
    prepareVideoFramesUseCase: PrepareVideoFrameIndexUseCase(
      duplicateRepository,
    ),
    findMatchesUseCase: FindImageMatchesUseCase(duplicateRepository),
    filePicker: filePicker ?? _FakeFilePicker(<ImageLookupSource>[source]),
    historyRepository: historyRepository,
    bookmarkService: BookmarkService.instance,
    isHistoryEnabled: () => historyEnabled,
    saveLookupMode: saveLookupMode ?? (_) async {},
    initialLookupMode: initialLookupMode,
    initialLookupPrecision: initialLookupPrecision,
    saveLookupPrecision: saveLookupPrecision,
    imageLinkAssetStore:
        imageLinkAssetStoreFuture ??
        (imageLinkAssetStore == null
            ? null
            : Future<ImageLookupAssetStore>.value(imageLinkAssetStore)),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'completed lookup is exposed and saved when history is enabled',
    () async {
      final source = _source();
      final duplicateRepository = _FakeDuplicateRepository()
        ..batch = _batch(source);
      final historyRepository = _FakeHistoryRepository();
      final viewModel = _viewModel(
        duplicateRepository: duplicateRepository,
        historyRepository: historyRepository,
      );

      await viewModel.startLookup(<ImageLookupSource>[source]);

      final phase = viewModel.state.phase as ImageLookupResults;
      expect(phase.session.results.single.source.path, source.path);
      expect(phase.session.searchedLibraryImages, 4);
      expect(historyRepository.sessions, hasLength(1));
      viewModel.dispose();
    },
  );

  test('storage warning is retained in result and history snapshots', () async {
    final source = _source();
    final duplicateRepository = _FakeDuplicateRepository()
      ..coverage = const DuplicateLibraryCoverage(
        totalImages: 2,
        readyImages: 1,
      )
      ..scanProgress = const DuplicateScanProgress(
        processed: 2,
        total: 2,
        isComplete: true,
        storageWarning: 'Diagnostic storage is unavailable.',
      )
      ..batch = _batch(source);
    duplicateRepository.scanGate.complete();
    final historyRepository = _FakeHistoryRepository();
    final viewModel = _viewModel(
      duplicateRepository: duplicateRepository,
      historyRepository: historyRepository,
    );

    await viewModel.startLookup(<ImageLookupSource>[source]);

    final phase = viewModel.state.phase as ImageLookupResults;
    expect(
      phase.session.preparationSummary?.storageWarning,
      'Diagnostic storage is unavailable.',
    );
    expect(
      historyRepository.sessions.single.preparationSummary?.storageWarning,
      'Diagnostic storage is unavailable.',
    );
    viewModel.dispose();
  });

  test('video lookup prepares and searches only indexed videos', () async {
    final source = _source(mediaType: MediaType.video);
    final duplicateRepository = _FakeDuplicateRepository()
      ..coverage = const DuplicateLibraryCoverage(
        totalImages: 2,
        readyImages: 1,
      )
      ..scanProgress = const DuplicateScanProgress(
        processed: 2,
        total: 2,
        isComplete: true,
      )
      ..batch = _batch(source);
    duplicateRepository.scanGate.complete();
    final viewModel = ImageLookupViewModel(
      profileId: 'profile-a',
      scanUseCase: ScanForDuplicatesUseCase(duplicateRepository),
      coverageUseCase: GetDuplicateLibraryCoverageUseCase(duplicateRepository),
      videoFrameCoverageUseCase: GetVideoFrameIndexCoverageUseCase(
        duplicateRepository,
      ),
      prepareVideoFramesUseCase: PrepareVideoFrameIndexUseCase(
        duplicateRepository,
      ),
      findMatchesUseCase: FindImageMatchesUseCase(duplicateRepository),
      filePicker: _FakeFilePicker(<ImageLookupSource>[source]),
      historyRepository: _FakeHistoryRepository(),
      bookmarkService: BookmarkService.instance,
      isHistoryEnabled: () => false,
      saveLookupMode: (_) async {},
    );

    await viewModel.startLookup(<ImageLookupSource>[source]);

    expect(duplicateRepository.coverageMediaTypes, <MediaType>{
      MediaType.video,
    });
    expect(duplicateRepository.trackVideoPreparationFlags, <bool>[true]);
    expect(viewModel.state.phase, isA<ImageLookupResults>());
    viewModel.dispose();
  });

  test(
    'video-from-frame mode searches the frame index and requests images',
    () async {
      final source = _source();
      final picker = _FakeFilePicker(<ImageLookupSource>[source]);
      final duplicateRepository = _FakeDuplicateRepository()
        ..videoFrameCoverage = const VideoFrameIndexCoverage(
          totalVideos: 2,
          readyVideos: 2,
        )
        ..batch = _batch(source, searchedLibraryImages: 2);
      final viewModel = _viewModel(
        duplicateRepository: duplicateRepository,
        historyRepository: _FakeHistoryRepository(),
        historyEnabled: false,
        initialLookupMode: MediaLookupMode.videoFromFrame,
        filePicker: picker,
      );

      await viewModel.pickMedia();

      expect(picker.allowedMediaTypes, <MediaType>{MediaType.image});
      expect(duplicateRepository.lookupMode, MediaLookupMode.videoFromFrame);
      final phase = viewModel.state.phase as ImageLookupResults;
      expect(phase.session.lookupMode, MediaLookupMode.videoFromFrame);
      viewModel.dispose();
    },
  );

  test(
    'video-from-frames action reuses only image queries at current precision',
    () async {
      final imageSource = _source();
      final videoSource = _source(mediaType: MediaType.video);
      final duplicateRepository = _FakeDuplicateRepository()
        ..batch = _batchForSources(<ImageLookupSource>[
          imageSource,
          videoSource,
        ], searchedLibraryImages: 2)
        ..videoFrameCoverage = const VideoFrameIndexCoverage(
          totalVideos: 2,
          readyVideos: 2,
        );
      final savedModes = <MediaLookupMode>[];
      final viewModel = _viewModel(
        duplicateRepository: duplicateRepository,
        historyRepository: _FakeHistoryRepository(),
        saveLookupMode: (mode) async => savedModes.add(mode),
        initialLookupPrecision: VideoFrameLookupPrecision.maximum,
      );

      await viewModel.startLookup(<ImageLookupSource>[
        imageSource,
        videoSource,
      ]);

      expect(viewModel.canSearchVideosFromFrames, isTrue);
      await viewModel.searchVideosFromFrames();

      expect(duplicateRepository.lookupMode, MediaLookupMode.videoFromFrame);
      expect(duplicateRepository.lookupSources, hasLength(1));
      expect(duplicateRepository.lookupSources!.single, same(imageSource));
      expect(
        duplicateRepository.lookupPrecision,
        VideoFrameLookupPrecision.maximum,
      );
      expect(savedModes, <MediaLookupMode>[MediaLookupMode.videoFromFrame]);
      expect(viewModel.state.lookupMode, MediaLookupMode.videoFromFrame);
      expect(viewModel.canSearchVideosFromFrames, isFalse);
      viewModel.dispose();
    },
  );

  test('video-from-frames action is hidden for video-only results', () async {
    final source = _source(mediaType: MediaType.video);
    final duplicateRepository = _FakeDuplicateRepository()
      ..batch = _batch(source);
    final viewModel = _viewModel(
      duplicateRepository: duplicateRepository,
      historyRepository: _FakeHistoryRepository(),
    );

    await viewModel.startLookup(<ImageLookupSource>[source]);

    expect(viewModel.canSearchVideosFromFrames, isFalse);
    viewModel.dispose();
  });

  test('video-from-frames action retains handed-off image leases', () async {
    final imageSource = _managedSource();
    final videoSource = _source(mediaType: MediaType.video);
    final duplicateRepository = _FakeDuplicateRepository()
      ..batch = _batchForSources(<ImageLookupSource>[imageSource, videoSource])
      ..videoFrameCoverage = const VideoFrameIndexCoverage(
        totalVideos: 1,
        readyVideos: 1,
      );
    final store = _TrackingAssetStore();
    final handedOffLease = await store.acquire(
      profileId: 'profile-a',
      assetId: 'asset-query',
      ownerId: 'image-lookup:profile-a',
    );
    final viewModel = _viewModel(
      duplicateRepository: duplicateRepository,
      historyRepository: _FakeHistoryRepository(),
      historyEnabled: false,
      imageLinkAssetStore: store,
    );

    await viewModel.startLookup(
      <ImageLookupSource>[imageSource, videoSource],
      managedAssetLeases: <ImageLookupAssetLease>[handedOffLease],
    );
    expect(store.activeLeases, hasLength(1));
    expect(viewModel.canSearchVideosFromFrames, isTrue);

    await viewModel.searchVideosFromFrames();

    expect(store.activeLeases, hasLength(1));
    expect(store.activeLeases.single, same(handedOffLease));
    viewModel.dispose();
  });

  test(
    'video-from-frames handoff cannot skip while bookmark access is pending',
    () async {
      if (!Platform.isMacOS && !Platform.isIOS) {
        return;
      }
      const bookmarkChannel = MethodChannel(
        'com.joaquinmx.media_fast_view/bookmarks',
      );
      final accessGate = Completer<String>();
      var accessCalls = 0;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(bookmarkChannel, (call) async {
            if (call.method == 'startAccessingBookmark') {
              accessCalls++;
              if (accessCalls == 1) {
                return '/query.jpg';
              }
              return accessGate.future;
            }
            if (call.method == 'stopAccessingBookmark') {
              return null;
            }
            return null;
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(bookmarkChannel, null),
      );

      final source = _managedSource().copyWith(bookmarkData: 'bookmark-data');
      final duplicateRepository = _FakeDuplicateRepository()
        ..batch = _batch(source)
        ..videoFrameCoverage = const VideoFrameIndexCoverage(
          totalVideos: 1,
          readyVideos: 1,
        );
      final viewModel = _viewModel(
        duplicateRepository: duplicateRepository,
        historyRepository: _FakeHistoryRepository(),
        historyEnabled: false,
      );

      await viewModel.startLookup(<ImageLookupSource>[source]);
      final handoff = viewModel.searchVideosFromFrames();
      await Future<void>.delayed(Duration.zero);

      expect(viewModel.state.canSkipPreparation, isFalse);
      expect(viewModel.state.phase, isA<ImageLookupPreparing>());
      viewModel.skipPreparation();
      expect(duplicateRepository.lookupMode, MediaLookupMode.mediaMatches);

      accessGate.complete('/query.jpg');
      await handoff;
      expect(duplicateRepository.lookupMode, MediaLookupMode.videoFromFrame);
      viewModel.dispose();
    },
  );

  test(
    'maximum precision changes apply only after an explicit search again',
    () async {
      final source = _source();
      final duplicateRepository = _FakeDuplicateRepository()
        ..videoFrameCoverage = const VideoFrameIndexCoverage(
          totalVideos: 1,
          readyVideos: 1,
        )
        ..batch = _batch(source, searchedLibraryImages: 1);
      final viewModel = _viewModel(
        duplicateRepository: duplicateRepository,
        historyRepository: _FakeHistoryRepository(),
        historyEnabled: false,
        initialLookupMode: MediaLookupMode.videoFromFrame,
      );

      await viewModel.startLookup(<ImageLookupSource>[source]);
      await viewModel.setLookupPrecision(VideoFrameLookupPrecision.maximum);

      expect(viewModel.canSearchAgain, isTrue);
      expect(
        (viewModel.state.phase as ImageLookupResults).session.lookupPrecision,
        VideoFrameLookupPrecision.standard,
      );

      await viewModel.searchAgain();

      expect(
        duplicateRepository.lookupPrecision,
        VideoFrameLookupPrecision.maximum,
      );
      expect(viewModel.canSearchAgain, isFalse);
      viewModel.dispose();
    },
  );

  test(
    'maximum precision preparation failures still search ready indexes',
    () async {
      final source = _source();
      final duplicateRepository = _FakeDuplicateRepository()
        ..videoFrameCoverage = const VideoFrameIndexCoverage(
          totalVideos: 1,
          readyVideos: 0,
        )
        ..failVideoPreparation = true
        ..batch = _batch(source);
      final viewModel = _viewModel(
        duplicateRepository: duplicateRepository,
        historyRepository: _FakeHistoryRepository(),
        historyEnabled: false,
        initialLookupMode: MediaLookupMode.videoFromFrame,
        initialLookupPrecision: VideoFrameLookupPrecision.maximum,
      );

      await viewModel.startLookup(<ImageLookupSource>[source]);

      final phase = viewModel.state.phase as ImageLookupResults;
      expect(phase.session.preparationSummary?.failedItemCount, 1);
      expect(phase.session.hasPartialCoverage, isTrue);
      expect(phase.session.results, hasLength(1));
      viewModel.dispose();
    },
  );

  test(
    'media matches continue after a library item preparation failure',
    () async {
      final source = _source();
      final duplicateRepository = _FakeDuplicateRepository()
        ..coverage = const DuplicateLibraryCoverage(
          totalImages: 2,
          readyImages: 1,
        )
        ..scanProgress = const DuplicateScanProgress(
          processed: 2,
          total: 2,
          failed: 1,
          isComplete: true,
        )
        ..batch = _batch(source, searchedLibraryImages: 1);
      final viewModel = _viewModel(
        duplicateRepository: duplicateRepository,
        historyRepository: _FakeHistoryRepository(),
      );
      duplicateRepository.scanGate.complete();

      await viewModel.startLookup(<ImageLookupSource>[source]);

      final phase = viewModel.state.phase as ImageLookupResults;
      expect(phase.session.preparationSummary?.failedItemCount, 1);
      expect(phase.session.preparationSummary?.wasSkipped, isFalse);
      expect(phase.session.hasPartialCoverage, isTrue);
      expect(phase.session.searchedLibraryImages, 1);
      viewModel.dispose();
    },
  );

  test(
    'standard video-from-frame continues after preparation failure',
    () async {
      final source = _source();
      final duplicateRepository = _FakeDuplicateRepository()
        ..videoFrameCoverage = const VideoFrameIndexCoverage(
          totalVideos: 2,
          readyVideos: 1,
        )
        ..videoPreparationProgress = const DuplicateScanProgress(
          processed: 2,
          total: 2,
          failed: 1,
          isComplete: true,
        )
        ..batch = _batch(source, searchedLibraryImages: 1);
      final viewModel = _viewModel(
        duplicateRepository: duplicateRepository,
        historyRepository: _FakeHistoryRepository(),
        historyEnabled: false,
        initialLookupMode: MediaLookupMode.videoFromFrame,
      );

      await viewModel.startLookup(<ImageLookupSource>[source]);

      final phase = viewModel.state.phase as ImageLookupResults;
      expect(phase.session.preparationSummary?.failedItemCount, 1);
      expect(phase.session.lookupMode, MediaLookupMode.videoFromFrame);
      expect(phase.session.searchedLibraryImages, 1);
      viewModel.dispose();
    },
  );

  test(
    'partial results can retry preparation and rematch keeps its summary',
    () async {
      final source = _source();
      final duplicateRepository = _FakeDuplicateRepository()
        ..coverage = const DuplicateLibraryCoverage(
          totalImages: 2,
          readyImages: 1,
        )
        ..scanProgress = const DuplicateScanProgress(
          processed: 2,
          total: 2,
          failed: 1,
          isComplete: true,
        )
        ..batch = _batch(source, searchedLibraryImages: 1)
        ..rematchedBatch = _batch(source, searchedLibraryImages: 1);
      final historyRepository = _FakeHistoryRepository();
      final viewModel = _viewModel(
        duplicateRepository: duplicateRepository,
        historyRepository: historyRepository,
      );
      duplicateRepository.scanGate.complete();
      await viewModel.startLookup(<ImageLookupSource>[source]);

      expect(viewModel.canRetryPreparation, isTrue);
      await viewModel.setSensitivity(DuplicateSensitivity.loose);
      final rematched = viewModel.state.phase as ImageLookupResults;
      expect(rematched.session.preparationFailureCount, 1);
      expect(rematched.session.hasPartialCoverage, isTrue);
      expect(historyRepository.sessions.single.preparationFailureCount, 1);

      duplicateRepository.scanProgress = const DuplicateScanProgress(
        processed: 2,
        total: 2,
        isComplete: true,
      );
      await viewModel.retryPreparation();
      expect(duplicateRepository.scanCalls, 2);
      expect(duplicateRepository.scanRetryFlags, <bool>[false, true]);
      final retried = viewModel.state.phase as ImageLookupResults;
      expect(retried.session.preparationSummary, isNull);
      expect(viewModel.canRetryPreparation, isFalse);
      viewModel.dispose();
    },
  );

  test('retry preparation preserves the linked query lease', () async {
    final source = _managedSource();
    final duplicateRepository = _FakeDuplicateRepository()
      ..coverage = const DuplicateLibraryCoverage(
        totalImages: 2,
        readyImages: 1,
      )
      ..scanProgress = const DuplicateScanProgress(
        processed: 2,
        total: 2,
        failed: 1,
        isComplete: true,
      )
      ..batch = _batch(source, searchedLibraryImages: 1);
    duplicateRepository.scanGate.complete();
    final store = _TrackingAssetStore();
    final viewModel = _viewModel(
      duplicateRepository: duplicateRepository,
      historyRepository: _FakeHistoryRepository(),
      historyEnabled: false,
      imageLinkAssetStore: store,
    );
    final handedOffLease = await store.acquire(
      profileId: 'profile-a',
      assetId: 'asset-query',
      ownerId: 'image-lookup:profile-a',
    );

    await viewModel.startLookup(
      <ImageLookupSource>[source],
      managedAssetLeases: <ImageLookupAssetLease>[handedOffLease],
    );
    expect(viewModel.canRetryPreparation, isTrue);
    expect(store.activeLeases, contains(same(handedOffLease)));

    duplicateRepository.scanProgress = const DuplicateScanProgress(
      processed: 2,
      total: 2,
      isComplete: true,
    );
    await viewModel.retryPreparation();

    expect(duplicateRepository.scanCalls, 2);
    expect(duplicateRepository.scanRetryFlags, <bool>[false, true]);
    expect(store.activeLeases, contains(same(handedOffLease)));
    expect(store.releaseCalls, 2);
    viewModel.dispose();
  });

  test(
    'all preparation failures still complete with no searchable candidates',
    () async {
      final source = _source();
      final duplicateRepository = _FakeDuplicateRepository()
        ..coverage = const DuplicateLibraryCoverage(
          totalImages: 2,
          readyImages: 0,
        )
        ..scanProgress = const DuplicateScanProgress(
          processed: 2,
          total: 2,
          failed: 2,
          isComplete: true,
        )
        ..batch = _batch(source, searchedLibraryImages: 0);
      final viewModel = _viewModel(
        duplicateRepository: duplicateRepository,
        historyRepository: _FakeHistoryRepository(),
        historyEnabled: false,
      );
      duplicateRepository.scanGate.complete();

      await viewModel.startLookup(<ImageLookupSource>[source]);

      final phase = viewModel.state.phase as ImageLookupResults;
      expect(phase.session.preparationSummary?.failedItemCount, 2);
      expect(phase.session.searchedLibraryImages, 0);
      expect(phase.session.results, hasLength(1));
      viewModel.dispose();
    },
  );

  test(
    'suppressed failures remain counted when retry finds nothing new',
    () async {
      final source = _source();
      final failures = <VideoPreparationFailure>[
        VideoPreparationFailure(
          mediaId: 'video-a',
          path: '/library/video-a.mp4',
          name: 'video-a.mp4',
          pipeline: VideoPreparationPipeline.mediaMatches,
          stage: VideoPreparationStage.opening,
          sourceFingerprint: 'fingerprint-a',
          attemptedAt: DateTime(2026),
          explanation: 'Previously failed.',
          previouslyFailed: true,
        ),
        VideoPreparationFailure(
          mediaId: 'video-b',
          path: '/library/video-b.mp4',
          name: 'video-b.mp4',
          pipeline: VideoPreparationPipeline.mediaMatches,
          stage: VideoPreparationStage.opening,
          sourceFingerprint: 'fingerprint-b',
          attemptedAt: DateTime(2026),
          explanation: 'Previously failed.',
          previouslyFailed: true,
        ),
      ];
      final duplicateRepository = _FakeDuplicateRepository()
        ..coverage = const DuplicateLibraryCoverage(
          totalImages: 2,
          readyImages: 0,
        )
        ..scanProgress = DuplicateScanProgress(
          processed: 2,
          total: 2,
          failed: 2,
          excludedFailureCount: 2,
          failures: failures,
          isComplete: true,
        )
        ..batch = _batch(source, searchedLibraryImages: 0);
      duplicateRepository.scanGate.complete();
      final viewModel = _viewModel(
        duplicateRepository: duplicateRepository,
        historyRepository: _FakeHistoryRepository(),
        historyEnabled: false,
      );

      await viewModel.startLookup(<ImageLookupSource>[source]);

      final phase = viewModel.state.phase as ImageLookupResults;
      final summary = phase.session.preparationSummary!;
      expect(summary.failedItemCount, 2);
      expect(summary.excludedFailureCount, 2);
      expect(summary.attemptedFailureCount, 0);
      expect(summary.failures, hasLength(2));
      viewModel.dispose();
    },
  );

  test(
    'skip after preparation failures records both facts and searches',
    () async {
      final source = _source();
      final duplicateRepository = _FakeDuplicateRepository()
        ..videoFrameCoverage = const VideoFrameIndexCoverage(
          totalVideos: 2,
          readyVideos: 1,
        )
        ..videoPreparationInitialProgress = const DuplicateScanProgress(
          processed: 1,
          total: 2,
          failed: 1,
        )
        ..videoPreparationGate = Completer<void>()
        ..batch = _batch(source, searchedLibraryImages: 1);
      final viewModel = _viewModel(
        duplicateRepository: duplicateRepository,
        historyRepository: _FakeHistoryRepository(),
        historyEnabled: false,
        initialLookupMode: MediaLookupMode.videoFromFrame,
      );
      final lookup = viewModel.startLookup(<ImageLookupSource>[source]);
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);

      viewModel.skipPreparation();
      await duplicateRepository.findStarted.future;
      await Future<void>.delayed(Duration.zero);

      final phase = viewModel.state.phase as ImageLookupResults;
      expect(phase.session.preparationSummary?.failedItemCount, 1);
      expect(phase.session.preparationSummary?.wasSkipped, isTrue);
      expect(phase.session.hasPartialCoverage, isTrue);
      duplicateRepository.videoPreparationGate!.complete();
      await lookup;
      viewModel.dispose();
    },
  );

  test('cancelled preparation never starts its automatic search', () async {
    final source = _source();
    final duplicateRepository = _FakeDuplicateRepository()
      ..videoFrameCoverage = const VideoFrameIndexCoverage(
        totalVideos: 2,
        readyVideos: 0,
      )
      ..videoPreparationGate = Completer<void>()
      ..batch = _batch(source);
    final viewModel = _viewModel(
      duplicateRepository: duplicateRepository,
      historyRepository: _FakeHistoryRepository(),
      historyEnabled: false,
      initialLookupMode: MediaLookupMode.videoFromFrame,
    );
    final lookup = viewModel.startLookup(<ImageLookupSource>[source]);
    await Future<void>.delayed(Duration.zero);
    await viewModel.cancel();
    duplicateRepository.videoPreparationGate!.complete();
    await lookup;

    expect(duplicateRepository.findStarted.isCompleted, isFalse);
    expect(viewModel.state.phase, isA<ImageLookupIdle>());
    viewModel.dispose();
  });

  test(
    'reported preparation cancellation never starts an automatic search',
    () async {
      final source = _source();
      final duplicateRepository = _FakeDuplicateRepository()
        ..coverage = const DuplicateLibraryCoverage(
          totalImages: 2,
          readyImages: 0,
        )
        ..scanProgress = const DuplicateScanProgress(
          processed: 1,
          total: 2,
          isCancelled: true,
        )
        ..batch = _batch(source);
      final viewModel = _viewModel(
        duplicateRepository: duplicateRepository,
        historyRepository: _FakeHistoryRepository(),
        historyEnabled: false,
      );
      duplicateRepository.scanGate.complete();

      await viewModel.startLookup(<ImageLookupSource>[source]);

      expect(duplicateRepository.findStarted.isCompleted, isFalse);
      expect(viewModel.state.phase, isA<ImageLookupIdle>());
      viewModel.dispose();
    },
  );

  test(
    'fatal preparation errors remain visible instead of being swallowed',
    () async {
      final source = _source();
      final duplicateRepository = _FakeDuplicateRepository()
        ..coverage = const DuplicateLibraryCoverage(
          totalImages: 2,
          readyImages: 0,
        )
        ..scanError = StateError('index unavailable')
        ..batch = _batch(source);
      final viewModel = _viewModel(
        duplicateRepository: duplicateRepository,
        historyRepository: _FakeHistoryRepository(),
        historyEnabled: false,
      );
      duplicateRepository.scanGate.complete();

      await viewModel.startLookup(<ImageLookupSource>[source]);

      final phase = viewModel.state.phase as ImageLookupFailure;
      expect(phase.message, contains('index unavailable'));
      viewModel.dispose();
    },
  );

  test(
    'changing lookup mode resets results and persists the preference',
    () async {
      final savedModes = <MediaLookupMode>[];
      final source = _source();
      final duplicateRepository = _FakeDuplicateRepository()
        ..batch = _batch(source);
      final viewModel = _viewModel(
        duplicateRepository: duplicateRepository,
        historyRepository: _FakeHistoryRepository(),
        saveLookupMode: (mode) async => savedModes.add(mode),
      );
      await viewModel.startLookup(<ImageLookupSource>[source]);

      await viewModel.setLookupMode(MediaLookupMode.videoFromFrame);

      expect(viewModel.state.lookupMode, MediaLookupMode.videoFromFrame);
      expect(viewModel.state.phase, isA<ImageLookupIdle>());
      expect(savedModes, <MediaLookupMode>[MediaLookupMode.videoFromFrame]);
      viewModel.dispose();
    },
  );

  test(
    'sensitivity rematches cached queries without a new query hash',
    () async {
      final source = _source();
      final duplicateRepository = _FakeDuplicateRepository()
        ..batch = _batch(source)
        ..rematchedBatch = _batch(source, searchedLibraryImages: 8);
      final viewModel = _viewModel(
        duplicateRepository: duplicateRepository,
        historyRepository: _FakeHistoryRepository(),
      );
      await viewModel.startLookup(<ImageLookupSource>[source]);

      await viewModel.setSensitivity(DuplicateSensitivity.loose);

      final phase = viewModel.state.phase as ImageLookupResults;
      expect(phase.session.sensitivity, DuplicateSensitivity.loose);
      expect(phase.session.searchedLibraryImages, 8);
      expect(duplicateRepository.rematchCalls, 1);
      viewModel.dispose();
    },
  );

  test(
    'skip starts maximum-precision search before preparation cleanup finishes',
    () async {
      final source = _source();
      final duplicateRepository = _FakeDuplicateRepository()
        ..videoFrameCoverage = const VideoFrameIndexCoverage(
          totalVideos: 2,
          readyVideos: 1,
        )
        ..videoPreparationGate = Completer<void>()
        ..batch = _batch(source);
      final viewModel = _viewModel(
        duplicateRepository: duplicateRepository,
        historyRepository: _FakeHistoryRepository(),
        historyEnabled: false,
        initialLookupMode: MediaLookupMode.videoFromFrame,
        initialLookupPrecision: VideoFrameLookupPrecision.maximum,
      );

      final lookup = viewModel.startLookup(<ImageLookupSource>[source]);
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      expect(viewModel.state.phase, isA<ImageLookupPreparing>());

      viewModel.skipPreparation();
      final searchingPhase = viewModel.state.phase as ImageLookupSearching;
      expect(searchingPhase.hasPartialCoverage, isTrue);
      expect(duplicateRepository.videoPreparationGate!.isCompleted, isFalse);

      await duplicateRepository.findStarted.future;
      await Future<void>.delayed(Duration.zero);

      final phase = viewModel.state.phase as ImageLookupResults;
      expect(phase.session.hasPartialCoverage, isTrue);
      expect(duplicateRepository.videoPreparationGate!.isCompleted, isFalse);

      duplicateRepository.videoPreparationGate!.complete();
      await lookup;
      expect(viewModel.state.phase, same(phase));
      viewModel.dispose();
    },
  );

  test(
    'progressive updates are retained and stop saves a partial snapshot',
    () async {
      final source = _source();
      final duplicateRepository = _FakeDuplicateRepository()
        ..coverage = const DuplicateLibraryCoverage(
          totalImages: 2,
          readyImages: 1,
        )
        ..scanProgress = const DuplicateScanProgress(
          processed: 2,
          total: 2,
          failed: 1,
          isComplete: true,
        )
        ..batch = _batch(source, searchedLibraryImages: 3)
        ..findGate = Completer<void>();
      final historyRepository = _FakeHistoryRepository();
      final viewModel = _viewModel(
        duplicateRepository: duplicateRepository,
        historyRepository: historyRepository,
      );
      duplicateRepository.scanGate.complete();
      final lookup = viewModel.startLookup(<ImageLookupSource>[source]);
      await duplicateRepository.findStarted.future;
      await Future<void>.delayed(Duration.zero);

      final earlierMatch = _batch(
        source,
        matches: <ImageLookupMatch>[_testMatch()],
      ).results.single;
      final remainingSource = source.copyWith(
        path: '/query-remaining.jpg',
        name: 'query-remaining.jpg',
      );
      final remainingQuery = ImageLookupResult(
        source: remainingSource,
        query: ImageLookupQuery(
          source: remainingSource,
          hash: 1,
          width: 800,
          height: 600,
        ),
        matches: const <ImageLookupMatch>[],
      );
      final update = ImageLookupUpdate(
        progress: const ImageLookupProgress(
          stage: ImageLookupProgressStage.verifyingVideoFrames,
          processed: 2,
          total: 3,
          currentItemProcessed: 2,
          currentItemTotal: 4,
          verificationPhase: ImageLookupVerificationPhase.remaining,
        ),
        results: <ImageLookupResult>[earlierMatch, remainingQuery],
        verificationSummary: const ImageLookupVerificationSummary(
          eligibleVideoCount: 3,
          verifiedVideoCount: 2,
        ),
      );
      duplicateRepository.findUpdate!.call(update);
      await Future<void>.delayed(Duration.zero);

      final searching = viewModel.state.phase as ImageLookupSearching;
      expect(searching.results, hasLength(2));
      expect(searching.results.first.matches, hasLength(1));
      expect(searching.verificationSummary?.verifiedVideoCount, 2);
      viewModel.syncLookupPrecisionFromSettings(
        VideoFrameLookupPrecision.maximum,
      );

      await viewModel.stopAndKeepResults();

      final results = viewModel.state.phase as ImageLookupResults;
      expect(results.session.hasStoppedVerification, isTrue);
      expect(results.session.hasPartialCoverage, isTrue);
      expect(results.session.preparationFailureCount, 1);
      expect(results.session.preparationWasSkipped, isFalse);
      expect(results.session.results, hasLength(2));
      expect(results.session.results.first.matches, hasLength(1));
      expect(
        results.session.lookupPrecision,
        VideoFrameLookupPrecision.standard,
      );
      expect(
        viewModel.state.lookupPrecision,
        VideoFrameLookupPrecision.maximum,
      );
      expect(historyRepository.sessions.single.hasStoppedVerification, isTrue);
      expect(historyRepository.sessions.single.preparationFailureCount, 1);

      final rematchedSummary = const ImageLookupVerificationSummary(
        eligibleVideoCount: 8,
        verifiedVideoCount: 8,
      );
      duplicateRepository.rematchedBatch = ImageLookupBatch(
        results: results.session.results,
        searchedLibraryImages: 8,
        verificationSummary: rematchedSummary,
      );
      await viewModel.setSensitivity(DuplicateSensitivity.loose);

      final rematched = viewModel.state.phase as ImageLookupResults;
      expect(rematched.session.sensitivity, DuplicateSensitivity.loose);
      expect(rematched.session.hasStoppedVerification, isFalse);
      expect(rematched.session.preparationFailureCount, 1);
      expect(rematched.session.verificationSummary, rematchedSummary);
      expect(rematched.session.searchedLibraryImages, 8);
      expect(historyRepository.sessions.single.hasStoppedVerification, isFalse);

      duplicateRepository.findGate!.complete();
      await lookup;
      expect(viewModel.state.phase, isA<ImageLookupResults>());
      viewModel.dispose();
    },
  );

  test(
    'cancel discards progressive results and ignores late callbacks',
    () async {
      final source = _source();
      final duplicateRepository = _FakeDuplicateRepository()
        ..batch = _batch(source)
        ..findGate = Completer<void>();
      final viewModel = _viewModel(
        duplicateRepository: duplicateRepository,
        historyRepository: _FakeHistoryRepository(),
        historyEnabled: false,
      );
      final lookup = viewModel.startLookup(<ImageLookupSource>[source]);
      await duplicateRepository.findStarted.future;
      await Future<void>.delayed(Duration.zero);
      duplicateRepository.findUpdate!.call(
        ImageLookupUpdate(
          progress: const ImageLookupProgress(
            stage: ImageLookupProgressStage.verifyingVideoFrames,
            processed: 1,
            total: 2,
          ),
          results: _batch(source).results,
          verificationSummary: const ImageLookupVerificationSummary(
            eligibleVideoCount: 2,
            verifiedVideoCount: 1,
          ),
        ),
      );
      await Future<void>.delayed(Duration.zero);

      await viewModel.cancel();
      expect(viewModel.state.phase, isA<ImageLookupIdle>());
      duplicateRepository.findUpdate!.call(
        ImageLookupUpdate(
          progress: const ImageLookupProgress(
            stage: ImageLookupProgressStage.verifyingVideoFrames,
            processed: 2,
            total: 2,
          ),
          results: _batch(source).results,
          verificationSummary: const ImageLookupVerificationSummary(),
        ),
      );
      expect(viewModel.state.phase, isA<ImageLookupIdle>());

      duplicateRepository.findGate!.complete();
      await lookup;
      viewModel.dispose();
    },
  );

  test(
    'managed search lease survives cancel until the native future settles',
    () async {
      final source = _managedSource();
      final duplicateRepository = _FakeDuplicateRepository()
        ..batch = _batch(source)
        ..findGate = Completer<void>();
      final store = _TrackingAssetStore();
      final viewModel = _viewModel(
        duplicateRepository: duplicateRepository,
        historyRepository: _FakeHistoryRepository(),
        historyEnabled: false,
        imageLinkAssetStore: store,
      );

      // This lease represents the dialog's completed transfer to the active
      // lookup owner. The VM must keep it separate from its native operation
      // lease below.
      final handedOffLease = await store.acquire(
        profileId: 'profile-a',
        assetId: 'asset-query',
        ownerId: 'image-lookup:profile-a',
      );
      final lookup = viewModel.startLookup(
        <ImageLookupSource>[source],
        managedAssetLeases: <ImageLookupAssetLease>[handedOffLease],
      );
      await duplicateRepository.findStarted.future;
      await Future<void>.delayed(Duration.zero);
      expect(store.acquireCalls, 2);
      expect(store.activeLeases, hasLength(2));

      await viewModel.cancel();
      expect(store.releaseCalls, 1);
      expect(store.activeLeases, hasLength(1));

      duplicateRepository.findGate!.complete();
      await lookup;
      expect(store.releaseCalls, 2);
      expect(store.activeLeases, isEmpty);
      viewModel.dispose();
    },
  );

  test(
    'managed rematch lease is independent from current lease cleanup',
    () async {
      final source = _managedSource();
      final duplicateRepository = _FakeDuplicateRepository()
        ..batch = _batch(source)
        ..rematchGate = Completer<void>();
      final store = _TrackingAssetStore();
      final viewModel = _viewModel(
        duplicateRepository: duplicateRepository,
        historyRepository: _FakeHistoryRepository(),
        historyEnabled: false,
        imageLinkAssetStore: store,
      );

      await viewModel.startLookup(<ImageLookupSource>[source]);
      expect(store.releaseCalls, 1);
      final rematch = viewModel.setSensitivity(DuplicateSensitivity.loose);
      await Future<void>.delayed(Duration.zero);
      expect(store.acquireCalls, 2);
      expect(store.activeLeases, hasLength(1));

      await viewModel.cancel();
      expect(store.releaseCalls, 1);
      expect(store.activeLeases, hasLength(1));

      duplicateRepository.rematchGate!.complete();
      await rematch;
      expect(store.releaseCalls, 2);
      expect(store.activeLeases, isEmpty);
      viewModel.dispose();
    },
  );

  test('opening history pins managed query through history clearing', () async {
    final source = _managedSource();
    final history = _FakeHistoryRepository();
    final store = _TrackingAssetStore();
    final viewModel = _viewModel(
      duplicateRepository: _FakeDuplicateRepository(),
      historyRepository: history,
      historyEnabled: false,
      imageLinkAssetStore: store,
    );
    final session = ImageLookupSession(
      id: 'managed-history',
      profileId: 'profile-a',
      createdAt: DateTime(2026),
      sensitivity: DuplicateSensitivity.balanced,
      hasPartialCoverage: false,
      searchedLibraryImages: 1,
      results: _batch(source).results,
    );

    await viewModel.openHistory(session);
    expect(store.acquireCalls, 1);
    expect(store.activeLeases, hasLength(1));

    await viewModel.clearHistory();
    expect(store.releaseCalls, 0);
    expect(store.activeLeases, hasLength(1));

    viewModel.dispose();
    await Future<void>.delayed(Duration.zero);
    expect(store.releaseCalls, 1);
    expect(store.activeLeases, isEmpty);
  });

  test(
    'local lookup does not await an unavailable managed asset store',
    () async {
      final source = _source();
      final duplicateRepository = _FakeDuplicateRepository()
        ..batch = _batch(source);
      final storeFuture = Completer<ImageLookupAssetStore>();
      final viewModel = _viewModel(
        duplicateRepository: duplicateRepository,
        historyRepository: _FakeHistoryRepository(),
        historyEnabled: false,
        imageLinkAssetStoreFuture: storeFuture.future,
      );

      await viewModel.startLookup(<ImageLookupSource>[source]);

      expect(viewModel.state.phase, isA<ImageLookupResults>());
      viewModel.dispose();
    },
  );

  test('cancel cleanup cannot publish after disposal', () async {
    final source = _managedSource();
    final duplicateRepository = _FakeDuplicateRepository()
      ..batch = _batch(source);
    final store = _TrackingAssetStore();
    final viewModel = _viewModel(
      duplicateRepository: duplicateRepository,
      historyRepository: _FakeHistoryRepository(),
      historyEnabled: false,
      imageLinkAssetStore: store,
    );
    final handedOffLease = await store.acquire(
      profileId: 'profile-a',
      assetId: 'asset-query',
      ownerId: 'image-lookup:profile-a',
    );
    await viewModel.startLookup(
      <ImageLookupSource>[source],
      managedAssetLeases: <ImageLookupAssetLease>[handedOffLease],
    );
    store
      ..delayedReleases = 1
      ..releaseGate = Completer<void>();

    final cancel = viewModel.cancel();
    for (var attempt = 0; attempt < 10 && store.releaseCalls < 2; attempt++) {
      await Future<void>.delayed(Duration.zero);
    }
    expect(store.releaseCalls, 2);

    viewModel.dispose();
    store.releaseGate!.complete();
    await cancel;
  });

  test('cancel cleanup cannot reset a newer lookup phase', () async {
    final source = _managedSource();
    final duplicateRepository = _FakeDuplicateRepository()
      ..batch = _batch(source);
    final store = _TrackingAssetStore();
    final viewModel = _viewModel(
      duplicateRepository: duplicateRepository,
      historyRepository: _FakeHistoryRepository(),
      historyEnabled: false,
      imageLinkAssetStore: store,
    );
    final handedOffLease = await store.acquire(
      profileId: 'profile-a',
      assetId: 'asset-query',
      ownerId: 'image-lookup:profile-a',
    );
    await viewModel.startLookup(
      <ImageLookupSource>[source],
      managedAssetLeases: <ImageLookupAssetLease>[handedOffLease],
    );
    store
      ..delayedReleases = 1
      ..releaseGate = Completer<void>();

    final cancel = viewModel.cancel();
    for (var attempt = 0; attempt < 10 && store.releaseCalls < 2; attempt++) {
      await Future<void>.delayed(Duration.zero);
    }
    expect(store.releaseCalls, 2);

    await viewModel.startLookup(<ImageLookupSource>[source]);
    expect(viewModel.state.phase, isA<ImageLookupResults>());

    store.releaseGate!.complete();
    await cancel;
    expect(viewModel.state.phase, isA<ImageLookupResults>());
    viewModel.dispose();
  });

  test('history cleanup cannot overwrite a newer lookup phase', () async {
    final managedSource = _managedSource();
    final duplicateRepository = _FakeDuplicateRepository()
      ..batch = _batch(managedSource);
    final history = _FakeHistoryRepository();
    final store = _TrackingAssetStore();
    final viewModel = _viewModel(
      duplicateRepository: duplicateRepository,
      historyRepository: history,
      historyEnabled: false,
      imageLinkAssetStore: store,
    );
    final handedOffLease = await store.acquire(
      profileId: 'profile-a',
      assetId: 'asset-query',
      ownerId: 'image-lookup:profile-a',
    );
    await viewModel.startLookup(
      <ImageLookupSource>[managedSource],
      managedAssetLeases: <ImageLookupAssetLease>[handedOffLease],
    );
    final session = ImageLookupSession(
      id: 'history-race',
      profileId: 'profile-a',
      createdAt: DateTime(2026),
      sensitivity: DuplicateSensitivity.balanced,
      hasPartialCoverage: false,
      searchedLibraryImages: 1,
      results: _batch(managedSource).results,
    );
    store
      ..delayedReleases = 1
      ..releaseGate = Completer<void>();

    final openHistory = viewModel.openHistory(session);
    for (var attempt = 0; attempt < 10 && store.releaseCalls < 2; attempt++) {
      await Future<void>.delayed(Duration.zero);
    }
    expect(store.releaseCalls, 2);

    await viewModel.startLookup(<ImageLookupSource>[_source()]);
    final phase = viewModel.state.phase;
    expect(phase, isA<ImageLookupResults>());
    expect((phase as ImageLookupResults).isHistorySnapshot, isFalse);

    store.releaseGate!.complete();
    await openHistory;
    final finalPhase = viewModel.state.phase;
    expect(finalPhase, isA<ImageLookupResults>());
    expect((finalPhase as ImageLookupResults).isHistorySnapshot, isFalse);
    viewModel.dispose();
  });

  test('early stop does not present query progress as video counts', () async {
    final source = _source();
    final duplicateRepository = _FakeDuplicateRepository()
      ..batch = _batch(source)
      ..findGate = Completer<void>();
    final viewModel = _viewModel(
      duplicateRepository: duplicateRepository,
      historyRepository: _FakeHistoryRepository(),
      historyEnabled: false,
    );
    final lookup = viewModel.startLookup(<ImageLookupSource>[source]);
    await duplicateRepository.findStarted.future;
    await Future<void>.delayed(Duration.zero);

    await viewModel.stopAndKeepResults();

    final results = viewModel.state.phase as ImageLookupResults;
    expect(results.session.hasStoppedVerification, isTrue);
    expect(results.session.verificationSummary?.eligibleVideoCount, 0);
    expect(results.session.verificationSummary?.verifiedVideoCount, 0);

    duplicateRepository.findGate!.complete();
    await lookup;
    viewModel.dispose();
  });

  test(
    'background search stays active until the terminal batch arrives',
    () async {
      final source = _source();
      final duplicateRepository = _FakeDuplicateRepository()
        ..batch = _batch(source)
        ..findGate = Completer<void>();
      final viewModel = _viewModel(
        duplicateRepository: duplicateRepository,
        historyRepository: _FakeHistoryRepository(),
        historyEnabled: false,
      );
      final lookup = viewModel.startLookup(<ImageLookupSource>[source]);
      await duplicateRepository.findStarted.future;
      await Future<void>.delayed(Duration.zero);

      viewModel.runInBackground();
      expect(viewModel.state.isRunningInBackground, isTrue);
      duplicateRepository.findUpdate!.call(
        ImageLookupUpdate(
          progress: const ImageLookupProgress(
            stage: ImageLookupProgressStage.verifyingVideoFrames,
            processed: 1,
            total: 2,
            verificationPhase: ImageLookupVerificationPhase.remaining,
          ),
          results: _batch(source).results,
          verificationSummary: const ImageLookupVerificationSummary(
            eligibleVideoCount: 2,
            verifiedVideoCount: 1,
          ),
        ),
      );
      await Future<void>.delayed(Duration.zero);
      expect(viewModel.state.isRunningInBackground, isTrue);

      duplicateRepository.findGate!.complete();
      await lookup;
      expect(viewModel.state.isRunningInBackground, isFalse);
      viewModel.dispose();
    },
  );

  test('disposing during a delayed search ignores late updates', () async {
    final source = _source();
    final duplicateRepository = _FakeDuplicateRepository()
      ..batch = _batch(source)
      ..findGate = Completer<void>();
    final viewModel = _viewModel(
      duplicateRepository: duplicateRepository,
      historyRepository: _FakeHistoryRepository(),
      historyEnabled: false,
    );
    final lookup = viewModel.startLookup(<ImageLookupSource>[source]);
    await duplicateRepository.findStarted.future;
    await Future<void>.delayed(Duration.zero);
    final update = duplicateRepository.findUpdate!;
    viewModel.dispose();

    update(
      ImageLookupUpdate(
        progress: const ImageLookupProgress(
          stage: ImageLookupProgressStage.verifyingVideoFrames,
          processed: 1,
          total: 2,
        ),
        results: _batch(source).results,
        verificationSummary: const ImageLookupVerificationSummary(
          eligibleVideoCount: 2,
          verifiedVideoCount: 1,
        ),
      ),
    );
    duplicateRepository.findGate!.complete();
    await lookup;
  });
}
