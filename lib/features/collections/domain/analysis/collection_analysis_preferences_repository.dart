import 'collection_analysis_coordinator.dart';

/// Stores explicit profile-scoped analysis opt-in independently of job rows.
abstract interface class CollectionAnalysisPreferencesRepository {
  Future<CollectionAnalysisSelection?> getSelection({
    required String profileId,
  });

  Future<void> saveSelection({
    required String profileId,
    required CollectionAnalysisSelection selection,
  });

  Future<void> deleteProfile({required String profileId});
}
