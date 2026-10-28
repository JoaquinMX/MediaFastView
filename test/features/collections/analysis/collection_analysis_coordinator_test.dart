import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/features/collections/data/analysis/collection_analysis_coordinator_impl.dart';
import 'package:media_fast_view/features/collections/domain/analysis/collection_analysis_coordinator.dart';
import 'package:media_fast_view/features/collections/domain/analysis/people_grouping_service.dart';
import 'package:media_fast_view/features/collections/domain/catalog/library_media_catalog.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_analysis_records.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_asset.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_types.dart';
import 'package:media_fast_view/features/collections/domain/people/people_analysis_bridge.dart';
import 'package:media_fast_view/features/media_analysis/domain/entities/media_analysis_preparation.dart';
import 'package:media_fast_view/features/media_analysis/domain/entities/media_analysis_request.dart';
import 'package:media_fast_view/features/media_analysis/domain/repositories/media_analysis_repository.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';

import 'analysis_fakes.dart';

void main() {
  test('fresh coordinator recovery preserves unset analysis opt-in', () async {
    final repository = FakeAnalysisRepository();
    final preferences = FakeAnalysisPreferencesRepository();
    final mediaAnalysis = FakeMediaAnalysisRepository();
    final coordinator = _coordinator(
      analysis: repository,
      catalog: FakeCatalog(<LibraryCatalogAsset>[
        _asset('photo.jpg', MediaType.image),
      ]),
      mediaAnalysis: mediaAnalysis,
      preferences: preferences,
    );
    addTearDown(coordinator.dispose);

    await coordinator.restorePersistedJobs(profileId: 'profile-a');

    expect(await coordinator.getSelection(profileId: 'profile-a'), isNull);
    expect(preferences.selections, isEmpty);
    expect(repository.jobs, isEmpty);
    expect(mediaAnalysis.requests, isEmpty);
  });

  test(
    'repeated start reuses the active same-scope job without restarting it',
    () async {
      final catalog = FakeCatalog(<LibraryCatalogAsset>[
        _asset('blocked.jpg', MediaType.image),
      ]);
      final repository = FakeAnalysisRepository();
      final blockedMediaAnalysis = _BlockingMediaAnalysisRepository();
      final coordinator = _coordinator(
        analysis: repository,
        catalog: catalog,
        mediaAnalysis: blockedMediaAnalysis,
      );
      addTearDown(coordinator.dispose);
      const selection = CollectionAnalysisSelection(
        subjectsEnabled: true,
        rootDirectoryIds: <String>['root-a', 'root-a'],
      );

      final first = await coordinator.start(
        profileId: 'profile-a',
        selection: selection,
      );
      await blockedMediaAnalysis.started.future;
      final activeBeforeRepeat = repository.jobs[first.single]!;
      final repeated = await coordinator.start(
        profileId: 'profile-a',
        selection: const CollectionAnalysisSelection(
          subjectsEnabled: true,
          rootDirectoryIds: <String>['root-a'],
        ),
      );

      expect(repeated, first);
      expect(repository.jobs, hasLength(1));
      expect(repository.jobs[first.single]!.status, activeBeforeRepeat.status);
      expect(repository.jobs[first.single]!.cursor, activeBeforeRepeat.cursor);
      expect(
        repository.jobs[first.single]!.scannedCount,
        activeBeforeRepeat.scannedCount,
      );
    },
  );

  test(
    'concurrent starts coalesce canonical roots while preparation is blocked',
    () async {
      final catalog = FakeCatalog(<LibraryCatalogAsset>[
        _asset('blocked.jpg', MediaType.image),
      ]);
      final repository = FakeAnalysisRepository();
      final blockedMediaAnalysis = _BlockingMediaAnalysisRepository();
      final coordinator = _coordinator(
        analysis: repository,
        catalog: catalog,
        mediaAnalysis: blockedMediaAnalysis,
      );
      addTearDown(coordinator.dispose);

      final results = await Future.wait(<Future<List<String>>>[
        coordinator.start(
          profileId: 'profile-a',
          selection: const CollectionAnalysisSelection(
            subjectsEnabled: true,
            rootDirectoryIds: <String>['root-b', 'root-a', 'root-a'],
          ),
        ),
        coordinator.start(
          profileId: 'profile-a',
          selection: const CollectionAnalysisSelection(
            subjectsEnabled: true,
            rootDirectoryIds: <String>['root-a', 'root-b'],
          ),
        ),
      ]);
      await blockedMediaAnalysis.started.future;

      expect(results[0], results[1]);
      expect(repository.jobs, hasLength(1));
      expect(repository.jobs.values.single.rootDirectoryIds, <String>[
        'root-a',
        'root-b',
      ]);
      expect(
        (await coordinator.watchProgress('profile-a').first).jobs,
        hasLength(1),
      );
    },
  );

  test(
    'direct start recovers a persisted equivalent row before queueing it',
    () async {
      final repository = FakeAnalysisRepository();
      final now = DateTime.utc(2026);
      await repository.saveAnalysisJob(
        CollectionAnalysisJob(
          id: 'persisted-running',
          profileId: 'profile-a',
          kind: CollectionAnalysisJobKind.people,
          status: CollectionAnalysisJobStatus.running,
          rootDirectoryIds: const <String>['root-a', 'root-a'],
          createdAt: now,
          updatedAt: now,
        ),
      );
      final people = FakePeopleGroupingService();
      final coordinator = _coordinator(
        analysis: repository,
        catalog: FakeCatalog(<LibraryCatalogAsset>[
          _asset('one.jpg', MediaType.image),
        ]),
        people: people,
      );
      addTearDown(coordinator.dispose);

      final jobIds = await coordinator.start(
        profileId: 'profile-a',
        selection: const CollectionAnalysisSelection(
          peopleEnabled: true,
          rootDirectoryIds: <String>['root-a'],
        ),
      );
      final completed = await _waitForJob(repository, jobIds.single);

      expect(jobIds, <String>['persisted-running']);
      expect(completed.status, CollectionAnalysisJobStatus.completed);
      expect(people.analyzedAssetIds, <String>['asset-one.jpg']);
      expect(repository.jobs, hasLength(1));
    },
  );

  test(
    'different profiles and canonical scopes retain separate jobs',
    () async {
      final repository = FakeAnalysisRepository();
      final coordinator = _coordinator(
        analysis: repository,
        catalog: FakeCatalog(<LibraryCatalogAsset>[
          _asset('one.jpg', MediaType.image),
        ]),
      );
      addTearDown(coordinator.dispose);

      final profileAAllRoots = await coordinator.start(
        profileId: 'profile-a',
        selection: const CollectionAnalysisSelection(subjectsEnabled: true),
      );
      await _waitForJob(repository, profileAAllRoots.single);
      final profileAExplicitRoot = await coordinator.start(
        profileId: 'profile-a',
        selection: const CollectionAnalysisSelection(
          subjectsEnabled: true,
          rootDirectoryIds: <String>['root-a'],
        ),
      );
      await _waitForJob(repository, profileAExplicitRoot.single);
      final profileBAllRoots = await coordinator.start(
        profileId: 'profile-b',
        selection: const CollectionAnalysisSelection(subjectsEnabled: true),
      );
      await _waitForJob(repository, profileBAllRoots.single);

      expect(profileAExplicitRoot.single, isNot(profileAAllRoots.single));
      expect(profileBAllRoots.single, isNot(profileAAllRoots.single));
      expect(repository.jobs, hasLength(3));
    },
  );

  test('a failed reservation does not block or poison a later start', () async {
    final repository = _FailOnceAnalysisRepository();
    final coordinator = _coordinator(
      analysis: repository,
      catalog: FakeCatalog(<LibraryCatalogAsset>[
        _asset('photo.jpg', MediaType.image),
      ]),
    );
    addTearDown(coordinator.dispose);
    const selection = CollectionAnalysisSelection(subjectsEnabled: true);

    await expectLater(
      coordinator.start(profileId: 'profile-a', selection: selection),
      throwsStateError,
    );
    final jobs = await coordinator.start(
      profileId: 'profile-a',
      selection: selection,
    );

    expect(jobs, hasLength(1));
    expect(
      await _waitForJob(repository, jobs.single),
      isA<CollectionAnalysisJob>().having(
        (job) => job.status,
        'status',
        CollectionAnalysisJobStatus.completed,
      ),
    );
    expect(repository.jobs, hasLength(1));
  });

  test(
    'People opt-in scans only photos and reports videos as excluded',
    () async {
      final catalog = FakeCatalog(<LibraryCatalogAsset>[
        _asset('image-1.jpg', MediaType.image),
        _asset('image-2.jpg', MediaType.image),
        _asset('video-1.mov', MediaType.video),
      ]);
      final repository = FakeAnalysisRepository();
      final people = FakePeopleGroupingService()
        ..cachedAssetIds.add('asset-image-2.jpg');
      final coordinator = _coordinator(
        analysis: repository,
        catalog: catalog,
        people: people,
      );
      addTearDown(coordinator.dispose);

      final jobs = await coordinator.start(
        profileId: 'profile-a',
        selection: const CollectionAnalysisSelection(
          peopleEnabled: true,
          rootDirectoryIds: <String>['root-a'],
        ),
      );
      final completed = await _waitForJob(repository, jobs.single);

      expect(people.analyzedAssetIds, <String>[
        'asset-image-1.jpg',
        'asset-image-2.jpg',
      ]);
      expect(completed.status, CollectionAnalysisJobStatus.completed);
      expect(completed.excludedCount, 1);
      expect(completed.noFaceCount, 2);
      expect(completed.scannedCount, 1);
      expect(completed.reusedCount, 1);
    },
  );

  test(
    'failed assets stay retryable until explicit retry sets retryFailed',
    () async {
      final catalog = FakeCatalog(<LibraryCatalogAsset>[
        _asset('one.jpg', MediaType.image),
      ]);
      final repository = FakeAnalysisRepository();
      final mediaAnalysis = FakeMediaAnalysisRepository()..failOnce = true;
      final coordinator = _coordinator(
        analysis: repository,
        catalog: catalog,
        mediaAnalysis: mediaAnalysis,
      );
      addTearDown(coordinator.dispose);

      final jobs = await coordinator.start(
        profileId: 'profile-a',
        selection: const CollectionAnalysisSelection(subjectsEnabled: true),
      );
      final firstPass = await _waitForJob(repository, jobs.single);
      expect(firstPass.status, CollectionAnalysisJobStatus.completed);
      expect(firstPass.failedCount, 1);
      expect(mediaAnalysis.requests.single.retryFailed, isFalse);

      await coordinator.retryFailed(profileId: 'profile-a', jobId: jobs.single);
      final retry = await _waitForJob(
        repository,
        jobs.single,
        minimumRequests: mediaAnalysis.requests,
        requestCount: 2,
      );
      expect(retry.status, CollectionAnalysisJobStatus.completed);
      expect(retry.failedCount, 0);
      expect(mediaAnalysis.requests.last.retryFailed, isTrue);
    },
  );

  test(
    'persistent subject projection failure records one file and stops the pass',
    () async {
      final repository = FakeAnalysisRepository();
      final issues = FakeIssueRepository();
      final mediaAnalysis = _ProjectionFailingMediaAnalysisRepository(
        '/root-a/b.jpg',
      );
      final coordinator = _coordinator(
        analysis: repository,
        catalog: _PerAssetCursorCatalog(<LibraryCatalogAsset>[
          _asset('a.jpg', MediaType.image),
          _asset('b.jpg', MediaType.image),
          _asset('c.jpg', MediaType.image),
        ]),
        mediaAnalysis: mediaAnalysis,
        issues: issues,
      );
      addTearDown(coordinator.dispose);

      final jobs = await coordinator.start(
        profileId: 'profile-a',
        selection: const CollectionAnalysisSelection(subjectsEnabled: true),
      );
      final failed = await _waitForJob(repository, jobs.single);

      expect(failed.status, CollectionAnalysisJobStatus.failed);
      expect(failed.errorStage, 'projection');
      expect(failed.failedCount, 1);
      expect(failed.scannedCount, 1);
      expect(failed.cursor, 'c:1:1');
      expect(mediaAnalysis.requests, hasLength(2));
      expect(mediaAnalysis.requests.map((request) => request.path), <String>[
        '/root-a/a.jpg',
        '/root-a/b.jpg',
      ]);
      expect(
        mediaAnalysis.requests.every(
          (request) => request.requireProjectionPersistence,
        ),
        isTrue,
      );
      expect(issues.issues.values, hasLength(1));
      expect(issues.issues.values.single.stage, 'projection');
      expect(issues.issues.values.single.assetId, 'asset-b.jpg');
      expect(issues.issues.values.single.path, '/root-a/b.jpg');
    },
  );

  test(
    'repeated explicit retries reset pass counters without clearing cache',
    () async {
      final catalog = FakeCatalog(<LibraryCatalogAsset>[
        _asset('cached.jpg', MediaType.image),
        _asset('fresh.jpg', MediaType.image),
        _asset('failed.jpg', MediaType.image),
        _asset('excluded.mov', MediaType.video),
      ]);
      final repository = FakeAnalysisRepository();
      final preferences = FakeAnalysisPreferencesRepository();
      final people = _RetryCountersPeopleGroupingService('failed.jpg')
        ..cachedAssetIds.add('asset-cached.jpg');
      final coordinator = _coordinator(
        analysis: repository,
        catalog: catalog,
        people: people,
        preferences: preferences,
      );
      addTearDown(coordinator.dispose);

      final jobs = await coordinator.start(
        profileId: 'profile-a',
        selection: const CollectionAnalysisSelection(
          peopleEnabled: true,
          rootDirectoryIds: <String>['root-a'],
        ),
      );
      final firstPass = await _waitForJob(repository, jobs.single);
      expect(firstPass.failedCount, 1);
      expect(firstPass.excludedCount, 1);
      expect(firstPass.scannedCount, 1);
      expect(firstPass.reusedCount, 1);
      expect(firstPass.noFaceCount, 2);
      expect(firstPass.lowQualityCount, 2);

      // Retrying People must not clear another capability's saved pause flag.
      await coordinator.saveSelection(
        profileId: 'profile-a',
        selection: const CollectionAnalysisSelection(
          subjectsEnabled: true,
          subjectsPaused: true,
          peopleEnabled: true,
          rootDirectoryIds: <String>['root-a'],
        ),
      );

      for (final expectedSuccessCalls in <int>[4, 6]) {
        await coordinator.retryFailed(
          profileId: 'profile-a',
          jobId: jobs.single,
        );
        final retried = await _waitForJob(
          repository,
          jobs.single,
          minimumRequests: people.analyzedAssetIds,
          requestCount: expectedSuccessCalls,
        );
        expect(retried.status, CollectionAnalysisJobStatus.completed);
        expect(retried.failedCount, 1);
        expect(retried.excludedCount, 1);
        expect(retried.scannedCount, 1);
        expect(retried.reusedCount, 1);
        expect(
          retried.scannedCount + retried.reusedCount,
          lessThanOrEqualTo(3),
        );
        expect(retried.noFaceCount, 2);
        expect(retried.lowQualityCount, 2);
        final savedSelection = await coordinator.getSelection(
          profileId: 'profile-a',
        );
        expect(savedSelection?.subjectsPaused, isTrue);
        expect(savedSelection?.peoplePaused, isFalse);
      }
    },
  );

  test(
    'retrying old failures does not enqueue beside an equivalent active update',
    () async {
      final repository = FakeAnalysisRepository();
      final people = _RetryThenBlockPeopleGroupingService();
      final coordinator = _coordinator(
        analysis: repository,
        catalog: FakeCatalog(<LibraryCatalogAsset>[
          _asset('failed.jpg', MediaType.image),
          _asset('held.jpg', MediaType.image),
        ]),
        people: people,
      );
      addTearDown(coordinator.dispose);
      const selection = CollectionAnalysisSelection(
        peopleEnabled: true,
        rootDirectoryIds: <String>['root-a'],
      );

      final failedPassIds = await coordinator.start(
        profileId: 'profile-a',
        selection: selection,
      );
      final failedPass = await _waitForJob(repository, failedPassIds.single);
      expect(failedPass.failedCount, 1);

      final updateIds = await coordinator.start(
        profileId: 'profile-a',
        selection: selection,
      );
      await people.secondPassStarted.future;
      final activeUpdateBeforeRetry = repository.jobs[updateIds.single]!;

      await expectLater(
        coordinator.retryFailed(
          profileId: 'profile-a',
          jobId: failedPassIds.single,
        ),
        throwsA(
          isA<StateError>().having(
            (error) => error.message,
            'message',
            contains('Retry failures after it finishes.'),
          ),
        ),
      );

      final activeJobs = await repository.getActiveAnalysisJobs(
        profileId: 'profile-a',
      );
      expect(activeJobs.map((job) => job.id).toSet(), <String>{
        updateIds.single,
      });
      expect(
        repository.jobs[updateIds.single]?.status,
        CollectionAnalysisJobStatus.running,
      );
      expect(
        repository.jobs[updateIds.single]?.cursor,
        activeUpdateBeforeRetry.cursor,
      );
      expect(
        repository.jobs[updateIds.single]?.scannedCount,
        activeUpdateBeforeRetry.scannedCount,
      );

      people.releaseSecondPass();
      final completedUpdate = await _waitForJob(repository, updateIds.single);
      expect(completedUpdate.status, CollectionAnalysisJobStatus.completed);

      await coordinator.retryFailed(
        profileId: 'profile-a',
        jobId: failedPassIds.single,
      );
      await people.thirdPassStarted.future;
      final retriedFailure = await _waitForJob(
        repository,
        failedPassIds.single,
      );
      expect(retriedFailure.status, CollectionAnalysisJobStatus.completed);
      expect(retriedFailure.failedCount, 0);
      expect(
        await repository.getActiveAnalysisJobs(profileId: 'profile-a'),
        isEmpty,
      );
    },
  );

  test(
    'retrying stale failures does not unpause an equivalent active job',
    () async {
      final repository = FakeAnalysisRepository();
      final people = _RetryThenBlockPeopleGroupingService();
      final preferences = FakeAnalysisPreferencesRepository();
      final coordinator = _coordinator(
        analysis: repository,
        preferences: preferences,
        catalog: FakeCatalog(<LibraryCatalogAsset>[
          _asset('failed.jpg', MediaType.image),
          _asset('held.jpg', MediaType.image),
        ]),
        people: people,
      );
      addTearDown(coordinator.dispose);
      const selection = CollectionAnalysisSelection(
        peopleEnabled: true,
        rootDirectoryIds: <String>['root-a'],
      );

      final failedPassIds = await coordinator.start(
        profileId: 'profile-a',
        selection: selection,
      );
      final failedPass = await _waitForJob(repository, failedPassIds.single);
      final updateIds = await coordinator.start(
        profileId: 'profile-a',
        selection: selection,
      );
      await people.secondPassStarted.future;
      final activeUpdateBeforePause = repository.jobs[updateIds.single]!;

      await coordinator.pause(profileId: 'profile-a', jobId: updateIds.single);
      final pausedUpdate = repository.jobs[updateIds.single]!;
      expect(pausedUpdate.status, CollectionAnalysisJobStatus.paused);
      expect(
        (await coordinator.getSelection(profileId: 'profile-a'))?.peoplePaused,
        isTrue,
      );

      await expectLater(
        coordinator.retryFailed(
          profileId: 'profile-a',
          jobId: failedPassIds.single,
        ),
        throwsA(
          isA<StateError>().having(
            (error) => error.message,
            'message',
            contains('Retry failures after it finishes.'),
          ),
        ),
      );

      expect(repository.jobs[failedPassIds.single]?.status, failedPass.status);
      expect(repository.jobs[failedPassIds.single]?.cursor, failedPass.cursor);
      expect(
        repository.jobs[failedPassIds.single]?.scannedCount,
        failedPass.scannedCount,
      );
      expect(repository.jobs[updateIds.single]?.status, pausedUpdate.status);
      expect(repository.jobs[updateIds.single]?.cursor, pausedUpdate.cursor);
      expect(
        repository.jobs[updateIds.single]?.scannedCount,
        activeUpdateBeforePause.scannedCount,
      );
      expect(
        (await coordinator.getSelection(profileId: 'profile-a'))?.peoplePaused,
        isTrue,
      );
      expect(
        (await repository.getActiveAnalysisJobs(
          profileId: 'profile-a',
        )).map((job) => job.id).toSet(),
        <String>{updateIds.single},
      );
    },
  );

  test(
    'completed opt-in survives coordinator restart without rescanning',
    () async {
      final catalog = FakeCatalog(<LibraryCatalogAsset>[
        _asset('one.jpg', MediaType.image),
      ]);
      final repository = FakeAnalysisRepository();
      final preferences = FakeAnalysisPreferencesRepository();
      final selection = const CollectionAnalysisSelection(
        subjectsEnabled: true,
        peopleEnabled: true,
        rootDirectoryIds: <String>['root-b', 'root-a', 'root-a'],
      );
      final firstCoordinator = _coordinator(
        analysis: repository,
        catalog: catalog,
        preferences: preferences,
      );
      final jobs = await firstCoordinator.start(
        profileId: 'profile-a',
        selection: selection,
      );
      for (final jobId in jobs) {
        await _waitForJob(repository, jobId);
      }
      final completedJobCount = repository.jobs.length;
      await firstCoordinator.dispose();

      final restarted = _coordinator(
        analysis: repository,
        catalog: catalog,
        preferences: preferences,
      );
      addTearDown(restarted.dispose);
      await restarted.restorePersistedJobs(profileId: 'profile-a');

      expect(
        await restarted.getSelection(profileId: 'profile-a'),
        isA<CollectionAnalysisSelection>()
            .having((value) => value.subjectsEnabled, 'subjects', isTrue)
            .having((value) => value.peopleEnabled, 'people', isTrue)
            .having((value) => value.rootDirectoryIds, 'roots', <String>[
              'root-a',
              'root-b',
            ]),
      );
      expect(repository.jobs, hasLength(completedJobCount));
      expect(
        repository.jobs.values.every(
          (job) => job.status == CollectionAnalysisJobStatus.completed,
        ),
        isTrue,
      );
    },
  );

  test(
    'paused capability remains paused across restart and catalog changes',
    () async {
      final catalog = FakeCatalog(<LibraryCatalogAsset>[
        _asset('one.jpg', MediaType.image),
      ]);
      final repository = FakeAnalysisRepository();
      final preferences = FakeAnalysisPreferencesRepository();
      final now = DateTime.utc(2026);
      final paused = CollectionAnalysisJob(
        id: 'paused-job',
        profileId: 'profile-a',
        kind: CollectionAnalysisJobKind.subjects,
        status: CollectionAnalysisJobStatus.paused,
        rootDirectoryIds: const <String>['root-a'],
        createdAt: now,
        updatedAt: now,
      );
      await repository.saveAnalysisJob(paused);
      await preferences.saveSelection(
        profileId: 'profile-a',
        selection: const CollectionAnalysisSelection(
          subjectsEnabled: true,
          rootDirectoryIds: <String>['root-a'],
        ),
      );
      final coordinator = _coordinator(
        analysis: repository,
        catalog: catalog,
        preferences: preferences,
      );
      addTearDown(coordinator.dispose);

      await coordinator.restorePersistedJobs(profileId: 'profile-a');
      await coordinator.notifyCatalogChanged(
        profileId: 'profile-a',
        selection: const CollectionAnalysisSelection(
          subjectsEnabled: true,
          rootDirectoryIds: <String>['root-a'],
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 30));

      expect(repository.jobs, hasLength(1));
      expect(
        repository.jobs['paused-job']?.status,
        CollectionAnalysisJobStatus.paused,
      );
    },
  );

  test(
    'recovery retires equivalent duplicates and keeps the valid checkpoint',
    () async {
      final repository = FakeAnalysisRepository();
      final preferences = FakeAnalysisPreferencesRepository();
      final now = DateTime.utc(2026);
      Future<void> saveJob({
        required String id,
        required String profileId,
        required List<String> roots,
        required String? cursor,
        required int scanned,
      }) => repository.saveAnalysisJob(
        CollectionAnalysisJob(
          id: id,
          profileId: profileId,
          kind: CollectionAnalysisJobKind.people,
          status: CollectionAnalysisJobStatus.queued,
          rootDirectoryIds: roots,
          cursor: cursor,
          scannedCount: scanned,
          createdAt: now,
          updatedAt: now,
        ),
      );

      await saveJob(
        id: 'stale-checkpoint',
        profileId: 'profile-a',
        roots: const <String>['root-a'],
        cursor: 'c:0:999',
        scanned: 999,
      );
      await saveJob(
        id: 'current-checkpoint',
        profileId: 'profile-a',
        roots: const <String>['root-a', 'root-a'],
        cursor: 'c:1:3',
        scanned: 3,
      );
      await saveJob(
        id: 'other-scope',
        profileId: 'profile-a',
        roots: const <String>['root-b'],
        cursor: 'c:1:1',
        scanned: 1,
      );
      await saveJob(
        id: 'other-profile',
        profileId: 'profile-b',
        roots: const <String>['root-a'],
        cursor: 'c:1:7',
        scanned: 7,
      );
      await preferences.saveSelection(
        profileId: 'profile-a',
        selection: const CollectionAnalysisSelection(
          peopleEnabled: true,
          peoplePaused: true,
          rootDirectoryIds: <String>['root-a'],
        ),
      );
      final coordinator = _coordinator(
        analysis: repository,
        catalog: FakeCatalog(<LibraryCatalogAsset>[]),
        preferences: preferences,
      );
      addTearDown(coordinator.dispose);

      await coordinator.restorePersistedJobs(profileId: 'profile-a');
      final activeA = await repository.getActiveAnalysisJobs(
        profileId: 'profile-a',
      );
      final recoveredCheckpoint = repository.jobs['current-checkpoint'];

      expect(repository.jobs['stale-checkpoint'], isNull);
      expect(activeA.map((job) => job.id).toSet(), <String>{
        'current-checkpoint',
        'other-scope',
      });
      expect(recoveredCheckpoint?.status, CollectionAnalysisJobStatus.paused);
      expect(recoveredCheckpoint?.cursor, 'c:1:3');
      expect(recoveredCheckpoint?.scannedCount, 3);
      expect(
        (await repository.getActiveAnalysisJobs(
          profileId: 'profile-b',
        )).single.id,
        'other-profile',
      );
      expect(
        (await coordinator.watchProgress('profile-a').first).jobs,
        hasLength(2),
      );
    },
  );

  test('explicit resume retires equivalent active shadows first', () async {
    final repository = FakeAnalysisRepository();
    final preferences = FakeAnalysisPreferencesRepository();
    final now = DateTime.utc(2026);
    await repository.saveAnalysisJob(
      CollectionAnalysisJob(
        id: 'stale-paused-shadow',
        profileId: 'profile-a',
        kind: CollectionAnalysisJobKind.people,
        status: CollectionAnalysisJobStatus.paused,
        rootDirectoryIds: const <String>['root-a'],
        cursor: 'c:0:999',
        scannedCount: 999,
        createdAt: now,
        updatedAt: now,
      ),
    );
    await repository.saveAnalysisJob(
      CollectionAnalysisJob(
        id: 'resumable-paused-job',
        profileId: 'profile-a',
        kind: CollectionAnalysisJobKind.people,
        status: CollectionAnalysisJobStatus.paused,
        rootDirectoryIds: const <String>['root-a', 'root-a'],
        createdAt: now,
        updatedAt: now,
      ),
    );
    await preferences.saveSelection(
      profileId: 'profile-a',
      selection: const CollectionAnalysisSelection(
        peopleEnabled: true,
        peoplePaused: true,
        rootDirectoryIds: <String>['root-a'],
      ),
    );
    final people = FakePeopleGroupingService();
    final coordinator = _coordinator(
      analysis: repository,
      catalog: FakeCatalog(<LibraryCatalogAsset>[
        _asset('one.jpg', MediaType.image),
      ]),
      people: people,
      preferences: preferences,
    );
    addTearDown(coordinator.dispose);

    await coordinator.resume(
      profileId: 'profile-a',
      jobId: 'stale-paused-shadow',
    );
    final completed = await _waitForJob(repository, 'resumable-paused-job');

    expect(completed.status, CollectionAnalysisJobStatus.completed);
    expect(repository.jobs['stale-paused-shadow'], isNull);
    expect(people.analyzedAssetIds, <String>['asset-one.jpg']);
  });

  test(
    'clear pause survives restart and suppresses catalog-triggered work',
    () async {
      final catalog = FakeCatalog(<LibraryCatalogAsset>[
        _asset('one.jpg', MediaType.image),
      ]);
      final repository = FakeAnalysisRepository();
      final preferences = FakeAnalysisPreferencesRepository();
      final mediaAnalysis = FakeMediaAnalysisRepository();
      final first = _coordinator(
        analysis: repository,
        catalog: catalog,
        mediaAnalysis: mediaAnalysis,
        preferences: preferences,
      );
      final started = await first.start(
        profileId: 'profile-a',
        selection: const CollectionAnalysisSelection(
          subjectsEnabled: true,
          rootDirectoryIds: <String>['root-a'],
        ),
      );
      await _waitForJob(repository, started.single);
      expect(mediaAnalysis.requests, hasLength(1));

      await first.clearAnalysis(profileId: 'profile-a');
      await first.dispose();
      expect(preferences.selections['profile-a']?.subjectsPaused, isTrue);

      final restarted = _coordinator(
        analysis: repository,
        catalog: catalog,
        mediaAnalysis: mediaAnalysis,
        preferences: preferences,
      );
      addTearDown(restarted.dispose);
      await restarted.restorePersistedJobs(profileId: 'profile-a');
      final selection = await restarted.getSelection(profileId: 'profile-a');
      expect(selection?.subjectsPaused, isTrue);
      await restarted.notifyCatalogChanged(
        profileId: 'profile-a',
        selection: selection!,
      );
      await Future<void>.delayed(const Duration(milliseconds: 30));

      expect(
        repository.jobs.values.where(
          (job) =>
              job.status == CollectionAnalysisJobStatus.queued ||
              job.status == CollectionAnalysisJobStatus.running,
        ),
        isEmpty,
      );
      expect(mediaAnalysis.requests, hasLength(1));

      final pausedUpdate = await restarted.start(
        profileId: 'profile-a',
        selection: selection,
      );
      expect(pausedUpdate, isEmpty);
      expect(preferences.selections['profile-a']?.subjectsPaused, isTrue);
      expect(mediaAnalysis.requests, hasLength(1));

      final resumed = await restarted.start(
        profileId: 'profile-a',
        selection: const CollectionAnalysisSelection(
          subjectsEnabled: true,
          rootDirectoryIds: <String>['root-a'],
        ),
      );
      await _waitForJob(repository, resumed.single);
      expect(preferences.selections['profile-a']?.subjectsPaused, isFalse);
      expect(mediaAnalysis.requests, hasLength(2));
    },
  );

  test(
    'catalog mutations replay into one active pass and include new media',
    () async {
      final catalog = FakeCatalog(<LibraryCatalogAsset>[
        _asset('one.jpg', MediaType.image),
      ]);
      final repository = FakeAnalysisRepository();
      final people = FakePeopleGroupingService()
        ..analyzeStarted = Completer<void>()
        ..releaseAnalysis = Completer<void>();
      final coordinator = _coordinator(
        analysis: repository,
        catalog: catalog,
        people: people,
      );
      addTearDown(coordinator.dispose);
      CollectionAnalysisProgress? latestProgress;
      final subscription = coordinator.watchProgress('profile-a').listen((
        value,
      ) {
        latestProgress = value;
      });
      addTearDown(subscription.cancel);
      const selection = CollectionAnalysisSelection(
        peopleEnabled: true,
        rootDirectoryIds: <String>['root-a'],
      );

      final jobs = await coordinator.start(
        profileId: 'profile-a',
        selection: selection,
      );
      await people.analyzeStarted!.future;
      catalog.assetsById['two.jpg'] = _asset('two.jpg', MediaType.image);
      catalog.currentGeneration++;
      final repeatedStart = coordinator.start(
        profileId: 'profile-a',
        selection: selection,
      );
      for (var eventIndex = 0; eventIndex < 5; eventIndex++) {
        await coordinator.notifyCatalogChanged(
          profileId: 'profile-a',
          selection: selection,
        );
      }
      expect(await repeatedStart, jobs);
      await Future<void>.delayed(const Duration(milliseconds: 30));

      expect(repository.jobs, hasLength(1));
      final runningProgress = latestProgress?.jobs.firstWhere(
        (job) => job.status == CollectionAnalysisJobStatus.running,
      );
      expect(runningProgress?.currentPath, '/root-a/one.jpg');
      expect(runningProgress?.currentStage, 'people');
      expect(runningProgress?.totalEligible, 1);

      people.releaseAnalysis!.complete();
      await _waitForJob(repository, jobs.single);
      expect(people.analyzedAssetIds, contains('asset-two.jpg'));
      expect(
        people.analyzedAssetIds.where((assetId) => assetId == 'asset-two.jpg'),
        hasLength(1),
      );
    },
  );

  test(
    'operation-wide People model failure stops the remaining catalog page',
    () async {
      final catalog = FakeCatalog(<LibraryCatalogAsset>[
        _asset('one.jpg', MediaType.image),
        _asset('two.jpg', MediaType.image),
      ]);
      final repository = FakeAnalysisRepository();
      final people = FakePeopleGroupingService()
        ..analyzeError = const PeopleAnalysisException(
          'model_unavailable',
          'The face model is unavailable.',
        );
      final coordinator = _coordinator(
        analysis: repository,
        catalog: catalog,
        people: people,
      );
      addTearDown(coordinator.dispose);

      final jobs = await coordinator.start(
        profileId: 'profile-a',
        selection: const CollectionAnalysisSelection(peopleEnabled: true),
      );
      final failed = await _waitForJob(repository, jobs.single);

      expect(failed.status, CollectionAnalysisJobStatus.failed);
      expect(failed.errorStage, 'people_capability');
      expect(people.analyzedAssetIds, hasLength(1));
    },
  );

  test(
    'unsupported Vision capability fails before catalog access or inference',
    () async {
      final catalog = FakeCatalog(<LibraryCatalogAsset>[
        _asset('one.jpg', MediaType.image),
      ]);
      final repository = FakeAnalysisRepository();
      final mediaAnalysis = FakeMediaAnalysisRepository();
      final coordinator = _coordinator(
        analysis: repository,
        catalog: catalog,
        mediaAnalysis: mediaAnalysis,
        subjectCapabilityFailure: () async => 'Vision is unavailable here.',
      );
      addTearDown(coordinator.dispose);

      final jobs = await coordinator.start(
        profileId: 'profile-a',
        selection: const CollectionAnalysisSelection(subjectsEnabled: true),
      );
      final failed = await _waitForJob(repository, jobs.single);

      expect(failed.status, CollectionAnalysisJobStatus.failed);
      expect(failed.errorStage, 'subject_capability');
      expect(catalog.pageVisibleMediaCalls, 0);
      expect(mediaAnalysis.requests, isEmpty);
    },
  );

  test('profile switch cancels and checkpoints the active file', () async {
    final catalog = FakeCatalog(<LibraryCatalogAsset>[
      _asset('blocked.jpg', MediaType.image),
    ]);
    final repository = FakeAnalysisRepository();
    final blockedMediaAnalysis = _BlockingMediaAnalysisRepository();
    final coordinator = _coordinator(
      analysis: repository,
      catalog: catalog,
      mediaAnalysis: blockedMediaAnalysis,
    );
    addTearDown(coordinator.dispose);

    final jobs = await coordinator.start(
      profileId: 'profile-a',
      selection: const CollectionAnalysisSelection(subjectsEnabled: true),
    );
    await blockedMediaAnalysis.started.future;
    await coordinator.switchProfile('profile-b');
    final checkpoint = repository.jobs[jobs.single]!;

    expect(blockedMediaAnalysis.cancelled, isTrue);
    expect(checkpoint.status, CollectionAnalysisJobStatus.queued);
    expect(checkpoint.profileId, 'profile-a');
    expect(checkpoint.cursor, isNull);
  });

  test(
    'pause remains paused after the in-flight native call cancels',
    () async {
      final catalog = FakeCatalog(<LibraryCatalogAsset>[
        _asset('blocked.jpg', MediaType.image),
      ]);
      final repository = FakeAnalysisRepository();
      final blockedMediaAnalysis = _BlockingMediaAnalysisRepository();
      final coordinator = _coordinator(
        analysis: repository,
        catalog: catalog,
        mediaAnalysis: blockedMediaAnalysis,
      );
      addTearDown(coordinator.dispose);

      final jobs = await coordinator.start(
        profileId: 'profile-a',
        selection: const CollectionAnalysisSelection(subjectsEnabled: true),
      );
      await blockedMediaAnalysis.started.future;
      await coordinator.pause(profileId: 'profile-a', jobId: jobs.single);
      await _waitForStatus(
        repository,
        jobs.single,
        CollectionAnalysisJobStatus.paused,
      );

      expect(blockedMediaAnalysis.cancelled, isTrue);
      expect(
        repository.jobs[jobs.single]!.status,
        CollectionAnalysisJobStatus.paused,
      );
    },
  );

  test(
    'pause and restart preserve per-file counts through a partial catalog page',
    () async {
      const int rowBeforeBlockedFile = 128;
      final List<LibraryCatalogAsset> assets = <LibraryCatalogAsset>[
        _asset('000-video.mov', MediaType.video),
        _asset('001-failed.jpg', MediaType.image),
        for (var index = 2; index < 260; index += 1)
          _asset(
            'photo-${index.toString().padLeft(3, '0')}.jpg',
            MediaType.image,
          ),
      ];
      final catalog = _PerAssetCursorCatalog(assets);
      final repository = FakeAnalysisRepository();
      final preferences = FakeAnalysisPreferencesRepository();
      final people = _CheckpointPeopleGroupingService(
        failedMediaId: '001-failed.jpg',
        blockedMediaId: 'photo-128.jpg',
      );
      final firstCoordinator = _coordinator(
        analysis: repository,
        catalog: catalog,
        people: people,
        preferences: preferences,
      );
      final jobs = await firstCoordinator.start(
        profileId: 'profile-a',
        selection: const CollectionAnalysisSelection(
          peopleEnabled: true,
          rootDirectoryIds: <String>['root-a'],
        ),
      );
      await people.blockedStarted.future;
      await firstCoordinator.pause(profileId: 'profile-a', jobId: jobs.single);
      final paused = repository.jobs[jobs.single]!;

      expect(paused.status, CollectionAnalysisJobStatus.paused);
      expect(paused.cursor, 'c:1:$rowBeforeBlockedFile');
      expect(paused.excludedCount, 1);
      expect(paused.failedCount, 1);
      expect(paused.scannedCount, rowBeforeBlockedFile - 2);
      expect(paused.noFaceCount, rowBeforeBlockedFile - 2);
      await firstCoordinator.dispose();

      final restarted = _coordinator(
        analysis: repository,
        catalog: catalog,
        people: people,
        preferences: preferences,
      );
      addTearDown(restarted.dispose);
      await restarted.restorePersistedJobs(profileId: 'profile-a');
      await restarted.resume(profileId: 'profile-a', jobId: jobs.single);
      final completed = await _waitForJob(repository, jobs.single);

      expect(completed.status, CollectionAnalysisJobStatus.completed);
      expect(completed.cursor, isNull);
      expect(completed.excludedCount, 1);
      expect(completed.failedCount, 1);
      expect(completed.scannedCount, 258);
      expect(completed.reusedCount, 0);
      expect(completed.noFaceCount, 258);
      expect(
        people.observedMediaIds.where((id) => id == '001-failed.jpg'),
        hasLength(1),
      );
      expect(
        people.observedMediaIds.where((id) => id == 'photo-128.jpg'),
        hasLength(2),
      );
      expect(people.observedMediaIds, isNot(contains('000-video.mov')));
    },
  );

  test(
    'profile switch retains only the last durable file checkpoint',
    () async {
      final catalog = _PerAssetCursorCatalog(<LibraryCatalogAsset>[
        _asset('photo-000.jpg', MediaType.image),
        _asset('photo-001.jpg', MediaType.image),
      ]);
      final repository = FakeAnalysisRepository();
      final people = _CheckpointPeopleGroupingService(
        failedMediaId: 'never-fails.jpg',
        blockedMediaId: 'photo-001.jpg',
      );
      final coordinator = _coordinator(
        analysis: repository,
        catalog: catalog,
        people: people,
      );
      addTearDown(coordinator.dispose);

      final jobs = await coordinator.start(
        profileId: 'profile-a',
        selection: const CollectionAnalysisSelection(peopleEnabled: true),
      );
      await people.blockedStarted.future;
      await coordinator.switchProfile('profile-b');
      final checkpoint = repository.jobs[jobs.single]!;

      expect(checkpoint.status, CollectionAnalysisJobStatus.queued);
      expect(checkpoint.cursor, 'c:1:1');
      expect(checkpoint.scannedCount, 1);
      expect(checkpoint.noFaceCount, 1);
      expect(people.observedMediaIds, <String>[
        'photo-000.jpg',
        'photo-001.jpg',
      ]);
    },
  );

  test(
    'mid-page cancellation without row cursors does not persist uncheckpointed counts',
    () async {
      final catalog = FakeCatalog(<LibraryCatalogAsset>[
        _asset('photo-000.jpg', MediaType.image),
        _asset('photo-001.jpg', MediaType.image),
      ]);
      final repository = FakeAnalysisRepository();
      final people = _CheckpointPeopleGroupingService(
        failedMediaId: 'never-fails.jpg',
        blockedMediaId: 'photo-001.jpg',
      );
      final firstCoordinator = _coordinator(
        analysis: repository,
        catalog: catalog,
        people: people,
      );
      final jobs = await firstCoordinator.start(
        profileId: 'profile-a',
        selection: const CollectionAnalysisSelection(peopleEnabled: true),
      );
      await people.blockedStarted.future;
      await firstCoordinator.pause(profileId: 'profile-a', jobId: jobs.single);
      final paused = repository.jobs[jobs.single]!;

      expect(paused.status, CollectionAnalysisJobStatus.paused);
      expect(paused.cursor, isNull);
      expect(paused.scannedCount, 0);
      expect(paused.noFaceCount, 0);
      await firstCoordinator.dispose();

      final restarted = _coordinator(
        analysis: repository,
        catalog: catalog,
        people: people,
      );
      addTearDown(restarted.dispose);
      await restarted.restorePersistedJobs(profileId: 'profile-a');
      await restarted.resume(profileId: 'profile-a', jobId: jobs.single);
      final completed = await _waitForJob(repository, jobs.single);

      expect(completed.status, CollectionAnalysisJobStatus.completed);
      expect(completed.scannedCount, 2);
      expect(completed.noFaceCount, 2);
      expect(
        people.observedMediaIds.where((id) => id == 'photo-000.jpg'),
        hasLength(2),
      );
    },
  );

  test(
    'catalog generation replay resets counters and reuses completed cache',
    () async {
      final catalog = _PerAssetCursorCatalog(<LibraryCatalogAsset>[
        _asset('one.jpg', MediaType.image),
        _asset('two.jpg', MediaType.image),
      ]);
      final repository = FakeAnalysisRepository();
      final mediaAnalysis = _GenerationBumpingMediaAnalysisRepository(catalog);
      final coordinator = _coordinator(
        analysis: repository,
        catalog: catalog,
        mediaAnalysis: mediaAnalysis,
      );
      addTearDown(coordinator.dispose);

      final jobs = await coordinator.start(
        profileId: 'profile-a',
        selection: const CollectionAnalysisSelection(subjectsEnabled: true),
      );
      final completed = await _waitForJob(repository, jobs.single);

      expect(completed.status, CollectionAnalysisJobStatus.completed);
      expect(completed.scannedCount, 0);
      expect(completed.reusedCount, 2);
      expect(mediaAnalysis.requests, hasLength(3));
    },
  );

  test(
    'progress counts wait for the matching cursor write to persist',
    () async {
      final catalog = _PerAssetCursorCatalog(<LibraryCatalogAsset>[
        _asset('one.jpg', MediaType.image),
      ]);
      final repository = _GatedAnalysisRepository();
      final coordinator = _coordinator(analysis: repository, catalog: catalog);
      addTearDown(coordinator.dispose);
      CollectionAnalysisProgress? latestProgress;
      final subscription = coordinator.watchProgress('profile-a').listen((
        value,
      ) {
        latestProgress = value;
      });
      addTearDown(subscription.cancel);

      final jobs = await coordinator.start(
        profileId: 'profile-a',
        selection: const CollectionAnalysisSelection(subjectsEnabled: true),
      );
      await repository.checkpointStarted.future;

      expect(repository.jobs[jobs.single]?.scannedCount, 0);
      expect(latestProgress?.jobs.single.counters.scanned, 0);
      repository.releaseCheckpoint.complete();
      final completed = await _waitForJob(repository, jobs.single);

      expect(completed.scannedCount, 1);
      expect(latestProgress?.jobs.single.counters.scanned, 1);
    },
  );

  test(
    'pause during People finish preserves the durable job checkpoint',
    () async {
      final catalog = _PerAssetCursorCatalog(<LibraryCatalogAsset>[
        _asset('finished.jpg', MediaType.image),
      ]);
      final repository = FakeAnalysisRepository();
      final people = FakePeopleGroupingService()
        ..finishStarted = Completer<void>()
        ..releaseFinish = Completer<void>();
      final coordinator = _coordinator(
        analysis: repository,
        catalog: catalog,
        people: people,
      );
      addTearDown(coordinator.dispose);

      final jobs = await coordinator.start(
        profileId: 'profile-a',
        selection: const CollectionAnalysisSelection(peopleEnabled: true),
      );
      await people.finishStarted!.future;
      final pausing = coordinator.pause(
        profileId: 'profile-a',
        jobId: jobs.single,
      );
      await _waitForStatus(
        repository,
        jobs.single,
        CollectionAnalysisJobStatus.paused,
      );
      people.releaseFinish!.complete();
      await pausing;
      await _waitForStatus(
        repository,
        jobs.single,
        CollectionAnalysisJobStatus.paused,
      );
      final checkpoint = repository.jobs[jobs.single]!;

      expect(people.finishCalls, 1);
      expect(checkpoint.scannedCount, 1);
      expect(checkpoint.cursor, 'c:1:1');
    },
  );

  test('pause applies to the whole capability across root scopes', () async {
    final repository = FakeAnalysisRepository();
    final preferences = FakeAnalysisPreferencesRepository();
    final now = DateTime.utc(2026);
    for (final (id, root) in <(String, String)>[
      ('subjects-root-a', 'root-a'),
      ('subjects-root-b', 'root-b'),
    ]) {
      await repository.saveAnalysisJob(
        CollectionAnalysisJob(
          id: id,
          profileId: 'profile-a',
          kind: CollectionAnalysisJobKind.subjects,
          status: CollectionAnalysisJobStatus.queued,
          rootDirectoryIds: <String>[root],
          createdAt: now,
          updatedAt: now,
        ),
      );
    }
    final coordinator = _coordinator(
      analysis: repository,
      catalog: FakeCatalog(const <LibraryCatalogAsset>[]),
      preferences: preferences,
    );
    addTearDown(coordinator.dispose);

    await coordinator.pause(profileId: 'profile-a', jobId: 'subjects-root-a');

    expect(
      repository.jobs.values.map((job) => job.status).toSet(),
      <CollectionAnalysisJobStatus>{CollectionAnalysisJobStatus.paused},
    );
    expect(
      (await coordinator.getSelection(profileId: 'profile-a'))?.subjectsPaused,
      isTrue,
    );
  });

  test(
    'directory remap preserves jobs, checkpoints, and user pause state',
    () async {
      final repository = FakeAnalysisRepository();
      final preferences = FakeAnalysisPreferencesRepository();
      final now = DateTime.utc(2026);
      await preferences.saveSelection(
        profileId: 'profile-a',
        selection: const CollectionAnalysisSelection(
          subjectsEnabled: true,
          peopleEnabled: true,
          subjectsPaused: false,
          peoplePaused: true,
          rootDirectoryIds: <String>['root-old', 'root-other'],
        ),
      );
      await preferences.saveSelection(
        profileId: 'profile-b',
        selection: const CollectionAnalysisSelection(
          subjectsEnabled: true,
          subjectsPaused: true,
          rootDirectoryIds: <String>['root-old'],
        ),
      );
      await repository.saveAnalysisJob(
        CollectionAnalysisJob(
          id: 'job-a',
          profileId: 'profile-a',
          kind: CollectionAnalysisJobKind.subjects,
          status: CollectionAnalysisJobStatus.queued,
          rootDirectoryIds: const <String>['root-old', 'root-other'],
          cursor: 'page-cursor',
          scannedCount: 12,
          reusedCount: 3,
          createdAt: now,
          updatedAt: now,
        ),
      );
      await repository.saveAnalysisJob(
        CollectionAnalysisJob(
          id: 'job-b',
          profileId: 'profile-b',
          kind: CollectionAnalysisJobKind.subjects,
          status: CollectionAnalysisJobStatus.paused,
          rootDirectoryIds: const <String>['root-old'],
          cursor: 'paused-cursor',
          createdAt: now,
          updatedAt: now,
        ),
      );
      final coordinator = _coordinator(
        analysis: repository,
        catalog: FakeCatalog(const <LibraryCatalogAsset>[]),
        preferences: preferences,
      );
      addTearDown(coordinator.dispose);
      await coordinator.getSelection(profileId: 'profile-a');
      await coordinator.getSelection(profileId: 'profile-b');

      await coordinator.remapDirectoryScopeIds(<String, String>{
        'root-old': 'root-new',
        'root-other': 'root-new',
      });

      final profileA = await coordinator.getSelection(profileId: 'profile-a');
      final profileB = await coordinator.getSelection(profileId: 'profile-b');
      expect(profileA?.rootDirectoryIds, <String>['root-new']);
      expect(profileA?.subjectsEnabled, isTrue);
      expect(profileA?.peopleEnabled, isTrue);
      expect(profileA?.peoplePaused, isTrue);
      expect(profileB?.rootDirectoryIds, <String>['root-new']);
      expect(profileB?.subjectsPaused, isTrue);
      expect(repository.jobs['job-a']?.rootDirectoryIds, <String>['root-new']);
      expect(
        repository.jobs['job-a']?.status,
        CollectionAnalysisJobStatus.queued,
      );
      expect(repository.jobs['job-a']?.cursor, 'page-cursor');
      expect(repository.jobs['job-a']?.scannedCount, 12);
      expect(repository.jobs['job-a']?.reusedCount, 3);
      expect(repository.jobs['job-b']?.rootDirectoryIds, <String>['root-new']);
      expect(
        repository.jobs['job-b']?.status,
        CollectionAnalysisJobStatus.paused,
      );
      expect(repository.jobs['job-b']?.cursor, 'paused-cursor');
    },
  );
}

