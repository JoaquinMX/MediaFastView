import 'dart:convert';

import 'package:isar/isar.dart';

import 'package:media_fast_view/core/services/isar_database.dart';
import 'package:media_fast_view/features/collections/domain/analysis/collection_analysis_coordinator.dart';
import 'package:media_fast_view/features/collections/domain/analysis/collection_analysis_preferences_repository.dart';
import 'collection_analysis_preferences_record.dart';

/// Isar storage for explicit analysis opt-in and selected roots.
final class IsarCollectionAnalysisPreferencesRepository
    implements CollectionAnalysisPreferencesRepository {
  IsarCollectionAnalysisPreferencesRepository({required IsarDatabase database})
    : _database = database;

  final IsarDatabase _database;

  Future<IsarCollection<CollectionAnalysisPreferencesRecord>> _records() async {
    if (!_database.isOpen) {
      await _database.open();
    }
    return _database.instance.collection<CollectionAnalysisPreferencesRecord>();
  }

  @override
  Future<CollectionAnalysisSelection?> getSelection({
    required String profileId,
  }) async {
    final records = await _records();
    final record = await records
        .where()
        .profileIdEqualTo(profileId)
        .findFirst();
    if (record == null) {
      return null;
    }
    final decoded = jsonDecode(record.rootDirectoryIdsJson);
    if (decoded is! List || decoded.any((value) => value is! String)) {
      throw const FormatException('Stored analysis roots are malformed.');
    }
    return CollectionAnalysisSelection(
      subjectsEnabled: record.subjectsEnabled,
      peopleEnabled: record.peopleEnabled,
      subjectsPaused: record.subjectsPaused,
      peoplePaused: record.peoplePaused,
      rootDirectoryIds: List<String>.unmodifiable(decoded.cast<String>()),
    );
  }

  @override
  Future<void> saveSelection({
    required String profileId,
    required CollectionAnalysisSelection selection,
  }) async {
    if (profileId.isEmpty) {
      throw ArgumentError.value(profileId, 'profileId', 'Must not be empty.');
    }
    final roots = selection.rootDirectoryIds.toSet().toList()..sort();
    final records = await _records();
    await _database.instance.writeTxn(() async {
      await records.put(
        CollectionAnalysisPreferencesRecord(
          profileId: profileId,
          subjectsEnabled: selection.subjectsEnabled,
          peopleEnabled: selection.peopleEnabled,
          subjectsPaused: selection.subjectsPaused,
          peoplePaused: selection.peoplePaused,
          rootDirectoryIdsJson: jsonEncode(roots),
          updatedAt: DateTime.now(),
        ),
      );
    });
  }

  @override
  Future<void> deleteProfile({required String profileId}) async {
    final records = await _records();
    await _database.instance.writeTxn(() async {
      await records.where().profileIdEqualTo(profileId).deleteAll();
    });
  }
}
