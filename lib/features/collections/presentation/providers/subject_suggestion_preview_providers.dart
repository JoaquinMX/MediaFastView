import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:media_fast_view/features/collections/domain/analysis/subject_directory_filter.dart';
import 'package:media_fast_view/features/collections/domain/analysis/subject_evidence.dart';
import 'package:media_fast_view/shared/providers/collection_analysis_providers.dart';

/// Stable arguments for one bounded page of an unsaved subject preview.
@immutable
final class SubjectSuggestionCandidatePageRequest {
  SubjectSuggestionCandidatePageRequest({
    required this.profileId,
    required this.visionLabel,
    required this.recipe,
    required this.rootScopeKey,
    required this.limit,
    this.afterAssetId,
    List<String> directoryPaths = const <String>[],
  }) : directoryPaths = canonicalSubjectDirectoryPaths(directoryPaths);

  final String profileId;
  final String visionLabel;
  final String recipe;
  final String rootScopeKey;
  final String? afterAssetId;
  final int limit;
  final List<String> directoryPaths;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SubjectSuggestionCandidatePageRequest &&
          profileId == other.profileId &&
          visionLabel == other.visionLabel &&
          recipe == other.recipe &&
          rootScopeKey == other.rootScopeKey &&
          afterAssetId == other.afterAssetId &&
          limit == other.limit &&
          listEquals(directoryPaths, other.directoryPaths);

  @override
  int get hashCode => Object.hash(
    profileId,
    visionLabel,
    recipe,
    rootScopeKey,
    afterAssetId,
    limit,
    Object.hashAll(directoryPaths),
  );
}

/// Loads one current, bounded page for an unsaved actual-label suggestion.
final subjectSuggestionCandidatePageProvider = FutureProvider.autoDispose
    .family<
      SubjectCollectionCandidatePage,
      SubjectSuggestionCandidatePageRequest
    >(
      (ref, request) => ref
          .watch(subjectSuggestionEngineProvider)
          .pageSuggestionCandidates(
            profileId: request.profileId,
            visionLabel: request.visionLabel,
            recipe: request.recipe,
            rootScopeKey: request.rootScopeKey,
            afterAssetId: request.afterAssetId,
            limit: request.limit,
            directoryPaths: request.directoryPaths,
          ),
    );
