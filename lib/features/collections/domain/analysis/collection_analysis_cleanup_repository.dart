/// Removes only recomputable analysis rows owned by one profile.
abstract interface class CollectionAnalysisCleanupRepository {
  Future<void> clearProfile({required String profileId});
}
