import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/features/collections/domain/analysis/collection_analysis_issue.dart';
import 'package:media_fast_view/features/collections/domain/analysis/collection_analysis_issue_repository.dart';
import 'package:media_fast_view/features/collections/domain/analysis/collection_analysis_cleanup_repository.dart';
import 'package:media_fast_view/features/collections/domain/analysis/collection_analysis_preferences_repository.dart';
import 'package:media_fast_view/features/collections/domain/analysis/collection_analysis_scope_remapper.dart';
import 'package:media_fast_view/features/collections/domain/analysis/collection_analysis_coordinator.dart';
import 'package:media_fast_view/features/collections/domain/analysis/people_grouping_service.dart';
import 'package:media_fast_view/features/collections/domain/analysis/subject_evidence.dart';
import 'package:media_fast_view/features/collections/domain/analysis/subject_evidence_index.dart';
import 'package:media_fast_view/features/collections/domain/analysis/subject_directory_filter.dart';
import 'package:media_fast_view/features/collections/domain/analysis/subject_suggestion_engine.dart';
import 'package:media_fast_view/features/collections/domain/catalog/library_media_catalog.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_analysis_records.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_asset.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_entity.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_types.dart';
import 'package:media_fast_view/features/collections/domain/repositories/collections_repository.dart';
import 'package:media_fast_view/features/collections/domain/repositories/collection_projection_repository.dart';
import 'package:media_fast_view/features/media_analysis/domain/entities/media_analysis_description.dart';
import 'package:media_fast_view/features/media_analysis/domain/entities/media_analysis_preparation.dart';
import 'package:media_fast_view/features/media_analysis/domain/entities/media_analysis_request.dart';
import 'package:media_fast_view/features/media_analysis/domain/repositories/media_analysis_repository.dart';

class FakeCatalog extends Fake implements LibraryMediaCatalog {
  FakeCatalog(Iterable<LibraryCatalogAsset> assets)
    : assetsById = {for (final asset in assets) asset.mediaId: asset};

  final Map<String, LibraryCatalogAsset> assetsById;
  int currentGeneration = 1;
  int pageVisibleMediaCalls = 0;

  @override
  int get generation => currentGeneration;

  @override
  Future<LibraryMediaPage> pageVisibleMedia({
    required String profileId,
    List<String> rootDirectoryIds = const <String>[],
    LibraryCatalogCursor? after,
    int limit = 256,
  }) async {
    pageVisibleMediaCalls++;
    final assets = assetsById.values.toList()
      ..sort((first, second) => first.mediaId.compareTo(second.mediaId));
    final start = after?.isarId ?? 0;
    final end = (start + limit).clamp(0, assets.length);
    final visible = assets.sublist(start, end);
    return LibraryMediaPage(
      assets: visible,
      nextCursor: end < assets.length ? LibraryCatalogCursor(end) : null,
      hasMore: end < assets.length,
      generation: currentGeneration,
    );
  }

  @override
  Future<Map<String, LibraryCatalogAsset>> resolveMediaIds({
    required String profileId,
    required Iterable<String> mediaIds,
    List<String> rootDirectoryIds = const <String>[],
  }) async {
    return <String, LibraryCatalogAsset>{
      for (final id in mediaIds)
        if (assetsById[id] case final asset?) id: asset,
    };
  }

  @override
  Future<Map<String, LibraryCatalogAsset>> resolvePaths({
    required String profileId,
    required Iterable<String> paths,
    List<String> rootDirectoryIds = const <String>[],
  }) async {
    final pathSet = paths.toSet();
    return <String, LibraryCatalogAsset>{
      for (final asset in assetsById.values)
        if (pathSet.contains(asset.path)) asset.path: asset,
    };
  }
}

class FakeSubjectEvidenceIndex extends Fake implements SubjectEvidenceIndex {
  final Map<String, SubjectAssetEvidence> _evidence = {};
  final Map<String, String> subjectEvidencePaths = <String, String>{};
  final List<int> subjectEvidencePageLimits = <int>[];
  final List<String?> subjectEvidencePageCursors = <String?>[];
  final List<List<String>> subjectEvidencePageDirectoryPaths = <List<String>>[];

