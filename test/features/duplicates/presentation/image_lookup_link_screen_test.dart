import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/core/models/media_lookup_mode.dart';
import 'package:media_fast_view/core/models/video_frame_lookup_precision.dart';
import 'package:media_fast_view/core/services/bookmark_service.dart';
import 'package:media_fast_view/features/duplicates/data/services/image_lookup_asset_store.dart';
import 'package:media_fast_view/features/duplicates/data/services/image_lookup_file_picker.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/duplicate_group.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/duplicate_library_coverage.dart';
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
import 'package:media_fast_view/features/duplicates/domain/entities/keeper_strategy.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/video_frame_index_coverage.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/video_preparation_failure.dart';
import 'package:media_fast_view/features/duplicates/domain/repositories/duplicate_repository.dart';
import 'package:media_fast_view/features/duplicates/domain/repositories/image_lookup_history_repository.dart';
import 'package:media_fast_view/features/duplicates/domain/use_cases/find_image_matches_use_case.dart';
import 'package:media_fast_view/features/duplicates/domain/use_cases/get_duplicate_library_coverage_use_case.dart';
import 'package:media_fast_view/features/duplicates/domain/use_cases/get_video_frame_index_coverage_use_case.dart';
import 'package:media_fast_view/features/duplicates/domain/use_cases/prepare_video_frame_index_use_case.dart';
import 'package:media_fast_view/features/duplicates/domain/use_cases/scan_for_duplicates_use_case.dart';
import 'package:media_fast_view/features/duplicates/presentation/controllers/image_link_import_controller.dart';
import 'package:media_fast_view/features/duplicates/presentation/screens/image_lookup_screen.dart';
import 'package:media_fast_view/features/duplicates/presentation/view_models/image_lookup_view_model.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';
import 'package:media_fast_view/shared/providers/active_profile_provider.dart';
import 'package:media_fast_view/shared/providers/image_lookup_link_providers.dart';

class _TrackingRepository implements DuplicateRepository {
  _TrackingRepository({this.searchGate});

  final Completer<void>? searchGate;
  int findCalls = 0;
  MediaLookupMode? lastLookupMode;
  VideoFrameLookupPrecision? lastLookupPrecision;
  List<ImageLookupSource>? lastSources;

  @override
  Future<DuplicateLibraryCoverage> getLibraryCoverage({
    Set<MediaType> mediaTypes = const <MediaType>{MediaType.image},
  }) async {
    return const DuplicateLibraryCoverage(totalImages: 0, readyImages: 0);
  }

  @override
  Future<VideoFrameIndexCoverage> getVideoFrameIndexCoverage({
    VideoFrameLookupPrecision lookupPrecision =
        VideoFrameLookupPrecision.standard,
  }) async {
    return VideoFrameIndexCoverage(
      totalVideos: 0,
      readyVideos: 0,
      precision: lookupPrecision,
    );
  }

  @override
  Stream<DuplicateScanProgress> hashLibrary({
    DuplicateScanCancellation? cancellation,
    Set<MediaType> mediaTypes = const <MediaType>{MediaType.image},
    bool retryFailed = false,
    bool trackVideoPreparation = false,
  }) => const Stream<DuplicateScanProgress>.empty();

  @override
  Stream<DuplicateScanProgress> hashVideoFrames({
    DuplicateScanCancellation? cancellation,
    VideoFrameLookupPrecision lookupPrecision =
        VideoFrameLookupPrecision.standard,
    bool retryFailed = false,
  }) => const Stream<DuplicateScanProgress>.empty();

  @override
  Future<List<VideoPreparationFailure>> getVideoPreparationFailures({
    VideoPreparationPipeline? pipeline,
  }) async => const <VideoPreparationFailure>[];

  @override
  Future<void> clearVideoPreparationFailures({
    VideoPreparationPipeline? pipeline,
  }) async {}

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
    findCalls++;
    lastLookupMode = lookupMode;
    lastLookupPrecision = lookupPrecision;
    lastSources = List<ImageLookupSource>.unmodifiable(sources);
    onProgress?.call(
      const ImageLookupProgress(
        stage: ImageLookupProgressStage.searchingIndexedMedia,
        processed: 0,
        total: 1,
      ),
    );
    final gate = searchGate;
    if (gate != null) {
      await gate.future;
    }
    return const ImageLookupBatch(
      results: <ImageLookupResult>[],
      searchedLibraryImages: 0,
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
  }) async => throw UnimplementedError();

  @override
  Future<List<DuplicateGroup>> loadGroups({
    required DuplicateSensitivity sensitivity,
    required KeeperStrategy keeperStrategy,
  }) async => throw UnimplementedError();

  @override
  Future<void> dismissGroup(String signature) async {
    throw UnimplementedError();
  }
}