CollectionAnalysisCoordinatorImpl _coordinator({
  required FakeAnalysisRepository analysis,
  required FakeCatalog catalog,
  MediaAnalysisRepository? mediaAnalysis,
  FakePeopleGroupingService? people,
  FakeAnalysisPreferencesRepository? preferences,
  FakeIssueRepository? issues,
  Future<String?> Function()? subjectCapabilityFailure,
}) {
  final analysisPreferences =
      preferences ?? FakeAnalysisPreferencesRepository();
  return CollectionAnalysisCoordinatorImpl(
    analysisRepository: analysis,
    collectionsRepository: FakeCollectionsRepository(),
    catalog: catalog,
    mediaAnalysis: mediaAnalysis ?? FakeMediaAnalysisRepository(),
    subjectEngine: FakeSubjectSuggestionEngine(),
    issues: issues ?? FakeIssueRepository(),
    preferences: analysisPreferences,
    scopeRemapper: FakeAnalysisScopeRemapper(
      analysis: analysis,
      preferences: analysisPreferences,
    ),
    cleanup: FakeAnalysisCleanupRepository(),
    peopleGrouping: people ?? FakePeopleGroupingService(),
    subjectCapabilityFailure: subjectCapabilityFailure,
    catalogChangeDebounce: Duration.zero,
  );
}