  @override
  Future<Set<String>> replaceAssetEvidence(
    SubjectAssetEvidence evidence,
  ) async {
    final key = _key(
      evidence.profileId,
      evidence.assetId,
      evidence.recipe,
      evidence.rootScopeKey,
    );
    final old = _evidence[key];
    _evidence[key] = evidence;
    return <String>{
      ...?old?.labels.map((label) => label.visionLabel),
      ...evidence.labels.map((label) => label.visionLabel),
    };
  }

  @override
  Future<Set<String>> removeAssetEvidence({
    required String profileId,
    required String assetId,
    required String recipe,
    required String rootScopeKey,
  }) async {
    final removed = _evidence.remove(
      _key(profileId, assetId, recipe, rootScopeKey),
    );
    return removed?.labels.map((label) => label.visionLabel).toSet() ??
        const <String>{};
  }

  @override
  Future<SubjectLabelTally> countLabel({
    required String profileId,
    required String recipe,
    required String rootScopeKey,
    required String visionLabel,
    double strongConfidence = 0.50,
    double possibleConfidence = 0.20,
    List<String> directoryPaths = const <String>[],
  }) async {
    final selectedDirectories = canonicalSubjectDirectoryPaths(directoryPaths);
    var strong = 0;
    var possible = 0;
    for (final evidence in _evidence.values) {
      if (evidence.profileId != profileId ||
          evidence.recipe != recipe ||
          evidence.rootScopeKey != rootScopeKey ||
          !isPathInCanonicalSubjectDirectoryFilter(
            subjectEvidencePaths[evidence.assetId] ?? '',
            selectedDirectories,
          )) {
        continue;
      }
      for (final label in evidence.labels) {
        if (label.visionLabel != visionLabel) {
          continue;
        }
        if (label.confidence >= possibleConfidence) {
          possible++;
        }
        if (label.confidence >= strongConfidence) {
          strong++;
        }
      }
    }
    return SubjectLabelTally(strongFiles: strong, possibleFiles: possible);
  }

  @override
  Future<SubjectEvidencePage> pageAssetsForLabel({
    required String profileId,
    required String recipe,
    required String rootScopeKey,
    required String visionLabel,
    required double minimumConfidence,
    String? afterAssetId,
    int limit = 256,
    List<String> directoryPaths = const <String>[],
  }) async {
    final selectedDirectories = canonicalSubjectDirectoryPaths(directoryPaths);
    subjectEvidencePageLimits.add(limit);
    subjectEvidencePageCursors.add(afterAssetId);
    subjectEvidencePageDirectoryPaths.add(selectedDirectories);
    final matches = <SubjectAssetEvidence>[];
    for (final evidence in _evidence.values) {
      if (evidence.profileId != profileId ||
          evidence.recipe != recipe ||
          evidence.rootScopeKey != rootScopeKey ||
          !isPathInCanonicalSubjectDirectoryFilter(
            subjectEvidencePaths[evidence.assetId] ?? '',
            selectedDirectories,
          ) ||
          (afterAssetId != null &&
              evidence.assetId.compareTo(afterAssetId) <= 0)) {
        continue;
      }
      if (evidence.labels.any(
        (label) =>
            label.visionLabel == visionLabel &&
            label.confidence >= minimumConfidence,
      )) {
        matches.add(evidence);
      }
    }
    matches.sort((first, second) => first.assetId.compareTo(second.assetId));
    final visible = matches.take(limit).toList();
    final hasMore = matches.length > visible.length;
    return SubjectEvidencePage(
      evidence: visible,
      nextAssetId: visible.isEmpty ? null : visible.last.assetId,
      hasMore: hasMore,
    );
  }

  @override
  Future<SubjectAssetEvidence?> getAssetForLabel({
    required String profileId,
    required String assetId,
    required String recipe,
    required String rootScopeKey,
    required String visionLabel,
  }) async {
    final evidence = _evidence[_key(profileId, assetId, recipe, rootScopeKey)];
    if (evidence == null ||
        !evidence.labels.any((label) => label.visionLabel == visionLabel)) {
      return null;
    }
    return SubjectAssetEvidence(
      profileId: evidence.profileId,
      assetId: evidence.assetId,
      mediaId: evidence.mediaId,
      revision: evidence.revision,
      recipe: evidence.recipe,
      rootScopeKey: evidence.rootScopeKey,
      labels: evidence.labels
          .where((label) => label.visionLabel == visionLabel)
          .toList(growable: false),
      updatedAt: evidence.updatedAt,
    );
  }

