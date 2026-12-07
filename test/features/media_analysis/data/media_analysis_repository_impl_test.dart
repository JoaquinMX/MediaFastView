import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/features/media_analysis/data/repositories/media_analysis_repository_impl.dart';
import 'package:media_fast_view/features/media_analysis/data/services/media_analysis_inference_scheduler.dart';
import 'package:media_fast_view/features/media_analysis/domain/entities/media_analysis_description.dart';
import 'package:media_fast_view/features/media_analysis/domain/entities/media_analysis_cache_entry.dart';
import 'package:media_fast_view/features/media_analysis/domain/entities/media_analysis_preparation.dart';
import 'package:media_fast_view/features/media_analysis/domain/repositories/media_analysis_cache.dart';
import 'package:media_fast_view/features/media_analysis/domain/entities/media_analysis_request.dart';
import 'package:media_fast_view/features/media_analysis/domain/repositories/media_analysis_file_metadata_reader.dart';
import 'package:media_fast_view/features/media_analysis/domain/repositories/media_analysis_native_bridge.dart';
import 'package:media_fast_view/features/media_analysis/domain/repositories/media_analysis_repository.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';
import 'package:media_fast_view/features/similar_media/data/services/similar_media_cache_store.dart';
import 'package:media_fast_view/features/similar_media/data/services/similar_media_file_metadata_reader.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'fresh preparation is cached and reused without another Vision call',
    () async {
      final root = await Directory.systemTemp.createTemp(
        'media-analysis-cache-',
      );
      addTearDown(() => root.delete(recursive: true));
      final file = File('${root.path}/image.jpg');
      await file.writeAsBytes(<int>[1, 2, 3]);
      final native = _FakeNativeBridge();
      final repository = _repository(root, native);
      final request = _request(file.path);

      final fresh = await repository.prepare(request);
      final reused = await repository.prepare(request);

      expect(fresh.wasCached, isFalse);
      expect(reused.wasCached, isTrue);
      expect(reused.description.frameSubjects.single['cat'], .9);
      expect(native.describeCount, 1);
    },
  );

  test(
    'failed projection is recovered from disk cache after restart',
    () async {
      final root = await Directory.systemTemp.createTemp(
        'media-analysis-projection-',
      );
      addTearDown(() => root.delete(recursive: true));
      final file = File('${root.path}/image.jpg');
      await file.writeAsBytes(<int>[1, 2, 3]);
      final native = _FakeNativeBridge();
      final failedSink = _FakeProjectionSink()..fail = true;
      final firstRepository = _repository(
        root,
        native,
        projectionSink: failedSink,
      );
      final request = _request(file.path);

      final fresh = await firstRepository.prepare(request);
      expect(failedSink.upsertAttempts, 1);
      final recoveredSink = _FakeProjectionSink();
      final restartedRepository = _repository(
        root,
        native,
        projectionSink: recoveredSink,
      );
      final reconciliation = await restartedRepository.reconcilePage(
        <MediaAnalysisRequest>[request],
      );

      expect(fresh.wasCached, isFalse);
      expect(reconciliation.processed, 1);
      expect(reconciliation.failures, isEmpty);
      expect(recoveredSink.projections, hasLength(1));
      expect(recoveredSink.projections.single.description.subjects['cat'], .9);
      expect(
        recoveredSink.projections.single.description.frameTimestampsMs,
        <int?>[1200],
      );
      expect(native.describeCount, 1);
    },
  );

  test(
    'cached preparation retries a transient projection write failure',
    () async {
      final root = await Directory.systemTemp.createTemp(
        'media-analysis-projection-retry-',
      );
      addTearDown(() => root.delete(recursive: true));
      final file = File('${root.path}/image.jpg');
      await file.writeAsBytes(<int>[1, 2, 3]);
      final native = _FakeNativeBridge();
      final request = _request(file.path);

      await _repository(root, native).prepare(request);
      final sink = _FakeProjectionSink()..failuresRemaining = 1;
      final repository = _repository(root, native, projectionSink: sink);

      final preparation = await repository.prepare(
        _request(file.path, requireProjectionPersistence: true),
      );
      final copiedRequest = _request(
        file.path,
        requireProjectionPersistence: true,
      ).copyWith(retryFailed: true);

      expect(preparation.wasCached, isTrue);
      expect(copiedRequest.requireProjectionPersistence, isTrue);
      expect(sink.upsertAttempts, 2);
      expect(sink.projections, hasLength(1));
      expect(native.describeCount, 1);
    },
  );

  test(
    'required projections reject timestamped frame requests before inference',
    () async {
      final root = await Directory.systemTemp.createTemp(
        'media-analysis-projection-frame-query-',
      );
      addTearDown(() => root.delete(recursive: true));
      final file = File('${root.path}/image.jpg');
      await file.writeAsBytes(<int>[1, 2, 3]);
      final native = _FakeNativeBridge();
      final sink = _FakeProjectionSink();
      final repository = _repository(root, native, projectionSink: sink);

      await expectLater(
        repository.prepare(
          _request(
            file.path,
            timestampMs: 1200,
            requireProjectionPersistence: true,
          ),
        ),
        throwsArgumentError,
      );

      expect(native.describeCount, 0);
      expect(sink.upsertAttempts, 0);

      final frameQuery = await repository.prepare(
        _request(file.path, timestampMs: 1200),
      );
      expect(frameQuery.wasCached, isFalse);
      expect(native.describeCount, 1);
      expect(sink.upsertAttempts, 0);
    },
  );

  test('required indexed projection reports identity lookup failure', () async {
    final root = await Directory.systemTemp.createTemp(
      'media-analysis-projection-identity-failure-',
    );
    addTearDown(() => root.delete(recursive: true));
    final file = File('${root.path}/image.jpg');
    await file.writeAsBytes(<int>[1, 2, 3]);
    final native = _FakeNativeBridge();
    await _repository(root, native).prepare(_request(file.path));
    final sink = _FakeProjectionSink();
    final repository = _repository(
      root,
      native,
      projectionSink: sink,
      projectionIdentityResolver: (request, preparation) async {
        throw StateError('Temporary catalog read failure');
      },
    );

    await expectLater(
      repository.prepare(
        _request(file.path, requireProjectionPersistence: true),
      ),
      throwsA(isA<MediaAnalysisProjectionPersistenceException>()),
    );
    final matchingResult = await repository.prepare(_request(file.path));

    expect(matchingResult.wasCached, isTrue);
    expect(sink.upsertAttempts, 0);
    expect(native.describeCount, 1);
  });

  test(
    'required indexed projection fails after bounded persistence attempts',
    () async {
      final root = await Directory.systemTemp.createTemp(
        'media-analysis-projection-persistence-failure-',
      );
      addTearDown(() => root.delete(recursive: true));
      final file = File('${root.path}/image.jpg');
      await file.writeAsBytes(<int>[1, 2, 3]);
      final native = _FakeNativeBridge();
      await _repository(root, native).prepare(_request(file.path));
      final sink = _FakeProjectionSink()..fail = true;
      final repository = _repository(root, native, projectionSink: sink);

      await expectLater(
        repository.prepare(
          _request(file.path, requireProjectionPersistence: true),
        ),
        throwsA(isA<MediaAnalysisProjectionPersistenceException>()),
      );
      final matchingResult = await repository.prepare(_request(file.path));
      final recoveredSink = _FakeProjectionSink();
      final recoveredRepository = _repository(
        root,
        native,
        projectionSink: recoveredSink,
      );
      final recoveredPreparation = await recoveredRepository.prepare(
        _request(file.path, requireProjectionPersistence: true),
      );

      expect(sink.upsertAttempts, 4);
      expect(matchingResult.wasCached, isTrue);
      expect(recoveredPreparation.wasCached, isTrue);
      expect(recoveredSink.upsertAttempts, 1);
      expect(recoveredSink.projections, hasLength(1));
      expect(native.describeCount, 1);
    },
  );

  test(
    'required projection retry stops when the request scope changes',
    () async {
      final root = await Directory.systemTemp.createTemp(
        'media-analysis-projection-scope-change-',
      );
      addTearDown(() => root.delete(recursive: true));
      final file = File('${root.path}/image.jpg');
      await file.writeAsBytes(<int>[1, 2, 3]);
      final native = _FakeNativeBridge();
      await _repository(root, native).prepare(_request(file.path));
      var isCurrent = true;
      final sink = _FakeProjectionSink()
        ..failuresRemaining = 3
        ..afterFailure = () => isCurrent = false;
      final repository = _repository(root, native, projectionSink: sink);

      await expectLater(
        repository.prepare(
          _request(
            file.path,
            requireProjectionPersistence: true,
            isStillCurrent: () => isCurrent,
          ),
        ),
        throwsA(isA<MediaAnalysisCancelledException>()),
      );

      expect(sink.upsertAttempts, 1);
      expect(sink.projections, isEmpty);
      expect(native.describeCount, 1);
    },
  );

  test(
    'required projection retry stops when its subscriber is cancelled',
    () async {
      final root = await Directory.systemTemp.createTemp(
        'media-analysis-projection-cancel-retry-',
      );
      addTearDown(() => root.delete(recursive: true));
      final file = File('${root.path}/image.jpg');
      await file.writeAsBytes(<int>[1, 2, 3]);
      final native = _FakeNativeBridge();
      await _repository(root, native).prepare(_request(file.path));
      final cancellation = _TestCancellation();
      final sink = _FakeProjectionSink()
        ..failuresRemaining = 3
        ..afterFailure = cancellation.cancel;
      final repository = _repository(root, native, projectionSink: sink);

      await expectLater(
        repository.prepare(
          _request(file.path, requireProjectionPersistence: true),
          cancellation: cancellation,
        ),
        throwsA(isA<MediaAnalysisCancelledException>()),
      );

      expect(sink.upsertAttempts, 1);
      expect(sink.projections, isEmpty);
      expect(native.describeCount, 1);
    },
  );

  test(
    'changed files bypass suppressed failures and explicit retry recovers',
    () async {
      final root = await Directory.systemTemp.createTemp(
        'media-analysis-retry-',
      );
      addTearDown(() => root.delete(recursive: true));
      final file = File('${root.path}/image.jpg');
      await file.writeAsBytes(<int>[1]);
      final native = _FakeNativeBridge()..fail = true;
      final repository = _repository(root, native);
      final request = _request(file.path);

      await expectLater(
        repository.prepare(request),
        throwsA(isA<StateError>()),
      );
      await expectLater(repository.prepare(request), throwsA(isA<Exception>()));
      expect(native.describeCount, 1);

      native.fail = false;
      final retry = await repository.prepare(
        request.copyWith(retryFailed: true),
      );
      expect(retry.wasCached, isFalse);
      expect(native.describeCount, 2);

      await file.writeAsBytes(<int>[1, 2, 3, 4]);
      final changed = await repository.prepare(request);
      expect(changed.wasCached, isFalse);
      expect(native.describeCount, 3);
    },
  );

  test(
    'explicit retry does not join ordinary work that saw a suppressed failure',
    () async {
      final root = await Directory.systemTemp.createTemp(
        'media-analysis-retry-join-ordinary-',
      );
      addTearDown(() => root.delete(recursive: true));
      final file = File('${root.path}/image.jpg');
      await file.writeAsBytes(<int>[1, 2, 3]);
      final native = _FakeNativeBridge()..fail = true;
      final repository = _repository(root, native);
      final request = _request(file.path);

      await expectLater(
        repository.prepare(request),
        throwsA(isA<StateError>()),
      );
      native.fail = false;

      final ordinary = repository.prepare(request);
      final retry = repository.prepare(request.copyWith(retryFailed: true));

      await expectLater(
        ordinary,
        throwsA(isA<MediaAnalysisSuppressedFailureException>()),
      );
      final result = await retry;

      expect(result.wasCached, isFalse);
      expect(native.describeCount, 2);
    },
  );

  test(
    'ordinary request cannot suppress an explicit retry already in flight',
    () async {
      final root = await Directory.systemTemp.createTemp(
        'media-analysis-retry-join-explicit-',
      );
      addTearDown(() => root.delete(recursive: true));
      final file = File('${root.path}/image.jpg');
      await file.writeAsBytes(<int>[1, 2, 3]);
      final native = _FakeNativeBridge()..fail = true;
      final repository = _repository(root, native);
      final request = _request(file.path);

      await expectLater(
        repository.prepare(request),
        throwsA(isA<StateError>()),
      );
      native
        ..fail = false
        ..holdDescription = true;

      final retry = repository.prepare(request.copyWith(retryFailed: true));
      await native.started.future;
      final ordinary = repository.prepare(request);

      await expectLater(
        ordinary,
        throwsA(isA<MediaAnalysisSuppressedFailureException>()),
      );
      native.completeDescription();
      final result = await retry;

      expect(result.wasCached, isFalse);
      expect(native.describeCount, 2);
    },
  );

  test(
    'resolves a current catalog identity for an untagged Similar Media request',
    () async {
      final root = await Directory.systemTemp.createTemp(
        'media-analysis-identity-',
      );
      addTearDown(() => root.delete(recursive: true));
      final file = File('${root.path}/indexed.jpg');
      await file.writeAsBytes(<int>[1, 2, 3]);
      final native = _FakeNativeBridge();
      final sink = _FakeProjectionSink();
      final repository = _repository(
        root,
        native,
        projectionSink: sink,
        projectionIdentityResolver: (request, preparation) async =>
            request.path.endsWith('indexed.jpg')
            ? MediaAnalysisProjectionIdentity(
                assetId: 'stable-collection-uuid',
                mediaId: 'current-media-id',
                revision: 'catalog-revision',
                path: request.path,
                isStillCurrent: () => true,
              )
            : null,
      );
      final request = MediaAnalysisRequest(
        profileId: 'profile-1',
        path: file.path,
        mediaType: MediaType.image,
        recipe: 'recipe-1',
      );

      await repository.prepare(request);

      expect(sink.projections, hasLength(1));
      expect(sink.projections.single.assetId, 'stable-collection-uuid');
      expect(sink.projections.single.mediaId, 'current-media-id');
      expect(sink.projections.single.revision, 'catalog-revision');

      final temporaryFile = File('${root.path}/temporary.jpg');
      await temporaryFile.writeAsBytes(<int>[4, 5, 6]);
      await repository.prepare(
        MediaAnalysisRequest(
          profileId: 'profile-1',
          path: temporaryFile.path,
          mediaType: MediaType.image,
          recipe: 'recipe-1',
        ),
      );
      expect(sink.projections, hasLength(1));
    },
  );

  test(
    'canceling background subscriber leaves foreground subscriber alive',
    () async {
      final root = await Directory.systemTemp.createTemp(
        'media-analysis-subscriber-',
      );
      addTearDown(() => root.delete(recursive: true));
      final file = File('${root.path}/image.jpg');
      await file.writeAsBytes(<int>[1, 2, 3]);
      final native = _FakeNativeBridge()..holdDescription = true;
      final repository = _repository(root, native);
      final request = _request(file.path);
      final backgroundCancellation = _TestCancellation();
      final background = repository.prepare(
        request,
        cancellation: backgroundCancellation,
        priority: MediaAnalysisPriority.background,
      );
      await native.started.future;
      final foreground = repository.prepare(request);

      backgroundCancellation.cancel();
      await expectLater(background, throwsA(isA<Exception>()));
      expect(native.cancelCount, 0);
      native.completeDescription();

      final result = await foreground;
      expect(result.wasCached, isFalse);
      expect(native.describeCount, 1);
      expect(native.cancelCount, 0);
    },
  );

  test(
    'background scope becoming stale does not invalidate foreground subscriber',
    () async {
      final root = await Directory.systemTemp.createTemp(
        'media-analysis-subscriber-scope-',
      );
      addTearDown(() => root.delete(recursive: true));
      final file = File('${root.path}/image.jpg');
      await file.writeAsBytes(<int>[1, 2, 3]);
      final native = _FakeNativeBridge()..holdDescription = true;
      final repository = _repository(root, native);
      var backgroundScopeIsCurrent = true;
      final backgroundCancellation = _TestCancellation();
      final background = repository.prepare(
        _request(file.path, isStillCurrent: () => backgroundScopeIsCurrent),
        cancellation: backgroundCancellation,
        priority: MediaAnalysisPriority.background,
      );
      await native.started.future;
      final foreground = repository.prepare(_request(file.path));

      backgroundScopeIsCurrent = false;
      backgroundCancellation.cancel();
      await expectLater(background, throwsA(isA<Exception>()));
      native.completeDescription();

      final result = await foreground;
      expect(result.wasCached, isFalse);
      expect(native.describeCount, 1);
      expect(native.cancelCount, 0);
    },
  );

  test(
    'in-flight work separates media type bookmark grant and cache generation',
    () async {
      final root = await Directory.systemTemp.createTemp(
        'media-analysis-incompatible-requests-',
      );
      addTearDown(() => root.delete(recursive: true));
      final file = File('${root.path}/image.jpg');
      await file.writeAsBytes(<int>[1, 2, 3]);
      final native = _FakeNativeBridge()..holdDescription = true;
      final scheduler = _TrackingScheduler(expectedScheduledCount: 4);
      final repository = _repository(
        root,
        native,
        scheduler: scheduler,
        metadataReader: const _BookmarkIgnoringMetadataReader(),
      );
      final requests = <MediaAnalysisRequest>[
        _request(file.path, bookmarkData: 'grant-one', cacheGeneration: 0),
        _request(
          file.path,
          mediaType: MediaType.video,
          bookmarkData: 'grant-one',
          cacheGeneration: 0,
        ),
        _request(file.path, bookmarkData: 'grant-two', cacheGeneration: 0),
        _request(file.path, bookmarkData: 'grant-one', cacheGeneration: 1),
      ];
      final preparations = <Future<MediaAnalysisPreparation>>[
        repository.prepare(requests[0]),
      ];
      await native.started.future;
      preparations.addAll(requests.skip(1).map(repository.prepare));

      try {
        await scheduler.expectedTasksScheduled.future.timeout(
          const Duration(seconds: 15),
        );
      } finally {
        native.completeDescription();
      }
      await Future.wait(preparations);

      expect(native.describeCount, 4);
      expect(
        native.requests,
        containsAll(<({MediaType mediaType, String? bookmarkData})>[
          (mediaType: MediaType.image, bookmarkData: 'grant-one'),
          (mediaType: MediaType.video, bookmarkData: 'grant-one'),
          (mediaType: MediaType.image, bookmarkData: 'grant-two'),
        ]),
      );
    },
  );

  test(
    'fresh prepare uses three metadata reads with sink and two without',
    () async {
      final root = await Directory.systemTemp.createTemp(
        'media-analysis-metadata-fresh-',
      );
      addTearDown(() => root.delete(recursive: true));
      final file = File('${root.path}/image.jpg');
      await file.writeAsBytes(<int>[1, 2, 3]);

      final nativeSink = _FakeNativeBridge();
      final countingSink = _CountingMetadataReader(
        const LocalSimilarMediaFileMetadataReader(),
      );
      final withSink = _repository(
        root,
        nativeSink,
        metadataReader: countingSink,
        projectionSink: _FakeProjectionSink(),
      );
      final fresh = await withSink.prepare(_request(file.path));
      // Was 4 before removing the pre-loop projection source check.
      expect(fresh.wasCached, isFalse);
      expect(countingSink.reads, 3);
      expect(nativeSink.describeCount, 1);

      final nativeBare = _FakeNativeBridge();
      final rootBare = await Directory.systemTemp.createTemp(
        'media-analysis-metadata-fresh-bare-',
      );
      addTearDown(() => rootBare.delete(recursive: true));
      final bareFile = File('${rootBare.path}/image.jpg');
      await bareFile.writeAsBytes(<int>[1, 2, 3]);
      final countingBare = _CountingMetadataReader(
        const LocalSimilarMediaFileMetadataReader(),
      );
      final bare = _repository(
        rootBare,
        nativeBare,
        metadataReader: countingBare,
      );
      final bareFresh = await bare.prepare(_request(bareFile.path));
      expect(bareFresh.wasCached, isFalse);
      expect(countingBare.reads, 2);
    },
  );

  test(
    'cached prepare uses two metadata reads with sink and one without',
    () async {
      final root = await Directory.systemTemp.createTemp(
        'media-analysis-metadata-cached-',
      );
      addTearDown(() => root.delete(recursive: true));
      final file = File('${root.path}/image.jpg');
      await file.writeAsBytes(<int>[1, 2, 3]);

      final native = _FakeNativeBridge();
      final counting = _CountingMetadataReader(
        const LocalSimilarMediaFileMetadataReader(),
      );
      final repository = _repository(
        root,
        native,
        metadataReader: counting,
        projectionSink: _FakeProjectionSink(),
      );
      await repository.prepare(_request(file.path));
      counting.reads = 0;
      final cached = await repository.prepare(_request(file.path));
      // Was 3 before removing the pre-loop projection source check.
      expect(cached.wasCached, isTrue);
      expect(counting.reads, 2);
      expect(native.describeCount, 1);

      final bareRoot = await Directory.systemTemp.createTemp(
        'media-analysis-metadata-cached-bare-',
      );
      addTearDown(() => bareRoot.delete(recursive: true));
      final bareFile = File('${bareRoot.path}/image.jpg');
      await bareFile.writeAsBytes(<int>[1, 2, 3]);
      final bareNative = _FakeNativeBridge();
      final bareCounting = _CountingMetadataReader(
        const LocalSimilarMediaFileMetadataReader(),
      );
      final bare = _repository(
        bareRoot,
        bareNative,
        metadataReader: bareCounting,
      );
      await bare.prepare(_request(bareFile.path));
      bareCounting.reads = 0;
      final bareCached = await bare.prepare(_request(bareFile.path));
      expect(bareCached.wasCached, isTrue);
      expect(bareCounting.reads, 1);
      expect(bareNative.describeCount, 1);
    },
  );

  test(
    'failure cache reads are skipped for explicit retry and cache hits',
    () async {
      final root = await Directory.systemTemp.createTemp(
        'media-analysis-failure-reads-',
      );
      addTearDown(() => root.delete(recursive: true));
      final file = File('${root.path}/image.jpg');
      await file.writeAsBytes(<int>[1, 2, 3]);
      final native = _FakeNativeBridge()..fail = true;
      final cache = _CountingCache(SimilarMediaCacheStore(rootDirectory: root));
      final repository = _repository(root, native, cache: cache);
      final request = _request(file.path);

      await expectLater(
        repository.prepare(request),
        throwsA(isA<StateError>()),
      );
      // First miss: one description read plus one failure read.
      expect(cache.descriptionReads, 1);
      expect(cache.failureReads, 1);
      expect(native.describeCount, 1);

      // Ordinary miss after a recorded failure performs one failure read
      // and is suppressed without a second Vision call.
      cache.descriptionReads = 0;
      cache.failureReads = 0;
      await expectLater(
        repository.prepare(request),
        throwsA(isA<MediaAnalysisSuppressedFailureException>()),
      );
      expect(cache.descriptionReads, 1);
      expect(cache.failureReads, 1);
      expect(native.describeCount, 1);

      // Explicit retry bypasses suppression with zero failure reads.
      native.fail = false;
      cache.descriptionReads = 0;
      cache.failureReads = 0;
      final retry = await repository.prepare(
        request.copyWith(retryFailed: true),
      );
      expect(retry.wasCached, isFalse);
      expect(cache.descriptionReads, 1);
      expect(cache.failureReads, 0);
      expect(native.describeCount, 2);

      // Description hit performs zero failure reads.
      cache.descriptionReads = 0;
      cache.failureReads = 0;
      final hit = await repository.prepare(request);
      expect(hit.wasCached, isTrue);
      expect(cache.descriptionReads, 1);
      expect(cache.failureReads, 0);
      expect(native.describeCount, 2);
    },
  );

  test('equivalent normalized paths share in-flight work', () async {
    final root = await Directory.systemTemp.createTemp(
      'media-analysis-equivalent-path-',
    );
    addTearDown(() => root.delete(recursive: true));
    final file = File('${root.path}/image.jpg');
    await file.writeAsBytes(<int>[1, 2, 3]);
    final native = _FakeNativeBridge()..holdDescription = true;
    final repository = _repository(root, native);
    final canonical = _request(file.path);
    final nonNormalized = _request('${root.path}/./image.jpg');

    final first = repository.prepare(canonical);
    await native.started.future;
    final second = repository.prepare(nonNormalized);
    native.completeDescription();
    final results = await Future.wait(<Future<MediaAnalysisPreparation>>[
      first,
      second,
    ]);

    expect(native.describeCount, 1);
    expect(results[0].description.subjects['cat'], .9);
    expect(results[1].description.subjects['cat'], .9);
    expect(results[0].wasCached, isFalse);
  });

  test('in-flight work separates every identity dimension', () async {
    final cases = <String, MediaAnalysisRequest Function(String)>{
      'profile': (path) => _requestFull(path, profileId: 'profile-2'),
      'revision': (path) => _requestFull(path, revision: 'revision-2'),
      'mediaType': (path) => _requestFull(path, mediaType: MediaType.video),
      'bookmark-empty-vs-null': (path) => _requestFull(path, bookmarkData: ''),
      'bookmark-grant': (path) => _requestFull(path, bookmarkData: 'grant-two'),
      'recipe': (path) => _requestFull(path, recipe: 'recipe-2'),
      'timestamp': (path) => _requestFull(path, timestampMs: 1200),
      'generation': (path) => _requestFull(path, cacheGeneration: 1),
      'retry': (path) => _requestFull(path, retryFailed: true),
    };
    for (final entry in cases.entries) {
      final root = await Directory.systemTemp.createTemp(
        'media-analysis-separation-${entry.key}-',
      );
      addTearDown(() => root.delete(recursive: true));
      final file = File('${root.path}/image.jpg');
      await file.writeAsBytes(<int>[1, 2, 3]);
      final native = _FakeNativeBridge()..holdDescription = true;
      final repository = _repository(
        root,
        native,
        metadataReader: const _BookmarkIgnoringMetadataReader(),
      );
      final first = repository.prepare(_requestFull(file.path));
      await native.started.future.timeout(const Duration(seconds: 15));
      final second = repository.prepare(entry.value(file.path));
      native.completeDescription();
      // Recipe mismatch still proves separation: the second Vision call
      // ran and then failed validation.
      if (entry.key == 'recipe') {
        final firstResult = await first;
        expect(firstResult.wasCached, isFalse);
        await expectLater(second, throwsA(isA<FormatException>()));
      } else {
        await Future.wait(<Future<MediaAnalysisPreparation>>[first, second]);
      }
      expect(
        native.describeCount,
        2,
        reason: 'dimension ${entry.key} must separate in-flight work',
      );
    }
  });

  test('overlapping retryPendingProjections shares a single drain', () async {
    final root = await Directory.systemTemp.createTemp(
      'media-analysis-retry-coalesce-',
    );
    addTearDown(() => root.delete(recursive: true));
    final file = File('${root.path}/image.jpg');
    await file.writeAsBytes(<int>[1, 2, 3]);
    final native = _FakeNativeBridge();
    final switchable = _SwitchableProjectionSink(
      _FakeProjectionSink()..fail = true,
    );
    final repository = _repository(root, native, projectionSink: switchable);
    await repository.prepare(_request(file.path));
    expect(switchable.upsertAttempts, 1);

    final gated = _GatedProjectionSink();
    switchable.delegate = gated;
    final first = repository.retryPendingProjections();
    await gated.entered.future.timeout(const Duration(seconds: 15));
    final second = repository.retryPendingProjections();
    // Release the shared drain only after both callers are attached.
    gated.gate.complete();
    await Future.wait(<Future<void>>[first, second]);

    expect(gated.upsertAttempts, 1);
    expect(gated.projections, hasLength(1));
  });

  test('failed retry entries remain recoverable on the next drain', () async {
    final root = await Directory.systemTemp.createTemp(
      'media-analysis-retry-recoverable-',
    );
    addTearDown(() => root.delete(recursive: true));
    final file = File('${root.path}/image.jpg');
    await file.writeAsBytes(<int>[1, 2, 3]);
    final native = _FakeNativeBridge();
    final switchable = _SwitchableProjectionSink(
      _FakeProjectionSink()..fail = true,
    );
    final repository = _repository(root, native, projectionSink: switchable);
    await repository.prepare(_request(file.path));

    await repository.retryPendingProjections();
    expect(switchable.upsertAttempts, 2);

    final recovered = _FakeProjectionSink();
    switchable.delegate = recovered;
    await repository.retryPendingProjections();

    expect(recovered.projections, hasLength(1));
    expect(recovered.projections.single.description.subjects['cat'], .9);
    // A further drain finds nothing left to persist.
    await repository.retryPendingProjections();
    expect(recovered.upsertAttempts, 1);
  });

  test(
    'replacement pending entries survive an older drain completion',
    () async {
      final root = await Directory.systemTemp.createTemp(
        'media-analysis-retry-replacement-',
      );
      addTearDown(() => root.delete(recursive: true));
      final file = File('${root.path}/image.jpg');
      await file.writeAsBytes(<int>[1, 2, 3]);
      final native = _FakeNativeBridge();
      final switchable = _SwitchableProjectionSink(
        _FakeProjectionSink()..fail = true,
      );
      final repository = _repository(root, native, projectionSink: switchable);
      await repository.prepare(_request(file.path));

      final gated = _GatedProjectionSink();
      switchable.delegate = gated;
      final olderDrain = repository.retryPendingProjections();
      await gated.entered.future.timeout(const Duration(seconds: 15));

      // While the older drain is blocked, a newer preparation replaces the
      // pending entry with a new projection instance under the same key.
      switchable.delegate = _FakeProjectionSink()..fail = true;
      await repository.prepare(_request(file.path));

      gated.gate.complete();
      await olderDrain;
      expect(gated.projections, hasLength(1));

      final recovered = _FakeProjectionSink();
      switchable.delegate = recovered;
      await repository.retryPendingProjections();
      expect(
        recovered.projections,
        hasLength(1),
        reason: 'older drain must not discard the replacement entry',
      );
    },
  );

  test(
    'joiner awaiting a drain also attempts entries inserted mid-drain',
    () async {
      final root = await Directory.systemTemp.createTemp(
        'media-analysis-retry-joiner-followup-',
      );
      addTearDown(() => root.delete(recursive: true));
      final fileA = File('${root.path}/a.jpg');
      await fileA.writeAsBytes(<int>[1, 2, 3]);
      final fileB = File('${root.path}/b.jpg');
      await fileB.writeAsBytes(<int>[4, 5, 6]);
      final native = _FakeNativeBridge();
      final switchable = _SwitchableProjectionSink(
        _FakeProjectionSink()..fail = true,
      );
      final repository = _repository(root, native, projectionSink: switchable);
      await repository.prepare(_requestFull(fileA.path, assetId: 'asset-a'));
      expect(switchable.upsertAttempts, 1);

      final gated = _GatedProjectionSink();
      switchable.delegate = gated;
      final first = repository.retryPendingProjections();
      await gated.entered.future.timeout(const Duration(seconds: 15));

      // Insert a second pending entry while the first drain is blocked; its
      // snapshot predates this insert.
      switchable.delegate = _FakeProjectionSink()..fail = true;
      await repository.prepare(_requestFull(fileB.path, assetId: 'asset-b'));

      switchable.delegate = gated;
      final joiner = repository.retryPendingProjections();
      gated.gate.complete();
      await Future.wait(<Future<void>>[first, joiner]);

      expect(gated.upsertAttempts, 2);
      expect(
        gated.projections.map((projection) => projection.assetId),
        containsAll(<String>['asset-a', 'asset-b']),
      );
    },
  );

  test(
    'stale-at-insert entries are never retained for a later drain',
    () async {
      final root = await Directory.systemTemp.createTemp(
        'media-analysis-retry-stale-insert-',
      );
      addTearDown(() => root.delete(recursive: true));
      final file = File('${root.path}/image.jpg');
      await file.writeAsBytes(<int>[1, 2, 3]);
      final native = _FakeNativeBridge();
      var isCurrent = true;
      final sink = _FakeProjectionSink()
        ..failuresRemaining = 1
        ..afterFailure = () => isCurrent = false;
      final repository = _repository(root, native, projectionSink: sink);

      await expectLater(
        repository.prepare(
          _request(file.path, isStillCurrent: () => isCurrent),
        ),
        throwsA(isA<MediaAnalysisCancelledException>()),
      );
      expect(sink.upsertAttempts, 1);

      // The entry was stale at insert time, so even after the scope reads
      // current again there must be nothing left to drain.
      isCurrent = true;
      await repository.retryPendingProjections();
      expect(sink.upsertAttempts, 1);
      expect(sink.projections, isEmpty);
    },
  );

  test(
    'successful direct upsert clears a pre-existing stale pending entry',
    () async {
      final root = await Directory.systemTemp.createTemp(
        'media-analysis-retry-stale-replay-',
      );
      addTearDown(() => root.delete(recursive: true));
      final file = File('${root.path}/image.jpg');
      await file.writeAsBytes(<int>[1, 2, 3]);
      final native = _FakeNativeBridge();
      final failing = _FakeProjectionSink()..fail = true;
      final switchable = _SwitchableProjectionSink(failing);
      final repository = _repository(root, native, projectionSink: switchable);

      // Seed a stale pending entry with a failing sink.
      await repository.prepare(_request(file.path));
      expect(failing.upsertAttempts, 1);

      // A later direct upsert succeeds and supersedes the stale entry.
      final working = _FakeProjectionSink();
      switchable.delegate = working;
      await repository.prepare(_request(file.path));
      expect(working.upsertAttempts, 1);
      expect(working.projections, hasLength(1));
      expect(native.describeCount, 1);

      // The stale entry must not replay over the newer projection.
      await repository.retryPendingProjections();
      expect(
        working.upsertAttempts,
        1,
        reason: 'stale entry must not replay after a successful upsert',
      );
      expect(working.projections, hasLength(1));
    },
  );

  test(
    'required persistence throws even when the identity scope goes stale',
    () async {
      final root = await Directory.systemTemp.createTemp(
        'media-analysis-required-stale-',
      );
      addTearDown(() => root.delete(recursive: true));
      final file = File('${root.path}/image.jpg');
      await file.writeAsBytes(<int>[1, 2, 3]);
      final native = _FakeNativeBridge();
      await _repository(root, native).prepare(_request(file.path));
      var identityCurrent = true;
      final sink = _FakeProjectionSink()..failuresRemaining = 3;
      sink.afterFailure = () {
        if (sink.upsertAttempts >= 3) {
          identityCurrent = false;
        }
      };
      final repository = _repository(
        root,
        native,
        projectionSink: sink,
        projectionIdentityResolver: (request, preparation) async =>
            MediaAnalysisProjectionIdentity(
              assetId: 'asset-1',
              mediaId: 'media-1',
              revision: 'revision-1',
              path: request.path,
              isStillCurrent: () => identityCurrent,
            ),
      );

      // The request scope stays current; only the identity scope goes stale
      // after the final persistence attempt.
      await expectLater(
        repository.prepare(
          _request(file.path, requireProjectionPersistence: true),
        ),
        throwsA(isA<MediaAnalysisProjectionPersistenceException>()),
      );
      expect(sink.upsertAttempts, 3);
      expect(sink.projections, isEmpty);

      // Required mode never populates the pending map, so a later drain
      // must not upsert anything for it.
      await repository.retryPendingProjections();
      expect(sink.upsertAttempts, 3);
      expect(sink.projections, isEmpty);
      expect(native.describeCount, 1);
    },
  );

  test(
    'source change during inference fails preparation without caching',
    () async {
      final root = await Directory.systemTemp.createTemp(
        'media-analysis-source-during-',
      );
      addTearDown(() => root.delete(recursive: true));
      final file = File('${root.path}/image.jpg');
      await file.writeAsBytes(<int>[1, 2, 3]);
      final native = _FakeNativeBridge()..holdDescription = true;
      final cache = _CountingCache(SimilarMediaCacheStore(rootDirectory: root));
      final repository = _repository(root, native, cache: cache);

      final future = repository.prepare(_request(file.path));
      await native.started.future.timeout(const Duration(seconds: 15));
      await file.writeAsBytes(<int>[9, 9, 9, 9]);
      native.completeDescription();

      await expectLater(
        future,
        throwsA(isA<MediaAnalysisFileUnavailableException>()),
      );
      expect(native.describeCount, 1);
      expect(cache.descriptionWrites, 0);
      expect(cache.failureWrites, 0);

      // Neither a description nor a failure record is cached for the
      // unavailable-source path (production rethrows before any cache write):
      // restoring the file and preparing again is a fresh Vision call, not a
      // cache hit, and the follow-up still consults the failure store.
      await file.writeAsBytes(<int>[1, 2, 3]);
      final followUp = await repository.prepare(_request(file.path));
      expect(followUp.wasCached, isFalse);
      expect(native.describeCount, 2);
      expect(cache.failureReads, 2);
    },
  );

  test(
    'source change between cache write and projection skips upsert',
    () async {
      final root = await Directory.systemTemp.createTemp(
        'media-analysis-source-before-projection-',
      );
      addTearDown(() => root.delete(recursive: true));
      final file = File('${root.path}/image.jpg');
      await file.writeAsBytes(<int>[1, 2, 3]);
      final native = _FakeNativeBridge();
      final changing = _SourceChangingMetadataReader(
        const LocalSimilarMediaFileMetadataReader(),
      );
      final sink = _FakeProjectionSink();

      // Phase 0 (cold): with a fresh cache root the muting reader fires on the
      // projection source revalidation (read 3 of the fresh path), so the
      // description write lands but the upsert is skipped. The counting cache
      // proves the post-write/pre-upsert ordering on the cold path: the write
      // landed (descriptionWrites == 1) and the upsert was skipped.
      final coldRoot = await Directory.systemTemp.createTemp(
        'media-analysis-source-before-projection-cold-',
      );
      addTearDown(() => coldRoot.delete(recursive: true));
      final coldFile = File('${coldRoot.path}/image.jpg');
      await coldFile.writeAsBytes(<int>[1, 2, 3]);
      final coldNative = _FakeNativeBridge();
      final coldChanging = _SourceChangingMetadataReader(
        const LocalSimilarMediaFileMetadataReader(),
      )..mutateFromRead = 3;
      final coldSink = _FakeProjectionSink();
      final coldCache = _CountingCache(
        SimilarMediaCacheStore(rootDirectory: coldRoot),
      );
      final coldRepository = _repository(
        coldRoot,
        coldNative,
        cache: coldCache,
        metadataReader: coldChanging,
        projectionSink: coldSink,
      );
      final cold = await coldRepository.prepare(_request(coldFile.path));
      expect(cold.wasCached, isFalse);
      expect(coldChanging.reads, 3);
      expect(coldCache.descriptionWrites, 1);
      expect(coldSink.upsertAttempts, 0);
      expect(coldSink.projections, isEmpty);
      expect(coldNative.describeCount, 1);

      // Phase 1: seed the disk cache with a non-muting reader so the
      // description write provably happens before any mutation is armed.
      final seeding = _repository(root, native, projectionSink: sink);
      final seeded = await seeding.prepare(_request(file.path));
      expect(seeded.wasCached, isFalse);
      expect(sink.upsertAttempts, 1);
      expect(sink.projections, hasLength(1));
      expect(native.describeCount, 1);

      // Phase 2: arm the mutation explicitly, then prepare through the muting
      // reader. The cache-hit path re-reads the source only for the
      // projection check, so the armed mutation skips the upsert without a
      // second Vision call.
      changing.reads = 0;
      changing.mutateFromRead = 2;
      final repository = _repository(
        root,
        native,
        metadataReader: changing,
        projectionSink: sink,
      );
      final preparation = await repository.prepare(_request(file.path));

      expect(preparation.wasCached, isTrue);
      expect(changing.reads, 2);
      expect(sink.upsertAttempts, 1);
      expect(sink.projections, hasLength(1));
      expect(native.describeCount, 1);

      // Phase 3: the description write from phase 1 actually landed — a
      // follow-up prepare against a non-muting reader is a cache hit.
      final restored = _repository(root, native, projectionSink: sink);
      final reread = await restored.prepare(_request(file.path));
      expect(reread.wasCached, isTrue);
      expect(native.describeCount, 1);
    },
  );

  test(
    'preparation fingerprint derives from file metadata and timestamp',
    () async {
      // Pins the `_sourceStillMatches` derivation invariant: the fingerprint
      // is fully determined by (size, lastModified, timestampMs), so the
      // simplified size+lastModified comparison covers every file-varying
      // input. Exercised across fresh, cache-hit, frame-query, and re-keyed
      // preparation paths.
      final root = await Directory.systemTemp.createTemp(
        'media-analysis-fingerprint-derivation-',
      );
      addTearDown(() => root.delete(recursive: true));
      final file = File('${root.path}/image.jpg');
      await file.writeAsBytes(<int>[1, 2, 3]);
      final native = _FakeNativeBridge();
      final repository = _repository(root, native);
      const reader = LocalSimilarMediaFileMetadataReader();

      final fresh = await repository.prepare(_request(file.path));
      final metadata = await reader.read(path: file.path);
      expect(metadata, isNotNull);
      // Golden pin without the prod helper so format changes fail fast:
      // '<size>:<microsecondsSinceEpoch>:<timestamp|all>'.
      final expectedFull =
          '${metadata!.size}:${metadata.lastModified.microsecondsSinceEpoch}:all';
      expect(fresh.wasCached, isFalse);
      expect(fresh.fingerprint, expectedFull);
      final freshParts = fresh.fingerprint.split(':');
      expect(freshParts, hasLength(3));
      expect(freshParts[0], '${metadata.size}');
      expect(freshParts[1], '${metadata.lastModified.microsecondsSinceEpoch}');
      expect(freshParts[2], 'all');

      final cached = await repository.prepare(_request(file.path));
      expect(cached.wasCached, isTrue);
      expect(cached.fingerprint, expectedFull);

      final frame = await repository.prepare(
        _request(file.path, timestampMs: 1200),
      );
      final expectedFrame = mediaAnalysisFingerprint(
        size: metadata.size,
        lastModified: metadata.lastModified,
        timestampMs: 1200,
      );
      expect(frame.fingerprint, expectedFrame);
      expect(frame.fingerprint, isNot(expectedFull));

      // Re-keyed path: concurrent subscribers with distinct identity fields
      // share one in-flight task; the second keeps its own request instance
      // but inherits the shared fingerprint.
      final rekeyRoot = await Directory.systemTemp.createTemp(
        'media-analysis-fingerprint-rekey-',
      );
      addTearDown(() => rekeyRoot.delete(recursive: true));
      final rekeyFile = File('${rekeyRoot.path}/image.jpg');
      await rekeyFile.writeAsBytes(<int>[1, 2, 3]);
      final rekeyNative = _FakeNativeBridge()..holdDescription = true;
      final rekeyRepository = _repository(rekeyRoot, rekeyNative);
      final requestA = _requestFull(
        rekeyFile.path,
        assetId: 'asset-a',
        mediaId: 'media-a',
      );
      final requestB = _requestFull(
        rekeyFile.path,
        assetId: 'asset-b',
        mediaId: 'media-b',
      );
      final futureA = rekeyRepository.prepare(requestA);
      await rekeyNative.started.future.timeout(const Duration(seconds: 15));
      final futureB = rekeyRepository.prepare(requestB);
      rekeyNative.completeDescription();
      final results = await Future.wait(<Future<MediaAnalysisPreparation>>[
        futureA,
        futureB,
      ]);
      final rekeyMetadata = await reader.read(path: rekeyFile.path);
      expect(rekeyMetadata, isNotNull);
      final expectedRekey = mediaAnalysisFingerprint(
        size: rekeyMetadata!.size,
        lastModified: rekeyMetadata.lastModified,
        timestampMs: null,
      );
      expect(identical(results[1].request, requestB), isTrue);
      expect(results[0].fingerprint, expectedRekey);
      expect(results[1].fingerprint, expectedRekey);
      expect(rekeyNative.describeCount, 1);
    },
  );

  test(
    'concurrent subscribers keep distinct identities and exact requests',
    () async {
      final root = await Directory.systemTemp.createTemp(
        'media-analysis-distinct-subscribers-',
      );
      addTearDown(() => root.delete(recursive: true));
      final file = File('${root.path}/image.jpg');
      await file.writeAsBytes(<int>[1, 2, 3]);
      final native = _FakeNativeBridge()..holdDescription = true;
      final sink = _FakeProjectionSink();
      final repository = _repository(root, native, projectionSink: sink);
      final requestA = _requestFull(
        file.path,
        assetId: 'asset-a',
        mediaId: 'media-a',
      );
      final requestB = _requestFull(
        file.path,
        assetId: 'asset-b',
        mediaId: 'media-b',
      );

      final futureA1 = repository.prepare(requestA);
      await native.started.future.timeout(const Duration(seconds: 15));
      final futureA2 = repository.prepare(requestA);
      final futureB = repository.prepare(requestB);
      native.completeDescription();
      final results = await Future.wait(<Future<MediaAnalysisPreparation>>[
        futureA1,
        futureA2,
        futureB,
      ]);

      expect(native.describeCount, 1);
      expect(identical(results[0].request, requestA), isTrue);
      expect(identical(results[1].request, requestA), isTrue);
      expect(identical(results[2].request, requestB), isTrue);
      expect(sink.upsertAttempts, 3);
      expect(sink.projections, hasLength(3));
      expect(
        sink.projections.map((projection) => projection.assetId),
        containsAll(<String>['asset-a', 'asset-b']),
      );
    },
  );

  test('resolver sees a cancellation-aware request and preparation', () async {
    final root = await Directory.systemTemp.createTemp(
      'media-analysis-resolver-guard-',
    );
    addTearDown(() => root.delete(recursive: true));
    final file = File('${root.path}/image.jpg');
    await file.writeAsBytes(<int>[1, 2, 3]);
    final native = _FakeNativeBridge();
    final sink = _FakeProjectionSink();
    MediaAnalysisRequest? seenRequest;
    MediaAnalysisPreparation? seenPreparation;
    final entered = Completer<void>();
    final gate = Completer<void>();
    final repository = _repository(
      root,
      native,
      projectionSink: sink,
      projectionIdentityResolver: (request, preparation) async {
        seenRequest = request;
        seenPreparation = preparation;
        if (!entered.isCompleted) {
          entered.complete();
        }
        await gate.future;
        return MediaAnalysisProjectionIdentity(
          assetId: 'asset-1',
          mediaId: 'media-1',
          revision: 'revision-1',
          path: request.path,
          isStillCurrent: () => true,
        );
      },
    );
    final cancellation = _TestCancellation();
    final future = repository.prepare(
      _request(file.path),
      cancellation: cancellation,
    );
    await entered.future.timeout(const Duration(seconds: 15));
    cancellation.cancel();
    gate.complete();

    await expectLater(future, throwsA(isA<MediaAnalysisCancelledException>()));
    expect(seenRequest, isNotNull);
    expect(seenPreparation, isNotNull);
    expect(identical(seenPreparation!.request, seenRequest), isTrue);
    expect(seenRequest!.isStillCurrent!(), isFalse);
    expect(seenPreparation!.request.isStillCurrent!(), isFalse);
    expect(sink.upsertAttempts, 0);
    expect(sink.projections, isEmpty);
  });

  test(
    'resolver identity with equivalent normalized path still persists',
    () async {
      final root = await Directory.systemTemp.createTemp(
        'media-analysis-equivalent-identity-',
      );
      addTearDown(() => root.delete(recursive: true));
      final file = File('${root.path}/image.jpg');
      await file.writeAsBytes(<int>[1, 2, 3]);
      final native = _FakeNativeBridge();
      final sink = _FakeProjectionSink();
      final repository = _repository(
        root,
        native,
        projectionSink: sink,
        projectionIdentityResolver: (request, preparation) async =>
            MediaAnalysisProjectionIdentity(
              assetId: 'asset-1',
              mediaId: 'media-1',
              revision: 'revision-1',
              path: '${root.path}/./image.jpg',
              isStillCurrent: () => true,
            ),
      );

      final preparation = await repository.prepare(_request(file.path));

      expect(preparation.wasCached, isFalse);
      expect(sink.projections, hasLength(1));
      expect(sink.projections.single.assetId, 'asset-1');

      final mismatchedSink = _FakeProjectionSink();
      final mismatchedRepository = _repository(
        root,
        native,
        projectionSink: mismatchedSink,
        projectionIdentityResolver: (request, preparation) async =>
            MediaAnalysisProjectionIdentity(
              assetId: 'asset-1',
              mediaId: 'media-1',
              revision: 'revision-1',
              path: '/elsewhere/other.jpg',
              isStillCurrent: () => true,
            ),
      );
      final cached = await mismatchedRepository.prepare(_request(file.path));

      expect(cached.wasCached, isTrue);
      expect(mismatchedSink.upsertAttempts, 0);
      expect(mismatchedSink.projections, isEmpty);
      expect(native.describeCount, 1);
    },
  );
}

