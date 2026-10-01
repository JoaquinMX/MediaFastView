import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/core/models/media_lookup_mode.dart';
import 'package:media_fast_view/core/models/video_frame_lookup_precision.dart';
import 'package:media_fast_view/core/services/bookmark_service.dart';
import 'package:media_fast_view/features/duplicates/data/services/image_lookup_file_picker.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/duplicate_library_coverage.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/duplicate_candidate.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/duplicate_scan_progress.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/duplicate_sensitivity.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/image_lookup_batch.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/image_lookup_session.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/image_lookup_match.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/image_lookup_progress.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/image_lookup_preparation_summary.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/image_lookup_query.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/image_lookup_result.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/image_lookup_source.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/image_lookup_update.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/image_lookup_verification_summary.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/matched_video_frame.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/video_frame_index_coverage.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/video_preparation_failure.dart';
import 'package:media_fast_view/features/duplicates/domain/repositories/duplicate_repository.dart';
import 'package:media_fast_view/features/duplicates/domain/repositories/image_lookup_history_repository.dart';
import 'package:media_fast_view/features/duplicates/domain/use_cases/find_image_matches_use_case.dart';
import 'package:media_fast_view/features/duplicates/domain/use_cases/get_duplicate_library_coverage_use_case.dart';
import 'package:media_fast_view/features/duplicates/domain/use_cases/get_video_frame_index_coverage_use_case.dart';
import 'package:media_fast_view/features/duplicates/domain/use_cases/prepare_video_frame_index_use_case.dart';
import 'package:media_fast_view/features/duplicates/domain/use_cases/scan_for_duplicates_use_case.dart';
import 'package:media_fast_view/features/duplicates/presentation/screens/image_lookup_screen.dart';
import 'package:media_fast_view/features/duplicates/presentation/view_models/image_lookup_view_model.dart';
import 'package:media_fast_view/features/duplicates/presentation/widgets/preparation_issues_report.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';
import 'package:media_fast_view/features/media_library/domain/entities/directory_entity.dart';
import 'package:media_fast_view/features/media_library/domain/repositories/directory_repository.dart';
import 'package:media_fast_view/shared/providers/repository_providers.dart';
import 'package:media_fast_view/shared/providers/active_profile_provider.dart';

