import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:uuid/uuid.dart';

import 'package:media_fast_view/features/collections/domain/analysis/subject_directory_filter.dart';
import 'package:media_fast_view/features/collections/domain/analysis/subject_evidence.dart';
import 'package:media_fast_view/features/collections/domain/analysis/subject_evidence_index.dart';
import 'package:media_fast_view/features/collections/domain/analysis/subject_suggestion_engine.dart';
import 'package:media_fast_view/features/collections/domain/catalog/collection_asset_revision.dart';
import 'package:media_fast_view/features/collections/domain/catalog/library_media_catalog.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_analysis_records.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_entity.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_types.dart';
import 'package:media_fast_view/features/collections/domain/repositories/collection_projection_repository.dart';
import 'package:media_fast_view/features/collections/domain/repositories/collections_repository.dart';
import 'package:media_fast_view/features/media_analysis/domain/repositories/media_analysis_file_metadata_reader.dart';

/// Builds subject proposals from complete, cached Vision projections.
///
/// The per-label evidence store is the query index. Proposal refreshes and
/// confirmation therefore page only matching assets rather than materializing
/// the library or re-running native inference.
final class IndexedSubjectSuggestionEngine implements SubjectSuggestionEngine {
  IndexedSubjectSuggestionEngine({
    required CollectionProjectionRepository projections,
    required CollectionAnalysisRepository analysis,
    required CollectionsRepository collections,
    required LibraryMediaCatalog catalog,
    required SubjectEvidenceIndex evidenceIndex,
    required MediaAnalysisFileMetadataReader metadataReader,
    Uuid uuid = const Uuid(),
    DateTime Function()? clock,
  }) : _projections = projections,
       _analysis = analysis,
       _collections = collections,
       _catalog = catalog,
       _evidenceIndex = evidenceIndex,
       _metadataReader = metadataReader,
       _uuid = uuid,
       _clock = clock ?? DateTime.now;

  static const int _defaultPageLimit = 256;
  static const int _maximumSuggestionCandidatePageSize = 100;
  static const int _minimumStrongFiles = 3;
  static const double _strongConfidence = 0.50;
  static const double _possibleConfidence = 0.20;
  static const String _subjectDismissalSeparator = '\u001f';

  final CollectionProjectionRepository _projections;
  final CollectionAnalysisRepository _analysis;
  final CollectionsRepository _collections;
  final LibraryMediaCatalog _catalog;
  final SubjectEvidenceIndex _evidenceIndex;
  final MediaAnalysisFileMetadataReader _metadataReader;
  final Uuid _uuid;
  final DateTime Function() _clock;