MediaAnalysisRepositoryImpl _repository(
  Directory root,
  _FakeNativeBridge native, {
  MediaAnalysisProjectionSink? projectionSink,
  MediaAnalysisProjectionIdentityResolver? projectionIdentityResolver,
  MediaAnalysisInferenceScheduler? scheduler,
  MediaAnalysisFileMetadataReader? metadataReader,
  MediaAnalysisCache? cache,
}) => MediaAnalysisRepositoryImpl(
  nativeBridge: native,
  cache: cache ?? SimilarMediaCacheStore(rootDirectory: root),
  metadataReader: metadataReader ?? const LocalSimilarMediaFileMetadataReader(),
  projectionSink: projectionSink,
  projectionIdentityResolver: projectionIdentityResolver,
  scheduler: scheduler ?? MediaAnalysisInferenceScheduler(),
);

MediaAnalysisRequest _request(
  String path, {
  bool retryFailed = false,
  bool requireProjectionPersistence = false,
  MediaType mediaType = MediaType.image,
  String? bookmarkData,
  int? timestampMs,
  int? cacheGeneration,
  bool Function()? isStillCurrent,
}) => _requestFull(
  path,
  retryFailed: retryFailed,
  requireProjectionPersistence: requireProjectionPersistence,
  mediaType: mediaType,
  bookmarkData: bookmarkData,
  timestampMs: timestampMs,
  cacheGeneration: cacheGeneration,
  isStillCurrent: isStillCurrent,
);

