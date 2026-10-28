import 'dart:ffi';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:isar/isar.dart';
import 'package:media_fast_view/core/services/isar_database.dart';
import 'package:media_fast_view/core/services/isar_schemas.dart';
import 'package:media_fast_view/features/collections/data/analysis/isar_collection_analysis_preferences_repository.dart';
import 'package:media_fast_view/features/collections/data/analysis/isar_collection_analysis_scope_remapper.dart';
import 'package:media_fast_view/features/collections/data/repositories/isar_collections_repository.dart';
import 'package:media_fast_view/features/collections/domain/analysis/collection_analysis_coordinator.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_analysis_records.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_types.dart';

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
    'remaps every profile selection and checkpoint across restart atomically',
    () async {
      final Directory directory = await Directory.systemTemp.createTemp(
        'collection-analysis-scope-remap-',
      );
      final String name =
          'analysis_scope_remap_${DateTime.now().microsecondsSinceEpoch}';
      final IsarDatabase first = _database(directory, name);
      await first.open();
      final IsarCollectionAnalysisPreferencesRepository preferences =
          IsarCollectionAnalysisPreferencesRepository(database: first);
      final IsarCollectionsRepository collections = IsarCollectionsRepository(
        first,
      );
      final DateTime now = DateTime.utc(2026, 10, 14);
      await preferences.saveSelection(
        profileId: 'profile-a',
        selection: const CollectionAnalysisSelection(
          subjectsEnabled: true,
          peopleEnabled: true,
          subjectsPaused: true,
          peoplePaused: false,
          rootDirectoryIds: <String>['old-a', 'old-b', 'keep'],
        ),
      );
      await preferences.saveSelection(
        profileId: 'profile-b',
        selection: const CollectionAnalysisSelection(
          subjectsEnabled: false,
          peopleEnabled: true,
          subjectsPaused: false,
          peoplePaused: true,
          rootDirectoryIds: <String>['old-b'],
        ),
      );
      await collections.saveAnalysisJob(
        CollectionAnalysisJob(
          id: 'job-a',
          profileId: 'profile-a',
          kind: CollectionAnalysisJobKind.people,
          status: CollectionAnalysisJobStatus.paused,
          rootDirectoryIds: const <String>['old-a', 'old-b'],
          cursor: 'checkpoint-a',
          completedCount: 7,
          scannedCount: 9,
          reusedCount: 2,
          failedCount: 1,
          excludedCount: 3,
          noFaceCount: 4,
          lowQualityCount: 5,
          retryFailed: true,
          createdAt: now,
          updatedAt: now,
        ),
      );
      await collections.saveAnalysisJob(
        CollectionAnalysisJob(
          id: 'job-b',
          profileId: 'profile-b',
          kind: CollectionAnalysisJobKind.subjects,
          status: CollectionAnalysisJobStatus.running,
          rootDirectoryIds: const <String>['old-b'],
          cursor: 'checkpoint-b',
          completedCount: 11,
          scannedCount: 12,
          retryFailed: false,
          createdAt: now,
          updatedAt: now,
        ),
      );

      final IsarCollectionAnalysisScopeRemapper remapper =
          IsarCollectionAnalysisScopeRemapper(database: first);
      await remapper.remapDirectoryScopeIds(const <String, String>{
        'old-a': 'new-a',
        'old-b': 'new-a',
      });
      await first.close();

      final IsarDatabase reopened = _database(directory, name);
      await reopened.open();
      addTearDown(() async {
        await reopened.close();
        await directory.delete(recursive: true);
      });
      final reopenedPreferences = IsarCollectionAnalysisPreferencesRepository(
        database: reopened,
      );
      final reopenedCollections = IsarCollectionsRepository(reopened);
      final profileA = await reopenedPreferences.getSelection(
        profileId: 'profile-a',
      );
      final profileB = await reopenedPreferences.getSelection(
        profileId: 'profile-b',
      );
      expect(profileA!.rootDirectoryIds, <String>['keep', 'new-a']);
      expect(profileA.subjectsPaused, isTrue);
      expect(profileA.peopleEnabled, isTrue);
      expect(profileB!.rootDirectoryIds, <String>['new-a']);
      expect(profileB.peoplePaused, isTrue);

      final jobA = await reopenedCollections.getAnalysisJob(
        profileId: 'profile-a',
        jobId: 'job-a',
      );
      final jobB = await reopenedCollections.getAnalysisJob(
        profileId: 'profile-b',
        jobId: 'job-b',
      );
      expect(jobA!.rootDirectoryIds, <String>['new-a']);
      expect(jobA.status, CollectionAnalysisJobStatus.paused);
      expect(jobA.cursor, 'checkpoint-a');
      expect(jobA.completedCount, 7);
      expect(jobA.failedCount, 1);
      expect(jobA.retryFailed, isTrue);
      expect(jobB!.rootDirectoryIds, <String>['new-a']);
      expect(jobB.status, CollectionAnalysisJobStatus.running);
      expect(jobB.cursor, 'checkpoint-b');
      expect(jobB.completedCount, 11);

      // Recovery may replay a directory identity map after a crash.
      await IsarCollectionAnalysisScopeRemapper(
        database: reopened,
      ).remapDirectoryScopeIds(const <String, String>{
        'old-a': 'new-a',
        'old-b': 'new-a',
      });
      expect(
        (await reopenedPreferences.getSelection(
          profileId: 'profile-a',
        ))!.rootDirectoryIds,
        <String>['keep', 'new-a'],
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
