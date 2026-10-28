import 'package:media_fast_view/features/collections/domain/catalog/library_media_catalog.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_asset.dart';
import 'package:media_fast_view/features/media_analysis/domain/entities/media_analysis_request.dart';

/// Confidence level of an unnamed face-group review suggestion.
enum PeopleGroupSuggestionConfidence { strong, possible }

/// Confidence level of a face suggestion for one existing named person.
enum PeopleNamedSuggestionConfidence { strong, possible }

/// One currently visible face available for review.
class PeopleGroupSuggestionFace {
  const PeopleGroupSuggestionFace({
    required this.anchorId,
    required this.assetId,
    required this.mediaId,
    required this.path,
    required this.revision,
    required this.sourceWidth,
    required this.sourceHeight,
    required this.left,
    required this.top,
    required this.width,
    required this.height,
    required this.similarity,
  });

  final String anchorId;
  final String assetId;
  final String mediaId;
  final String path;
  final String revision;
  final int sourceWidth;
  final int sourceHeight;
  final double left;
  final double top;
  final double width;
  final double height;
  final double similarity;
}

/// An unnamed, non-transitive face cluster offered for explicit review.
class PeopleGroupSuggestion {
  const PeopleGroupSuggestion({
    required this.projectionId,
    required this.recipe,
    required this.confidence,
    required this.faces,
  });

  final String projectionId;
  final String recipe;
  final PeopleGroupSuggestionConfidence confidence;
  final List<PeopleGroupSuggestionFace> faces;
}

/// Stable keyset page of unnamed face suggestions.
class PeopleGroupSuggestionPage {
  const PeopleGroupSuggestionPage({
    required this.items,
    required this.nextCursor,
    required this.hasMore,
  });

  final List<PeopleGroupSuggestion> items;
  final String? nextCursor;
  final bool hasMore;
}

/// One current face suggested for an existing confirmed person.
class PeopleNamedPersonSuggestion {
  const PeopleNamedPersonSuggestion({
    required this.projectionId,
    required this.personCollectionId,
    required this.personName,
    required this.confidence,
    required this.similarity,
    required this.margin,
    required this.face,
  });

  final String projectionId;
  final String personCollectionId;
  final String personName;
  final PeopleNamedSuggestionConfidence confidence;
  final double similarity;
  final double margin;
  final PeopleGroupSuggestionFace face;
}

/// Stable keyset page of current named-person face suggestions.
class PeopleNamedPersonSuggestionPage {
  const PeopleNamedPersonSuggestionPage({
    required this.items,
    required this.nextCursor,
    required this.hasMore,
  });

  final List<PeopleNamedPersonSuggestion> items;
  final String? nextCursor;
  final bool hasMore;
}

/// Per-photo outcome from native People analysis and group reconciliation.
class PeopleGroupingOutcome {
  const PeopleGroupingOutcome({
    this.noFace = false,
    this.lowQuality = 0,
    this.wasCached = false,
  });

  final bool noFace;
  final int lowQuality;
  final bool wasCached;
}

/// Performs one profile-visible photo analysis and updates derived People data.
abstract interface class PeopleGroupingService {
  /// Returns null when the offline engine is unavailable on this platform.
  Future<String?> capabilityFailure();

  /// Opens the profile/root-scoped native index and restores durable shards.
  Future<void> beginJob({
    required String profileId,
    required List<String> rootDirectoryIds,
    MediaAnalysisCancellation? cancellation,
    bool Function()? isStillCurrent,
  });

  /// Analyzes one photo and reconciles all of its face detections.
  Future<PeopleGroupingOutcome> analyzeAsset({
    required String profileId,
    required LibraryCatalogAsset media,
    required CollectionAssetRef reference,
    required MediaAnalysisCancellation cancellation,
    required bool Function() isStillCurrent,
  });

  /// Publishes dirty descriptor shards after one bounded catalog page.
  Future<void> finishPage({required String profileId});

  /// Persists a complete model-versioned index after the opt-in scan finishes.
  Future<void> finishJob({
    required String profileId,
    MediaAnalysisCancellation? cancellation,
    bool Function()? isStillCurrent,
  });

  /// Removes face cache and native index shards while preserving review choices.
  Future<void> clearAnalysis({required String profileId});

  /// Removes all analysis-owned face state, including review choices.
  Future<void> deleteProfile({required String profileId});

  /// Pages current face-group proposals in stable projection-ID order.
  Future<PeopleGroupSuggestionPage> pageSuggestions({
    required String profileId,
    required List<String> rootDirectoryIds,
    String? afterProjectionId,
    int limit = 50,
    bool strongOnly = false,
    List<String> directoryPaths = const <String>[],
  });

  /// Pages source-checked suggestions to existing confirmed people.
  Future<PeopleNamedPersonSuggestionPage> pageNamedPersonSuggestions({
    required String profileId,
    required String personCollectionId,
    required List<String> rootDirectoryIds,
    String? afterProjectionId,
    int limit = 50,
    bool strongOnly = false,
    List<String> directoryPaths = const <String>[],
  });

  /// Resolves a face only when its source revision remains profile-visible.
  Future<PeopleGroupSuggestionFace?> getFaceDetails({
    required String profileId,
    required String anchorId,
    required List<String> rootDirectoryIds,
    List<String> directoryPaths = const <String>[],
  });

  /// Creates a named person from selected current faces in a suggestion.
  Future<String> confirmSuggestion({
    required String profileId,
    required String suggestionId,
    required String name,
    required List<String> rootDirectoryIds,
    List<String>? selectedAnchorIds,
    List<String> directoryPaths = const <String>[],
  });

  /// Adds selected current faces from a suggestion to an existing person.
  Future<void> addSuggestionToPerson({
    required String profileId,
    required String suggestionId,
    required String collectionId,
    required List<String> rootDirectoryIds,
    List<String>? selectedAnchorIds,
    List<String> directoryPaths = const <String>[],
  });

  /// Accepts selected current named-person matches atomically for one target.
  Future<void> confirmNamedPersonSuggestions({
    required String profileId,
    required String personCollectionId,
    required List<String> anchorIds,
    required List<String> rootDirectoryIds,
    List<String> directoryPaths = const <String>[],
  });

  /// Rejects selected current matches only for this target person.
  Future<void> rejectNamedPersonSuggestions({
    required String profileId,
    required String personCollectionId,
    required List<String> anchorIds,
    required List<String> rootDirectoryIds,
    List<String> directoryPaths = const <String>[],
  });

  /// Moves selected source-person faces into an existing person atomically.
  Future<void> moveFacesToPerson({
    required String profileId,
    required String sourcePersonCollectionId,
    required String targetPersonCollectionId,
    required List<String> anchorIds,
    required List<String> rootDirectoryIds,
    bool overrideDifferentPersonConflict = false,
    List<String> directoryPaths = const <String>[],
  });

  /// Splits confirmed anchors into a new person while preserving constraints.
  Future<String> splitPerson({
    required String profileId,
    required String sourceCollectionId,
    required String newName,
    required List<String> anchorIds,
    required List<String> rootDirectoryIds,
    List<String> directoryPaths = const <String>[],
  });

  /// Hides a suggestion and records its face-pair corrections durably.
  Future<void> dismissSuggestion({
    required String profileId,
    required String suggestionId,
    List<String> directoryPaths = const <String>[],
  });

  /// Restores a dismissed suggestion's face-pair corrections.
  Future<void> restoreSuggestion({
    required String profileId,
    required String suggestionId,
    List<String> directoryPaths = const <String>[],
  });
}