  @override
  Future<void> deleteProfileEvidence({required String profileId}) async {
    _evidence.removeWhere((_, evidence) => evidence.profileId == profileId);
  }

  String _key(String profileId, String assetId, String recipe, String scope) =>
      '$profileId\u0000$assetId\u0000$recipe\u0000$scope';
}

class FakeCollectionsRepository extends Fake implements CollectionsRepository {
  final List<CollectionDecision> decisions = <CollectionDecision>[];
  final List<CollectionAsset> confirmedAssets = <CollectionAsset>[];
  final Map<String, CollectionEntity> collections =
      <String, CollectionEntity>{};
  final Map<String, CollectionMember> members = <String, CollectionMember>{};
  SubjectCollectionRule? confirmedRule;
  String? confirmedRootScopeKey;
  List<SubjectEvidenceSelection> confirmedSubjectCandidates =
      <SubjectEvidenceSelection>[];
  Map<String, String> rejectedSubjectCandidates = <String, String>{};
  final List<SubjectAssetEvidence> reconciledSubjectCandidates =
      <SubjectAssetEvidence>[];
  final List<(String, String)> removedSubjectCandidates = <(String, String)>[];
  final List<(String?, String?)> removedSubjectCandidateScopes =
      <(String?, String?)>[];

  @override
  Future<bool> hasSavedSubjectRule({
    required String profileId,
    required String visionLabel,
    List<String> directoryPaths = const <String>[],
  }) async {
    final requestedDirectories = canonicalSubjectDirectoryPaths(directoryPaths);
    return collections.values.any((collection) {
      final rule = collection.subjectRule;
      if (collection.profileId != profileId ||
          collection.kind != CollectionKind.subject ||
          rule?.visionLabel != visionLabel) {
        return false;
      }
      final savedDirectories = canonicalSubjectDirectoryPaths(
        rule!.directoryPaths,
      );
      return savedDirectories.isEmpty ||
          _sameDirectoryPaths(savedDirectories, requestedDirectories);
    });
  }

  bool _sameDirectoryPaths(List<String> first, List<String> second) =>
      first.length == second.length &&
      first.indexed.every((entry) => second[entry.$1] == entry.$2);

  @override
  Future<void> reconcileSubjectCandidatesForAsset({
    required SubjectAssetEvidence evidence,
  }) async {
    reconciledSubjectCandidates.add(evidence);
  }

  @override
  Future<void> removeSubjectCandidatesForAsset({
    required String profileId,
    required String assetId,
    String? recipe,
    String? rootScopeKey,
  }) async {
    removedSubjectCandidates.add((profileId, assetId));
    removedSubjectCandidateScopes.add((recipe, rootScopeKey));
  }

  @override
  Future<CollectionSummaryPage> pageCollections({
    required String profileId,
    String? afterCollectionId,
    CollectionKind? kind,
    String? nameQuery,
    int limit = 100,
  }) async {
    final query = nameQuery?.toLowerCase();
    final matching =
        collections.values
            .where(
              (collection) =>
                  collection.profileId == profileId &&
                  (kind == null || collection.kind == kind) &&
                  (afterCollectionId == null ||
                      collection.id.compareTo(afterCollectionId) > 0) &&
                  (query == null ||
                      collection.name.toLowerCase().contains(query)),
            )
            .toList()
          ..sort((first, second) => first.id.compareTo(second.id));
    final visible = matching.take(limit).toList(growable: false);
    return CollectionSummaryPage(
      collections: <CollectionSummary>[
        for (final collection in visible)
          CollectionSummary(
            collection: collection,
            memberCount: members.keys
                .where((key) => key.startsWith('${collection.id}\u0000'))
                .length,
            availableCount: 0,
          ),
      ],
      nextCursor: visible.isEmpty ? null : visible.last.id,
      hasMore: matching.length > visible.length,
    );
  }