MediaAnalysisRequest _requestFull(
  String path, {
  String profileId = 'profile-1',
  MediaType mediaType = MediaType.image,
  String recipe = 'recipe-1',
  String? bookmarkData,
  int? timestampMs,
  String? assetId = 'asset-1',
  String? mediaId = 'media-1',
  String? revision = 'revision-1',
  bool retryFailed = false,
  bool requireProjectionPersistence = false,
  int? cacheGeneration,
  bool Function()? isStillCurrent,
}) => MediaAnalysisRequest(
  profileId: profileId,
  path: path,
  mediaType: mediaType,
  recipe: recipe,
  bookmarkData: bookmarkData,
  timestampMs: timestampMs,
  assetId: assetId,
  mediaId: mediaId,
  revision: revision,
  retryFailed: retryFailed,
  requireProjectionPersistence: requireProjectionPersistence,
  cacheGeneration: cacheGeneration,
  isStillCurrent: isStillCurrent,
);

class _CountingMetadataReader implements MediaAnalysisFileMetadataReader {
  _CountingMetadataReader(this.delegate);

  final MediaAnalysisFileMetadataReader delegate;
  int reads = 0;

  @override
  Future<MediaAnalysisFileMetadata?> read({
    required String path,
    String? bookmarkData,
  }) {
    reads++;
    return delegate.read(path: path, bookmarkData: bookmarkData);
  }
}