  @override
  Future<SubjectReconciliationResult> reconcilePage({
    required String profileId,
    required List<String> rootDirectoryIds,
    String? afterProjectionId,
    int limit = _defaultPageLimit,
  }) async {
    if (limit < 1) {
      throw ArgumentError.value(limit, 'limit', 'Must be positive.');
    }
    final boundedLimit = limit.clamp(1, _defaultPageLimit);
    final rootIds = _canonicalRoots(rootDirectoryIds);
    final scopeKey = _rootScopeKey(rootIds);
    final projections = await _projections.pageSubjectProjections(
      profileId: profileId,
      afterProjectionId: afterProjectionId,
      limit: boundedLimit,
    );
    var processed = 0;
    var failed = 0;
    var nextProjectionId = afterProjectionId;
    final changedLabelKeys = <({String recipe, String label})>{};
    // One bounded bulk read for the whole page; at most 256 distinct IDs.
    // A failed bulk read fails the whole page without persisting anything.
    // Resolver throws are page-global: per-path visibility errors are
    // swallowed inside _CatalogPathAccess and surface as missing entries,
    // so a bulk throw cannot be mapped back to one offending projection.
    // The page is therefore failed as a unit (up to 256 rows) and the caller
    // retries; no partial evidence is written.
    final distinctMediaIds = <String>{
      for (final projection in projections) projection.mediaId,
    }.toList(growable: false);
    Map<String, LibraryCatalogAsset> resolved =
        const <String, LibraryCatalogAsset>{};
    var observedGeneration = _catalog.generation;
    // Once set, every remaining persist-candidate row revalidates: one bump
    // can affect any subset of rows, so the first row to observe it must not
    // consume the signal for later victims.
    var bulkMoved = false;
    if (projections.isNotEmpty) {
      try {
        resolved = await _catalog.resolveMediaIds(
          profileId: profileId,
          mediaIds: distinctMediaIds,
          rootDirectoryIds: rootIds,
        );
      } catch (_) {
        // A failed bulk read must not prune evidence: every row fails
        // without persisting anything, failing the page as a unit (see
        // above) for the caller to retry.
        for (final projection in projections) {
          nextProjectionId = _projectionCursor(projection);
          failed++;
        }
        return SubjectReconciliationResult(
          processed: processed,
          failed: failed,
          nextProjectionId: nextProjectionId,
          hasMore: projections.length == boundedLimit,
        );
      }
      // Capture the generation BEFORE the second bulk read and treat that
      // pre-call instant as observed: a mutation landing between the
      // second map's snapshot and a post-call generation read must still
      // trigger per-row revalidation below instead of being absorbed
      // into observedGeneration.
      final secondObserved = _catalog.generation;
      if (secondObserved != observedGeneration) {
        // Visibility moved during the bulk read; re-validate once so we
        // never persist evidence from a torn observation. Physical revision
        // checks below still guard each row even if it moves again.
        try {
          resolved = await _catalog.resolveMediaIds(
            profileId: profileId,
            mediaIds: distinctMediaIds,
            rootDirectoryIds: rootIds,
          );
        } catch (_) {
          for (final projection in projections) {
            nextProjectionId = _projectionCursor(projection);
            failed++;
          }
          return SubjectReconciliationResult(
            processed: processed,
            failed: failed,
            nextProjectionId: nextProjectionId,
            hasMore: projections.length == boundedLimit,
          );
        }
        // Keep the freshest map; per-row generation checks below remain
        // authoritative for mutations that land after this second read.
        observedGeneration = secondObserved;
      }
    }
    for (final projection in projections) {
      nextProjectionId = _projectionCursor(projection);
      try {
        if (projection.profileId != profileId || projection.recipe.isEmpty) {
          throw const FormatException('Projection identity is incomplete.');
        }
        var asset = resolved[projection.mediaId];
        final labels = _parseLabels(projection.payload);
        if (asset != null && asset.revision == projection.revision) {
          // Narrow the bulk-read/persist window per row (F1 option a): if
          // the catalog generation moved since the bulk read, a library
          // rescan may have deleted this row or hidden its root after the
          // bulk map was taken. Re-resolve just this row before persisting
          // so stale SubjectAssetEvidence is never written for a vanished
          // asset, and keep revalidating every remaining row once a move
          // is observed. The generation signal is best-effort (Isar watch
          // events arrive asynchronously); the fresh single-row read is
          // authoritative when it runs.
          if (_catalog.generation != observedGeneration) {
            bulkMoved = true;
          }
          if (bulkMoved) {
            try {
              final fresh = await _catalog.resolveMediaIds(
                profileId: profileId,
                mediaIds: <String>[projection.mediaId],
                rootDirectoryIds: rootIds,
              );
              asset = fresh[projection.mediaId];
            } catch (_) {
              failed++;
              continue;
            }
          }
        }
        if (asset == null ||
            asset.revision != projection.revision ||
            !await _matchesPhysicalRevision(asset)) {
          final removedLabels = await _pruneAssetEvidence(
            profileId: profileId,
            assetId: projection.assetId,
            recipe: projection.recipe,
            rootScopeKey: scopeKey,
          );
          changedLabelKeys.addAll(
            <String>{
              ...removedLabels,
              ...labels.map((label) => label.visionLabel),
            }.map((label) => (recipe: projection.recipe, label: label)),
          );
          processed++;
          continue;
        }
        final evidence = SubjectAssetEvidence(
          profileId: profileId,
          assetId: projection.assetId,
          mediaId: projection.mediaId,
          revision: projection.revision,
          recipe: projection.recipe,
          rootScopeKey: scopeKey,
          labels: labels,
          updatedAt: projection.updatedAt,
        );
        final replacedLabels = await _evidenceIndex.replaceAssetEvidence(
          evidence,
        );
        await _collections.reconcileSubjectCandidatesForAsset(
          evidence: evidence,
        );
        changedLabelKeys.addAll(
          replacedLabels.map(
            (label) => (recipe: projection.recipe, label: label),
          ),
        );
        processed++;
      } catch (_) {
        failed++;
      }
    }

    // Refresh each touched label only after all rows in this page are indexed,
    // so an old label removed from the last file can also be withdrawn.
    for (final changed in changedLabelKeys) {
      try {
        await _refreshSuggestion(
          profileId: profileId,
          recipe: changed.recipe,
          visionLabel: changed.label,
          rootScopeKey: scopeKey,
        );
      } catch (_) {
        failed++;
      }
    }
    return SubjectReconciliationResult(
      processed: processed,
      failed: failed,
      nextProjectionId: nextProjectionId,
      hasMore: projections.length == boundedLimit,
    );
  }