class _UnusedDuplicateRepository implements DuplicateRepository {
  @override
  Future<DuplicateLibraryCoverage> getLibraryCoverage({
    Set<MediaType> mediaTypes = const <MediaType>{MediaType.image},
  }) async => const DuplicateLibraryCoverage(totalImages: 0, readyImages: 0);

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
  }) async => const ImageLookupBatch(
    results: <ImageLookupResult>[],
    searchedLibraryImages: 0,
  );

  @override
  Future<VideoFrameIndexCoverage> getVideoFrameIndexCoverage({
    VideoFrameLookupPrecision lookupPrecision =
        VideoFrameLookupPrecision.standard,
  }) async {
    return const VideoFrameIndexCoverage(totalVideos: 0, readyVideos: 0);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

class _UnusedPicker implements MediaLookupFilePicker {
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
  _EmptyHistory([this.sessions = const <ImageLookupSession>[]]);

  final List<ImageLookupSession> sessions;

  @override
  Future<void> clear(String profileId) async {}

  @override
  Future<void> delete(String sessionId) async {}

  @override
  Future<List<ImageLookupSession>> load(String profileId) async => sessions;

  @override
  Future<void> save(ImageLookupSession session) async {}
}

class _RegisteredDirectoryRepository implements DirectoryRepository {
  @override
  Future<List<DirectoryEntity>> getDirectories() async {
    return <DirectoryEntity>[
      DirectoryEntity(
        id: 'library-root',
        path: '/library',
        name: 'Library',
        thumbnailPath: null,
        tagIds: const <String>[],
        lastModified: DateTime(2024),
      ),
    ];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

class _RecordingNavigatorObserver extends NavigatorObserver {
  Route<dynamic>? pushedRoute;
  bool poppedDialog = false;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    pushedRoute = route;
    super.didPush(route, previousRoute);
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    poppedDialog = true;
    super.didPop(route, previousRoute);
  }
}

class _SeededActiveProfileNotifier extends ActiveProfileIdNotifier {
  _SeededActiveProfileNotifier() : super('profile');
}

class _TestImageLookupViewModel extends ImageLookupViewModel {
  _TestImageLookupViewModel({
    List<ImageLookupSession> history = const <ImageLookupSession>[],
  }) : super(
         profileId: 'profile',
         scanUseCase: ScanForDuplicatesUseCase(_UnusedDuplicateRepository()),
         coverageUseCase: GetDuplicateLibraryCoverageUseCase(
           _UnusedDuplicateRepository(),
         ),
         videoFrameCoverageUseCase: GetVideoFrameIndexCoverageUseCase(
           _UnusedDuplicateRepository(),
         ),
         prepareVideoFramesUseCase: PrepareVideoFrameIndexUseCase(
           _UnusedDuplicateRepository(),
         ),
         findMatchesUseCase: FindImageMatchesUseCase(
           _UnusedDuplicateRepository(),
         ),
         filePicker: _UnusedPicker(),
         historyRepository: _EmptyHistory(history),
         bookmarkService: BookmarkService.instance,
         isHistoryEnabled: () => false,
         saveLookupMode: (_) async {},
       );

  void emit(ImageLookupViewState value) {
    state = value;
  }
}

Future<void> _pumpScreen(
  WidgetTester tester,
  _TestImageLookupViewModel viewModel, {
  List<Override> overrides = const <Override>[],
  NavigatorObserver? navigatorObserver,
}) {
  return tester.pumpWidget(
    ProviderScope(
      overrides: [
        imageLookupViewModelProvider.overrideWith((ref) => viewModel),
        ...overrides,
      ],
      child: MaterialApp(
        home: const ImageLookupScreen(),
        navigatorObservers: <NavigatorObserver>[
          if (navigatorObserver != null) navigatorObserver,
        ],
      ),
    ),
  );
}

ImageLookupSource _source({
  String path = '/query.jpg',
  MediaType mediaType = MediaType.image,
}) {
  return ImageLookupSource(
    path: path,
    name: path.split('/').last,
    size: 100,
    lastModified: DateTime(2024),
    mediaType: mediaType,
  );
}

ImageLookupResult _result(ImageLookupSource source, {String? errorMessage}) {
  return ImageLookupResult(
    source: source,
    query: errorMessage == null
        ? ImageLookupQuery(source: source, hash: 0, width: 800, height: 600)
        : null,
    matches: const <ImageLookupMatch>[],
    errorMessage: errorMessage,
  );
}

ImageLookupSession _session(
  ImageLookupSource source, {
  MediaLookupMode lookupMode = MediaLookupMode.mediaMatches,
  VideoFrameLookupPrecision lookupPrecision =
      VideoFrameLookupPrecision.standard,
  bool hasPartialCoverage = false,
  int searchedLibraryImages = 0,
  ImageLookupPreparationSummary? preparationSummary,
  ImageLookupVerificationSummary? verificationSummary,
  ImageLookupResult? result,
}) {
  return ImageLookupSession(
    id: 'session-${source.path}',
    profileId: 'profile',
    createdAt: DateTime(2024),
    sensitivity: DuplicateSensitivity.balanced,
    lookupMode: lookupMode,
    lookupPrecision: lookupPrecision,
    hasPartialCoverage: hasPartialCoverage,
    searchedLibraryImages: searchedLibraryImages,
    preparationSummary: preparationSummary,
    verificationSummary: verificationSummary,
    results: <ImageLookupResult>[result ?? _result(source)],
  );
}

void main() {
  testWidgets('idle screen explains picker and drop input', (tester) async {
    final viewModel = _TestImageLookupViewModel();
    await _pumpScreen(tester, viewModel);
    await tester.pump();

    expect(find.text('Find Media Matches'), findsOneWidget);
    expect(
      find.text('Check images or videos against your library'),
      findsOneWidget,
    );
    expect(find.text('Choose Media'), findsOneWidget);
    expect(find.byIcon(Icons.perm_media_outlined), findsWidgets);
  });

  testWidgets('video-from-frame mode explains five-frame image lookup', (
    tester,
  ) async {
    final viewModel = _TestImageLookupViewModel();
    viewModel.emit(
      const ImageLookupViewState(
        isHistoryLoading: false,
        lookupMode: MediaLookupMode.videoFromFrame,
      ),
    );

    await _pumpScreen(tester, viewModel);
    await tester.pump();

    expect(find.text('Find a video from one of its frames'), findsOneWidget);
    expect(find.text('Choose Image Frames'), findsOneWidget);
    expect(find.textContaining('10%, 30%, 50%, 70%, and 90%'), findsOneWidget);
  });

  testWidgets('lookup options exposes and toggles maximum precision', (
    tester,
  ) async {
    final viewModel = _TestImageLookupViewModel();
    viewModel.emit(
      const ImageLookupViewState(
        isHistoryLoading: false,
        lookupMode: MediaLookupMode.videoFromFrame,
      ),
    );

    await _pumpScreen(tester, viewModel);
    await tester.tap(find.byTooltip('Lookup options'));
    await tester.pumpAndSettle();

    expect(find.text('Maximum precision video-frame search'), findsOneWidget);
    expect(
      find.textContaining('requires additional cache space'),
      findsOneWidget,
    );
    await tester.tap(find.byType(Switch).last);
    await tester.pump();

    expect(viewModel.state.lookupPrecision, VideoFrameLookupPrecision.maximum);
    expect(find.byType(Switch).last, findsOneWidget);
  });

  testWidgets('video results show the active scope and searched video count', (
    tester,
  ) async {
    final viewModel = _TestImageLookupViewModel();
    final source = ImageLookupSource(
      path: '/frame.jpg',
      name: 'frame.jpg',
      size: 100,
      lastModified: DateTime(2024),
    );
    viewModel.emit(
      ImageLookupViewState(
        isHistoryLoading: false,
        lookupMode: MediaLookupMode.videoFromFrame,
        phase: ImageLookupResults(
          session: ImageLookupSession(
            id: 'video-scope-session',
            profileId: 'profile',
            createdAt: DateTime(2024),
            sensitivity: DuplicateSensitivity.balanced,
            lookupMode: MediaLookupMode.videoFromFrame,
            hasPartialCoverage: false,
            searchedLibraryImages: 3,
            results: <ImageLookupResult>[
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
          ),
        ),
      ),
    );

    await _pumpScreen(tester, viewModel);
    await tester.pump();

    expect(find.text('Lookup scope: Video from frame'), findsOneWidget);
    expect(find.text('Searched 3 indexed videos'), findsOneWidget);
    expect(
      find.byTooltip('Active lookup mode: Video from frame'),
      findsOneWidget,
    );
    expect(
      find.text('No matches found in the currently indexed library.'),
      findsOneWidget,
    );
  });

  testWidgets('preparation exposes skip cancel and background controls', (
    tester,
  ) async {
    final viewModel = _TestImageLookupViewModel();
    final source = ImageLookupSource(
      path: '/query.jpg',
      name: 'query.jpg',
      size: 100,
      lastModified: DateTime(2024),
    );
    viewModel.emit(
      ImageLookupViewState(
        isHistoryLoading: false,
        phase: ImageLookupPreparing(
          sources: <ImageLookupSource>[source],
          progress: const DuplicateScanProgress(processed: 2, total: 10),
        ),
      ),
    );

    await _pumpScreen(tester, viewModel);
    await tester.pump();

    expect(find.text('Preparing Library'), findsOneWidget);
    expect(find.text('Skip & Search'), findsOneWidget);
    expect(find.text('Cancel'), findsOneWidget);
    expect(find.text('Run in Background'), findsOneWidget);
  });

  testWidgets(
    'preparation handoff keeps skip disabled until sources are ready',
    (tester) async {
      final viewModel = _TestImageLookupViewModel();
      final source = _source();
      viewModel.emit(
        ImageLookupViewState(
          isHistoryLoading: false,
          canSkipPreparation: false,
          phase: ImageLookupPreparing(
            sources: <ImageLookupSource>[source],
            progress: const DuplicateScanProgress.initial(),
          ),
        ),
      );

      await _pumpScreen(tester, viewModel);
      await tester.pump();

      expect(find.text('Preparing Library'), findsOneWidget);
      expect(find.text('Skip & Search'), findsNothing);
      expect(find.text('Cancel'), findsOneWidget);
      expect(find.text('Run in Background'), findsOneWidget);
    },
  );

  testWidgets('preparation warning opens diagnostics without a failure', (
    tester,
  ) async {
    final viewModel = _TestImageLookupViewModel();
    viewModel.emit(
      const ImageLookupViewState(
        isHistoryLoading: false,
        phase: ImageLookupPreparing(
          sources: <ImageLookupSource>[],
          progress: DuplicateScanProgress(
            processed: 1,
            total: 1,
            isComplete: true,
            storageWarning: 'Diagnostic storage is unavailable.',
          ),
        ),
      ),
    );

    await _pumpScreen(tester, viewModel);
    await tester.pump();
    expect(find.text('Preparation diagnostics'), findsOneWidget);
    await tester.tap(find.text('Preparation diagnostics'));
    await tester.pump();
    expect(find.text('Diagnostic storage is unavailable.'), findsOneWidget);
  });

  testWidgets('preparation report follows live progress and identifies video', (
    tester,
  ) async {
    final viewModel = _TestImageLookupViewModel();
    final source = _source();
    VideoPreparationFailure failure(String id, VideoPreparationStage stage) {
      return VideoPreparationFailure(
        mediaId: id,
        path: '/library/$id.mp4',
        name: '$id.mp4',
        pipeline: VideoPreparationPipeline.standard,
        stage: stage,
        sourceFingerprint: 'fingerprint-$id',
        attemptedAt: DateTime(2026),
        explanation: 'The video reader could not open this file.',
        frameCount: 2,
      );
    }

    viewModel.emit(
      ImageLookupViewState(
        isHistoryLoading: false,
        phase: ImageLookupPreparing(
          sources: <ImageLookupSource>[source],
          progress: DuplicateScanProgress(
            processed: 0,
            total: 2,
            currentVideoId: 'video-a',
            currentVideoName: 'video-a.mp4',
            currentVideoPath: '/library/video-a.mp4',
            pipeline: VideoPreparationPipeline.standard,
            stage: VideoPreparationStage.opening,
            failed: 1,
            failures: <VideoPreparationFailure>[
              failure('video-a', VideoPreparationStage.opening),
            ],
          ),
        ),
      ),
    );

    await _pumpScreen(tester, viewModel);
    await tester.pump();
    expect(find.text('Current video: video-a.mp4'), findsOneWidget);
    expect(find.text('Stage: opening'), findsOneWidget);
    expect(find.text('Pipeline: Standard precision'), findsOneWidget);
    await tester.tap(find.text('Preparation issues (1)'));
    await tester.pump();
    expect(find.text('video-a.mp4'), findsOneWidget);

    viewModel.emit(
      ImageLookupViewState(
        isHistoryLoading: false,
        phase: ImageLookupPreparing(
          sources: <ImageLookupSource>[source],
          progress: DuplicateScanProgress(
            processed: 1,
            total: 2,
            currentVideoId: 'video-b',
            currentVideoName: 'video-b.mp4',
            currentVideoPath: '/library/video-b.mp4',
            pipeline: VideoPreparationPipeline.standard,
            stage: VideoPreparationStage.decoding,
            currentItemProcessed: 4,
            currentItemTotal: 10,
            failed: 2,
            failures: <VideoPreparationFailure>[
              failure('video-a', VideoPreparationStage.opening),
              failure('video-b', VideoPreparationStage.decoding),
            ],
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.textContaining('2 new failures'), findsOneWidget);
    expect(
      find.text('2 new failures. These videos were excluded from matching.'),
      findsOneWidget,
    );

    // The report remains open while preparation hands off to searching. Its
    // final preparation summary must keep every failure accumulated during
    // the pass instead of reverting to the snapshot used when it opened.
    viewModel.emit(
      ImageLookupViewState(
        isHistoryLoading: false,
        phase: ImageLookupSearching(
          sources: <ImageLookupSource>[source],
          progress: const ImageLookupProgress(
            stage: ImageLookupProgressStage.searchingIndexedMedia,
            processed: 0,
            total: 1,
          ),
          hasPartialCoverage: true,
          preparationSummary: ImageLookupPreparationSummary(
            totalItemCount: 2,
            failedItemCount: 2,
            failures: <VideoPreparationFailureSummary>[
              failure('video-a', VideoPreparationStage.opening).toSummary(),
              failure('video-b', VideoPreparationStage.decoding).toSummary(),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.drag(find.byType(ListView).last, const Offset(0, -500));
    await tester.pump();
    expect(find.text('video-b.mp4'), findsOneWidget);
  });

  testWidgets('go to directory closes report and pushes the library route', (
    tester,
  ) async {
    final viewModel = _TestImageLookupViewModel();
    final source = _source();
    final failure = VideoPreparationFailure(
      mediaId: 'video-a',
      path: '/library/video-a.mp4',
      name: 'video-a.mp4',
      pipeline: VideoPreparationPipeline.standard,
      stage: VideoPreparationStage.opening,
      sourceFingerprint: 'fingerprint-video-a',
      attemptedAt: DateTime(2026),
      explanation: 'The video reader could not open this file.',
      frameCount: 2,
    );
    final observer = _RecordingNavigatorObserver();
    viewModel.emit(
      ImageLookupViewState(
        isHistoryLoading: false,
        phase: ImageLookupPreparing(
          sources: <ImageLookupSource>[source],
          progress: DuplicateScanProgress(
            processed: 0,
            total: 1,
            failed: 1,
            failures: <VideoPreparationFailure>[failure],
          ),
        ),
      ),
    );

    await _pumpScreen(
      tester,
      viewModel,
      overrides: <Override>[
        activeProfileIdProvider.overrideWith(_SeededActiveProfileNotifier.new),
        directoryRepositoryProvider.overrideWith(
          (ref) =>
              DirectoryRepositoryNotifier(_RegisteredDirectoryRepository()),
        ),
      ],
      navigatorObserver: observer,
    );
    await tester.tap(find.text('Preparation issues (1)'));
    await tester.pump();
    expect(find.text('Preparation issues'), findsOneWidget);

    await tester.tap(find.text('Go to directory'));
    // The destination grid starts a real media load, so settling the whole
    // route would wait on the platform filesystem. One frame is enough to
    // verify the route transition and its modal teardown.
    await tester.pump(const Duration(seconds: 1));

    expect(observer.poppedDialog, isTrue);
    expect(find.byType(PreparationIssuesReport), findsNothing);
    expect(observer.pushedRoute, isA<MaterialPageRoute<void>>());
    expect(tester.takeException(), isNull);
  });

  testWidgets('partial matching identifies the indexed-video scope', (
    tester,
  ) async {
    final viewModel = _TestImageLookupViewModel();
    final source = ImageLookupSource(
      path: '/query.jpg',
      name: 'query.jpg',
      size: 100,
      lastModified: DateTime(2024),
    );
    viewModel.emit(
      ImageLookupViewState(
        isHistoryLoading: false,
        lookupMode: MediaLookupMode.videoFromFrame,
        lookupPrecision: VideoFrameLookupPrecision.maximum,
        phase: ImageLookupSearching(
          sources: <ImageLookupSource>[source],
          progress: const ImageLookupProgress.preparingQueries(
            processed: 0,
            total: 1,
          ),
          hasPartialCoverage: true,
        ),
      ),
    );

    await _pumpScreen(tester, viewModel);
    await tester.pump();

    expect(find.text('Finding Matches in Indexed Videos'), findsOneWidget);
    expect(
      find.text('Preparing the query image before searching the index…'),
      findsOneWidget,
    );
    expect(
      tester
          .widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator))
          .value,
      isNull,
    );
  });

  testWidgets('live search reports preparation failure count', (tester) async {
    final viewModel = _TestImageLookupViewModel();
    final source = _source();
    viewModel.emit(
      ImageLookupViewState(
        isHistoryLoading: false,
        phase: ImageLookupSearching(
          sources: <ImageLookupSource>[source],
          progress: const ImageLookupProgress(
            stage: ImageLookupProgressStage.searchingIndexedMedia,
            processed: 0,
            total: 1,
          ),
          hasPartialCoverage: true,
          preparationSummary: const ImageLookupPreparationSummary(
            totalItemCount: 5,
            failedItemCount: 2,
          ),
          results: <ImageLookupResult>[_result(source)],
        ),
      ),
    );

    await _pumpScreen(tester, viewModel);
    await tester.pump();

    expect(
      find.textContaining('2 library items could not be prepared'),
      findsOneWidget,
    );
    expect(find.textContaining('preparation skipped'), findsNothing);
  });

  testWidgets(
    'partial results show searched count and retry without saying skipped',
    (tester) async {
      final viewModel = _TestImageLookupViewModel();
      final source = _source();
      viewModel.emit(
        ImageLookupViewState(
          isHistoryLoading: false,
          phase: ImageLookupResults(
            session: _session(
              source,
              hasPartialCoverage: true,
              searchedLibraryImages: 3,
              preparationSummary: const ImageLookupPreparationSummary(
                totalItemCount: 5,
                failedItemCount: 1,
              ),
            ),
          ),
        ),
      );

      await _pumpScreen(tester, viewModel);
      await tester.pump();

      expect(find.text('Searched 3 indexed media items'), findsOneWidget);
      expect(
        find.textContaining(
          'These results cover 3 currently indexed media items',
        ),
        findsOneWidget,
      );
      expect(
        find.textContaining('1 library item could not be prepared'),
        findsOneWidget,
      );
      expect(find.text('Retry preparation'), findsOneWidget);
      expect(
        find.textContaining('Library preparation was skipped'),
        findsNothing,
      );
    },
  );

  testWidgets('skipped preparation uses a distinct partial warning', (
    tester,
  ) async {
    final viewModel = _TestImageLookupViewModel();
    final source = _source();
    viewModel.emit(
      ImageLookupViewState(
        isHistoryLoading: false,
        phase: ImageLookupResults(
          session: _session(
            source,
            hasPartialCoverage: true,
            searchedLibraryImages: 2,
            preparationSummary: const ImageLookupPreparationSummary(
              totalItemCount: 5,
              wasSkipped: true,
            ),
          ),
        ),
      ),
    );

    await _pumpScreen(tester, viewModel);
    await tester.pump();

    expect(
      find.textContaining('Library preparation was skipped'),
      findsOneWidget,
    );
    expect(find.textContaining('could not be prepared'), findsNothing);
  });

  testWidgets(
    'live media results offer video-from-frames for image queries only',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(880, 700));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final imageSource = _source();
      final videoSource = _source(
        path: '/query.mov',
        mediaType: MediaType.video,
      );
      final viewModel = _TestImageLookupViewModel();
      viewModel.emit(
        ImageLookupViewState(
          isHistoryLoading: false,
          phase: ImageLookupResults(
            session: ImageLookupSession(
              id: 'mixed-media-session',
              profileId: 'profile',
              createdAt: DateTime(2024),
              sensitivity: DuplicateSensitivity.balanced,
              results: <ImageLookupResult>[
                _result(imageSource),
                _result(videoSource),
              ],
              hasPartialCoverage: false,
              searchedLibraryImages: 2,
            ),
          ),
        ),
      );

      await _pumpScreen(tester, viewModel);
      await tester.pump();

      expect(find.text('Search videos from frames'), findsOneWidget);
      expect(
        find.byTooltip('Search videos from these original query images'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);

      await tester.tap(find.text('Search videos from frames'));
      await tester.pump();

      expect(viewModel.state.lookupMode, MediaLookupMode.videoFromFrame);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('video-from-frames action is hidden for history and video-only', (
    tester,
  ) async {
    final videoSource = _source(path: '/query.mov', mediaType: MediaType.video);
    final session = _session(videoSource);
    final viewModel = _TestImageLookupViewModel();
    viewModel.emit(
      ImageLookupViewState(
        isHistoryLoading: false,
        phase: ImageLookupResults(session: session),
      ),
    );

    await _pumpScreen(tester, viewModel);
    await tester.pump();
    expect(find.text('Search videos from frames'), findsNothing);

    final imageSession = _session(_source());
    viewModel.emit(
      ImageLookupViewState(
        isHistoryLoading: false,
        phase: ImageLookupResults(
          session: imageSession,
          isHistorySnapshot: true,
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Search videos from frames'), findsNothing);
  });

  testWidgets('history reopening retains preparation warning without retry', (
    tester,
  ) async {
    final source = _source();
    final session = _session(
      source,
      hasPartialCoverage: true,
      searchedLibraryImages: 3,
      preparationSummary: const ImageLookupPreparationSummary(
        totalItemCount: 5,
        failedItemCount: 1,
      ),
    );
    final viewModel = _TestImageLookupViewModel(
      history: <ImageLookupSession>[session],
    );

    await _pumpScreen(tester, viewModel);
    await tester.pump();
    await tester.tap(find.byTooltip('Lookup history'));
    await tester.pumpAndSettle();

    expect(find.textContaining('1 preparation failure'), findsOneWidget);
    await tester.tap(find.byType(ListTile).first);
    await tester.pump();

    expect(
      find.textContaining('1 library item could not be prepared'),
      findsOneWidget,
    );
    expect(find.text('Retry preparation'), findsNothing);
  });

  testWidgets('warning-only result and history reports remain visible', (
    tester,
  ) async {
    final source = _source();
    const summary = ImageLookupPreparationSummary(
      storageWarning: 'Diagnostic storage is unavailable.',
    );
    final viewModel = _TestImageLookupViewModel();
    viewModel.emit(
      ImageLookupViewState(
        isHistoryLoading: false,
        phase: ImageLookupResults(
          session: _session(source, preparationSummary: summary),
        ),
      ),
    );

    await _pumpScreen(tester, viewModel);
    await tester.pump();
    expect(find.text('Preparation issues'), findsOneWidget);
    await tester.tap(find.text('Preparation issues'));
    await tester.pump();
    expect(find.text('Diagnostic storage is unavailable.'), findsOneWidget);
    await tester.tap(find.text('Done'));
    await tester.pump();

    viewModel.emit(
      ImageLookupViewState(
        isHistoryLoading: false,
        phase: ImageLookupResults(
          session: _session(source, preparationSummary: summary),
          isHistorySnapshot: true,
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Preparation issues'), findsOneWidget);
    await tester.tap(find.text('Preparation issues'));
    await tester.pump();
    expect(find.text('Diagnostic storage is unavailable.'), findsOneWidget);
    expect(find.text('Retry failed'), findsNothing);
  });

  testWidgets('zero searchable candidates show an explicit notice', (
    tester,
  ) async {
    final viewModel = _TestImageLookupViewModel();
    final source = _source();
    viewModel.emit(
      ImageLookupViewState(
        isHistoryLoading: false,
        phase: ImageLookupResults(
          session: _session(
            source,
            hasPartialCoverage: true,
            preparationSummary: const ImageLookupPreparationSummary(
              totalItemCount: 2,
              failedItemCount: 2,
            ),
          ),
        ),
      ),
    );

    await _pumpScreen(tester, viewModel);
    await tester.pump();

    expect(
      find.textContaining('No indexed media items were searched'),
      findsOneWidget,
    );
  });

  testWidgets(
    'early stopped lookup with unknown count does not claim no candidates',
    (tester) async {
      final viewModel = _TestImageLookupViewModel();
      final source = _source();
      viewModel.emit(
        ImageLookupViewState(
          isHistoryLoading: false,
          phase: ImageLookupResults(
            session: _session(
              source,
              lookupMode: MediaLookupMode.videoFromFrame,
              searchedLibraryImages: 0,
              verificationSummary: const ImageLookupVerificationSummary(
                stopped: true,
              ),
            ),
          ),
        ),
      );

      await _pumpScreen(tester, viewModel);
      await tester.pump();

      expect(find.textContaining('Verification was stopped'), findsOneWidget);
      expect(find.textContaining('Nothing was searchable'), findsNothing);
      expect(
        find.text('No indexed videos were searched for this lookup.'),
        findsNothing,
      );
    },
  );

  testWidgets('query errors do not claim that the library has no candidates', (
    tester,
  ) async {
    final viewModel = _TestImageLookupViewModel();
    final source = _source();
    viewModel.emit(
      ImageLookupViewState(
        isHistoryLoading: false,
        phase: ImageLookupResults(
          session: _session(
            source,
            result: _result(
              source,
              errorMessage: 'The image could not be read or decoded.',
            ),
          ),
        ),
      ),
    );

    await _pumpScreen(tester, viewModel);
    await tester.pump();

    expect(
      find.text('The image could not be read or decoded.'),
      findsOneWidget,
    );
    expect(find.textContaining('Nothing was searchable'), findsNothing);
    expect(
      find.text('No indexed media items were searched for this lookup.'),
      findsOneWidget,
    );
  });

  testWidgets(
    'partial results keep Retry preparation and Search again side by side',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 600));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final source = _source();
      final viewModel = _TestImageLookupViewModel();
      viewModel.emit(
        ImageLookupViewState(
          isHistoryLoading: false,
          lookupMode: MediaLookupMode.videoFromFrame,
          lookupPrecision: VideoFrameLookupPrecision.maximum,
          phase: ImageLookupResults(
            session: _session(
              source,
              lookupMode: MediaLookupMode.videoFromFrame,
              lookupPrecision: VideoFrameLookupPrecision.standard,
              hasPartialCoverage: true,
              searchedLibraryImages: 2,
              preparationSummary: const ImageLookupPreparationSummary(
                totalItemCount: 4,
                failedItemCount: 1,
              ),
            ),
          ),
        ),
      );

      await _pumpScreen(tester, viewModel);
      await tester.pump();

      expect(find.text('Retry preparation'), findsOneWidget);
      expect(find.text('Search again'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('ready query shows an active index-loading stage', (
    tester,
  ) async {
    final viewModel = _TestImageLookupViewModel();
    final source = ImageLookupSource(
      path: '/query.jpg',
      name: 'query.jpg',
      size: 100,
      lastModified: DateTime(2024),
    );
    viewModel.emit(
      ImageLookupViewState(
        isHistoryLoading: false,
        lookupMode: MediaLookupMode.videoFromFrame,
        lookupPrecision: VideoFrameLookupPrecision.maximum,
        phase: ImageLookupSearching(
          sources: <ImageLookupSource>[source],
          progress: const ImageLookupProgress.preparingQueries(
            processed: 1,
            total: 1,
          ),
          hasPartialCoverage: true,
        ),
      ),
    );

    await _pumpScreen(tester, viewModel);
    await tester.pump();

    expect(
      find.text('Query image ready. Loading the indexed library…'),
      findsOneWidget,
    );
    expect(find.textContaining('Processed 1 of 1'), findsNothing);
    expect(
      tester
          .widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator))
          .value,
      isNull,
    );
  });

  testWidgets('maximum search displays live video and frame progress', (
    tester,
  ) async {
    final viewModel = _TestImageLookupViewModel();
    final source = ImageLookupSource(
      path: '/query.jpg',
      name: 'query.jpg',
      size: 100,
      lastModified: DateTime(2024),
    );
    viewModel.emit(
      ImageLookupViewState(
        isHistoryLoading: false,
        lookupMode: MediaLookupMode.videoFromFrame,
        lookupPrecision: VideoFrameLookupPrecision.maximum,
        phase: ImageLookupSearching(
          sources: <ImageLookupSource>[source],
          progress: const ImageLookupProgress(
            stage: ImageLookupProgressStage.scanningVideoFrames,
            processed: 1,
            total: 4,
            currentItemProcessed: 250,
            currentItemTotal: 1000,
          ),
          hasPartialCoverage: true,
        ),
      ),
    );

    await _pumpScreen(tester, viewModel);
    await tester.pump();

    expect(
      find.text('Scanning video 2 of 4 · 250 of 1000 frames'),
      findsOneWidget,
    );
    expect(
      tester
          .widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator))
          .value,
      closeTo(0.3125, 0.0001),
    );
  });

  testWidgets('maximum search explains the bounded Vision verification pass', (
    tester,
  ) async {
    final viewModel = _TestImageLookupViewModel();
    final source = ImageLookupSource(
      path: '/query.jpg',
      name: 'query.jpg',
      size: 100,
      lastModified: DateTime(2024),
    );
    viewModel.emit(
      ImageLookupViewState(
        isHistoryLoading: false,
        lookupMode: MediaLookupMode.videoFromFrame,
        lookupPrecision: VideoFrameLookupPrecision.maximum,
        phase: ImageLookupSearching(
          sources: <ImageLookupSource>[source],
          progress: const ImageLookupProgress(
            stage: ImageLookupProgressStage.verifyingVideoFrames,
            processed: 0,
            total: 1,
            currentItemTotal: 12,
          ),
          hasPartialCoverage: true,
        ),
      ),
    );

    await _pumpScreen(tester, viewModel);
    await tester.pump();

    expect(find.textContaining('Checking likely scenes'), findsOneWidget);
    expect(
      tester
          .widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator))
          .value,
      isNull,
    );
  });

  testWidgets('searching view shows accumulated results and stop action', (
    tester,
  ) async {
    final viewModel = _TestImageLookupViewModel();
    final source = ImageLookupSource(
      path: '/query.jpg',
      name: 'query.jpg',
      size: 100,
      lastModified: DateTime(2024),
    );
    final invalidSource = source.copyWith(
      path: '/invalid.jpg',
      name: 'invalid.jpg',
    );
    viewModel.emit(
      ImageLookupViewState(
        isHistoryLoading: false,
        lookupMode: MediaLookupMode.videoFromFrame,
        phase: ImageLookupSearching(
          sources: <ImageLookupSource>[source],
          progress: const ImageLookupProgress(
            stage: ImageLookupProgressStage.verifyingVideoFrames,
            processed: 2,
            total: 4,
            currentItemProcessed: 2,
            currentItemTotal: 4,
            verificationPhase: ImageLookupVerificationPhase.remaining,
          ),
          hasPartialCoverage: false,
          results: <ImageLookupResult>[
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
            ImageLookupResult(
              source: invalidSource,
              errorMessage: 'The image could not be read or decoded.',
              matches: const <ImageLookupMatch>[],
            ),
          ],
          verificationSummary: const ImageLookupVerificationSummary(
            eligibleVideoCount: 4,
            verifiedVideoCount: 2,
          ),
          startedAt: DateTime(2024),
        ),
      ),
    );

    await _pumpScreen(tester, viewModel);
    await tester.pump();

    expect(
      find.text(
        'Checking likely scenes in the remaining videos · 2 of 4 videos checked · '
        '2 of 4 videos in this pass…',
      ),
      findsOneWidget,
    );
    expect(
      find.text('Checked 2 of 4 videos · 2 verified · 0 matches so far'),
      findsOneWidget,
    );
    expect(find.textContaining('1 result so far'), findsNothing);
    expect(find.text('Stop & Keep Results'), findsOneWidget);
    expect(find.text('query.jpg'), findsOneWidget);
    expect(
      find.text('Results will appear here as videos are checked.'),
      findsNothing,
    );
    expect(
      find.text('Still checking this query against the indexed library…'),
      findsOneWidget,
    );
    expect(
      find.text('No matches found in the currently indexed library.'),
      findsNothing,
    );
    final searching = viewModel.state.phase as ImageLookupSearching;
    expect(searching.results, hasLength(2));
    expect(searching.results.last.hasError, isTrue);
  });

  testWidgets('video results identify and render the generated miniature', (
    tester,
  ) async {
    final viewModel = _TestImageLookupViewModel();
    final source = ImageLookupSource(
      path: '/query.mov',
      name: 'query.mov',
      size: 5000,
      lastModified: DateTime(2024),
      mediaType: MediaType.video,
    );
    viewModel.emit(
      ImageLookupViewState(
        isHistoryLoading: false,
        phase: ImageLookupResults(
          session: ImageLookupSession(
            id: 'video-session',
            profileId: 'profile',
            createdAt: DateTime(2024),
            sensitivity: DuplicateSensitivity.balanced,
            hasPartialCoverage: false,
            searchedLibraryImages: 2,
            results: <ImageLookupResult>[
              ImageLookupResult(
                source: source,
                query: ImageLookupQuery(
                  source: source,
                  hash: 0,
                  width: 512,
                  height: 288,
                ),
                matches: const [],
              ),
            ],
          ),
        ),
      ),
    );

    await _pumpScreen(tester, viewModel);
    await tester.pump();

    expect(find.text('Video'), findsOneWidget);
    expect(find.textContaining('Video miniature · 512 × 288'), findsOneWidget);
    expect(
      find.text('No matches found in the currently indexed library.'),
      findsOneWidget,
    );
  });

  testWidgets('stopped verification is distinct from skipped index coverage', (
    tester,
  ) async {
    final viewModel = _TestImageLookupViewModel();
    final source = ImageLookupSource(
      path: '/query.jpg',
      name: 'query.jpg',
      size: 100,
      lastModified: DateTime(2024),
    );
    viewModel.emit(
      ImageLookupViewState(
        isHistoryLoading: false,
        lookupMode: MediaLookupMode.videoFromFrame,
        phase: ImageLookupResults(
          session: ImageLookupSession(
            id: 'stopped-session',
            profileId: 'profile',
            createdAt: DateTime(2024),
            sensitivity: DuplicateSensitivity.balanced,
            lookupMode: MediaLookupMode.videoFromFrame,
            hasPartialCoverage: false,
            searchedLibraryImages: 4,
            verificationSummary: const ImageLookupVerificationSummary(
              eligibleVideoCount: 4,
              verifiedVideoCount: 2,
              stopped: true,
            ),
            results: <ImageLookupResult>[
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
          ),
        ),
      ),
    );

    await _pumpScreen(tester, viewModel);
    await tester.pump();

    expect(
      find.text(
        'Verification was stopped after checking 2 of 4 eligible videos. '
        'The results below are partial.',
      ),
      findsOneWidget,
    );
    expect(
      find.textContaining('Library preparation was skipped'),
      findsNothing,
    );
  });

  testWidgets('frame results show the best sample timestamp', (tester) async {
    final viewModel = _TestImageLookupViewModel();
    final source = ImageLookupSource(
      path: '/frame.jpg',
      name: 'frame.jpg',
      size: 100,
      lastModified: DateTime(2024),
    );
    final video = MediaEntity(
      id: 'video',
      path: '/video.mov',
      name: 'video.mov',
      type: MediaType.video,
      size: 5000,
      lastModified: DateTime(2024),
      tagIds: const <String>[],
      directoryId: 'directory',
    );
    viewModel.emit(
      ImageLookupViewState(
        isHistoryLoading: false,
        lookupMode: MediaLookupMode.videoFromFrame,
        phase: ImageLookupResults(
          session: ImageLookupSession(
            id: 'frame-session',
            profileId: 'profile',
            createdAt: DateTime(2024),
            sensitivity: DuplicateSensitivity.balanced,
            lookupMode: MediaLookupMode.videoFromFrame,
            hasPartialCoverage: false,
            searchedLibraryImages: 1,
            results: <ImageLookupResult>[
              ImageLookupResult(
                source: source,
                query: ImageLookupQuery(
                  source: source,
                  hash: 0,
                  width: 800,
                  height: 600,
                ),
                matches: <ImageLookupMatch>[
                  ImageLookupMatch(
                    candidate: DuplicateCandidate(
                      media: video,
                      width: 512,
                      height: 288,
                      hash: 0,
                    ),
                    distance: 0,
                    matchedVideoFrame: const MatchedVideoFrame(
                      positionPercent: 30,
                      timestamp: Duration(minutes: 2, seconds: 13),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );

    await _pumpScreen(tester, viewModel);
    await tester.pump();

    expect(find.text('Matched around 02:13 · 30%'), findsOneWidget);
  });
}