/// Returns mutated metadata once the projection source revalidation runs.
///
/// The mutation is armed explicitly per phase: the test sets
/// [mutateFromRead] to the 1-based read ordinal (within [reads]) from which
/// reads report a larger size, resetting [reads] first so the phase is
/// declared by the test rather than hardcoded in the reader. While
/// [mutateFromRead] is null every read sees the real file. A silent
/// early-returning source check cannot make the test pass vacuously — the
/// same-phase read counts and upsertAttempts pins would fail.
class _SourceChangingMetadataReader implements MediaAnalysisFileMetadataReader {
  _SourceChangingMetadataReader(this.delegate);

  final MediaAnalysisFileMetadataReader delegate;
  int? mutateFromRead;
  int reads = 0;

  @override
  Future<MediaAnalysisFileMetadata?> read({
    required String path,
    String? bookmarkData,
  }) async {
    reads++;
    final metadata = await delegate.read(
      path: path,
      bookmarkData: bookmarkData,
    );
    if (metadata != null &&
        mutateFromRead != null &&
        reads >= mutateFromRead!) {
      return MediaAnalysisFileMetadata(
        size: metadata.size + 1,
        lastModified: metadata.lastModified,
      );
    }
    return metadata;
  }
}

class _CountingCache implements MediaAnalysisCache {
  _CountingCache(this.delegate);