  @override
  Future<void> confirmSuggestion({
    required String profileId,
    required String visionLabel,
    required String recipe,
    required List<String> rootDirectoryIds,
    required String name,
    List<String> directoryPaths = const <String>[],
  }) async {
    final rootIds = _canonicalRoots(rootDirectoryIds);
    final subjectDirectoryPaths = canonicalSubjectDirectoryPaths(
      directoryPaths,
    );
    final scopeKey = _rootScopeKey(rootIds);
    final staleLabels = await _pruneStaleLabelEvidence(
      profileId: profileId,
      recipe: recipe,
      rootScopeKey: scopeKey,
      visionLabel: visionLabel,
      rootDirectoryIds: rootIds,
      directoryPaths: subjectDirectoryPaths,
    );
    for (final label in staleLabels) {
      await _refreshSuggestion(
        profileId: profileId,
        recipe: recipe,
        visionLabel: label,
        rootScopeKey: scopeKey,
      );
    }
    final tally = await _evidenceIndex.countLabel(
      profileId: profileId,
      recipe: recipe,
      rootScopeKey: scopeKey,
      visionLabel: visionLabel,
      strongConfidence: _strongConfidence,
      possibleConfidence: _possibleConfidence,
      directoryPaths: subjectDirectoryPaths,
    );
    if (tally.strongFiles < _minimumStrongFiles) {
      throw StateError('At least three strong files are required.');
    }
    await _collections.confirmSubjectSuggestionFromEvidence(
      profileId: profileId,
      collectionId: _uuid.v4(),
      name: name,
      rule: SubjectCollectionRule(
        visionLabel: visionLabel,
        strongConfidence: _strongConfidence,
        possibleConfidence: _possibleConfidence,
        minimumStrongFiles: _minimumStrongFiles,
        directoryPaths: subjectDirectoryPaths,
      ),
      recipe: recipe,
      rootScopeKey: scopeKey,
    );
  }