final class _ProjectionFailingMediaAnalysisRepository
    extends FakeMediaAnalysisRepository {
  _ProjectionFailingMediaAnalysisRepository(this.failingPath);

  final String failingPath;

  @override
  Future<MediaAnalysisPreparation> prepare(
    MediaAnalysisRequest request, {
    MediaAnalysisCancellation? cancellation,
    MediaAnalysisPriority priority = MediaAnalysisPriority.foreground,
  }) async {
    if (request.path == failingPath) {
      requests.add(request);
      throw const MediaAnalysisProjectionPersistenceException(
        'Could not persist the indexed subject projection.',
      );
    }
    return super.prepare(
      request,
      cancellation: cancellation,
      priority: priority,
    );
  }
}

Future<CollectionAnalysisJob> _waitForJob(
  FakeAnalysisRepository repository,
  String jobId, {
  List<Object>? minimumRequests,
  int requestCount = 0,
}) async {
  for (var attempt = 0; attempt < 200; attempt++) {
    final job = repository.jobs[jobId];
    if (job != null &&
        <CollectionAnalysisJobStatus>{
          CollectionAnalysisJobStatus.completed,
          CollectionAnalysisJobStatus.failed,
        }.contains(job.status) &&
        (minimumRequests == null || minimumRequests.length >= requestCount)) {
      return job;
    }
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
  throw TimeoutException('Analysis job $jobId did not settle.');
}

Future<void> _waitForStatus(
  FakeAnalysisRepository repository,
  String jobId,
  CollectionAnalysisJobStatus status,
) async {
  for (var attempt = 0; attempt < 200; attempt++) {
    if (repository.jobs[jobId]?.status == status) {
      return;
    }
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
  throw TimeoutException('Analysis job $jobId did not reach $status.');
}

LibraryCatalogAsset _asset(String name, MediaType type) => LibraryCatalogAsset(
  mediaId: name,
  path: '/root-a/$name',
  name: name,
  revision: 'revision-$name',
  type: type,
  size: 100,
  lastModified: DateTime.utc(2026),
  directoryId: 'root-a',
);

final class _BlockingMediaAnalysisRepository extends Fake
    implements MediaAnalysisRepository {
  final Completer<void> started = Completer<void>();
  bool cancelled = false;

  @override
  String? get storageWarning => null;

  @override
  Future<MediaAnalysisPreparation> prepare(
    MediaAnalysisRequest request, {
    MediaAnalysisCancellation? cancellation,
    MediaAnalysisPriority priority = MediaAnalysisPriority.foreground,
  }) async {
    final released = Completer<void>();
    final removeListener = cancellation?.addListener(() {
      cancelled = true;
      if (!released.isCompleted) {
        released.complete();
      }
    });
    if (!started.isCompleted) {
      started.complete();
    }
    await released.future;
    removeListener?.call();
    throw const MediaAnalysisCancelledException();
  }

  @override
  Future<void> retryPendingProjections() async {}
}

final class _FailOnceAnalysisRepository extends FakeAnalysisRepository {
  bool _shouldFail = true;

  @override
  Future<void> saveAnalysisJob(CollectionAnalysisJob job) async {
    if (_shouldFail && job.status == CollectionAnalysisJobStatus.queued) {
      _shouldFail = false;
      throw StateError('The first queue reservation failed.');
    }
    await super.saveAnalysisJob(job);
  }
}

final class _RetryThenBlockPeopleGroupingService
    extends FakePeopleGroupingService {
  final Completer<void> secondPassStarted = Completer<void>();
  final Completer<void> thirdPassStarted = Completer<void>();
  final Completer<void> _releaseSecondPass = Completer<void>();
  int _jobNumber = 0;
  bool _failedFirstPass = false;

  void releaseSecondPass() {
    if (!_releaseSecondPass.isCompleted) {
      _releaseSecondPass.complete();
    }
  }

  @override
  Future<void> beginJob({
    required String profileId,
    required List<String> rootDirectoryIds,
    MediaAnalysisCancellation? cancellation,
    bool Function()? isStillCurrent,
  }) async {
    _jobNumber++;
    if (_jobNumber == 3 && !thirdPassStarted.isCompleted) {
      thirdPassStarted.complete();
    }
  }

  @override
  Future<PeopleGroupingOutcome> analyzeAsset({
    required String profileId,
    required LibraryCatalogAsset media,
    required CollectionAssetRef reference,
    required MediaAnalysisCancellation cancellation,
    required bool Function() isStillCurrent,
  }) async {
    if (_jobNumber == 1 && media.mediaId == 'failed.jpg' && !_failedFirstPass) {
      _failedFirstPass = true;
      throw StateError('The first pass has one retryable failure.');
    }
    if (_jobNumber == 2) {
      final removeListener = cancellation.addListener(() {
        releaseSecondPass();
      });
      if (!secondPassStarted.isCompleted) {
        secondPassStarted.complete();
      }
      await _releaseSecondPass.future;
      removeListener();
      if (cancellation.isCancelled || !isStillCurrent()) {
        throw const MediaAnalysisCancelledException();
      }
    }
    return super.analyzeAsset(
      profileId: profileId,
      media: media,
      reference: reference,
      cancellation: cancellation,
      isStillCurrent: isStillCurrent,
    );
  }
}

final class _PerAssetCursorCatalog extends FakeCatalog {
  _PerAssetCursorCatalog(super.assets);

  @override
  Future<LibraryMediaPage> pageVisibleMedia({
    required String profileId,
    List<String> rootDirectoryIds = const <String>[],
    LibraryCatalogCursor? after,
    int limit = 256,
  }) async {
    final LibraryMediaPage page = await super.pageVisibleMedia(
      profileId: profileId,
      rootDirectoryIds: rootDirectoryIds,
      after: after,
      limit: limit,
    );
    final int start = after?.isarId ?? 0;
    final List<LibraryCatalogAsset> assets = <LibraryCatalogAsset>[
      for (var index = 0; index < page.assets.length; index += 1)
        _copyWithCursor(
          page.assets[index],
          LibraryCatalogCursor(start + index + 1),
        ),
    ];
    return LibraryMediaPage(
      assets: assets,
      nextCursor: page.nextCursor,
      hasMore: page.hasMore,
      generation: page.generation,
    );
  }
}

LibraryCatalogAsset _copyWithCursor(
  LibraryCatalogAsset asset,
  LibraryCatalogCursor cursor,
) => LibraryCatalogAsset(
  mediaId: asset.mediaId,
  path: asset.path,
  name: asset.name,
  revision: asset.revision,
  type: asset.type,
  size: asset.size,
  lastModified: asset.lastModified,
  cursor: cursor,
  directoryId: asset.directoryId,
  tagIds: asset.tagIds,
  bookmarkData: asset.bookmarkData,
);

final class _CheckpointPeopleGroupingService extends FakePeopleGroupingService {
  _CheckpointPeopleGroupingService({
    required this.failedMediaId,
    required this.blockedMediaId,
  });

  final String failedMediaId;
  final String blockedMediaId;
  final Completer<void> blockedStarted = Completer<void>();
  final List<String> observedMediaIds = <String>[];
  bool _failedOnce = false;
  bool _blockedOnce = false;

  @override
  Future<PeopleGroupingOutcome> analyzeAsset({
    required String profileId,
    required LibraryCatalogAsset media,
    required CollectionAssetRef reference,
    required MediaAnalysisCancellation cancellation,
    required bool Function() isStillCurrent,
  }) async {
    observedMediaIds.add(media.mediaId);
    if (media.mediaId == failedMediaId && !_failedOnce) {
      _failedOnce = true;
      throw StateError('Per-file inference failed.');
    }
    if (media.mediaId == blockedMediaId && !_blockedOnce) {
      _blockedOnce = true;
      final Completer<void> released = Completer<void>();
      final removeListener = cancellation.addListener(() {
        if (!released.isCompleted) {
          released.complete();
        }
      });
      blockedStarted.complete();
      await released.future;
      removeListener();
      throw const MediaAnalysisCancelledException();
    }
    if (cancellation.isCancelled || !isStillCurrent()) {
      throw const MediaAnalysisCancelledException();
    }
    return super.analyzeAsset(
      profileId: profileId,
      media: media,
      reference: reference,
      cancellation: cancellation,
      isStillCurrent: isStillCurrent,
    );
  }
}

final class _RetryCountersPeopleGroupingService
    extends FakePeopleGroupingService {
  _RetryCountersPeopleGroupingService(this.failedMediaId);

  final String failedMediaId;

  @override
  Future<PeopleGroupingOutcome> analyzeAsset({
    required String profileId,
    required LibraryCatalogAsset media,
    required CollectionAssetRef reference,
    required MediaAnalysisCancellation cancellation,
    required bool Function() isStillCurrent,
  }) async {
    if (media.mediaId == failedMediaId) {
      throw StateError('This photo fails on each explicit retry.');
    }
    final outcome = await super.analyzeAsset(
      profileId: profileId,
      media: media,
      reference: reference,
      cancellation: cancellation,
      isStillCurrent: isStillCurrent,
    );
    return PeopleGroupingOutcome(
      noFace: outcome.noFace,
      lowQuality: 1,
      wasCached: outcome.wasCached,
    );
  }
}

final class _GenerationBumpingMediaAnalysisRepository
    extends FakeMediaAnalysisRepository {
  _GenerationBumpingMediaAnalysisRepository(this.catalog);

  final FakeCatalog catalog;
  bool _hasBumped = false;

  @override
  Future<MediaAnalysisPreparation> prepare(
    MediaAnalysisRequest request, {
    MediaAnalysisCancellation? cancellation,
    MediaAnalysisPriority priority = MediaAnalysisPriority.foreground,
  }) async {
    final MediaAnalysisPreparation prepared = await super.prepare(
      request,
      cancellation: cancellation,
      priority: priority,
    );
    if (!_hasBumped) {
      _hasBumped = true;
      catalog.currentGeneration += 1;
    }
    return prepared;
  }
}

final class _GatedAnalysisRepository extends FakeAnalysisRepository {
  final Completer<void> checkpointStarted = Completer<void>();
  final Completer<void> releaseCheckpoint = Completer<void>();
  bool _hasGatedCheckpoint = false;

  @override
  Future<void> saveAnalysisJob(CollectionAnalysisJob job) async {
    if (!_hasGatedCheckpoint &&
        job.cursor?.startsWith('c:') == true &&
        job.scannedCount > 0) {
      _hasGatedCheckpoint = true;
      checkpointStarted.complete();
      await releaseCheckpoint.future;
    }
    await super.saveAnalysisJob(job);
  }
}