class _TrackingImporter implements ImageLinkImporter {
  _TrackingImporter({this.gate});

  final Completer<void>? gate;
  ImageLinkImportCancellation? lastCancellation;
  int importCalls = 0;

  @override
  Future<ImageLinkImportResult> importLink(
    String normalizedUrl, {
    required String profileId,
    required String ownerId,
    required ImageLinkImportCancellation cancellation,
    required ImageLinkImportBudget budget,
    void Function(ImageLinkImportProgress progress)? onProgress,
  }) async {
    importCalls++;
    lastCancellation = cancellation;
    onProgress?.call(
      const ImageLinkImportProgress(bytesReceived: 8, totalBytes: 16),
    );
    final importGate = gate;
    if (importGate != null) {
      await importGate.future;
    }
    return ImageLinkImportResult(
      source: ImageLookupSource(
        path: '/tmp/image-link-$importCalls.png',
        name: 'image-link.png',
        size: 16,
        lastModified: DateTime(2026),
        originalUrl: normalizedUrl,
        cachedAssetId: 'asset-$importCalls',
      ),
      lease: ImageLookupAssetLease(
        profileId: profileId,
        assetId: 'asset-$importCalls',
        ownerId: ownerId,
        token: 'draft-lease-$importCalls',
      ),
      byteCount: 16,
    );
  }
}