  @override
  Future<SubjectCollectionCandidatePage> pageCollectionCandidates({
    required String profileId,
    required String collectionId,
    required String recipe,
    required List<String> rootDirectoryIds,
    String? afterAssetId,
    int limit = 50,
  }) async {
    if (limit < 1) {
      throw ArgumentError.value(limit, 'limit', 'Must be positive.');
    }
    final boundedLimit = limit.clamp(1, 100);
    final collection = await _collections.getCollection(
      profileId: profileId,
      collectionId: collectionId,
    );
    final rule = collection?.subjectRule;
    if (collection?.kind != CollectionKind.subject || rule == null) {
      throw StateError('The requested collection is not a saved subject.');
    }
    final rootIds = _canonicalRoots(rootDirectoryIds);
    final scopeKey = _rootScopeKey(rootIds);
    final directoryPaths = canonicalSubjectDirectoryPaths(rule.directoryPaths);
    final candidates = <SubjectCollectionCandidate>[];
    var cursor = afterAssetId;
    var hasMore = false;

    while (candidates.length <= boundedLimit) {
      final page = await _evidenceIndex.pageAssetsForLabel(
        profileId: profileId,
        recipe: recipe,
        rootScopeKey: scopeKey,
        visionLabel: rule.visionLabel,
        minimumConfidence: rule.possibleConfidence,
        afterAssetId: cursor,
        limit: _defaultPageLimit,
        directoryPaths: directoryPaths,
      );
      if (page.evidence.isEmpty) {
        final nextPageCursor = page.nextAssetId;
        final canAdvance =
            page.hasMore &&
            nextPageCursor != null &&
            (cursor == null || nextPageCursor.compareTo(cursor) > 0);
        if (!canAdvance) {
          hasMore = false;
          break;
        }
        cursor = nextPageCursor;
        hasMore = true;
        continue;
      }
      final visible = await _catalog.resolveMediaIds(
        profileId: profileId,
        mediaIds: page.evidence.map((item) => item.mediaId).toSet(),
        rootDirectoryIds: rootIds,
      );
      final currentSourceByAssetId = <String, LibraryCatalogAsset>{};
      for (final evidence in page.evidence) {
        final source = visible[evidence.mediaId];
        if (source == null ||
            !isPathInCanonicalSubjectDirectoryFilter(
              source.path,
              directoryPaths,
            ) ||
            source.revision != evidence.revision ||
            !await _matchesPhysicalRevision(source)) {
          continue;
        }
        currentSourceByAssetId[evidence.assetId] = source;
      }
      final revisionByAssetId = <String, String>{
        for (final evidence in page.evidence)
          if (currentSourceByAssetId.containsKey(evidence.assetId))
            evidence.assetId: evidence.revision,
      };
      final rejected = revisionByAssetId.isEmpty
          ? const <String>{}
          : await _collections.getRejectedSubjectAssetIds(
              profileId: profileId,
              collectionId: collectionId,
              revisionsByAssetId: revisionByAssetId,
            );

      var overflow = false;
      for (final evidence in page.evidence) {
        cursor = evidence.assetId;
        final source = currentSourceByAssetId[evidence.assetId];
        if (source == null || rejected.contains(evidence.assetId)) {
          continue;
        }
        final member = await _collections.getMember(
          profileId: profileId,
          collectionId: collectionId,
          assetId: evidence.assetId,
        );
        if (member != null &&
            !member.canReviewSubjectCandidateAtRevision(evidence.revision)) {
          continue;
        }
        final label = evidence.labels.firstWhere(
          (item) => item.visionLabel == rule.visionLabel,
        );
        if (candidates.length == boundedLimit) {
          // Leave the cursor before this lookahead row so the next page sees it.
          cursor = candidates.last.assetId;
          hasMore = true;
          overflow = true;
          break;
        }
        candidates.add(
          SubjectCollectionCandidate(
            assetId: evidence.assetId,
            mediaId: source.mediaId,
            path: source.path,
            revision: evidence.revision,
            type: source.type,
            size: source.size,
            lastModified: source.lastModified,
            directoryId: source.directoryId,
            bookmarkData: source.bookmarkData,
            visionLabel: rule.visionLabel,
            recipe: recipe,
            confidence: label.confidence,
            strength: label.confidence >= rule.strongConfidence
                ? SubjectCandidateStrength.strong
                : SubjectCandidateStrength.possible,
            bestVideoTimestampMs: label.bestVideoTimestampMs,
          ),
        );
      }
      if (overflow) {
        break;
      }
      hasMore = page.hasMore;
      if (!page.hasMore || page.nextAssetId == null) {
        break;
      }
      cursor = page.nextAssetId;
    }

    return SubjectCollectionCandidatePage(
      items: List<SubjectCollectionCandidate>.unmodifiable(candidates),
      nextCursor: hasMore ? cursor : null,
      hasMore: hasMore,
    );
  }

