import 'package:isar/isar.dart';

import 'package:media_fast_view/core/services/isar_id.dart';

part 'collection_analysis_preferences_record.g.dart';

/// Isar row for a profile's explicit analysis selection and root scope.
@collection
class CollectionAnalysisPreferencesRecord {
  CollectionAnalysisPreferencesRecord({
    required this.profileId,
    required this.subjectsEnabled,
    required this.peopleEnabled,
    required this.subjectsPaused,
    required this.peoplePaused,
    required this.rootDirectoryIdsJson,
    required this.updatedAt,
  });

  Id get id => isarIdFromKey('collection-analysis-preferences:$profileId');
  set id(Id value) {}

  @Index(unique: true, replace: true, type: IndexType.hash)
  String profileId;

  bool subjectsEnabled;
  bool peopleEnabled;
  bool subjectsPaused;
  bool peoplePaused;
  String rootDirectoryIdsJson;
  DateTime updatedAt;
}
