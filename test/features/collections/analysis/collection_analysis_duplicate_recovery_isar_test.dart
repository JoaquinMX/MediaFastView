import 'dart:ffi';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:isar/isar.dart';
import 'package:media_fast_view/core/services/isar_database.dart';
import 'package:media_fast_view/core/services/isar_schemas.dart';
import 'package:media_fast_view/features/collections/data/analysis/collection_analysis_coordinator_impl.dart';
import 'package:media_fast_view/features/collections/data/repositories/isar_collections_repository.dart';
import 'package:media_fast_view/features/collections/domain/analysis/collection_analysis_coordinator.dart';
import 'package:media_fast_view/features/collections/domain/analysis/collection_analysis_scope_remapper.dart';
import 'package:media_fast_view/features/collections/domain/catalog/library_media_catalog.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_analysis_records.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_entity.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_types.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';

import 'analysis_fakes.dart';

const String _corePath =
    'macos/Flutter/ephemeral/.symlinks/plugins/'
    'isar_flutter_libs/macos/libisar.dylib';

void main() {
  final bool canRun = Platform.isMacOS && File(_corePath).existsSync();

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
    'retired equivalent rows stay gone after completion and database restart',
    () async {
      final Directory directory = await Directory.systemTemp.createTemp(
        'collection-analysis-duplicate-recovery-',
      );
      final String name =
          'analysis_duplicate_recovery_${DateTime.now().microsecondsSinceEpoch}';
      final IsarDatabase firstDatabase = _database(directory, name);
      await firstDatabase.open();
      final IsarCollectionsRepository firstRepository =
          IsarCollectionsRepository(firstDatabase);
      final DateTime now = DateTime.utc(2026);
      const CollectionAnalysisSelection selection = CollectionAnalysisSelection(
        peopleEnabled: true,
        rootDirectoryIds: <String>['root-a'],
      );
      final CollectionEntity organization = await firstRepository
          .createCollection(
            profileId: 'profile-a',
            name: 'Reviewed person',
            kind: CollectionKind.person,
          );
      await firstRepository.saveAnalysisJob(
        CollectionAnalysisJob(
          id: 'stale-shadow',
          profileId: 'profile-a',
          kind: CollectionAnalysisJobKind.people,
          status: CollectionAnalysisJobStatus.queued,
          rootDirectoryIds: const <String>['root-a'],
          cursor: 'c:0:999',
          scannedCount: 999,
          createdAt: now,
          updatedAt: now,
        ),
      );
      await firstRepository.saveAnalysisJob(
        CollectionAnalysisJob(
          id: 'resumable-keeper',
          profileId: 'profile-a',
          kind: CollectionAnalysisJobKind.people,
          status: CollectionAnalysisJobStatus.queued,
          rootDirectoryIds: const <String>['root-a', 'root-a'],
          createdAt: now,
          updatedAt: now,
        ),
      );
      await firstRepository.saveAnalysisJob(
        CollectionAnalysisJob(
          id: 'other-profile-job',
          profileId: 'profile-b',
          kind: CollectionAnalysisJobKind.people,
          status: CollectionAnalysisJobStatus.queued,
          rootDirectoryIds: const <String>['root-a'],
          createdAt: now,
          updatedAt: now,
        ),
      );
      final FakeCatalog firstCatalog = FakeCatalog(<LibraryCatalogAsset>[
        _asset('one.jpg'),
      ]);
      final FakePeopleGroupingService firstPeople = FakePeopleGroupingService();
      final CollectionAnalysisCoordinatorImpl firstCoordinator =
          await _coordinator(
            analysis: firstRepository,
            catalog: firstCatalog,
            people: firstPeople,
            selection: selection,
          );
      await firstCoordinator.restorePersistedJobs(profileId: 'profile-a');
      final CollectionAnalysisJob completed = await _waitForStatus(
        firstRepository,
        'resumable-keeper',
        CollectionAnalysisJobStatus.completed,
      );

      expect(completed.scannedCount, 1);
      expect(firstPeople.analyzedAssetIds, hasLength(1));
      expect(
        await firstRepository.getAnalysisJob(
          profileId: 'profile-a',
          jobId: 'stale-shadow',
        ),
        isNull,
      );
      expect(
        await firstRepository.getActiveAnalysisJobs(profileId: 'profile-a'),
        isEmpty,
      );
      expect(
        (await firstRepository.getActiveAnalysisJobs(
          profileId: 'profile-b',
        )).single.id,
        'other-profile-job',
      );
      expect(
        await firstRepository.getCollection(
          profileId: 'profile-a',
          collectionId: organization.id,
        ),
        isNotNull,
      );
      await firstCoordinator.dispose();
      await firstDatabase.close();

      final IsarDatabase reopenedDatabase = _database(directory, name);
      await reopenedDatabase.open();
      addTearDown(() async {
        await reopenedDatabase.close();
        await directory.delete(recursive: true);
      });
      final IsarCollectionsRepository reopenedRepository =
          IsarCollectionsRepository(reopenedDatabase);
      final FakeCatalog reopenedCatalog = FakeCatalog(<LibraryCatalogAsset>[
        _asset('one.jpg'),
      ]);
      final FakePeopleGroupingService reopenedPeople =
          FakePeopleGroupingService();
      final CollectionAnalysisCoordinatorImpl reopenedCoordinator =
          await _coordinator(
            analysis: reopenedRepository,
            catalog: reopenedCatalog,
            people: reopenedPeople,
            selection: selection,
          );
      addTearDown(reopenedCoordinator.dispose);
      await reopenedCoordinator.restorePersistedJobs(profileId: 'profile-a');

      expect(reopenedCatalog.pageVisibleMediaCalls, 0);
      expect(reopenedPeople.analyzedAssetIds, isEmpty);
      expect(
        (await reopenedRepository.getAnalysisJob(
          profileId: 'profile-a',
          jobId: 'resumable-keeper',
        ))?.status,
        CollectionAnalysisJobStatus.completed,
      );
      expect(
        await reopenedRepository.getAnalysisJob(
          profileId: 'profile-a',
          jobId: 'stale-shadow',
        ),
        isNull,
      );
      expect(
        (await reopenedRepository.getActiveAnalysisJobs(
          profileId: 'profile-b',
        )).single.id,
        'other-profile-job',
      );
      expect(
        await reopenedRepository.getCollection(
          profileId: 'profile-a',
          collectionId: organization.id,
        ),
        isNotNull,
      );
    },
    skip: canRun ? false : 'Requires the bundled macOS Isar core.',
  );
}