  final MediaAnalysisCache delegate;
  int descriptionReads = 0;
  int failureReads = 0;
  int descriptionWrites = 0;
  int failureWrites = 0;

  @override
  String? get storageWarning => delegate.storageWarning;

  @override
  Future<MediaAnalysisCachedDescription?> readDescription({
    required String profileId,
    required String path,
    required String fingerprint,
    int? timestampMs,
    String? recipe,
  }) {
    descriptionReads++;
    return delegate.readDescription(
      profileId: profileId,
      path: path,
      fingerprint: fingerprint,
      timestampMs: timestampMs,
      recipe: recipe,
    );
  }

  @override
  Future<MediaAnalysisCachedFailure?> readFailure({
    required String profileId,
    required String path,
    required String fingerprint,
    int? timestampMs,
    String? recipe,
  }) {
    failureReads++;
    return delegate.readFailure(
      profileId: profileId,
      path: path,
      fingerprint: fingerprint,
      timestampMs: timestampMs,
      recipe: recipe,
    );
  }

  @override
  Future<void> writeDescription({
    required String profileId,
    required MediaAnalysisCachedDescription description,
    int? expectedGeneration,
    bool Function()? isStillValid,
  }) {
    descriptionWrites++;
    return delegate.writeDescription(
      profileId: profileId,
      description: description,
      expectedGeneration: expectedGeneration,
      isStillValid: isStillValid,
    );
  }