  @override
  Future<SubjectCollectionCandidatePage> pageSuggestionCandidates({
    required String profileId,
    required String visionLabel,
    required String recipe,
    required String rootScopeKey,
    String? afterAssetId,
    int limit = 50,
    List<String> directoryPaths = const <String>[],
  }) async {
    if (limit < 1) {
      throw ArgumentError.value(limit, 'limit', 'Must be positive.');
    }
    final boundedLimit = limit.clamp(1, _maximumSuggestionCandidatePageSize);
    final subjectDirectoryPaths = canonicalSubjectDirectoryPaths(
      directoryPaths,
    );
    final evidencePage = await _evidenceIndex.pageAssetsForLabel(
      profileId: profileId,
      recipe: recipe,
      rootScopeKey: rootScopeKey,
      visionLabel: visionLabel,
      minimumConfidence: _possibleConfidence,
      afterAssetId: afterAssetId,
      limit: _defaultPageLimit,
      directoryPaths: subjectDirectoryPaths,
    );
    if (evidencePage.evidence.isEmpty) {
      final nextEvidenceCursor = evidencePage.nextAssetId;
      final hasAdvancingContinuation =
          evidencePage.hasMore &&
          nextEvidenceCursor != null &&
          (afterAssetId == null ||
              nextEvidenceCursor.compareTo(afterAssetId) > 0);
      return SubjectCollectionCandidatePage(
        items: const <SubjectCollectionCandidate>[],
        nextCursor: hasAdvancingContinuation ? nextEvidenceCursor : null,
        hasMore: hasAdvancingContinuation,
      );
    }

    // Each engine request stays bounded even if an alternate index violates
    // its page contract. Resolve against all roots currently visible to this
    // profile; the original scope is already enforced by the evidence query.
    final evidence = evidencePage.evidence
        .take(_defaultPageLimit)
        .toList(growable: false);
    final visible = await _catalog.resolveMediaIds(
      profileId: profileId,
      mediaIds: evidence.map((item) => item.mediaId).toSet(),
    );
    final candidates = <SubjectCollectionCandidate>[];
    final seenAssetIds = <String>{};
    final seenMediaIds = <String>{};
    var processedCursor = afterAssetId;
    var hasMore = false;
    String? nextCursor;
    var stoppedAtLookahead = false;

    for (final item in evidence) {
      final source = visible[item.mediaId];
      SubjectLabelEvidence? matchingLabel;
      for (final label in item.labels) {
        if (label.visionLabel == visionLabel &&
            label.confidence >= _possibleConfidence &&
            label.confidence <= 1 &&
            label.confidence.isFinite &&
            (matchingLabel == null ||
                label.confidence > matchingLabel.confidence)) {
          matchingLabel = label;
        }
      }
      if (item.profileId != profileId ||
          item.recipe != recipe ||
          item.rootScopeKey != rootScopeKey ||
          source == null ||
          source.revision != item.revision ||
          matchingLabel == null ||
          !isPathInCanonicalSubjectDirectoryFilter(
            source.path,
            subjectDirectoryPaths,
          ) ||
          !await _matchesPhysicalRevision(source)) {
        processedCursor = item.assetId;
        continue;
      }
      if (seenAssetIds.contains(item.assetId) ||
          seenMediaIds.contains(source.mediaId)) {
        processedCursor = item.assetId;
        continue;
      }
      if (candidates.length == boundedLimit) {
        // Keep the cursor before this valid lookahead row so it appears next.
        hasMore = true;
        nextCursor = processedCursor;
        stoppedAtLookahead = true;
        break;
      }

      seenAssetIds.add(item.assetId);
      seenMediaIds.add(source.mediaId);
      candidates.add(
        SubjectCollectionCandidate(
          assetId: item.assetId,
          mediaId: source.mediaId,
          path: source.path,
          revision: item.revision,
          type: source.type,
          size: source.size,
          lastModified: source.lastModified,
          directoryId: source.directoryId,
          bookmarkData: source.bookmarkData,
          visionLabel: visionLabel,
          recipe: recipe,
          confidence: matchingLabel.confidence,
          strength: matchingLabel.confidence >= _strongConfidence
              ? SubjectCandidateStrength.strong
              : SubjectCandidateStrength.possible,
          bestVideoTimestampMs: matchingLabel.bestVideoTimestampMs,
        ),
      );
      processedCursor = item.assetId;
    }

    if (!stoppedAtLookahead && evidencePage.hasMore) {
      hasMore = true;
      nextCursor = evidencePage.nextAssetId ?? processedCursor;
    }

    return SubjectCollectionCandidatePage(
      items: List<SubjectCollectionCandidate>.unmodifiable(candidates),
      nextCursor: hasMore ? nextCursor : null,
      hasMore: hasMore,
    );
  }

  @override
  Future<SubjectLabelTally> countSuggestionCandidates({
    required String profileId,
    required String visionLabel,
    required String recipe,
    required String rootScopeKey,
    List<String> directoryPaths = const <String>[],
  }) => _evidenceIndex.countLabel(
    profileId: profileId,
    recipe: recipe,
    rootScopeKey: rootScopeKey,
    visionLabel: visionLabel,
    strongConfidence: _strongConfidence,
    possibleConfidence: _possibleConfidence,
    directoryPaths: canonicalSubjectDirectoryPaths(directoryPaths),
  );

  @override
  Future<void> confirmSelectedCandidates({
    required String profileId,
    required String collectionId,
    required String recipe,
    required List<String> rootDirectoryIds,
    required List<SubjectCollectionCandidate> candidates,
  }) async {
    final selected = await _validateSelectedCandidates(
      profileId: profileId,
      collectionId: collectionId,
      recipe: recipe,
      rootDirectoryIds: rootDirectoryIds,
      candidates: candidates,
    );
    if (selected.isEmpty) {
      throw ArgumentError.value(candidates, 'candidates', 'Must not be empty.');
    }
    final rootScopeKey = _rootScopeKey(_canonicalRoots(rootDirectoryIds));
    final collection = await _requireSubjectCollection(
      profileId: profileId,
      collectionId: collectionId,
    );
    await _collections.confirmSubjectCandidates(
      profileId: profileId,
      collectionId: collectionId,
      recipe: recipe,
      rootScopeKey: rootScopeKey,
      visionLabel: collection.subjectRule!.visionLabel,
      candidates: selected,
    );
  }