  @override
  Future<CollectionEntity?> getCollection({
    required String profileId,
    required String collectionId,
  }) async {
    final collection = collections[collectionId];
    return collection?.profileId == profileId ? collection : null;
  }

  @override
  Future<CollectionMember?> getMember({
    required String profileId,
    required String collectionId,
    required String assetId,
  }) async {
    final member = members['$collectionId\u0000$assetId'];
    return member?.asset.profileId == profileId ? member : null;
  }

  @override
  Future<Set<String>> getRejectedSubjectAssetIds({
    required String profileId,
    required String collectionId,
    required Map<String, String> revisionsByAssetId,
  }) async => <String>{
    for (final decision in decisions)
      if (decision.profileId == profileId &&
          decision.kind == CollectionDecisionKind.photoRemoved &&
          decision.collectionId == collectionId &&
          decision.assetId != null &&
          decision.revision == revisionsByAssetId[decision.assetId])
        decision.assetId!,
  };

  @override
  Future<List<CollectionDecision>> getDecisions({
    required String profileId,
    CollectionDecisionKind? kind,
  }) async => decisions
      .where((decision) => kind == null || decision.kind == kind)
      .toList(growable: false);

  @override
  Future<CollectionAssetRef> ensureAsset({
    required String profileId,
    required CollectionAsset asset,
  }) async => CollectionAssetRef(
    assetId: asset.assetId ?? 'asset-${asset.mediaId}',
    profileId: profileId,
    mediaId: asset.mediaId,
    path: asset.path,
    name: asset.path.split('/').last,
    revision: asset.revision,
    type: asset.type,
    size: asset.size,
    lastModified: asset.lastModified,
    directoryId: asset.directoryId,
    tagIds: asset.tagIds,
    availability: CollectionAssetAvailability.available,
    lastObservedAt: DateTime.utc(2026),
    bookmarkData: asset.bookmarkData,
  );

  @override
  Future<void> confirmSubjectSuggestionFromEvidence({
    required String profileId,
    required String collectionId,
    required String name,
    required SubjectCollectionRule rule,
    required String recipe,
    required String rootScopeKey,
  }) async {
    confirmedRule = rule;
    confirmedRootScopeKey = rootScopeKey;
  }

  @override
  Future<void> confirmSubjectCandidates({
    required String profileId,
    required String collectionId,
    required String recipe,
    required String rootScopeKey,
    required String visionLabel,
    required List<SubjectEvidenceSelection> candidates,
  }) async {
    confirmedSubjectCandidates = List<SubjectEvidenceSelection>.of(candidates);
  }

  @override
  Future<void> rejectSubjectCandidates({
    required String profileId,
    required String collectionId,
    required String visionLabel,
    required Map<String, String> revisionsByAssetId,
  }) async {
    rejectedSubjectCandidates = Map<String, String>.of(revisionsByAssetId);
    for (final entry in revisionsByAssetId.entries) {
      decisions.add(
        CollectionDecision(
          id: 'rejected-${entry.key}-${entry.value}',
          profileId: profileId,
          collectionId: collectionId,
          assetId: entry.key,
          revision: entry.value,
          kind: CollectionDecisionKind.photoRemoved,
          reason: visionLabel,
          createdAt: DateTime.utc(2026),
        ),
      );
    }
  }

  @override
  Future<void> restoreSubjectSuggestion({
    required String profileId,
    required String visionLabel,
  }) async {
    decisions.removeWhere((decision) {
      if (decision.profileId != profileId ||
          decision.kind != CollectionDecisionKind.subjectDismissed) {
        return false;
      }
      final reason = decision.reason ?? '';
      final separator = reason.lastIndexOf('\u001f');
      final label = separator < 0 ? reason : reason.substring(separator + 1);
      return label == visionLabel;
    });
  }
}