  @override
  Future<void> writeFailure({
    required String profileId,
    required MediaAnalysisCachedFailure failure,
    int? expectedGeneration,
    bool Function()? isStillValid,
  }) {
    failureWrites++;
    return delegate.writeFailure(
      profileId: profileId,
      failure: failure,
      expectedGeneration: expectedGeneration,
      isStillValid: isStillValid,
    );
  }
}

class _SwitchableProjectionSink implements MediaAnalysisProjectionSink {
  _SwitchableProjectionSink(this.delegate);

  MediaAnalysisProjectionSink delegate;
  int get upsertAttempts => delegate is _FakeProjectionSink
      ? (delegate as _FakeProjectionSink).upsertAttempts
      : -1;

  @override
  Future<void> upsert(MediaAnalysisProjection projection) =>
      delegate.upsert(projection);
}

class _GatedProjectionSink implements MediaAnalysisProjectionSink {
  final List<MediaAnalysisProjection> projections = <MediaAnalysisProjection>[];
  final Completer<void> entered = Completer<void>();
  Completer<void> gate = Completer<void>();
  int upsertAttempts = 0;

  @override
  Future<void> upsert(MediaAnalysisProjection projection) async {
    upsertAttempts++;
    if (!entered.isCompleted) {
      entered.complete();
    }
    await gate.future;
    projections.add(projection);
  }
}

