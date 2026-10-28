/// Remaps durable analysis scopes after directory identity reconciliation.
abstract interface class CollectionAnalysisScopeRemapper {
  /// Rewrites all saved profile roots and job roots atomically.
  Future<void> remapDirectoryScopeIds(Map<String, String> oldToNewMap);
}