class FakeSubjectSuggestionEngine extends Fake
    implements SubjectSuggestionEngine {
  int reconciliationCalls = 0;
  SubjectReconciliationResult nextResult = const SubjectReconciliationResult(
    processed: 0,
    failed: 0,
    nextProjectionId: null,
    hasMore: false,
  );

  @override
  Future<SubjectReconciliationResult> reconcilePage({
    required String profileId,
    required List<String> rootDirectoryIds,
    String? afterProjectionId,
    int limit = 256,
  }) async {
    reconciliationCalls++;
    return nextResult;
  }
}

class FakeAnalysisRepository extends Fake
    implements CollectionAnalysisRepository, CollectionProjectionRepository {
  final Map<String, CollectionAnalysisJob> jobs = {};
  final Map<String, CollectionProjection> projections = {};
  final Map<String, SubjectClassificationProjection> subjectProjections = {};

  @override
  Future<CollectionAnalysisJob?> getAnalysisJob({
    required String profileId,
    required String jobId,
  }) async {
    final job = jobs[jobId];
    return job?.profileId == profileId ? job : null;
  }

  @override
  Future<void> saveAnalysisJob(CollectionAnalysisJob job) async {
    jobs[job.id] = job;
  }

  @override
  Future<void> deleteAnalysisJobsByIds({
    required String profileId,
    required List<String> jobIds,
  }) async {
    for (final jobId in jobIds) {
      if (jobs[jobId]?.profileId == profileId) {
        jobs.remove(jobId);
      }
    }
  }

  @override
  Future<List<CollectionAnalysisJob>> getActiveAnalysisJobs({
    required String profileId,
  }) async => jobs.values
      .where(
        (job) =>
            job.profileId == profileId &&
            <CollectionAnalysisJobStatus>{
              CollectionAnalysisJobStatus.queued,
              CollectionAnalysisJobStatus.running,
              CollectionAnalysisJobStatus.paused,
            }.contains(job.status),
      )
      .toList(growable: false);

  @override
  Future<void> upsertProjection(CollectionProjection projection) async {
    projections[projection.id] = projection;
  }

  @override
  Future<List<CollectionProjection>> getProjectionPage({
    required String profileId,
    required CollectionProjectionKind kind,
    String? afterProjectionId,
    int limit = 256,
  }) async {
    final rows =
        projections.values
            .where(
              (projection) =>
                  projection.profileId == profileId &&
                  projection.kind == kind &&
                  (afterProjectionId == null ||
                      projection.id.compareTo(afterProjectionId) > 0),
            )
            .toList()
          ..sort((first, second) => first.id.compareTo(second.id));
    return rows.take(limit).toList(growable: false);
  }

  @override
  Future<List<CollectionProjection>> getCollectionProjectionPage({
    required String profileId,
    required String collectionId,
    required CollectionProjectionKind kind,
    String? afterProjectionId,
    int limit = 100,
  }) async {
    final rows =
        projections.values
            .where(
              (projection) =>
                  projection.profileId == profileId &&
                  projection.collectionId == collectionId &&
                  projection.kind == kind &&
                  (afterProjectionId == null ||
                      projection.id.compareTo(afterProjectionId) > 0),
            )
            .toList()
          ..sort((first, second) => first.id.compareTo(second.id));
    return rows.take(limit.clamp(1, 100)).toList(growable: false);
  }

  @override
  Future<void> deleteProjection({
    required String profileId,
    required CollectionProjectionKind kind,
    required String projectionId,
  }) async {
    projections.remove(projectionId);
  }

  @override
  Future<void> upsertSubjectProjection(
    SubjectClassificationProjection projection,
  ) async {
    subjectProjections[_subjectKey(projection)] = projection;
  }

  @override
  Future<List<SubjectClassificationProjection>> pageSubjectProjections({
    required String profileId,
    String? afterProjectionId,
    int limit = 256,
  }) async {
    final rows =
        subjectProjections.values
            .where((projection) => projection.profileId == profileId)
            .toList()
          ..sort(
            (first, second) =>
                _subjectKey(first).compareTo(_subjectKey(second)),
          );
    final filtered = rows
        .where(
          (projection) =>
              afterProjectionId == null ||
              _subjectKey(projection).compareTo(afterProjectionId) > 0,
        )
        .take(limit)
        .toList(growable: false);
    return filtered;
  }

  String _subjectKey(SubjectClassificationProjection projection) => sha256
      .convert(
        utf8.encode(
          '${projection.profileId}\u0000${projection.assetId}'
          '\u0000${projection.revision}\u0000${projection.recipe}',
        ),
      )
      .toString();
}