  @override
  Future<void> rejectSelectedCandidates({
    required String profileId,
    required String collectionId,
    required String recipe,
    required List<String> rootDirectoryIds,
    required List<SubjectCollectionCandidate> candidates,
  }) async {
    final selected = await _validateSelectedCandidates(
      profileId: profileId,
      collectionId: collectionId,
      recipe: recipe,
      rootDirectoryIds: rootDirectoryIds,
      candidates: candidates,
    );
    if (selected.isEmpty) {
      throw ArgumentError.value(candidates, 'candidates', 'Must not be empty.');
    }
    final collection = await _requireSubjectCollection(
      profileId: profileId,
      collectionId: collectionId,
    );
    await _collections.rejectSubjectCandidates(
      profileId: profileId,
      collectionId: collectionId,
      visionLabel: collection.subjectRule!.visionLabel,
      revisionsByAssetId: <String, String>{
        for (final candidate in selected) candidate.assetId: candidate.revision,
      },
    );
  }

  Future<List<SubjectEvidenceSelection>> _validateSelectedCandidates({
    required String profileId,
    required String collectionId,
    required String recipe,
    required List<String> rootDirectoryIds,
    required List<SubjectCollectionCandidate> candidates,
  }) async {
    if (candidates.isEmpty) {
      return const <SubjectEvidenceSelection>[];
    }
    if (candidates.length > 100) {
      throw ArgumentError.value(
        candidates.length,
        'candidates',
        'Maximum is 100.',
      );
    }
    final collection = await _requireSubjectCollection(
      profileId: profileId,
      collectionId: collectionId,
    );
    final rootIds = _canonicalRoots(rootDirectoryIds);
    final scopeKey = _rootScopeKey(rootIds);
    final uniqueIds = <String>{};
    final indexed = <String, SubjectAssetEvidence>{};
    for (final candidate in candidates) {
      if (!uniqueIds.add(candidate.assetId) ||
          candidate.recipe != recipe ||
          candidate.visionLabel != collection.subjectRule!.visionLabel) {
        throw StateError(
          'Selected subject candidates do not match the saved rule.',
        );
      }
      final evidence = await _evidenceIndex.getAssetForLabel(
        profileId: profileId,
        assetId: candidate.assetId,
        recipe: recipe,
        rootScopeKey: scopeKey,
        visionLabel: collection.subjectRule!.visionLabel,
      );
      if (evidence == null || evidence.revision != candidate.revision) {
        throw StateError('A selected subject candidate is no longer current.');
      }
      indexed[candidate.assetId] = evidence;
    }
    final mediaIds = indexed.values.map((evidence) => evidence.mediaId).toSet();
    final visible = await _catalog.resolveMediaIds(
      profileId: profileId,
      mediaIds: mediaIds,
      rootDirectoryIds: rootIds,
    );
    final current = <SubjectEvidenceSelection>[];
    final directoryPaths = canonicalSubjectDirectoryPaths(
      collection.subjectRule!.directoryPaths,
    );
    for (final entry in indexed.entries) {
      final evidence = entry.value;
      final source = visible[evidence.mediaId];
      if (source == null || source.revision != evidence.revision) {
        await _pruneSelectedEvidence(
          profileId: profileId,
          evidence: evidence,
          visionLabel: collection.subjectRule!.visionLabel,
          rootScopeKey: scopeKey,
        );
        throw StateError('A selected subject candidate is no longer visible.');
      }
      if (!isPathInCanonicalSubjectDirectoryFilter(
        source.path,
        directoryPaths,
      )) {
        throw StateError(
          'A selected subject candidate is outside the saved directory filter.',
        );
      }
      if (!await _matchesPhysicalRevision(source)) {
        await _pruneSelectedEvidence(
          profileId: profileId,
          evidence: evidence,
          visionLabel: collection.subjectRule!.visionLabel,
          rootScopeKey: scopeKey,
        );
        throw StateError('A selected subject candidate is no longer visible.');
      }
      final label = evidence.labels.single;
      if (label.visionLabel != collection.subjectRule!.visionLabel ||
          label.confidence < collection.subjectRule!.possibleConfidence) {
        throw StateError(
          'A selected candidate no longer meets the saved rule.',
        );
      }
      current.add(
        SubjectEvidenceSelection(
          assetId: evidence.assetId,
          revision: evidence.revision,
          confidence: label.confidence,
          bestVideoTimestampMs: label.bestVideoTimestampMs,
        ),
      );
    }
    return List<SubjectEvidenceSelection>.unmodifiable(current);
  }

