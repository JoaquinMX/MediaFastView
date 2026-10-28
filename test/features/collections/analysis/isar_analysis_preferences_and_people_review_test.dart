import 'dart:ffi';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:isar/isar.dart';
import 'package:media_fast_view/core/services/isar_database.dart';
import 'package:media_fast_view/core/services/isar_schemas.dart';
import 'package:media_fast_view/features/collections/data/analysis/isar_collection_analysis_preferences_repository.dart';
import 'package:media_fast_view/features/collections/data/grouping/isar_people_group_review_decision_repository.dart';
import 'package:media_fast_view/features/collections/domain/analysis/collection_analysis_coordinator.dart';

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
    'profile analysis opt-in survives coordinator/database restart',
    () async {
      final Directory directory = await Directory.systemTemp.createTemp(
        'collection-analysis-preferences-',
      );
      final String name =
          'analysis_preferences_${DateTime.now().microsecondsSinceEpoch}';
      final IsarDatabase first = _database(directory, name);
      await first.open();
      final IsarCollectionAnalysisPreferencesRepository firstRepository =
          IsarCollectionAnalysisPreferencesRepository(database: first);
      await firstRepository.saveSelection(
        profileId: 'profile-a',
        selection: const CollectionAnalysisSelection(
          subjectsEnabled: true,
          peopleEnabled: true,
          subjectsPaused: true,
          peoplePaused: false,
          rootDirectoryIds: <String>['root-b', 'root-a', 'root-b'],
        ),
      );
      await first.close();

      final IsarDatabase reopened = _database(directory, name);
      await reopened.open();
      addTearDown(() async {
        await reopened.close();
        await directory.delete(recursive: true);
      });
      final IsarCollectionAnalysisPreferencesRepository repository =
          IsarCollectionAnalysisPreferencesRepository(database: reopened);
      final selection = await repository.getSelection(profileId: 'profile-a');
      expect(selection, isNotNull);
      expect(selection!.subjectsEnabled, isTrue);
      expect(selection.peopleEnabled, isTrue);
      expect(selection.subjectsPaused, isTrue);
      expect(selection.peoplePaused, isFalse);
      expect(selection.rootDirectoryIds, <String>['root-a', 'root-b']);
      expect(await repository.getSelection(profileId: 'other-profile'), isNull);

      await repository.deleteProfile(profileId: 'profile-a');
      expect(await repository.getSelection(profileId: 'profile-a'), isNull);
    },
    skip: canRun ? false : 'Requires the bundled macOS Isar core.',
  );

  test(
    'unnamed face-pair dismissals survive restart and restore by suggestion',
    () async {
      final Directory directory = await Directory.systemTemp.createTemp(
        'people-review-decisions-',
      );
      final String name =
          'people_review_${DateTime.now().microsecondsSinceEpoch}';
      final IsarDatabase first = _database(directory, name);
      await first.open();
      final IsarPeopleGroupReviewDecisionRepository firstRepository =
          IsarPeopleGroupReviewDecisionRepository(database: first);
      await firstRepository.dismissPairs(
        profileId: 'profile-a',
        suggestionId: 'suggestion-recipe-1',
        pairs: const <(String, String)>[
          ('anchor-a', 'anchor-b'),
          ('anchor-a', 'anchor-c'),
        ],
      );
      await firstRepository.dismissPairs(
        profileId: 'profile-b',
        suggestionId: 'suggestion-recipe-1',
        pairs: const <(String, String)>[('anchor-a', 'anchor-b')],
      );
      await first.close();

      final IsarDatabase reopened = _database(directory, name);
      await reopened.open();
      addTearDown(() async {
        await reopened.close();
        await directory.delete(recursive: true);
      });
      final IsarPeopleGroupReviewDecisionRepository repository =
          IsarPeopleGroupReviewDecisionRepository(database: reopened);
      expect(
        await repository.getDismissedPairKeys(profileId: 'profile-a'),
        hasLength(2),
      );
      expect(
        await repository.getDismissedPairKeys(profileId: 'profile-b'),
        hasLength(1),
      );

      await repository.restoreSuggestion(
        profileId: 'profile-a',
        suggestionId: 'suggestion-recipe-1',
      );
      expect(
        await repository.getDismissedPairKeys(profileId: 'profile-a'),
        isEmpty,
      );
      expect(
        await repository.getDismissedPairKeys(profileId: 'profile-b'),
        hasLength(1),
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