IsarDatabase _database(Directory directory, String name) => IsarDatabase(
  schemas: isarCollectionSchemas,
  name: name,
  directoryResolver: () async => directory,
);

Future<CollectionAnalysisCoordinatorImpl> _coordinator({
  required IsarCollectionsRepository analysis,
  required FakeCatalog catalog,
  required FakePeopleGroupingService people,
  required CollectionAnalysisSelection selection,
}) async {
  final FakeAnalysisPreferencesRepository preferences =
      FakeAnalysisPreferencesRepository();
  await preferences.saveSelection(profileId: 'profile-a', selection: selection);
  return CollectionAnalysisCoordinatorImpl(
    analysisRepository: analysis,
    collectionsRepository: FakeCollectionsRepository(),
    catalog: catalog,
    mediaAnalysis: FakeMediaAnalysisRepository(),
    subjectEngine: FakeSubjectSuggestionEngine(),
    issues: FakeIssueRepository(),
    preferences: preferences,
    scopeRemapper: _NoopScopeRemapper(),
    cleanup: FakeAnalysisCleanupRepository(),
    peopleGrouping: people,
  );
}

LibraryCatalogAsset _asset(String name) => LibraryCatalogAsset(
  mediaId: name,
  path: '/root-a/$name',
  name: name,
  revision: 'revision-$name',
  type: MediaType.image,
  size: 100,
  lastModified: DateTime.utc(2026),
  directoryId: 'root-a',
);

Future<CollectionAnalysisJob> _waitForStatus(
  IsarCollectionsRepository repository,
  String jobId,
  CollectionAnalysisJobStatus status,
) async {
  for (var attempt = 0; attempt < 200; attempt++) {
    final CollectionAnalysisJob? job = await repository.getAnalysisJob(
      profileId: 'profile-a',
      jobId: jobId,
    );
    if (job?.status == status) {
      return job!;
    }
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
  throw StateError('Analysis job $jobId did not reach $status.');
}

final class _NoopScopeRemapper extends Fake
    implements CollectionAnalysisScopeRemapper {}