  Future<void> _pruneSelectedEvidence({
    required String profileId,
    required SubjectAssetEvidence evidence,
    required String visionLabel,
    required String rootScopeKey,
  }) async {
    final changedLabels = <String>{
      ...await _pruneAssetEvidence(
        profileId: profileId,
        assetId: evidence.assetId,
        recipe: evidence.recipe,
        rootScopeKey: rootScopeKey,
      ),
      visionLabel,
    };
    for (final label in changedLabels) {
      await _refreshSuggestion(
        profileId: profileId,
        recipe: evidence.recipe,
        visionLabel: label,
        rootScopeKey: rootScopeKey,
      );
    }
  }

  Future<Set<String>> _pruneStaleLabelEvidence({
    required String profileId,
    required String recipe,
    required String rootScopeKey,
    required String visionLabel,
    required List<String> rootDirectoryIds,
    List<String> directoryPaths = const <String>[],
  }) async {
    final changedLabels = <String>{};
    String? cursor;
    while (true) {
      final page = await _evidenceIndex.pageAssetsForLabel(
        profileId: profileId,
        recipe: recipe,
        rootScopeKey: rootScopeKey,
        visionLabel: visionLabel,
        minimumConfidence: _possibleConfidence,
        afterAssetId: cursor,
        limit: _defaultPageLimit,
        directoryPaths: directoryPaths,
      );
      if (page.evidence.isEmpty) {
        final nextPageCursor = page.nextAssetId;
        final canAdvance =
            page.hasMore &&
            nextPageCursor != null &&
            (cursor == null || nextPageCursor.compareTo(cursor) > 0);
        if (!canAdvance) {
          break;
        }
        cursor = nextPageCursor;
        continue;
      }
      final visible = await _catalog.resolveMediaIds(
        profileId: profileId,
        mediaIds: page.evidence.map((item) => item.mediaId).toSet(),
        rootDirectoryIds: rootDirectoryIds,
      );
      for (final evidence in page.evidence) {
        final source = visible[evidence.mediaId];
        if (source != null &&
            !isPathInCanonicalSubjectDirectoryFilter(
              source.path,
              directoryPaths,
            )) {
          continue;
        }
        if (source != null &&
            source.revision == evidence.revision &&
            await _matchesPhysicalRevision(source)) {
          continue;
        }
        changedLabels.addAll(
          await _pruneAssetEvidence(
            profileId: profileId,
            assetId: evidence.assetId,
            recipe: recipe,
            rootScopeKey: rootScopeKey,
          ),
        );
      }
      if (!page.hasMore || page.nextAssetId == null) {
        break;
      }
      cursor = page.nextAssetId;
    }
    return changedLabels;
  }

  Future<Set<String>> _pruneAssetEvidence({
    required String profileId,
    required String assetId,
    required String recipe,
    required String rootScopeKey,
  }) async {
    final removed = await _evidenceIndex.removeAssetEvidence(
      profileId: profileId,
      assetId: assetId,
      recipe: recipe,
      rootScopeKey: rootScopeKey,
    );
    await _collections.removeSubjectCandidatesForAsset(
      profileId: profileId,
      assetId: assetId,
      recipe: recipe,
      rootScopeKey: rootScopeKey,
    );
    return removed;
  }

  Future<bool> _matchesPhysicalRevision(LibraryCatalogAsset asset) async {
    final metadata = await _metadataReader.read(
      path: asset.path,
      bookmarkData: asset.bookmarkData,
    );
    if (metadata == null) {
      return false;
    }
    return collectionAssetRevision(
          size: metadata.size,
          lastModified: metadata.lastModified,
        ) ==
        asset.revision;
  }

  Future<CollectionEntity> _requireSubjectCollection({
    required String profileId,
    required String collectionId,
  }) async {
    final collection = await _collections.getCollection(
      profileId: profileId,
      collectionId: collectionId,
    );
    if (collection?.kind != CollectionKind.subject ||
        collection?.subjectRule == null) {
      throw StateError('The requested collection is not a saved subject.');
    }
    return collection!;
  }