class _FakeNativeBridge implements MediaAnalysisNativeBridge {
  int describeCount = 0;
  int cancelCount = 0;
  bool fail = false;
  bool holdDescription = false;
  final List<({MediaType mediaType, String? bookmarkData})> requests = [];
  final Completer<void> started = Completer<void>();
  final Completer<MediaAnalysisDescription> _description =
      Completer<MediaAnalysisDescription>();

  @override
  Future<MediaAnalysisDescription> describeMedia({
    required String requestId,
    required String path,
    required MediaType mediaType,
    String? bookmarkData,
    int? timestampMs,
  }) async {
    describeCount++;
    requests.add((mediaType: mediaType, bookmarkData: bookmarkData));
    if (holdDescription) {
      if (!started.isCompleted) {
        started.complete();
      }
      return _description.future;
    }
    if (fail) {
      throw StateError('Vision unavailable');
    }
    return _descriptionValue();
  }

  @override
  Future<void> cancel(String requestId) async {
    cancelCount++;
  }

  void completeDescription() {
    _description.complete(_descriptionValue());
  }
}

class _TrackingScheduler extends MediaAnalysisInferenceScheduler {
  _TrackingScheduler({required this.expectedScheduledCount});

  final int expectedScheduledCount;
  final Completer<void> expectedTasksScheduled = Completer<void>();
  int scheduledCount = 0;

