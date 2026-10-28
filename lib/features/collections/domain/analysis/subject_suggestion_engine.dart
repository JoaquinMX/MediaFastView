import 'subject_evidence.dart';

/// Turns complete cached classifications into indexed evidence and proposals.
abstract interface class SubjectSuggestionEngine {
  /// Consumes one bounded page of persisted classification projections.
  Future<SubjectReconciliationResult> reconcilePage({
    required String profileId,
    required List<String> rootDirectoryIds,
    String? afterProjectionId,
    int limit = 256,
  });

  /// Re-reads indexed matches and confirms them in one repository transaction.
  Future<void> confirmSuggestion({
    required String profileId,
    required String visionLabel,
    required String recipe,
    required List<String> rootDirectoryIds,
    required String name,
    List<String> directoryPaths = const <String>[],
  });

  /// Pages current visible candidates not already confirmed in a saved rule.
  Future<SubjectCollectionCandidatePage> pageCollectionCandidates({
    required String profileId,
    required String collectionId,
    required String recipe,
    required List<String> rootDirectoryIds,
    String? afterAssetId,
    int limit = 50,
  });

  /// Pages current candidates for an unsaved suggestion without creating a
  /// collection or changing membership and review state.
  ///
  /// [recipe] and [rootScopeKey] must come from the suggestion being previewed
  /// so the query remains tied to the evidence that produced it. Each call
  /// examines at most 256 indexed rows and returns at most 100 current items.
  /// A page can be empty and still have a cursor when its indexed rows are no
  /// longer visible or current. [directoryPaths] limits display and preview
  /// evidence without changing [rootScopeKey].
  Future<SubjectCollectionCandidatePage> pageSuggestionCandidates({
    required String profileId,
    required String visionLabel,
    required String recipe,
    required String rootScopeKey,
    String? afterAssetId,
    int limit = 50,
    List<String> directoryPaths = const <String>[],
  });

  /// Counts indexed candidates visible in [directoryPaths] for one label.
  ///
  /// The count is derived from current profile-owned asset records and indexed
  /// evidence. It does not re-read file metadata, so preview confirmation still
  /// performs the existing fresh revision validation.
  Future<SubjectLabelTally> countSuggestionCandidates({
    required String profileId,
    required String visionLabel,
    required String recipe,
    required String rootScopeKey,
    List<String> directoryPaths = const <String>[],
  });

  /// Confirms a bounded set of selected, current candidates atomically.
  Future<void> confirmSelectedCandidates({
    required String profileId,
    required String collectionId,
    required String recipe,
    required List<String> rootDirectoryIds,
    required List<SubjectCollectionCandidate> candidates,
  });

  /// Rejects selected candidates only for their current source revisions.
  Future<void> rejectSelectedCandidates({
    required String profileId,
    required String collectionId,
    required String recipe,
    required List<String> rootDirectoryIds,
    required List<SubjectCollectionCandidate> candidates,
  });
}