class FakeIssueRepository extends Fake
    implements CollectionAnalysisIssueRepository {
  final Map<String, CollectionAnalysisIssue> issues = {};

  @override
  Future<void> upsertIssue(CollectionAnalysisIssue issue) async {
    issues[issue.id] = issue;
  }

  @override
  Future<void> resolveIssue({
    required String profileId,
    required CollectionAnalysisJobKind jobKind,
    required String? assetId,
    required String? revision,
    required String stage,
  }) async {
    issues.removeWhere(
      (_, issue) =>
          issue.profileId == profileId &&
          issue.jobKind == jobKind &&
          issue.assetId == assetId &&
          issue.revision == revision &&
          issue.stage == stage,
    );
  }

  @override
  Future<CollectionAnalysisIssuePage> pageIssues({
    required String profileId,
    CollectionAnalysisJobKind? jobKind,
    String? afterIssueId,
    int limit = 100,
  }) async => const CollectionAnalysisIssuePage(
    issues: <CollectionAnalysisIssue>[],
    nextIssueId: null,
    hasMore: false,
  );

  @override
  Future<void> deleteProfileIssues({required String profileId}) async {
    issues.removeWhere((_, issue) => issue.profileId == profileId);
  }
}

class FakeAnalysisPreferencesRepository extends Fake
    implements CollectionAnalysisPreferencesRepository {
  final Map<String, CollectionAnalysisSelection> selections =
      <String, CollectionAnalysisSelection>{};

  @override
  Future<CollectionAnalysisSelection?> getSelection({
    required String profileId,
  }) async => selections[profileId];

  @override
  Future<void> saveSelection({
    required String profileId,
    required CollectionAnalysisSelection selection,
  }) async {
    selections[profileId] = selection;
  }

  @override
  Future<void> deleteProfile({required String profileId}) async {
    selections.remove(profileId);
  }
}

class FakeAnalysisCleanupRepository extends Fake
    implements CollectionAnalysisCleanupRepository {
  final List<String> clearedProfiles = <String>[];

  @override
  Future<void> clearProfile({required String profileId}) async {
    clearedProfiles.add(profileId);
  }
}

class FakeAnalysisScopeRemapper extends Fake
    implements CollectionAnalysisScopeRemapper {
  FakeAnalysisScopeRemapper({
    required this.analysis,
    required this.preferences,
  });

  final FakeAnalysisRepository analysis;
  final FakeAnalysisPreferencesRepository preferences;

  @override
  Future<void> remapDirectoryScopeIds(Map<String, String> oldToNewMap) async {
    for (final entry in analysis.jobs.entries.toList(growable: false)) {
      final job = entry.value;
      final roots =
          job.rootDirectoryIds
              .map((root) => oldToNewMap[root] ?? root)
              .toSet()
              .toList()
            ..sort();
      if (!_sameRootIds(roots, job.rootDirectoryIds)) {
        analysis.jobs[entry.key] = CollectionAnalysisJob(
          id: job.id,
          profileId: job.profileId,
          kind: job.kind,
          status: job.status,
          rootDirectoryIds: roots,
          cursor: job.cursor,
          completedCount: job.completedCount,
          scannedCount: job.scannedCount,
          reusedCount: job.reusedCount,
          failedCount: job.failedCount,
          excludedCount: job.excludedCount,
          noFaceCount: job.noFaceCount,
          lowQualityCount: job.lowQualityCount,
          retryFailed: job.retryFailed,
          errorStage: job.errorStage,
          errorMessage: job.errorMessage,
          createdAt: job.createdAt,
          updatedAt: DateTime.utc(2026),
        );
      }
    }
    for (final entry in preferences.selections.entries.toList(
      growable: false,
    )) {
      final selection = entry.value;
      final roots =
          selection.rootDirectoryIds
              .map((root) => oldToNewMap[root] ?? root)
              .toSet()
              .toList()
            ..sort();
      if (!_sameRootIds(roots, selection.rootDirectoryIds)) {
        preferences.selections[entry.key] = CollectionAnalysisSelection(
          subjectsEnabled: selection.subjectsEnabled,
          peopleEnabled: selection.peopleEnabled,
          subjectsPaused: selection.subjectsPaused,
          peoplePaused: selection.peoplePaused,
          rootDirectoryIds: roots,
        );
      }
    }
  }

  bool _sameRootIds(List<String> first, List<String> second) {
    if (first.length != second.length) {
      return false;
    }
    for (var index = 0; index < first.length; index++) {
      if (first[index] != second[index]) {
        return false;
      }
    }
    return true;
  }
}