  @override
  Future<T> run<T>({
    required MediaAnalysisPriority Function() priority,
    required MediaAnalysisCancellation cancellation,
    required Future<T> Function() action,
  }) {
    scheduledCount++;
    if (scheduledCount >= expectedScheduledCount &&
        !expectedTasksScheduled.isCompleted) {
      expectedTasksScheduled.complete();
    }
    return super.run<T>(
      priority: priority,
      cancellation: cancellation,
      action: action,
    );
  }
}

class _BookmarkIgnoringMetadataReader
    implements MediaAnalysisFileMetadataReader {
  const _BookmarkIgnoringMetadataReader();

  @override
  Future<MediaAnalysisFileMetadata?> read({
    required String path,
    String? bookmarkData,
  }) => const LocalSimilarMediaFileMetadataReader().read(path: path);
}

class _FakeProjectionSink implements MediaAnalysisProjectionSink {
  final List<MediaAnalysisProjection> projections = <MediaAnalysisProjection>[];
  bool fail = false;
  int failuresRemaining = 0;
  int upsertAttempts = 0;
  void Function()? afterFailure;

  @override
  Future<void> upsert(MediaAnalysisProjection projection) async {
    upsertAttempts++;
    if (failuresRemaining > 0) {
      failuresRemaining--;
      afterFailure?.call();
      throw StateError('Projection persistence temporarily unavailable');
    }
    if (fail) {
      throw StateError('Projection persistence unavailable');
    }
    projections.add(projection);
  }
}

class _TestCancellation implements MediaAnalysisCancellation {
  bool _isCancelled = false;
  final Set<void Function()> _listeners = <void Function()>{};

  @override
  bool get isCancelled => _isCancelled;

  @override
  void Function() addListener(void Function() listener) {
    if (_isCancelled) {
      listener();
      return () {};
    }
    _listeners.add(listener);
    return () => _listeners.remove(listener);
  }

  void cancel() {
    if (_isCancelled) {
      return;
    }
    _isCancelled = true;
    final listeners = List<void Function()>.from(_listeners);
    _listeners.clear();
    for (final listener in listeners) {
      listener();
    }
  }
}

MediaAnalysisDescription _descriptionValue() => MediaAnalysisDescription(
  recipe: 'recipe-1',
  visualDescriptors: <Uint8List>[
    Uint8List.fromList(<int>[1, 2, 3]),
  ],
  subjects: const <String, double>{'cat': .9},
  frameTimestampsMs: const <int?>[1200],
  frameSubjects: const <Map<String, double>>[
    <String, double>{'cat': .9},
  ],
);