class _TrackingStore implements ImageLookupAssetStore {
  int acquireCalls = 0;
  int transferCalls = 0;
  final List<ImageLookupAssetLease> releasedLeases = <ImageLookupAssetLease>[];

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
    acquireCalls++;
    return ImageLookupAssetLease(
      profileId: profileId,
      assetId: assetId,
      ownerId: ownerId,
      token: 'lookup-lease-$acquireCalls',
    );
  }

  @override
  Future<ImageLookupAssetLease> transfer(
    ImageLookupAssetLease lease, {
    required String ownerId,
  }) async {
    transferCalls++;
    return ImageLookupAssetLease(
      profileId: lease.profileId,
      assetId: lease.assetId,
      ownerId: ownerId,
      token: 'transferred-$transferCalls',
    );
  }

  @override
  Future<void> release(ImageLookupAssetLease lease) async {
    releasedLeases.add(lease);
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

class _EmptyPicker implements MediaLookupFilePicker {
  @override
  Future<List<ImageLookupSource>> pickMedia({
    Set<MediaType> allowedMediaTypes = const <MediaType>{
      MediaType.image,
      MediaType.video,
    },
  }) async => const <ImageLookupSource>[];

  @override
  Future<List<ImageLookupSource>> sourcesFromPaths(
    Iterable<String> paths, {
    Set<MediaType> allowedMediaTypes = const <MediaType>{
      MediaType.image,
      MediaType.video,
    },
  }) async => const <ImageLookupSource>[];
}

class _EmptyHistory implements ImageLookupHistoryRepository {
  @override
  Future<void> clear(String profileId) async {}

  @override
  Future<void> delete(String sessionId) async {}

  @override
  Future<List<ImageLookupSession>> load(String profileId) async =>
      const <ImageLookupSession>[];

  @override
  Future<void> save(ImageLookupSession session) async {}
}

class _TestViewModel extends ImageLookupViewModel {
  _TestViewModel({
    required _TrackingRepository repository,
    required _TrackingImporter importer,
    required _TrackingStore store,
    MediaLookupMode mode = MediaLookupMode.mediaMatches,
    VideoFrameLookupPrecision precision = VideoFrameLookupPrecision.standard,
  }) : super(
         profileId: 'profile-a',
         scanUseCase: ScanForDuplicatesUseCase(repository),
         coverageUseCase: GetDuplicateLibraryCoverageUseCase(repository),
         videoFrameCoverageUseCase: GetVideoFrameIndexCoverageUseCase(
           repository,
         ),
         prepareVideoFramesUseCase: PrepareVideoFrameIndexUseCase(repository),
         findMatchesUseCase: FindImageMatchesUseCase(repository),
         filePicker: _EmptyPicker(),
         historyRepository: _EmptyHistory(),
         bookmarkService: BookmarkService.instance,
         isHistoryEnabled: () => false,
         saveLookupMode: (_) async {},
         initialLookupMode: mode,
         initialLookupPrecision: precision,
         imageLinkImporter: importer,
         imageLinkAssetStore: Future<ImageLookupAssetStore>.value(store),
       );

  void emit(ImageLookupViewState value) {
    state = value;
  }
}

class _TestActiveProfileNotifier extends ActiveProfileIdNotifier {
  _TestActiveProfileNotifier() : super('profile-a');

  void changeProfile(String profileId) {
    state = profileId;
  }
}

Future<void> _pumpScreen(
  WidgetTester tester,
  _TestViewModel viewModel, {
  _TrackingStore? assetStore,
}) async {
  tester.view.physicalSize = const Size(2560, 2000);
  tester.view.devicePixelRatio = 2;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
  await tester.pumpWidget(
    ProviderScope(
      overrides: <Override>[
        activeProfileIdProvider.overrideWith(_TestActiveProfileNotifier.new),
        imageLookupViewModelProvider.overrideWith((ref) => viewModel),
        if (assetStore != null)
          imageLookupAssetStoreProvider.overrideWith(
            (ref) => Future<ImageLookupAssetStore>.value(assetStore),
          ),
      ],
      child: const MaterialApp(home: ImageLookupScreen()),
    ),
  );
  await tester.pump();
}

ProviderContainer _containerForScreen(WidgetTester tester) {
  return ProviderScope.containerOf(
    tester.element(find.byType(ImageLookupScreen)),
  );
}

Future<void> _openToolbarLinks(WidgetTester tester) async {
  await tester.tap(find.byTooltip('Add image links'));
  await tester.pump();
  expect(find.text('Add image links'), findsOneWidget);
}

Future<void> _addOneLink(WidgetTester tester) async {
  await tester.enterText(find.byType(TextField), 'https://example.test/a.png');
  await tester.tap(find.text('Add'));
  await tester.pump(const Duration(milliseconds: 20));
}

void main() {
  testWidgets(
    'media matches exposes add links from the toolbar and idle view',
    (tester) async {
      final repository = _TrackingRepository();
      final viewModel = _TestViewModel(
        repository: repository,
        importer: _TrackingImporter(),
        store: _TrackingStore(),
      );
      await _pumpScreen(tester, viewModel);

      expect(find.byTooltip('Add image links'), findsOneWidget);
      expect(find.text('Add Image Links'), findsOneWidget);

      await _openToolbarLinks(tester);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.text('Add image links'), findsNothing);

      await tester.tap(find.text('Add Image Links'));
      await tester.pump();
      expect(find.text('Add image links'), findsOneWidget);
    },
  );

  testWidgets(
    'video from frame exposes add links for standard and maximum precision',
    (tester) async {
      final repository = _TrackingRepository();
      final viewModel = _TestViewModel(
        repository: repository,
        importer: _TrackingImporter(),
        store: _TrackingStore(),
        mode: MediaLookupMode.videoFromFrame,
      );
      await _pumpScreen(tester, viewModel);

      expect(find.byTooltip('Add image links'), findsOneWidget);
      expect(find.text('Add Image Links'), findsOneWidget);
      expect(find.text('Choose Image Frames'), findsOneWidget);
      expect(
        viewModel.state.lookupPrecision,
        VideoFrameLookupPrecision.standard,
      );

      await _openToolbarLinks(tester);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Lookup options'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(Switch).last);
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect(
        viewModel.state.lookupPrecision,
        VideoFrameLookupPrecision.maximum,
      );
      expect(find.text('Add Image Links'), findsOneWidget);

      await tester.tap(find.text('Add Image Links'));
      await tester.pump();
      expect(find.text('Add image links'), findsOneWidget);
    },
  );

  testWidgets(
    'search closes links dialog and keeps search progress visible while pending',
    (tester) async {
      final searchGate = Completer<void>();
      final repository = _TrackingRepository(searchGate: searchGate);
      final store = _TrackingStore();
      final viewModel = _TestViewModel(
        repository: repository,
        importer: _TrackingImporter(),
        store: store,
      );
      await _pumpScreen(tester, viewModel);

      await _openToolbarLinks(tester);
      await _addOneLink(tester);
      expect(find.text('Ready'), findsOneWidget);

      await tester.tap(find.text('Search 1 image'));
      // Give the modal route's reverse transition one frame to finish. The
      // repository remains gated, so this does not wait for lookup completion.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(repository.findCalls, 1);
      expect(find.text('Add image links'), findsNothing);
      expect(repository.lastLookupMode, MediaLookupMode.mediaMatches);
      expect(viewModel.state.phase, isA<ImageLookupSearching>());
      expect(
        find.text('Comparing query 1 of 1 against indexed media…'),
        findsOneWidget,
      );
      expect(find.text('Cancel'), findsOneWidget);

      searchGate.complete();
      await tester.pump(const Duration(milliseconds: 20));
    },
  );

  testWidgets(
    'profile change closes and cancels a pending links draft without lookup handoff',
    (tester) async {
      final importGate = Completer<void>();
      final importer = _TrackingImporter(gate: importGate);
      final repository = _TrackingRepository();
      final store = _TrackingStore();
      final viewModel = _TestViewModel(
        repository: repository,
        importer: importer,
        store: store,
      );
      await _pumpScreen(tester, viewModel);

      await _openToolbarLinks(tester);
      await tester.enterText(
        find.byType(TextField),
        'https://example.test/a.png',
      );
      await tester.tap(find.text('Add'));
      await tester.pump();
      expect(find.text('Downloading · 8 B of 16 B'), findsOneWidget);

      final notifier =
          _containerForScreen(tester).read(activeProfileIdProvider.notifier)
              as _TestActiveProfileNotifier;
      notifier.changeProfile('profile-b');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 20));

      expect(find.text('Add image links'), findsNothing);
      expect(importer.lastCancellation?.isCancelled, isTrue);
      expect(repository.findCalls, 0);

      importGate.complete();
      await tester.pump(const Duration(milliseconds: 30));
      expect(repository.findCalls, 0);
      expect(store.releasedLeases, hasLength(1));
    },
  );

  testWidgets(
    'links draft keeps its managed preview lease until the dialog closes',
    (tester) async {
      final importer = _TrackingImporter();
      final store = _TrackingStore();
      final viewModel = _TestViewModel(
        repository: _TrackingRepository(),
        importer: importer,
        store: store,
      );
      await _pumpScreen(tester, viewModel);

      await _openToolbarLinks(tester);
      await _addOneLink(tester);
      expect(find.text('Ready'), findsOneWidget);
      expect(store.transferCalls, 0);
      expect(store.releasedLeases, isEmpty);

      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(store.releasedLeases, hasLength(1));
    },
  );

  testWidgets(
    'linked preview keeps its lease after the current history query is released',
    (tester) async {
      final repository = _TrackingRepository();
      final store = _TrackingStore();
      final source = ImageLookupSource(
        path: '/tmp/history-link.png',
        name: 'history-link.png',
        size: 16,
        lastModified: DateTime(2026),
        originalUrl: 'https://example.test/history-link.png',
        cachedAssetId: 'asset-1',
      );
      final viewModel = _TestViewModel(
        repository: repository,
        importer: _TrackingImporter(),
        store: store,
      );
      await viewModel.openHistory(
        ImageLookupSession(
          id: 'history-link-session',
          profileId: 'profile-a',
          createdAt: DateTime(2026),
          sensitivity: DuplicateSensitivity.balanced,
          hasPartialCoverage: false,
          searchedLibraryImages: 0,
          results: <ImageLookupResult>[
            ImageLookupResult(
              source: source,
              query: ImageLookupQuery(
                source: source,
                hash: 0,
                width: 32,
                height: 32,
              ),
              matches: const <ImageLookupMatch>[],
            ),
          ],
        ),
      );
      await _pumpScreen(tester, viewModel, assetStore: store);

      expect(store.acquireCalls, 1);
      expect(find.byType(Image), findsOneWidget);
      await tester.tap(find.byType(Image));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 20));

      expect(find.byTooltip('Close preview'), findsOneWidget);
      expect(store.acquireCalls, 2);

      await viewModel.cancel();
      await tester.pump(const Duration(milliseconds: 20));
      expect(store.releasedLeases, hasLength(1));

      await tester.tap(find.byTooltip('Close preview'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(store.releasedLeases, hasLength(2));
    },
  );
}
