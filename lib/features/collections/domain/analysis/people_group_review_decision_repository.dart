/// Stores durable negative corrections for unnamed face-group proposals.
abstract interface class PeopleGroupReviewDecisionRepository {
  Future<Set<String>> getDismissedPairKeys({required String profileId});

  Future<void> dismissPairs({
    required String profileId,
    required String suggestionId,
    required Iterable<(String, String)> pairs,
  });

  Future<void> restoreSuggestion({
    required String profileId,
    required String suggestionId,
  });

  Future<void> deleteProfile({required String profileId});
}