class FakeMediaAnalysisRepository extends Fake
    implements MediaAnalysisRepository {
  String? warning;
  bool failOnce = false;
  final List<MediaAnalysisRequest> requests = <MediaAnalysisRequest>[];

  @override
  String? get storageWarning => warning;

  @override
  Future<MediaAnalysisPreparation> prepare(
    MediaAnalysisRequest request, {
    MediaAnalysisCancellation? cancellation,
    MediaAnalysisPriority priority = MediaAnalysisPriority.foreground,
  }) async {
    requests.add(request);
    if (failOnce) {
      failOnce = false;
      throw StateError('temporary source issue');
    }
    final description = MediaAnalysisDescription(
      recipe: request.recipe,
      visualDescriptors: <Uint8List>[
        Uint8List.fromList(<int>[1]),
      ],
      subjects: const <String, double>{'tree': 0.8},
    );
    return MediaAnalysisPreparation(
      request: request,
      description: description,
      metadata: MediaAnalysisFileMetadata(
        size: 100,
        lastModified: DateTime.utc(2026),
      ),
      fingerprint: 'fingerprint',
      wasCached: requests.length > 1,
    );
  }

  @override
  Future<void> retryPendingProjections() async {}
}

class FakePeopleGroupingService extends Fake implements PeopleGroupingService {
  String? capabilityError;
  Object? analyzeError;
  final List<String> analyzedAssetIds = <String>[];
  final Set<String> cachedAssetIds = <String>{};
  Completer<void>? analyzeStarted;
  Completer<void>? releaseAnalysis;
  Completer<void>? finishStarted;
  Completer<void>? releaseFinish;
  int finishCalls = 0;

  @override
  Future<String?> capabilityFailure() async => capabilityError;

  @override
  Future<void> beginJob({
    required String profileId,
    required List<String> rootDirectoryIds,
    MediaAnalysisCancellation? cancellation,
    bool Function()? isStillCurrent,
  }) async {}

  @override
  Future<PeopleGroupingOutcome> analyzeAsset({
    required String profileId,
    required LibraryCatalogAsset media,
    required CollectionAssetRef reference,
    required MediaAnalysisCancellation cancellation,
    required bool Function() isStillCurrent,
  }) async {
    analyzedAssetIds.add(reference.assetId);
    final started = analyzeStarted;
    final release = releaseAnalysis;
    if (started != null && !started.isCompleted) {
      started.complete();
    }
    if (release != null) {
      await release.future;
      if (cancellation.isCancelled || !isStillCurrent()) {
        throw const MediaAnalysisCancelledException();
      }
    }
    if (analyzeError case final error?) {
      throw error;
    }
    return PeopleGroupingOutcome(
      noFace: true,
      wasCached: cachedAssetIds.contains(reference.assetId),
    );
  }

  @override
  Future<void> finishPage({required String profileId}) async {}

  @override
  Future<void> finishJob({
    required String profileId,
    MediaAnalysisCancellation? cancellation,
    bool Function()? isStillCurrent,
  }) async {
    finishCalls++;
    final started = finishStarted;
    if (started != null && !started.isCompleted) {
      started.complete();
    }
    final release = releaseFinish;
    if (release != null) {
      await release.future;
      if (cancellation?.isCancelled == true ||
          isStillCurrent?.call() == false) {
        throw const MediaAnalysisCancelledException();
      }
    }
  }

  @override
  Future<void> clearAnalysis({required String profileId}) async {}

  @override
  Future<void> deleteProfile({required String profileId}) async {}
}