  Future<void> _refreshSuggestion({
    required String profileId,
    required String recipe,
    required String visionLabel,
    required String rootScopeKey,
  }) async {
    final key = _suggestionKey(recipe, rootScopeKey, visionLabel);
    if (await _collections.hasSavedSubjectRule(
      profileId: profileId,
      visionLabel: visionLabel,
    )) {
      await _deleteSuggestion(profileId: profileId, key: key);
      return;
    }
    final tally = await _evidenceIndex.countLabel(
      profileId: profileId,
      recipe: recipe,
      rootScopeKey: rootScopeKey,
      visionLabel: visionLabel,
      strongConfidence: _strongConfidence,
      possibleConfidence: _possibleConfidence,
    );
    if (tally.strongFiles < _minimumStrongFiles) {
      await _deleteSuggestion(profileId: profileId, key: key);
      return;
    }
    final decisions = await _collections.getDecisions(
      profileId: profileId,
      kind: CollectionDecisionKind.subjectDismissed,
    );
    if (decisions.any(
      (decision) => _dismissedLabel(decision.reason ?? '') == visionLabel,
    )) {
      await _deleteSuggestion(profileId: profileId, key: key);
      return;
    }
    final now = _clock();
    final projection = CollectionProjection(
      id: key,
      profileId: profileId,
      kind: CollectionProjectionKind.subjectSuggestion,
      key: key,
      recipe: recipe,
      payload: jsonEncode(<String, Object?>{
        'visionLabel': visionLabel,
        'rootScopeKey': rootScopeKey,
        'strongFileCount': tally.strongFiles,
        'possibleFileCount': tally.possibleFiles,
      }),
      updatedAt: now,
    );
    await _analysis.upsertProjection(projection);
  }

  Future<void> _deleteSuggestion({
    required String profileId,
    required String key,
  }) async {
    String? cursor;
    var hasMore = true;
    while (hasMore) {
      final rows = await _analysis.getProjectionPage(
        profileId: profileId,
        kind: CollectionProjectionKind.subjectSuggestion,
        afterProjectionId: cursor,
        limit: _defaultPageLimit,
      );
      for (final row in rows.where((row) => row.key == key)) {
        await _analysis.deleteProjection(
          profileId: profileId,
          kind: CollectionProjectionKind.subjectSuggestion,
          projectionId: row.id,
        );
      }
      if (rows.length < _defaultPageLimit) {
        hasMore = false;
      } else {
        cursor = rows.last.id;
      }
    }
  }

  List<SubjectLabelEvidence> _parseLabels(String payload) {
    final decoded = jsonDecode(payload);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Subject projection must be a JSON object.');
    }
    final labels = <String, SubjectLabelEvidence>{};
    void mergeSubjects(Object? source, {int? timestampMs}) {
      if (source is! Map) {
        return;
      }
      for (final entry in source.entries) {
        if (entry.key is! String || entry.value is! num) {
          continue;
        }
        final label = entry.key as String;
        final confidence = (entry.value as num).toDouble();
        if (label.isEmpty ||
            !confidence.isFinite ||
            confidence < 0 ||
            confidence > 1) {
          continue;
        }
        final old = labels[label];
        if (old == null || confidence > old.confidence) {
          labels[label] = SubjectLabelEvidence(
            visionLabel: label,
            confidence: confidence,
            bestVideoTimestampMs: timestampMs,
          );
        }
      }
    }

    mergeSubjects(decoded['subjects']);
    final frames = decoded['frames'];
    if (frames is List) {
      for (final frame in frames) {
        if (frame is! Map) {
          continue;
        }
        final rawTimestamp = frame['timestampMs'];
        final timestamp = rawTimestamp is num ? rawTimestamp.toInt() : null;
        mergeSubjects(frame['subjects'], timestampMs: timestamp);
      }
    }
    return List<SubjectLabelEvidence>.unmodifiable(labels.values);
  }

  String _projectionCursor(SubjectClassificationProjection projection) =>
      _sha256(
        '${projection.profileId}\u0000${projection.assetId}'
        '\u0000${projection.revision}\u0000${projection.recipe}',
      );

  String _suggestionKey(String recipe, String scope, String label) =>
      _sha256('$recipe\u0000$scope\u0000$label');

  String _dismissedLabel(String reason) {
    final separator = reason.lastIndexOf(_subjectDismissalSeparator);
    return separator < 0 ? reason : reason.substring(separator + 1);
  }

  String _rootScopeKey(List<String> roots) =>
      roots.isEmpty ? 'all' : _sha256(roots.join('\u0000'));

  String _sha256(String value) => sha256.convert(utf8.encode(value)).toString();

  List<String> _canonicalRoots(List<String> roots) =>
      (roots.toSet().toList()..sort());
}
