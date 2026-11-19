import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import 'package:media_fast_view/features/media_analysis/data/services/media_analysis_inference_scheduler.dart';
import 'package:media_fast_view/features/media_analysis/domain/entities/media_analysis_preparation.dart'
    show MediaAnalysisCancelledException;
import 'package:media_fast_view/features/media_analysis/domain/entities/media_analysis_request.dart'
    show MediaAnalysisCancellation, MediaAnalysisPriority;
import 'package:media_fast_view/features/collections/domain/analysis/people_face_analysis.dart';
import 'package:media_fast_view/features/collections/domain/analysis/people_face_analysis_cache.dart';
import 'package:media_fast_view/features/collections/domain/analysis/people_group_review_decision_repository.dart';
import 'package:media_fast_view/features/collections/domain/analysis/people_grouping_rules.dart';
import 'package:media_fast_view/features/collections/domain/analysis/people_grouping_service.dart';
import 'package:media_fast_view/features/collections/domain/analysis/subject_directory_filter.dart';
import 'package:media_fast_view/features/collections/domain/catalog/collection_asset_revision.dart';
import 'package:media_fast_view/features/collections/domain/catalog/library_media_catalog.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_analysis_records.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_asset.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_entity.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_types.dart';
import 'package:media_fast_view/features/collections/domain/people/people_analysis_bridge.dart';
import 'package:media_fast_view/features/collections/domain/repositories/collections_repository.dart';
import 'package:media_fast_view/features/media_analysis/domain/entities/media_analysis_preparation.dart';
import 'package:media_fast_view/features/media_analysis/domain/repositories/media_analysis_file_metadata_reader.dart';

/// Resolves a private, profile- and root-scope-specific native HNSW directory.
typedef PeopleIndexDirectoryResolver =
    Future<String> Function(String profileId, String rootScopeKey);

typedef _CatalogSourceValidationKey = (
  String,
  String,
  String,
  String,
  String,
  String?,
  String,
);
typedef _CatalogMediaResolution = ({
  int generation,
  Map<String, LibraryCatalogAsset> mediaById,
});

/// Native People inference, durable face caching, and confirmed-exemplar search.
///
/// Unconfirmed detections are persisted as review anchors but are never used as
/// named-person exemplars. Each confirmed person contributes at most five
/// diverse photos to the profile-scoped native index.
final class PeopleGroupingServiceImpl implements PeopleGroupingService {
  PeopleGroupingServiceImpl({
    required PeopleAnalysisBridge bridge,
    required PeopleFaceAnalysisCache faceCache,
    required PeopleGroupReviewDecisionRepository reviewDecisions,
    required PeopleOrganizationRepository peopleRepository,
    required CollectionsRepository collectionsRepository,
    required CollectionAnalysisRepository analysisRepository,
    required LibraryMediaCatalog catalog,
    required MediaAnalysisFileMetadataReader metadataReader,
    required PeopleIndexDirectoryResolver indexDirectoryResolver,
    MediaAnalysisInferenceScheduler? scheduler,
    Uuid uuid = const Uuid(),
    DateTime Function()? clock,
  }) : _bridge = bridge,
       _faceCache = faceCache,
       _reviewDecisions = reviewDecisions,
       _peopleRepository = peopleRepository,
       _collectionsRepository = collectionsRepository,
       _analysisRepository = analysisRepository,
       _catalog = catalog,
       _metadataReader = metadataReader,
       _indexDirectoryResolver = indexDirectoryResolver,
       _scheduler = scheduler ?? MediaAnalysisInferenceScheduler.shared,
       _uuid = uuid,
       _clock = clock ?? DateTime.now;

  static const int _catalogPageSize = 256;
  static const int _descriptorPageSize = 256;
  static const int _maximumShardEntries = 50000;
  static const int _maximumQueries = 128;
  static const int _maximumNeighbors = 50;
  static const int _maximumExemplarsPerPerson = 5;
  static const int _maximumCachedFaceLookups =
      _maximumQueries * _maximumNeighbors;
  static const int _maximumRequestCacheEntries = 512;

  /// Attempts used to revalidate one suggestion page after a mid-validation
  /// catalog generation change before the page is served as settled.
  static const int _suggestionRetryAttempts = 2;

  /// Bounded rescans of one page position after a discard restores the
  /// pre-page cursor. Sustained catalog churn degrades to the settled page
  /// instead of rescanning forever: at most three fetch attempts per page
  /// position (the initial fetch plus two rescans).
  static const int _maximumPageRescans = 2;

  /// Removes the oldest entry once [cache] reached [cap].
  ///
  /// Dart maps iterate in insertion order, so dropping the first key is an
  /// oldest-first eviction shared by every bounded request cache. The cap is
  /// a caller-provided bound so request and face caches keep their own
  /// documented limits; every call site must pass its module cap
  /// ([_maximumRequestCacheEntries] or [_maximumCachedFaceLookups]), never a
  /// larger or unbounded value. Exposed for tests to pin the bound without
  /// driving full scans.
  @visibleForTesting
  static void evictOldestIfFull<K, V>(Map<K, V> cache, int cap) {
    if (cache.length >= cap) {
      cache.remove(cache.keys.first);
    }
  }

  static const int _namedIndexFormatVersion = 3;
  static const int _unnamedIndexFormatVersion = 1;
  static const double peopleGroupStrongThreshold = 0.55;
  static const double peopleGroupPossibleThreshold = 0.363;

  final PeopleAnalysisBridge _bridge;
  final PeopleFaceAnalysisCache _faceCache;
  final PeopleGroupReviewDecisionRepository _reviewDecisions;
  final PeopleOrganizationRepository _peopleRepository;
  final CollectionsRepository _collectionsRepository;
  final CollectionAnalysisRepository _analysisRepository;
  final LibraryMediaCatalog _catalog;
  final MediaAnalysisFileMetadataReader _metadataReader;
  final PeopleIndexDirectoryResolver _indexDirectoryResolver;
  final MediaAnalysisInferenceScheduler _scheduler;
  final Uuid _uuid;
  final DateTime Function() _clock;
  final Map<String, _PeopleRunState> _runs = {};
  final Map<(String, String), Future<void>> _namedIndexRefreshes = {};
  final Set<String> _clearingProfiles = <String>{};

  @override
  Future<String?> capabilityFailure() async {
    final capabilities = await _bridge.capabilities();
    if (!capabilities.supported) {
      return capabilities.unsupportedReason ??
          'Offline People analysis is unavailable on this device.';
    }
    if (capabilities.modelVersion.isEmpty || capabilities.recipe.isEmpty) {
      return 'The installed People engine did not provide a valid model recipe.';
    }
    return null;
  }

  @override
  Future<void> beginJob({
    required String profileId,
    required List<String> rootDirectoryIds,
    MediaAnalysisCancellation? cancellation,
    bool Function()? isStillCurrent,
  }) async {
    if (_clearingProfiles.contains(profileId)) {
      throw const MediaAnalysisCancelledException();
    }
    final roots = rootDirectoryIds.toSet().toList()..sort();
    final state = await _createRunState(profileId: profileId, roots: roots);
    state.cancellation = cancellation;
    state.isStillCurrent = isStillCurrent;
    _requireRunCurrent(state);
    _runs[profileId] = state;
    await _ensureNamedIndexCurrent(state);
  }

  Future<_PeopleRunState> _createRunState({
    required String profileId,
    required List<String> roots,
  }) async {
    final capabilities = await _bridge.capabilities();
    if (!capabilities.supported) {
      throw PeopleAnalysisException(
        'unsupported',
        capabilities.unsupportedReason ?? 'People analysis is unavailable.',
      );
    }
    final scopeKey = _scopeKey(roots);
    return _PeopleRunState(
      profileId: profileId,
      roots: roots,
      scopeKey: scopeKey,
      modelVersion: capabilities.modelVersion,
      recipe: capabilities.recipe,
      indexDirectory: await _indexDirectoryResolver(profileId, scopeKey),
      dismissedPairKeys: await _reviewDecisions.getDismissedPairKeys(
        profileId: profileId,
      ),
    );
  }

  @override
  Future<PeopleGroupingOutcome> analyzeAsset({
    required String profileId,
    required LibraryCatalogAsset media,
    required CollectionAssetRef reference,
    required MediaAnalysisCancellation cancellation,
    required bool Function() isStillCurrent,
  }) async {
    final state = _runs[profileId];
    if (state == null) {
      throw StateError('beginJob must be called before People analysis.');
    }
    if (cancellation.isCancelled || !isStillCurrent()) {
      throw const MediaAnalysisCancelledException();
    }
    await _ensureCurrentFileRevision(
      media,
      isStillCurrent: isStillCurrent,
      cancellation: cancellation,
    );
    final cached = await _faceCache.get(
      profileId: profileId,
      assetId: reference.assetId,
      revision: media.revision,
      modelVersion: state.modelVersion,
      recipe: state.recipe,
    );
    await _ensureCurrentFileRevision(
      media,
      isStillCurrent: isStillCurrent,
      cancellation: cancellation,
    );
    if (cached != null) {
      if (cancellation.isCancelled || !isStillCurrent()) {
        throw const MediaAnalysisCancelledException();
      }
      await _observeUnnamedAsset(
        state: state,
        media: media,
        assetId: reference.assetId,
        faces: cached.faces,
      );
      await _writeNamedSuggestions(
        state,
        media,
        cached.faces,
        isStillCurrent: isStillCurrent,
      );
      return _outcome(cached.faces, wasCached: true);
    }

    final requestId = _uuid.v4();
    final request = PeopleAnalysisRequest(
      requestId: requestId,
      profileId: profileId,
      assetId: reference.assetId,
      mediaId: media.mediaId,
      path: media.path,
      revision: media.revision,
      bookmarkData: media.bookmarkData,
    );
    final removeCancellationListener = cancellation.addListener(() {
      unawaited(_bridge.cancel(requestId));
    });
    PeopleAnalysisResult result;
    try {
      await _ensureCurrentFileRevision(
        media,
        isStillCurrent: isStillCurrent,
        cancellation: cancellation,
      );
      result = await _scheduler.run<PeopleAnalysisResult>(
        priority: () => MediaAnalysisPriority.background,
        cancellation: cancellation,
        action: () => _bridge.analyze(request),
      );
    } finally {
      removeCancellationListener();
    }
    if (cancellation.isCancelled || !isStillCurrent()) {
      throw const MediaAnalysisCancelledException();
    }
    await _ensureCurrentFileRevision(
      media,
      isStillCurrent: isStillCurrent,
      cancellation: cancellation,
    );
    if (result.requestId != requestId ||
        result.assetId != reference.assetId ||
        result.mediaId != media.mediaId ||
        result.revision != media.revision ||
        result.modelVersion != state.modelVersion ||
        result.recipe != state.recipe ||
        result.sourceWidth < 1 ||
        result.sourceHeight < 1) {
      throw const PeopleAnalysisException(
        'stale_result',
        'The native People result did not match the requested source revision.',
      );
    }
    final detectedAnchors = <FaceAnchor>[
      for (var index = 0; index < result.faces.length; index++)
        _anchorFor(
          request: request,
          media: media,
          detection: result.faces[index],
          detectionIndex: index,
          modelVersion: result.modelVersion,
        ),
    ];
    final canonicalAnchors = await _peopleRepository.reconcileFaceAnchors(
      profileId: profileId,
      assetId: reference.assetId,
      mediaId: media.mediaId,
      path: media.path,
      revision: media.revision,
      modelVersion: result.modelVersion,
      detectedAnchors: detectedAnchors,
    );
    if (canonicalAnchors.length != result.faces.length) {
      throw StateError('Face-anchor reconciliation changed detection count.');
    }
    if (cancellation.isCancelled || !isStillCurrent()) {
      throw const MediaAnalysisCancelledException();
    }
    await _ensureCurrentFileRevision(
      media,
      isStillCurrent: isStillCurrent,
      cancellation: cancellation,
    );
    final cachedFaces = <PeopleCachedFace>[
      for (var index = 0; index < result.faces.length; index++)
        PeopleCachedFace(
          anchor: canonicalAnchors[index],
          descriptor:
              _isGroupable(
                result.faces[index],
                sourceWidth: result.sourceWidth,
                sourceHeight: result.sourceHeight,
              )
              ? result.faces[index].descriptor
              : null,
          sourceWidth: result.sourceWidth,
          sourceHeight: result.sourceHeight,
        ),
    ];
    final projection = PeopleFaceAnalysisProjection(
      profileId: profileId,
      assetId: reference.assetId,
      mediaId: media.mediaId,
      path: media.path,
      directoryId: media.directoryId,
      revision: media.revision,
      modelVersion: result.modelVersion,
      recipe: result.recipe,
      sourceWidth: result.sourceWidth,
      sourceHeight: result.sourceHeight,
      faces: cachedFaces,
      updatedAt: _clock(),
    );
    await _faceCache.put(projection);
    if (cancellation.isCancelled || !isStillCurrent()) {
      throw const MediaAnalysisCancelledException();
    }
    await _observeUnnamedAsset(
      state: state,
      media: media,
      assetId: reference.assetId,
      faces: cachedFaces,
    );
    await _writeNamedSuggestions(
      state,
      media,
      cachedFaces,
      isStillCurrent: isStillCurrent,
    );
    return _outcome(cachedFaces);
  }

  Future<void> _ensureCurrentFileRevision(
    LibraryCatalogAsset media, {
    required bool Function() isStillCurrent,
    required MediaAnalysisCancellation cancellation,
  }) async {
    if (cancellation.isCancelled || !isStillCurrent()) {
      throw const MediaAnalysisCancelledException();
    }
    final metadata = await _metadataReader.read(
      path: media.path,
      bookmarkData: media.bookmarkData,
    );
    if (cancellation.isCancelled || !isStillCurrent()) {
      throw const MediaAnalysisCancelledException();
    }
    if (metadata == null) {
      throw PeopleAnalysisException(
        'source_unavailable',
        'The indexed photo is no longer available at ${media.path}.',
      );
    }
    final currentRevision = collectionAssetRevision(
      size: metadata.size,
      lastModified: metadata.lastModified,
    );
    if (currentRevision != media.revision) {
      throw PeopleAnalysisException(
        'stale_source',
        'The indexed photo changed after the library catalog was updated.',
      );
    }
  }

  Future<bool> _matchesCurrentFileRevision(LibraryCatalogAsset media) async {
    final metadata = await _metadataReader.read(
      path: media.path,
      bookmarkData: media.bookmarkData,
    );
    if (metadata == null) {
      return false;
    }
    return collectionAssetRevision(
          size: metadata.size,
          lastModified: metadata.lastModified,
        ) ==
        media.revision;
  }

  Future<_CatalogMediaResolution?> _resolveVisibleMediaIdsInBatches({
    required String profileId,
    required List<String> rootDirectoryIds,
    required Iterable<String> mediaIds,
    void Function()? checkCurrent,
  }) async {
    final uniqueMediaIds = mediaIds.toSet().toList(growable: false);
    for (var attempt = 0; attempt < 2; attempt++) {
      checkCurrent?.call();
      final generation = _catalog.generation;
      final mediaById = <String, LibraryCatalogAsset>{};
      for (
        var offset = 0;
        offset < uniqueMediaIds.length;
        offset += _catalogPageSize
      ) {
        checkCurrent?.call();
        final batch = uniqueMediaIds
            .skip(offset)
            .take(_catalogPageSize)
            .toList(growable: false);
        mediaById.addAll(
          await _catalog.resolveMediaIds(
            profileId: profileId,
            mediaIds: batch,
            rootDirectoryIds: rootDirectoryIds,
          ),
        );
      }
      checkCurrent?.call();
      if (generation == _catalog.generation) {
        return (generation: generation, mediaById: mediaById);
      }
    }
    return null;
  }

  _CatalogSourceValidationKey _sourceValidationKey({
    required String profileId,
    required String scopeKey,
    required LibraryCatalogAsset source,
  }) => (
    profileId,
    scopeKey,
    source.mediaId,
    source.path,
    source.revision,
    source.bookmarkData,
    source.directoryId,
  );

  Future<bool> _matchesCurrentFileRevisionOnce({
    required Map<_CatalogSourceValidationKey, bool> cache,
    required String profileId,
    required String scopeKey,
    required LibraryCatalogAsset source,
  }) async {
    final key = _sourceValidationKey(
      profileId: profileId,
      scopeKey: scopeKey,
      source: source,
    );
    if (cache.containsKey(key)) {
      return cache[key]!;
    }
    final matches = await _matchesCurrentFileRevision(source);
    evictOldestIfFull(cache, _maximumRequestCacheEntries);
    cache[key] = matches;
    return matches;
  }

  bool _sameCatalogSource(
    LibraryCatalogAsset expected,
    LibraryCatalogAsset current,
  ) =>
      expected.mediaId == current.mediaId &&
      expected.path == current.path &&
      expected.revision == current.revision &&
      expected.bookmarkData == current.bookmarkData &&
      expected.directoryId == current.directoryId;

  Future<bool> _isVisibleCurrentSource({
    required _PeopleRunState state,
    required LibraryCatalogAsset expected,
    required void Function() checkCurrent,
  }) async {
    final resolution = await _resolveVisibleMediaIdsInBatches(
      profileId: state.profileId,
      rootDirectoryIds: state.roots,
      mediaIds: <String>[expected.mediaId],
      checkCurrent: checkCurrent,
    );
    final current = resolution?.mediaById[expected.mediaId];
    if (resolution == null ||
        current == null ||
        !_sameCatalogSource(expected, current)) {
      return false;
    }
    final isCurrent = await _matchesCurrentFileRevision(current);
    checkCurrent();
    return isCurrent && resolution.generation == _catalog.generation;
  }

  @override
  Future<void> finishPage({required String profileId}) async {
    final state = _runs[profileId];
    if (state == null) {
      return;
    }
    await _commitPendingUnnamedAssets(state);
  }

  @override
  Future<void> finishJob({
    required String profileId,
    MediaAnalysisCancellation? cancellation,
    bool Function()? isStillCurrent,
  }) async {
    final state = _runs[profileId];
    if (state == null) {
      return;
    }
    if (cancellation != null) {
      state.cancellation = cancellation;
    }
    if (isStillCurrent != null) {
      state.isStillCurrent = isStillCurrent;
    }
    _requireRunCurrent(state);
    await _ensureNamedIndexCurrent(state);
    await _finishUnnamedAnalysis(state);
  }

  @override
  Future<void> clearAnalysis({required String profileId}) async {
    _clearingProfiles.add(profileId);
    _runs.remove(profileId);
    try {
      final refreshes = _namedIndexRefreshes.entries
          .where((entry) => entry.key.$1 == profileId)
          .map((entry) => entry.value)
          .toList(growable: false);
      await Future.wait(refreshes);
      await _removeProfileNativeIndices(profileId);
      await _faceCache.deleteProfile(profileId: profileId);
      await _deleteProfileProjections(profileId);
    } finally {
      _clearingProfiles.remove(profileId);
    }
  }

  void _requireRunCurrent(_PeopleRunState state) {
    if (_clearingProfiles.contains(state.profileId) ||
        state.cancellation?.isCancelled == true ||
        state.isStillCurrent?.call() == false) {
      throw const MediaAnalysisCancelledException();
    }
  }

  void _requireProfileAvailable(String profileId) {
    if (_clearingProfiles.contains(profileId)) {
      throw const MediaAnalysisCancelledException();
    }
  }

  @override
  Future<void> deleteProfile({required String profileId}) async {
    await clearAnalysis(profileId: profileId);
    await _reviewDecisions.deleteProfile(profileId: profileId);
  }

  @override
  Future<PeopleGroupSuggestionPage> pageSuggestions({
    required String profileId,
    required List<String> rootDirectoryIds,
    String? afterProjectionId,
    int limit = 50,
    bool strongOnly = false,
    List<String> directoryPaths = const <String>[],
  }) async {
    _requireProfileAvailable(profileId);
    if (limit < 1) {
      throw ArgumentError.value(limit, 'limit', 'Must be positive.');
    }
    final boundedLimit = limit.clamp(1, 100);
    final roots = rootDirectoryIds.toSet().toList()..sort();
    final directories = canonicalSubjectDirectoryPaths(directoryPaths);
    final scopeKey = _scopeKey(roots);
    final dismissed = await _reviewDecisions.getDismissedPairKeys(
      profileId: profileId,
    );
    _requireProfileAvailable(profileId);
    final result = <PeopleGroupSuggestion>[];
    String? cursor = afterProjectionId;
    var hasMoreRows = true;
    var hasMore = false;
    final assignmentCache = <String, FaceAssignment?>{};
    final sourceValidationCache = <_CatalogSourceValidationKey, bool>{};
    // Consecutive page restores without an intervening served page. Each
    // restore re-fetches the same page position, so the count bounds
    // rescans under sustained catalog churn; progress resets it.
    var consecutiveRestores = 0;
    while (hasMoreRows && result.length <= boundedLimit) {
      _requireProfileAvailable(profileId);
      // Snapshot the cursor before the page: every discard below restores
      // it, so the next fetch resumes from unserved rows instead of losing
      // them or pointing into discarded rows.
      final pageCursor = cursor;
      final rows = await _analysisRepository.getProjectionPage(
        profileId: profileId,
        kind: CollectionProjectionKind.faceGroupSummary,
        afterProjectionId: cursor,
        limit: 256,
      );
      _requireProfileAvailable(profileId);
      if (rows.isEmpty) {
        break;
      }
      final candidates = <(CollectionProjection, _DecodedGroupSuggestion)>[];
      for (final row in rows) {
        _requireProfileAvailable(profileId);
        cursor = row.id;
        if (row.key.startsWith('people-unnamed-index:')) {
          continue;
        }
        final decoded = _decodeSuggestion(row);
        if (decoded == null || decoded.scopeKey != scopeKey) {
          continue;
        }
        candidates.add((row, decoded));
      }
      if (candidates.isNotEmpty) {
        final mediaIds = <String>{
          for (final candidate in candidates)
            for (final face in candidate.$2.faces) face.mediaId,
        };
        var resolution = await _resolveVisibleMediaIdsInBatches(
          profileId: profileId,
          rootDirectoryIds: roots,
          mediaIds: mediaIds,
          checkCurrent: () => _requireProfileAvailable(profileId),
        );
        _requireProfileAvailable(profileId);
        if (resolution == null) {
          // The catalog generation moved twice mid-resolution, so nothing
          // on this page validated: keep the pre-page cursor and rescan
          // from unserved rows a bounded number of times, then serve what
          // settled so far.
          cursor = pageCursor;
          hasMore = false;
          if (consecutiveRestores < _maximumPageRescans) {
            consecutiveRestores++;
            continue;
          }
          break;
        }
        {
          final beforePage = result.length;
          var generationChanged = false;
          for (var attempt = 0; attempt < _suggestionRetryAttempts; attempt++) {
            // The final attempt always serves its freshly validated page: a
            // residual race can serve items revoked by a concurrent catalog
            // write, but those entries were visible when validated and the
            // review screen's refresh clears anything revoked after
            // validation, instead of producing an empty page with hasMore
            // set.
            final isFinalAttempt = attempt + 1 >= _suggestionRetryAttempts;
            if (attempt > 0) {
              sourceValidationCache.clear();
              assignmentCache.clear();
              result.removeRange(beforePage, result.length);
              resolution = await _resolveVisibleMediaIdsInBatches(
                profileId: profileId,
                rootDirectoryIds: roots,
                mediaIds: mediaIds,
                checkCurrent: () => _requireProfileAvailable(profileId),
              );
              _requireProfileAvailable(profileId);
              if (resolution == null) {
                break;
              }
            }
            final current = resolution;
            if (current == null) {
              break;
            }
            var overflow = false;
            for (final candidate in candidates) {
              _requireProfileAvailable(profileId);
              final suggestion = await _currentSuggestionWithResolution(
                profileId: profileId,
                scopeKey: scopeKey,
                projection: candidate.$1,
                decoded: candidate.$2,
                dismissedPairKeys: dismissed,
                mediaById: current.mediaById,
                sourceValidationCache: sourceValidationCache,
                assignmentCache: assignmentCache,
                directoryPaths: directories,
              );
              _requireProfileAvailable(profileId);
              if (suggestion == null ||
                  (strongOnly &&
                      suggestion.confidence !=
                          PeopleGroupSuggestionConfidence.strong)) {
                continue;
              }
              result.add(suggestion);
              if (result.length > boundedLimit) {
                hasMore = true;
                overflow = true;
                break;
              }
            }
            if (overflow) {
              _requireProfileAvailable(profileId);
              if (current.generation != _catalog.generation &&
                  !isFinalAttempt) {
                generationChanged = true;
                continue;
              }
              generationChanged = false;
              break;
            }
            _requireProfileAvailable(profileId);
            if (current.generation != _catalog.generation && !isFinalAttempt) {
              generationChanged = true;
              continue;
            }
            generationChanged = false;
            break;
          }
          if (generationChanged) {
            result.removeRange(beforePage, result.length);
            sourceValidationCache.clear();
            assignmentCache.clear();
            // The discarded attempt must not advance past unserved rows:
            // restore the pre-page cursor and drop its overflow flag, then
            // rescan boundedly or serve what settled so far.
            cursor = pageCursor;
            hasMore = false;
            if (consecutiveRestores < _maximumPageRescans) {
              consecutiveRestores++;
              continue;
            }
            break;
          }
          consecutiveRestores = 0;
          if (result.length > boundedLimit) {
            hasMoreRows = false;
          } else if (rows.length < 256) {
            hasMoreRows = false;
          } else {
            cursor = rows.last.id;
          }
          if (result.length > boundedLimit) {
            break;
          }
          continue;
        }
      }
      if (result.length > boundedLimit || rows.length < 256) {
        hasMoreRows = false;
      } else {
        consecutiveRestores = 0;
        cursor = rows.last.id;
      }
    }
    final pageItems = result.take(boundedLimit).toList(growable: false);
    return PeopleGroupSuggestionPage(
      items: List<PeopleGroupSuggestion>.unmodifiable(pageItems),
      nextCursor: hasMore && pageItems.isNotEmpty
          ? pageItems.last.projectionId
          : null,
      hasMore: hasMore,
    );
  }

  @override
  Future<PeopleNamedPersonSuggestionPage> pageNamedPersonSuggestions({
    required String profileId,
    required String personCollectionId,
    required List<String> rootDirectoryIds,
    String? afterProjectionId,
    int limit = 50,
    bool strongOnly = false,
    List<String> directoryPaths = const <String>[],
  }) async {
    _requireProfileAvailable(profileId);
    if (limit < 1) {
      throw ArgumentError.value(limit, 'limit', 'Must be positive.');
    }
    final boundedLimit = limit.clamp(1, 100);
    final person = await _collectionsRepository.getCollection(
      profileId: profileId,
      collectionId: personCollectionId,
    );
    if (person?.kind != CollectionKind.person) {
      throw StateError('The requested collection is not a person.');
    }
    final roots = rootDirectoryIds.toSet().toList()..sort();
    final directories = canonicalSubjectDirectoryPaths(directoryPaths);
    final scopeKey = _scopeKey(roots);
    final decisions = await _collectionsRepository.getDecisions(
      profileId: profileId,
      kind: CollectionDecisionKind.faceRejected,
    );
    _requireProfileAvailable(profileId);
    final rejected = <(String, String, String)>{
      for (final decision in decisions)
        if (decision.collectionId == personCollectionId &&
            decision.anchorId != null &&
            decision.revision != null)
          (decision.anchorId!, decision.collectionId!, decision.revision!),
    };
    final suggestions = <PeopleNamedPersonSuggestion>[];
    var cursor = afterProjectionId;
    var hasMore = false;
    final anchorCache = <String, FaceAnchor?>{};
    final assignmentCache = <String, FaceAssignment?>{};
    final sourceValidationCache = <_CatalogSourceValidationKey, bool>{};
    final faceProjectionCache = <String, PeopleFaceAnalysisProjection?>{};
    // Consecutive page restores without an intervening served page, mirroring
    // the unnamed pager: each restore re-fetches the same page position, so
    // the count bounds rescans under sustained catalog churn.
    var consecutiveRestores = 0;
    while (suggestions.length <= boundedLimit) {
      _requireProfileAvailable(profileId);
      final rows = await _analysisRepository.getCollectionProjectionPage(
        profileId: profileId,
        collectionId: personCollectionId,
        kind: CollectionProjectionKind.personSuggestion,
        afterProjectionId: cursor,
        limit: 100,
      );
      _requireProfileAvailable(profileId);
      if (rows.isEmpty) {
        hasMore = false;
        break;
      }
      // Snapshot the cursor before the page: every discard below restores
      // it, so the next fetch resumes from unserved rows instead of losing
      // them or pointing into discarded rows.
      final pageCursor = cursor;
      var overflow = false;
      final candidates =
          <(CollectionProjection, _DecodedNamedMatch, FaceAnchor)>[];
      for (final row in rows) {
        _requireProfileAvailable(profileId);
        cursor = row.id;
        final decoded = _decodeNamedMatch(row);
        if (decoded == null || row.collectionId != personCollectionId) {
          continue;
        }
        if (strongOnly &&
            decoded.confidence != PeopleNamedSuggestionConfidence.strong) {
          continue;
        }
        final anchor = await _anchorCacheValue(
          anchorCache,
          profileId: profileId,
          anchorId: decoded.anchorId,
        );
        _requireProfileAvailable(profileId);
        if (anchor == null ||
            anchor.assetId != decoded.assetId ||
            anchor.revision != decoded.revision ||
            rejected.contains((
              anchor.id,
              personCollectionId,
              anchor.revision,
            ))) {
          continue;
        }
        candidates.add((row, decoded, anchor));
      }
      if (candidates.isNotEmpty) {
        var resolution = await _resolveVisibleMediaIdsInBatches(
          profileId: profileId,
          rootDirectoryIds: roots,
          mediaIds: <String>{
            for (final candidate in candidates) candidate.$3.mediaId,
          },
          checkCurrent: () => _requireProfileAvailable(profileId),
        );
        _requireProfileAvailable(profileId);
        if (resolution == null) {
          // The catalog generation moved twice mid-resolution, so nothing
          // on this page validated: keep the pre-page cursor and rescan
          // from unserved rows a bounded number of times, then serve what
          // settled so far.
          cursor = pageCursor;
          hasMore = false;
          if (consecutiveRestores < _maximumPageRescans) {
            consecutiveRestores++;
            continue;
          }
          break;
        }
        {
          var pageDiscarded = false;
          for (var attempt = 0; attempt < _suggestionRetryAttempts; attempt++) {
            // The final attempt always serves its freshly validated page: a
            // residual race can serve items revoked by a concurrent catalog
            // write, but those entries were visible when validated and the
            // review screen's refresh clears anything revoked after
            // validation, instead of rescanning forever.
            final isFinalAttempt = attempt + 1 >= _suggestionRetryAttempts;
            if (attempt > 0) {
              sourceValidationCache.clear();
              assignmentCache.clear();
              resolution = await _resolveVisibleMediaIdsInBatches(
                profileId: profileId,
                rootDirectoryIds: roots,
                mediaIds: <String>{
                  for (final candidate in candidates) candidate.$3.mediaId,
                },
                checkCurrent: () => _requireProfileAvailable(profileId),
              );
              _requireProfileAvailable(profileId);
              if (resolution == null) {
                pageDiscarded = true;
                break;
              }
            }
            final current = resolution;
            if (current == null) {
              break;
            }
            final beforePage = suggestions.length;
            overflow = false;
            for (final candidate in candidates) {
              _requireProfileAvailable(profileId);
              final row = candidate.$1;
              final decoded = candidate.$2;
              final anchor = candidate.$3;
              final source = current.mediaById[anchor.mediaId];
              if (source == null || source.revision != anchor.revision) {
                continue;
              }
              if (!isPathInCanonicalSubjectDirectoryFilter(
                source.path,
                directories,
              )) {
                continue;
              }
              if (await _assignmentCacheValue(
                    assignmentCache,
                    profileId: profileId,
                    anchorId: anchor.id,
                  ) !=
                  null) {
                _requireProfileAvailable(profileId);
                continue;
              }
              _requireProfileAvailable(profileId);
              final cached = await _faceProjectionOnce(
                cache: faceProjectionCache,
                profileId: profileId,
                assetId: anchor.assetId,
                revision: anchor.revision,
                modelVersion: anchor.modelVersion,
                recipe: row.recipe,
              );
              _requireProfileAvailable(profileId);
              if (cached == null) {
                continue;
              }
              var matchesAnchor = false;
              for (final item in cached.faces) {
                if (item.anchor.id == anchor.id) {
                  matchesAnchor = true;
                  break;
                }
              }
              if (!matchesAnchor) {
                continue;
              }
              if (!await _matchesCurrentFileRevisionOnce(
                cache: sourceValidationCache,
                profileId: profileId,
                scopeKey: scopeKey,
                source: source,
              )) {
                _requireProfileAvailable(profileId);
                continue;
              }
              _requireProfileAvailable(profileId);
              if (suggestions.length == boundedLimit) {
                cursor = suggestions.last.projectionId;
                hasMore = true;
                overflow = true;
                break;
              }
              suggestions.add(
                PeopleNamedPersonSuggestion(
                  projectionId: row.id,
                  personCollectionId: personCollectionId,
                  personName: person!.name,
                  confidence: decoded.confidence,
                  similarity: decoded.similarity,
                  margin: decoded.margin,
                  face: _faceDto(
                    anchor,
                    source,
                    similarity: decoded.similarity,
                    sourceWidth: cached.sourceWidth,
                    sourceHeight: cached.sourceHeight,
                  ),
                ),
              );
            }
            if (overflow) {
              _requireProfileAvailable(profileId);
              if (current.generation != _catalog.generation &&
                  !isFinalAttempt) {
                suggestions.removeRange(beforePage, suggestions.length);
                sourceValidationCache.clear();
                assignmentCache.clear();
                pageDiscarded = true;
                continue;
              }
              pageDiscarded = false;
              break;
            }
            _requireProfileAvailable(profileId);
            if (current.generation != _catalog.generation && !isFinalAttempt) {
              suggestions.removeRange(beforePage, suggestions.length);
              sourceValidationCache.clear();
              assignmentCache.clear();
              pageDiscarded = true;
              continue;
            }
            pageDiscarded = false;
            break;
          }
          if (pageDiscarded) {
            // Never serve or advance past rows validated against a stale
            // generation: restore the pre-page cursor and drop the
            // discarded overflow flag, then rescan boundedly or serve what
            // settled so far.
            cursor = pageCursor;
            hasMore = false;
            if (consecutiveRestores < _maximumPageRescans) {
              consecutiveRestores++;
              continue;
            }
            break;
          }
          consecutiveRestores = 0;
          if (overflow) {
            break;
          }
          _requireProfileAvailable(profileId);
          hasMore = rows.length == 100;
          if (!hasMore) {
            break;
          }
          cursor = rows.last.id;
          continue;
        }
      }
      hasMore = rows.length == 100;
      if (!hasMore) {
        break;
      }
      consecutiveRestores = 0;
      cursor = rows.last.id;
    }
    return PeopleNamedPersonSuggestionPage(
      items: List<PeopleNamedPersonSuggestion>.unmodifiable(suggestions),
      nextCursor: hasMore ? cursor : null,
      hasMore: hasMore,
    );
  }

  @override
  Future<PeopleGroupSuggestionFace?> getFaceDetails({
    required String profileId,
    required String anchorId,
    required List<String> rootDirectoryIds,
    List<String> directoryPaths = const <String>[],
  }) async {
    final anchor = await _peopleRepository.getFaceAnchor(
      profileId: profileId,
      anchorId: anchorId,
    );
    if (anchor == null) {
      return null;
    }
    final visible = await _catalog.resolveMediaIds(
      profileId: profileId,
      mediaIds: <String>[anchor.mediaId],
      rootDirectoryIds: rootDirectoryIds,
    );
    final source = visible[anchor.mediaId];
    if (source == null ||
        source.revision != anchor.revision ||
        !isPathInSubjectDirectoryFilter(source.path, directoryPaths) ||
        !await _matchesCurrentFileRevision(source)) {
      return null;
    }
    final run = _runs[profileId];
    final projection = run == null
        ? null
        : await _faceCache.get(
            profileId: profileId,
            assetId: anchor.assetId,
            revision: anchor.revision,
            modelVersion: run.modelVersion,
            recipe: run.recipe,
          );
    return _faceDto(
      anchor,
      source,
      similarity: 1,
      sourceWidth: projection?.sourceWidth ?? 0,
      sourceHeight: projection?.sourceHeight ?? 0,
    );
  }

  @override
  Future<String> confirmSuggestion({
    required String profileId,
    required String suggestionId,
    required String name,
    required List<String> rootDirectoryIds,
    List<String>? selectedAnchorIds,
    List<String> directoryPaths = const <String>[],
  }) async {
    final anchors = await _anchorsForSuggestionAction(
      profileId: profileId,
      suggestionId: suggestionId,
      rootDirectoryIds: rootDirectoryIds,
      selectedAnchorIds: selectedAnchorIds,
      expectedCollectionId: null,
      directoryPaths: directoryPaths,
    );
    if (anchors.isEmpty) {
      throw StateError(
        'No current unassigned faces remain in this suggestion.',
      );
    }
    await _verifyCurrentAnchors(
      profileId: profileId,
      anchors: anchors,
      rootDirectoryIds: rootDirectoryIds,
      directoryPaths: directoryPaths,
    );
    final collectionId = _uuid.v4();
    await _peopleRepository.confirmPerson(
      profileId: profileId,
      collectionId: collectionId,
      name: name,
      anchors: anchors,
      directoryPaths: directoryPaths,
    );
    return collectionId;
  }

  @override
  Future<void> addSuggestionToPerson({
    required String profileId,
    required String suggestionId,
    required String collectionId,
    required List<String> rootDirectoryIds,
    List<String>? selectedAnchorIds,
    List<String> directoryPaths = const <String>[],
  }) async {
    final person = await _collectionsRepository.getCollection(
      profileId: profileId,
      collectionId: collectionId,
    );
    if (person?.kind != CollectionKind.person) {
      throw StateError('The destination collection is not a person.');
    }
    final anchors = await _anchorsForSuggestionAction(
      profileId: profileId,
      suggestionId: suggestionId,
      rootDirectoryIds: rootDirectoryIds,
      selectedAnchorIds: selectedAnchorIds,
      expectedCollectionId: collectionId,
      directoryPaths: directoryPaths,
    );
    if (anchors.isEmpty) {
      throw StateError(
        'No current unassigned faces remain in this suggestion.',
      );
    }
    await _verifyCurrentAnchors(
      profileId: profileId,
      anchors: anchors,
      rootDirectoryIds: rootDirectoryIds,
      directoryPaths: directoryPaths,
    );
    await _peopleRepository.confirmPerson(
      profileId: profileId,
      collectionId: collectionId,
      name: person!.name,
      anchors: anchors,
      directoryPaths: directoryPaths,
    );
  }

  @override
  Future<void> confirmNamedPersonSuggestions({
    required String profileId,
    required String personCollectionId,
    required List<String> anchorIds,
    required List<String> rootDirectoryIds,
    List<String> directoryPaths = const <String>[],
  }) async {
    final person = await _requirePerson(
      profileId: profileId,
      personCollectionId: personCollectionId,
    );
    final anchors = await _requireCurrentUnassignedAnchors(
      profileId: profileId,
      anchorIds: anchorIds,
      rootDirectoryIds: rootDirectoryIds,
      directoryPaths: directoryPaths,
    );
    await _verifyCurrentAnchors(
      profileId: profileId,
      anchors: anchors,
      rootDirectoryIds: rootDirectoryIds,
      directoryPaths: directoryPaths,
    );
    await _peopleRepository.confirmPerson(
      profileId: profileId,
      collectionId: personCollectionId,
      name: person.name,
      anchors: anchors,
      directoryPaths: directoryPaths,
    );
  }

  @override
  Future<void> rejectNamedPersonSuggestions({
    required String profileId,
    required String personCollectionId,
    required List<String> anchorIds,
    required List<String> rootDirectoryIds,
    List<String> directoryPaths = const <String>[],
  }) async {
    await _requirePerson(
      profileId: profileId,
      personCollectionId: personCollectionId,
    );
    final anchors = await _requireCurrentUnassignedAnchors(
      profileId: profileId,
      anchorIds: anchorIds,
      rootDirectoryIds: rootDirectoryIds,
      directoryPaths: directoryPaths,
    );
    await _verifyCurrentAnchors(
      profileId: profileId,
      anchors: anchors,
      rootDirectoryIds: rootDirectoryIds,
      directoryPaths: directoryPaths,
    );
    await _peopleRepository.rejectFaces(
      profileId: profileId,
      collectionId: personCollectionId,
      revisionsByAnchorId: <String, String>{
        for (final anchor in anchors) anchor.id: anchor.revision,
      },
      directoryPaths: directoryPaths,
    );
  }

  @override
  Future<void> moveFacesToPerson({
    required String profileId,
    required String sourcePersonCollectionId,
    required String targetPersonCollectionId,
    required List<String> anchorIds,
    required List<String> rootDirectoryIds,
    bool overrideDifferentPersonConflict = false,
    List<String> directoryPaths = const <String>[],
  }) async {
    if (sourcePersonCollectionId == targetPersonCollectionId) {
      throw ArgumentError('Source and destination people must differ.');
    }
    await _requirePerson(
      profileId: profileId,
      personCollectionId: sourcePersonCollectionId,
    );
    await _requirePerson(
      profileId: profileId,
      personCollectionId: targetPersonCollectionId,
    );
    if (anchorIds.isEmpty) {
      throw ArgumentError.value(anchorIds, 'anchorIds', 'Must not be empty.');
    }
    final revisionsByAnchorId = <String, String>{};
    final anchors = <FaceAnchor>[];
    for (final anchorId in anchorIds.toSet()) {
      final anchor = await _requireCurrentAnchor(
        profileId: profileId,
        anchorId: anchorId,
        rootDirectoryIds: rootDirectoryIds,
        directoryPaths: directoryPaths,
      );
      final assignment = await _peopleRepository.getFaceAssignment(
        profileId: profileId,
        anchorId: anchorId,
      );
      if (assignment?.personCollectionId != sourcePersonCollectionId) {
        throw StateError(
          'Every selected face must belong to the source person.',
        );
      }
      revisionsByAnchorId[anchorId] = anchor.revision;
      anchors.add(anchor);
    }
    await _verifyCurrentAnchors(
      profileId: profileId,
      anchors: anchors,
      rootDirectoryIds: rootDirectoryIds,
      directoryPaths: directoryPaths,
    );
    await _peopleRepository.moveFaceAnchorsToPerson(
      profileId: profileId,
      sourceCollectionId: sourcePersonCollectionId,
      targetCollectionId: targetPersonCollectionId,
      revisionsByAnchorId: revisionsByAnchorId,
      overrideDifferentPersonConflict: overrideDifferentPersonConflict,
      directoryPaths: directoryPaths,
    );
  }

  @override
  Future<String> splitPerson({
    required String profileId,
    required String sourceCollectionId,
    required String newName,
    required List<String> anchorIds,
    required List<String> rootDirectoryIds,
    List<String> directoryPaths = const <String>[],
  }) async {
    if (anchorIds.isEmpty) {
      throw ArgumentError.value(anchorIds, 'anchorIds', 'Must not be empty.');
    }
    final anchors = <FaceAnchor>[];
    for (final anchorId in anchorIds.toSet()) {
      final anchor = await _requireCurrentAnchor(
        profileId: profileId,
        anchorId: anchorId,
        rootDirectoryIds: rootDirectoryIds,
        directoryPaths: directoryPaths,
      );
      final assignment = await _peopleRepository.getFaceAssignment(
        profileId: profileId,
        anchorId: anchorId,
      );
      if (assignment?.personCollectionId != sourceCollectionId) {
        throw StateError('Every split face must belong to the source person.');
      }
      anchors.add(anchor);
    }
    await _verifyCurrentAnchors(
      profileId: profileId,
      anchors: anchors,
      rootDirectoryIds: rootDirectoryIds,
      directoryPaths: directoryPaths,
    );
    final newCollectionId = _uuid.v4();
    await _peopleRepository.splitPerson(
      profileId: profileId,
      sourceCollectionId: sourceCollectionId,
      newCollectionId: newCollectionId,
      newName: newName,
      anchorIds: anchors.map((anchor) => anchor.id).toList(growable: false),
      directoryPaths: directoryPaths,
    );
    return newCollectionId;
  }

  @override
  Future<void> dismissSuggestion({
    required String profileId,
    required String suggestionId,
    List<String> directoryPaths = const <String>[],
  }) async {
    final loaded = await _loadSuggestion(profileId, suggestionId);
    if (loaded == null) {
      return;
    }
    final directories = canonicalSubjectDirectoryPaths(directoryPaths);
    List<String> anchorIds;
    if (directories.isEmpty) {
      anchorIds = loaded.decoded.faces
          .map((face) => face.anchorId)
          .toList(growable: false);
    } else {
      final dismissed = await _reviewDecisions.getDismissedPairKeys(
        profileId: profileId,
      );
      final current = await _currentSuggestion(
        profileId: profileId,
        rootDirectoryIds: const <String>[],
        projection: loaded.projection,
        decoded: loaded.decoded,
        dismissedPairKeys: dismissed,
        directoryPaths: directories,
      );
      anchorIds =
          current?.faces.map((face) => face.anchorId).toList(growable: false) ??
          const <String>[];
    }
    if (anchorIds.length < 2) {
      return;
    }
    final pairs = <(String, String)>[
      for (var firstIndex = 0; firstIndex < anchorIds.length; firstIndex++)
        for (
          var secondIndex = firstIndex + 1;
          secondIndex < anchorIds.length;
          secondIndex++
        )
          (anchorIds[firstIndex], anchorIds[secondIndex]),
    ];
    await _reviewDecisions.dismissPairs(
      profileId: profileId,
      suggestionId: _scopedSuggestionActionId(suggestionId, directories),
      pairs: pairs,
    );
    _runs[profileId]?.dismissedPairKeys.addAll(
      pairs.map((pair) => _pairKey(pair.$1, pair.$2)),
    );
  }

  @override
  Future<void> restoreSuggestion({
    required String profileId,
    required String suggestionId,
    List<String> directoryPaths = const <String>[],
  }) async {
    final directories = canonicalSubjectDirectoryPaths(directoryPaths);
    await _reviewDecisions.restoreSuggestion(
      profileId: profileId,
      suggestionId: _scopedSuggestionActionId(suggestionId, directories),
    );
    final state = _runs[profileId];
    if (state != null) {
      state.dismissedPairKeys
        ..clear()
        ..addAll(
          await _reviewDecisions.getDismissedPairKeys(profileId: profileId),
        );
    }
  }

  Future<void> _observeUnnamedAsset({
    required _PeopleRunState state,
    required LibraryCatalogAsset media,
    required String assetId,
    required List<PeopleCachedFace> faces,
  }) async {
    _requireRunCurrent(state);
    final anchorIds =
        faces
            .where((face) => face.descriptor != null)
            .map((face) => face.anchor.id)
            .toList(growable: false)
          ..sort();
    final previous = await _readUnnamedAssetManifest(
      profileId: state.profileId,
      scopeKey: state.scopeKey,
      assetId: assetId,
    );
    _requireRunCurrent(state);
    if (previous == null) {
      final manifest = await _readManifestForKey(
        state.profileId,
        _unnamedManifestKey(state.scopeKey),
      );
      final generation = await _peopleRepository
          .getPeopleOrganizationGeneration(profileId: state.profileId);
      _requireRunCurrent(state);
      if (!_isCurrentUnnamedManifest(manifest, state, generation)) {
        state.forceUnnamedRebuild = true;
        return;
      }
      state.pendingUnnamedAssets[assetId] = _PendingUnnamedAsset(
        assetId: assetId,
        mediaId: media.mediaId,
        revision: media.revision,
      );
      return;
    }
    if (previous.mediaId != media.mediaId ||
        previous.revision != media.revision ||
        previous.directoryId != media.directoryId ||
        previous.modelVersion != state.modelVersion ||
        previous.recipe != state.recipe ||
        !_sameStrings(previous.anchorIds, anchorIds)) {
      state.forceUnnamedRebuild = true;
      state.pendingUnnamedAssets.remove(assetId);
    }
  }

  Future<void> _finishUnnamedAnalysis(_PeopleRunState state) async {
    await _commitPendingUnnamedAssets(state);
    _requireRunCurrent(state);
    final manifest = await _readManifestForKey(
      state.profileId,
      _unnamedManifestKey(state.scopeKey),
    );
    final organizationGeneration = await _peopleRepository
        .getPeopleOrganizationGeneration(profileId: state.profileId);
    if (state.forceUnnamedRebuild ||
        !_isCurrentUnnamedManifest(manifest, state, organizationGeneration) ||
        await _hasStaleUnnamedAsset(state)) {
      await _rebuildUnnamedSuggestions(state);
    }
  }

  Future<void> _commitPendingUnnamedAssets(_PeopleRunState state) async {
    _requireRunCurrent(state);
    if (state.pendingUnnamedAssets.isEmpty && !state.forceUnnamedRebuild) {
      return;
    }
    final manifest = await _readManifestForKey(
      state.profileId,
      _unnamedManifestKey(state.scopeKey),
    );
    final organizationGeneration = await _peopleRepository
        .getPeopleOrganizationGeneration(profileId: state.profileId);
    if (state.forceUnnamedRebuild ||
        !_isCurrentUnnamedManifest(manifest, state, organizationGeneration)) {
      await _rebuildUnnamedSuggestions(state);
      return;
    }
    final pending = state.pendingUnnamedAssets.values.toList()
      ..sort((first, second) => first.assetId.compareTo(second.assetId));
    if (pending.isEmpty) {
      return;
    }
    await _appendUnnamedAssets(
      state: state,
      manifest: manifest!,
      organizationGeneration: organizationGeneration,
      assets: pending,
    );
    state.pendingUnnamedAssets.clear();
  }

  Future<_UnnamedAssetInput?> _loadPendingUnnamedAsset(
    _PeopleRunState state,
    _PendingUnnamedAsset pending,
  ) async {
    _requireRunCurrent(state);
    final visible = await _catalog.resolveMediaIds(
      profileId: state.profileId,
      mediaIds: <String>[pending.mediaId],
      rootDirectoryIds: state.roots,
    );
    _requireRunCurrent(state);
    final media = visible[pending.mediaId];
    if (media == null ||
        media.revision != pending.revision ||
        !await _matchesCurrentFileRevision(media)) {
      return null;
    }
    final projection = await _faceCache.get(
      profileId: state.profileId,
      assetId: pending.assetId,
      revision: pending.revision,
      modelVersion: state.modelVersion,
      recipe: state.recipe,
    );
    _requireRunCurrent(state);
    if (projection == null) {
      return null;
    }
    return _UnnamedAssetInput(
      assetId: pending.assetId,
      media: media,
      faces: projection.faces,
    );
  }

  bool _isCurrentUnnamedManifest(
    _PeopleIndexManifest? manifest,
    _PeopleRunState state,
    int organizationGeneration,
  ) =>
      manifest != null &&
      manifest.isComplete &&
      manifest.modelVersion == state.modelVersion &&
      manifest.formatVersion == _unnamedIndexFormatVersion &&
      manifest.organizationGeneration == organizationGeneration;

  Future<bool> _hasStaleUnnamedAsset(_PeopleRunState state) async {
    _requireRunCurrent(state);
    final prefix = _unnamedAssetManifestPrefix(state.scopeKey);
    final manifest = await _readManifestForKey(
      state.profileId,
      _unnamedManifestKey(state.scopeKey),
    );
    final organizationGeneration = await _peopleRepository
        .getPeopleOrganizationGeneration(profileId: state.profileId);
    _requireRunCurrent(state);
    if (!_isCurrentUnnamedManifest(manifest, state, organizationGeneration)) {
      return true;
    }
    String? cursor;
    while (true) {
      _requireRunCurrent(state);
      final rows = await _analysisRepository.getProjectionPage(
        profileId: state.profileId,
        kind: CollectionProjectionKind.peopleIndexMetadata,
        afterProjectionId: cursor,
        limit: _descriptorPageSize,
      );
      if (rows.isEmpty) {
        return false;
      }
      final assets = <_UnnamedAssetManifest>[];
      for (final row in rows) {
        if (row.key.startsWith(prefix)) {
          final asset = _decodeUnnamedAssetManifest(row);
          if (asset == null) {
            return true;
          }
          if (asset.modelVersion != state.modelVersion ||
              asset.recipe != state.recipe ||
              asset.shardIndex < -1 ||
              asset.shardIndex >= manifest!.shardCount) {
            return true;
          }
          assets.add(asset);
        }
      }
      if (assets.isNotEmpty) {
        final visible = await _catalog.resolveMediaIds(
          profileId: state.profileId,
          mediaIds: assets.map((asset) => asset.mediaId).toSet(),
          rootDirectoryIds: state.roots,
        );
        _requireRunCurrent(state);
        for (final indexed in assets) {
          final current = visible[indexed.mediaId];
          if (current == null ||
              current.revision != indexed.revision ||
              current.directoryId != indexed.directoryId ||
              !await _matchesCurrentFileRevision(current)) {
            return true;
          }
        }
      }
      if (rows.length < _descriptorPageSize) {
        return false;
      }
      cursor = rows.last.id;
    }
  }

  Future<void> _appendUnnamedAssets({
    required _PeopleRunState state,
    required _PeopleIndexManifest manifest,
    required int organizationGeneration,
    required List<_PendingUnnamedAsset> assets,
  }) async {
    final directory = '${state.indexDirectory}/anonymous';
    var completedShardCount =
        manifest.completedShardCount ??
        (manifest.tailEntryCount == 0
            ? manifest.shardCount
            : manifest.shardCount - 1);
    var tailEntryCount = manifest.tailEntryCount ?? 0;
    var tailIndex = completedShardCount;
    final entries = <PeopleIndexEntry>[];
    var tailDirty = false;
    if (tailEntryCount > 0) {
      await _loadUnnamedTailEntries(
        state: state,
        shardIndex: tailIndex,
        entries: entries,
      );
      if (entries.length != tailEntryCount) {
        state.forceUnnamedRebuild = true;
        await _rebuildUnnamedSuggestions(state);
        return;
      }
    }
    var manifestShardCount = manifest.shardCount;
    await _writeManifest(
      state,
      key: _unnamedManifestKey(state.scopeKey),
      shardCount: manifestShardCount,
      completedShardCount: completedShardCount,
      tailEntryCount: tailEntryCount,
      isComplete: false,
      formatVersion: _unnamedIndexFormatVersion,
      organizationGeneration: organizationGeneration,
    );

    Future<void> flushTail({required bool full}) async {
      if (entries.isEmpty) {
        return;
      }
      _requireRunCurrent(state);
      final shardCountForWrite = math.max(manifestShardCount, tailIndex + 1);
      await _writeManifest(
        state,
        key: _unnamedManifestKey(state.scopeKey),
        shardCount: shardCountForWrite,
        completedShardCount: completedShardCount,
        tailEntryCount: tailEntryCount,
        isComplete: false,
        formatVersion: _unnamedIndexFormatVersion,
        organizationGeneration: organizationGeneration,
      );
      await _bridge.replaceIndexShard(
        directory: directory,
        shardId: _unnamedShardId(state.scopeKey, tailIndex),
        modelVersion: state.modelVersion,
        entries: List<PeopleIndexEntry>.unmodifiable(entries),
      );
      if (full) {
        completedShardCount++;
        tailIndex = completedShardCount;
        tailEntryCount = 0;
      } else {
        tailEntryCount = entries.length;
      }
      manifestShardCount = shardCountForWrite;
      tailDirty = false;
      entries.clear();
      _requireRunCurrent(state);
      await _writeManifest(
        state,
        key: _unnamedManifestKey(state.scopeKey),
        shardCount: manifestShardCount,
        completedShardCount: completedShardCount,
        tailEntryCount: tailEntryCount,
        isComplete: false,
        formatVersion: _unnamedIndexFormatVersion,
        organizationGeneration: organizationGeneration,
      );
    }

    for (final pending in assets) {
      _requireRunCurrent(state);
      final input = await _loadPendingUnnamedAsset(state, pending);
      if (input == null) {
        state.forceUnnamedRebuild = true;
        await _rebuildUnnamedSuggestions(state);
        return;
      }
      final groupable = <PeopleCachedFace>[];
      for (final face in input.faces) {
        if (face.descriptor == null) {
          continue;
        }
        if (await _peopleRepository.getFaceAssignment(
              profileId: state.profileId,
              anchorId: face.anchor.id,
            ) ==
            null) {
          groupable.add(face);
        }
      }
      if (groupable.length > _maximumShardEntries) {
        state.forceUnnamedRebuild = true;
        await _rebuildUnnamedSuggestions(state);
        return;
      }
      if (groupable.isEmpty) {
        await _writeUnnamedAssetManifest(
          state: state,
          input: input,
          anchorIds: const <String>[],
          shardIndex: -1,
        );
        continue;
      }
      if (entries.length + groupable.length > _maximumShardEntries) {
        await flushTail(full: true);
      }
      final assignedShard = tailIndex;
      for (final face in groupable) {
        entries.add(
          PeopleIndexEntry(
            faceId: face.anchor.id,
            descriptor: face.descriptor!,
          ),
        );
      }
      tailDirty = true;
      await _writeUnnamedAssetManifest(
        state: state,
        input: input,
        anchorIds: groupable.map((face) => face.anchor.id).toList(),
        shardIndex: assignedShard,
      );
      if (entries.length == _maximumShardEntries) {
        await flushTail(full: true);
      }
    }
    if (tailDirty) {
      await flushTail(full: false);
    }
    final finalShardCount = completedShardCount + (tailEntryCount == 0 ? 0 : 1);
    final generationAfterAppend = await _peopleRepository
        .getPeopleOrganizationGeneration(profileId: state.profileId);
    _requireRunCurrent(state);
    if (generationAfterAppend != organizationGeneration) {
      state.forceUnnamedRebuild = true;
      await _writeManifest(
        state,
        key: _unnamedManifestKey(state.scopeKey),
        shardCount: finalShardCount,
        completedShardCount: completedShardCount,
        tailEntryCount: tailEntryCount,
        isComplete: false,
        formatVersion: _unnamedIndexFormatVersion,
        organizationGeneration: organizationGeneration,
      );
      await _rebuildUnnamedSuggestions(state);
      return;
    }
    var seedBatch = <PeopleCachedFace>[];
    final consumedSeeds = <String>{};
    for (final pending in assets) {
      _requireRunCurrent(state);
      final input = await _loadPendingUnnamedAsset(state, pending);
      if (input == null) {
        state.forceUnnamedRebuild = true;
        await _rebuildUnnamedSuggestions(state);
        return;
      }
      for (final face in input.faces) {
        if (face.descriptor == null ||
            await _peopleRepository.getFaceAssignment(
                  profileId: state.profileId,
                  anchorId: face.anchor.id,
                ) !=
                null) {
          continue;
        }
        seedBatch.add(face);
        if (seedBatch.length == _maximumQueries) {
          await _processUnnamedSeedBatch(
            state: state,
            directory: directory,
            seeds: seedBatch,
            consumed: consumedSeeds,
          );
          seedBatch = <PeopleCachedFace>[];
        }
      }
    }
    if (seedBatch.isNotEmpty) {
      await _processUnnamedSeedBatch(
        state: state,
        directory: directory,
        seeds: seedBatch,
        consumed: consumedSeeds,
      );
    }
    await _writeManifest(
      state,
      key: _unnamedManifestKey(state.scopeKey),
      shardCount: finalShardCount,
      completedShardCount: completedShardCount,
      tailEntryCount: tailEntryCount,
      isComplete: true,
      formatVersion: _unnamedIndexFormatVersion,
      organizationGeneration: organizationGeneration,
    );
  }

  Future<void> _processUnnamedSeedBatch({
    required _PeopleRunState state,
    required String directory,
    required List<PeopleCachedFace> seeds,
    required Set<String> consumed,
  }) async {
    if (seeds.isEmpty) {
      return;
    }
    _requireRunCurrent(state);
    // Query and descriptor caches are intentionally scoped to this bounded
    // batch; no face vector survives into the next page.
    final faceByAnchor = <String, PeopleCachedFace?>{};
    final neighbors = await _bridge.searchIndex(
      directory: directory,
      modelVersion: state.modelVersion,
      queries: <PeopleIndexQuery>[
        for (final face in seeds)
          PeopleIndexQuery(
            queryId: face.anchor.id,
            descriptor: face.descriptor!,
          ),
      ],
      limit: _maximumNeighbors,
    );
    _requireRunCurrent(state);
    final neighborsBySeed = <String, List<PeopleIndexNeighbor>>{};
    for (final neighbor in neighbors) {
      neighborsBySeed
          .putIfAbsent(neighbor.queryId, () => <PeopleIndexNeighbor>[])
          .add(neighbor);
    }
    final anchorCache = <String, FaceAnchor?>{};
    final candidateAnchorIds = neighbors
        .where(
          (neighbor) =>
              neighbor.cosineSimilarity >= peopleGroupPossibleThreshold &&
              neighbor.cosineSimilarity.isFinite,
        )
        .map((neighbor) => neighbor.faceId)
        .toSet();
    for (final anchorId in candidateAnchorIds) {
      _requireRunCurrent(state);
      await _anchorCacheValue(
        anchorCache,
        profileId: state.profileId,
        anchorId: anchorId,
      );
    }
    final resolution = await _resolveVisibleMediaIdsInBatches(
      profileId: state.profileId,
      rootDirectoryIds: state.roots,
      mediaIds: anchorCache.values.whereType<FaceAnchor>().map(
        (anchor) => anchor.mediaId,
      ),
      checkCurrent: () => _requireRunCurrent(state),
    );
    if (resolution == null) {
      return;
    }
    final anchorsByMediaId = <String, List<FaceAnchor>>{};
    for (final anchor in anchorCache.values.whereType<FaceAnchor>()) {
      anchorsByMediaId
          .putIfAbsent(anchor.mediaId, () => <FaceAnchor>[])
          .add(anchor);
    }
    final sourceValidationCache = <_CatalogSourceValidationKey, bool>{};
    final validatedSourceByMediaId = <String, LibraryCatalogAsset>{};
    for (final entry in anchorsByMediaId.entries) {
      _requireRunCurrent(state);
      final source = resolution.mediaById[entry.key];
      if (source == null ||
          !entry.value.any((anchor) => anchor.revision == source.revision)) {
        continue;
      }
      if (await _matchesCurrentFileRevisionOnce(
        cache: sourceValidationCache,
        profileId: state.profileId,
        scopeKey: state.scopeKey,
        source: source,
      )) {
        validatedSourceByMediaId[entry.key] = source;
      }
    }
    _requireRunCurrent(state);
    if (resolution.generation != _catalog.generation) {
      return;
    }
    final assignmentCache = <String, FaceAssignment?>{};
    for (final seed in seeds) {
      _requireRunCurrent(state);
      final seedId = seed.anchor.id;
      if (consumed.contains(seedId) ||
          await _assignmentCacheValue(
                assignmentCache,
                profileId: state.profileId,
                anchorId: seedId,
              ) !=
              null) {
        continue;
      }
      final candidateRows =
          (neighborsBySeed[seedId] ?? <PeopleIndexNeighbor>[])
              .where(
                (neighbor) =>
                    neighbor.faceId != seedId &&
                    neighbor.cosineSimilarity >= peopleGroupPossibleThreshold &&
                    neighbor.cosineSimilarity.isFinite,
              )
              .toList()
            ..sort(
              (first, second) =>
                  second.cosineSimilarity.compareTo(first.cosineSimilarity),
            );
      final group = <_StoredGroupFace>[
        _StoredGroupFace.fromCachedFace(seed, similarity: 1),
      ];
      final representativeDescriptors = <Float32List>[seed.descriptor!];
      final includedMedia = <String>{seed.anchor.mediaId};
      var groupIsStrong = true;
      for (final neighbor in candidateRows) {
        final anchorId = neighbor.faceId;
        if (consumed.contains(anchorId) ||
            _isDismissedPair(state, seedId, anchorId)) {
          continue;
        }
        final anchor = anchorCache[anchorId];
        if (anchor == null ||
            anchor.modelVersion != state.modelVersion ||
            anchor.revision.isEmpty ||
            includedMedia.contains(anchor.mediaId)) {
          continue;
        }
        final source = validatedSourceByMediaId[anchor.mediaId];
        if (source == null || source.revision != anchor.revision) {
          continue;
        }
        final cachedFace = await _cachedFaceForAnchor(
          state: state,
          anchor: anchor,
          source: source,
          cache: faceByAnchor,
        );
        final descriptor = cachedFace?.descriptor;
        if (cachedFace == null || descriptor == null) {
          continue;
        }
        final representativeScores = representativeDescriptors
            .map(
              (representative) => cosineSimilarity(representative, descriptor),
            )
            .toList(growable: false);
        if (representativeScores.any(
          (similarity) => similarity < peopleGroupPossibleThreshold,
        )) {
          continue;
        }
        if (representativeScores.any(
          (similarity) => similarity < peopleGroupStrongThreshold,
        )) {
          groupIsStrong = false;
        }
        if (await _assignmentCacheValue(
              assignmentCache,
              profileId: state.profileId,
              anchorId: anchorId,
            ) !=
            null) {
          continue;
        }
        includedMedia.add(anchor.mediaId);
        group.add(
          _StoredGroupFace.fromCachedFace(
            cachedFace,
            similarity: neighbor.cosineSimilarity,
          ),
        );
        if (representativeDescriptors.length < _maximumExemplarsPerPerson &&
            representativeDescriptors.every(
              (representative) =>
                  cosineSimilarity(representative, descriptor) < 0.9999,
            )) {
          representativeDescriptors.add(descriptor);
        }
        if (group.length >= _maximumNeighbors) {
          break;
        }
      }
      if (includedMedia.length < 2) {
        continue;
      }
      _requireRunCurrent(state);
      final wasWritten = await _writeUnnamedSuggestion(
        state,
        group,
        confidence: groupIsStrong
            ? PeopleGroupSuggestionConfidence.strong
            : PeopleGroupSuggestionConfidence.possible,
      );
      if (wasWritten) {
        consumed.addAll(group.map((face) => face.anchorId));
      }
    }
  }

  Future<void> _loadUnnamedTailEntries({
    required _PeopleRunState state,
    required int shardIndex,
    required List<PeopleIndexEntry> entries,
  }) async {
    final prefix = _unnamedShardAssetPrefix(state.scopeKey, shardIndex);
    String? cursor = prefix.substring(0, prefix.length - 1);
    while (true) {
      _requireRunCurrent(state);
      final rows = await _analysisRepository.getProjectionPage(
        profileId: state.profileId,
        kind: CollectionProjectionKind.peopleIndexMetadata,
        afterProjectionId: cursor,
        limit: _descriptorPageSize,
      );
      if (rows.isEmpty) {
        return;
      }
      var passedPrefix = false;
      for (final row in rows) {
        if (!row.id.startsWith(prefix)) {
          passedPrefix = true;
          break;
        }
        cursor = row.id;
        final asset = _decodeUnnamedAssetManifest(row);
        if (asset == null) {
          continue;
        }
        final cached = await _faceCache.get(
          profileId: state.profileId,
          assetId: asset.assetId,
          revision: asset.revision,
          modelVersion: state.modelVersion,
          recipe: state.recipe,
        );
        if (cached == null ||
            !_sameStrings(
              cached.faces
                  .where((face) => face.descriptor != null)
                  .map((face) => face.anchor.id)
                  .toList()
                ..sort(),
              asset.anchorIds,
            )) {
          state.forceUnnamedRebuild = true;
          return;
        }
        entries.addAll(
          cached.faces
              .where((face) => face.descriptor != null)
              .map(
                (face) => PeopleIndexEntry(
                  faceId: face.anchor.id,
                  descriptor: face.descriptor!,
                ),
              ),
        );
      }
      if (passedPrefix || rows.length < _descriptorPageSize) {
        return;
      }
    }
  }

  Future<void> _writeUnnamedAssetManifest({
    required _PeopleRunState state,
    required _UnnamedAssetInput input,
    required List<String> anchorIds,
    required int shardIndex,
  }) async {
    _requireRunCurrent(state);
    final key = _unnamedAssetManifestKey(state.scopeKey, input.assetId);
    final existing = await _readUnnamedAssetManifest(
      profileId: state.profileId,
      scopeKey: state.scopeKey,
      assetId: input.assetId,
    );
    final payload = jsonEncode(<String, Object?>{
      'assetId': input.assetId,
      'mediaId': input.media.mediaId,
      'revision': input.media.revision,
      'directoryId': input.media.directoryId,
      'modelVersion': state.modelVersion,
      'recipe': state.recipe,
      'anchorIds': anchorIds,
      'shardIndex': shardIndex,
    });
    await _analysisRepository.upsertProjection(
      CollectionProjection(
        id: key,
        profileId: state.profileId,
        kind: CollectionProjectionKind.peopleIndexMetadata,
        key: key,
        recipe: state.modelVersion,
        payload: payload,
        assetId: input.assetId,
        mediaId: input.media.mediaId,
        revision: input.media.revision,
        updatedAt: _clock(),
      ),
    );
    final oldShardIndex = existing?.shardIndex;
    if (oldShardIndex != null &&
        oldShardIndex >= 0 &&
        oldShardIndex != shardIndex) {
      await _analysisRepository.deleteProjection(
        profileId: state.profileId,
        kind: CollectionProjectionKind.peopleIndexMetadata,
        projectionId: _unnamedShardAssetKey(
          state.scopeKey,
          oldShardIndex,
          input.assetId,
        ),
      );
    }
    if (shardIndex >= 0) {
      final shardKey = _unnamedShardAssetKey(
        state.scopeKey,
        shardIndex,
        input.assetId,
      );
      await _analysisRepository.upsertProjection(
        CollectionProjection(
          id: shardKey,
          profileId: state.profileId,
          kind: CollectionProjectionKind.peopleIndexMetadata,
          key: shardKey,
          recipe: state.modelVersion,
          payload: payload,
          assetId: input.assetId,
          mediaId: input.media.mediaId,
          revision: input.media.revision,
          updatedAt: _clock(),
        ),
      );
    }
  }

  Future<_UnnamedAssetManifest?> _readUnnamedAssetManifest({
    required String profileId,
    required String scopeKey,
    required String assetId,
  }) async {
    final key = _unnamedAssetManifestKey(scopeKey, assetId);
    final rows = await _analysisRepository.getProjectionPage(
      profileId: profileId,
      kind: CollectionProjectionKind.peopleIndexMetadata,
      afterProjectionId: key.substring(0, key.length - 1),
      limit: 8,
    );
    for (final row in rows) {
      if (row.id == key) {
        return _decodeUnnamedAssetManifest(row);
      }
      if (row.id.compareTo(key) > 0) {
        break;
      }
    }
    return null;
  }

  _UnnamedAssetManifest? _decodeUnnamedAssetManifest(CollectionProjection row) {
    try {
      final payload = jsonDecode(row.payload);
      if (payload is! Map<String, dynamic> ||
          payload['assetId'] is! String ||
          payload['mediaId'] is! String ||
          payload['revision'] is! String ||
          payload['directoryId'] is! String ||
          payload['modelVersion'] is! String ||
          payload['recipe'] is! String ||
          payload['anchorIds'] is! List ||
          payload['shardIndex'] is! num) {
        return null;
      }
      return _UnnamedAssetManifest(
        assetId: payload['assetId'] as String,
        mediaId: payload['mediaId'] as String,
        revision: payload['revision'] as String,
        directoryId: payload['directoryId'] as String,
        modelVersion: payload['modelVersion'] as String,
        recipe: payload['recipe'] as String,
        anchorIds: (payload['anchorIds'] as List).whereType<String>().toList(),
        shardIndex: (payload['shardIndex'] as num).toInt(),
      );
    } on Object {
      return null;
    }
  }

  bool _sameStrings(List<String> first, List<String> second) {
    if (first.length != second.length) {
      return false;
    }
    final sortedFirst = List<String>.of(first)..sort();
    final sortedSecond = List<String>.of(second)..sort();
    for (var index = 0; index < sortedFirst.length; index++) {
      if (sortedFirst[index] != sortedSecond[index]) {
        return false;
      }
    }
    return true;
  }

  Future<void> _rebuildUnnamedSuggestions(_PeopleRunState state) async {
    final directory = '${state.indexDirectory}/anonymous';
    final manifestKey = _unnamedManifestKey(state.scopeKey);
    final previous = await _readManifestForKey(state.profileId, manifestKey);
    final organizationGeneration = await _peopleRepository
        .getPeopleOrganizationGeneration(profileId: state.profileId);
    await _writeManifest(
      state,
      key: manifestKey,
      shardCount: previous?.shardCount ?? 0,
      isComplete: false,
      formatVersion: _unnamedIndexFormatVersion,
      organizationGeneration: organizationGeneration,
      completedShardCount: 0,
      tailEntryCount: 0,
    );
    for (var index = 0; index < (previous?.shardCount ?? 0); index++) {
      _requireRunCurrent(state);
      await _bridge.removeIndexShard(
        directory: directory,
        shardId: _unnamedShardId(state.scopeKey, index),
      );
    }
    await _deleteUnnamedAssetManifests(state);
    await _deleteUnnamedProjections(state);
    final directories = await _visibleDirectoryIds(state);
    final shardEntries = <PeopleIndexEntry>[];
    var shardCount = 0;
    var lastShardEntryCount = 0;

    Future<void> flushShard() async {
      if (shardEntries.isEmpty) {
        return;
      }
      _requireRunCurrent(state);
      await _bridge.replaceIndexShard(
        directory: directory,
        shardId: _unnamedShardId(state.scopeKey, shardCount),
        modelVersion: state.modelVersion,
        entries: List<PeopleIndexEntry>.unmodifiable(shardEntries),
      );
      lastShardEntryCount = shardEntries.length;
      shardEntries.clear();
      shardCount++;
      _requireRunCurrent(state);
    }

    for (final directoryId in directories.toList()..sort()) {
      _requireRunCurrent(state);
      String? cursor;
      while (true) {
        _requireRunCurrent(state);
        final eligible = await _eligibleDirectoryPage(
          state: state,
          directoryId: directoryId,
          afterAssetId: cursor,
        );
        final facesByAssetId = <String, List<PeopleCachedFace>>{};
        for (final face in eligible.faces) {
          facesByAssetId
              .putIfAbsent(face.anchor.assetId, () => <PeopleCachedFace>[])
              .add(face);
        }
        if (facesByAssetId.isNotEmpty) {
          final mediaById = await _catalog.resolveMediaIds(
            profileId: state.profileId,
            mediaIds: facesByAssetId.values
                .expand((faces) => faces)
                .map((face) => face.anchor.mediaId)
                .toSet(),
            rootDirectoryIds: state.roots,
          );
          _requireRunCurrent(state);
          final assets = facesByAssetId.entries.toList()
            ..sort((first, second) => first.key.compareTo(second.key));
          for (final entry in assets) {
            final faces = entry.value;
            if (faces.length > _maximumShardEntries) {
              throw StateError(
                'One photo exceeded the native descriptor shard capacity.',
              );
            }
            final source = mediaById[faces.first.anchor.mediaId];
            if (source == null) {
              continue;
            }
            if (shardEntries.length + faces.length > _maximumShardEntries) {
              await flushShard();
            }
            final shardIndex = shardCount;
            for (final face in faces) {
              shardEntries.add(
                PeopleIndexEntry(
                  faceId: face.anchor.id,
                  descriptor: face.descriptor!,
                ),
              );
            }
            await _writeUnnamedAssetManifest(
              state: state,
              input: _UnnamedAssetInput(
                assetId: entry.key,
                media: source,
                faces: faces,
              ),
              anchorIds: faces.map((face) => face.anchor.id).toList(),
              shardIndex: shardIndex,
            );
            if (shardEntries.length == _maximumShardEntries) {
              await flushShard();
            }
          }
        }
        if (!eligible.hasMore || eligible.nextAssetId == null) {
          break;
        }
        cursor = eligible.nextAssetId;
      }
    }
    _requireRunCurrent(state);
    await flushShard();
    for (final pending in state.pendingUnnamedAssets.values) {
      _requireRunCurrent(state);
      final input = await _loadPendingUnnamedAsset(state, pending);
      if (input == null) {
        continue;
      }
      if (await _readUnnamedAssetManifest(
            profileId: state.profileId,
            scopeKey: state.scopeKey,
            assetId: input.assetId,
          ) ==
          null) {
        await _writeUnnamedAssetManifest(
          state: state,
          input: input,
          anchorIds: const <String>[],
          shardIndex: -1,
        );
      }
    }
    for (var index = shardCount; index < (previous?.shardCount ?? 0); index++) {
      _requireRunCurrent(state);
      await _bridge.removeIndexShard(
        directory: directory,
        shardId: _unnamedShardId(state.scopeKey, index),
      );
    }
    final consumed = <String>{};
    for (final directoryId in directories.toList()..sort()) {
      _requireRunCurrent(state);
      String? cursor;
      while (true) {
        _requireRunCurrent(state);
        final eligible = await _eligibleDirectoryPage(
          state: state,
          directoryId: directoryId,
          afterAssetId: cursor,
        );
        for (
          var offset = 0;
          offset < eligible.faces.length;
          offset += _maximumQueries
        ) {
          final seeds = eligible.faces
              .skip(offset)
              .take(_maximumQueries)
              .where((face) => !consumed.contains(face.anchor.id))
              .toList(growable: false);
          if (seeds.isEmpty) {
            continue;
          }
          await _processUnnamedSeedBatch(
            state: state,
            directory: directory,
            seeds: seeds,
            consumed: consumed,
          );
        }
        if (!eligible.hasMore || eligible.nextAssetId == null) {
          break;
        }
        cursor = eligible.nextAssetId;
      }
    }
    _requireRunCurrent(state);
    final generationAfterBuild = await _peopleRepository
        .getPeopleOrganizationGeneration(profileId: state.profileId);
    _requireRunCurrent(state);
    if (generationAfterBuild != organizationGeneration) {
      state.forceUnnamedRebuild = true;
      await _writeManifest(
        state,
        key: manifestKey,
        shardCount: shardCount,
        isComplete: false,
        formatVersion: _unnamedIndexFormatVersion,
        organizationGeneration: organizationGeneration,
      );
      await _rebuildUnnamedSuggestions(state);
      return;
    }
    state.pendingUnnamedAssets.clear();
    state.forceUnnamedRebuild = false;
    await _writeManifest(
      state,
      key: manifestKey,
      shardCount: shardCount,
      isComplete: true,
      formatVersion: _unnamedIndexFormatVersion,
      organizationGeneration: organizationGeneration,
      completedShardCount: lastShardEntryCount == _maximumShardEntries
          ? shardCount
          : shardCount - (lastShardEntryCount > 0 ? 1 : 0),
      tailEntryCount: lastShardEntryCount == _maximumShardEntries
          ? 0
          : lastShardEntryCount,
    );
  }

  Future<_EligibleFacePage> _eligibleDirectoryPage({
    required _PeopleRunState state,
    required String directoryId,
    String? afterAssetId,
  }) async {
    _requireRunCurrent(state);
    final page = await _faceCache.pageDirectoryDescriptors(
      profileId: state.profileId,
      directoryId: directoryId,
      modelVersion: state.modelVersion,
      recipe: state.recipe,
      afterAssetId: afterAssetId,
      limit: _descriptorPageSize,
    );
    _requireRunCurrent(state);
    final mediaIds = page.faces.map((face) => face.anchor.mediaId).toSet();
    final visible = await _catalog.resolveMediaIds(
      profileId: state.profileId,
      mediaIds: mediaIds,
      rootDirectoryIds: state.roots,
    );
    _requireRunCurrent(state);
    final eligible = <PeopleCachedFace>[];
    final currentRevisionByMediaId = <String, bool?>{};
    for (final face in page.faces) {
      _requireRunCurrent(state);
      final anchor = face.anchor;
      final source = visible[anchor.mediaId];
      if (face.descriptor == null ||
          anchor.modelVersion != state.modelVersion ||
          source == null ||
          source.revision != anchor.revision) {
        continue;
      }
      final isCurrentOnDisk =
          currentRevisionByMediaId[anchor.mediaId] ??
          await _matchesCurrentFileRevision(source);
      currentRevisionByMediaId[anchor.mediaId] = isCurrentOnDisk;
      if (!isCurrentOnDisk) {
        continue;
      }
      if (await _peopleRepository.getFaceAssignment(
            profileId: state.profileId,
            anchorId: anchor.id,
          ) !=
          null) {
        continue;
      }
      eligible.add(face);
    }
    eligible.sort(
      (first, second) => first.anchor.id.compareTo(second.anchor.id),
    );
    return _EligibleFacePage(
      faces: eligible,
      nextAssetId: page.nextAssetId,
      hasMore: page.hasMore,
    );
  }

  Future<bool> _writeUnnamedSuggestion(
    _PeopleRunState state,
    List<_StoredGroupFace> faces, {
    required PeopleGroupSuggestionConfidence confidence,
  }) async {
    _requireRunCurrent(state);
    final resolution = await _resolveVisibleMediaIdsInBatches(
      profileId: state.profileId,
      rootDirectoryIds: state.roots,
      mediaIds: faces.map((face) => face.mediaId),
      checkCurrent: () => _requireRunCurrent(state),
    );
    if (resolution == null) {
      return false;
    }
    final sourceValidationCache = <_CatalogSourceValidationKey, bool>{};
    final currentSourceByMediaId = <String, LibraryCatalogAsset>{};
    for (final mediaId in faces.map((face) => face.mediaId).toSet()) {
      _requireRunCurrent(state);
      final source = resolution.mediaById[mediaId];
      if (source == null) {
        return false;
      }
      final expectedFaces = faces.where((face) => face.mediaId == mediaId);
      if (!expectedFaces.every(
        (face) => face.revision == source.revision && face.path == source.path,
      )) {
        return false;
      }
      if (!await _matchesCurrentFileRevisionOnce(
        cache: sourceValidationCache,
        profileId: state.profileId,
        scopeKey: state.scopeKey,
        source: source,
      )) {
        return false;
      }
      currentSourceByMediaId[mediaId] = source;
    }
    _requireRunCurrent(state);
    if (resolution.generation != _catalog.generation ||
        currentSourceByMediaId.length !=
            faces.map((face) => face.mediaId).toSet().length) {
      return false;
    }
    final seedAnchorId = faces.first.anchorId;
    final projectionId = _sha256('${state.scopeKey}\u0000$seedAnchorId');
    final key = 'unnamed:${state.scopeKey}:$seedAnchorId';
    await _analysisRepository.upsertProjection(
      CollectionProjection(
        id: projectionId,
        profileId: state.profileId,
        kind: CollectionProjectionKind.faceGroupSummary,
        key: key,
        recipe: state.recipe,
        payload: jsonEncode(<String, Object?>{
          'kind': 'unnamedFaceGroup',
          'scopeKey': state.scopeKey,
          'seedAnchorId': seedAnchorId,
          'confidence': confidence.name,
          'faces': <Map<String, Object?>>[
            for (final face in faces) face.toJson(),
          ],
        }),
        updatedAt: _clock(),
      ),
    );
    return true;
  }

  Future<void> _deleteUnnamedProjections(_PeopleRunState state) async {
    String? cursor;
    while (true) {
      _requireRunCurrent(state);
      final rows = await _analysisRepository.getProjectionPage(
        profileId: state.profileId,
        kind: CollectionProjectionKind.faceGroupSummary,
        afterProjectionId: cursor,
        limit: 256,
      );
      if (rows.isEmpty) {
        return;
      }
      for (final row in rows) {
        _requireRunCurrent(state);
        if (row.key.startsWith('unnamed:${state.scopeKey}:')) {
          await _analysisRepository.deleteProjection(
            profileId: state.profileId,
            kind: CollectionProjectionKind.faceGroupSummary,
            projectionId: row.id,
          );
        }
      }
      if (rows.length < 256) {
        return;
      }
      cursor = rows.last.id;
    }
  }

  Future<void> _deleteUnnamedAssetManifests(_PeopleRunState state) async {
    String? cursor;
    while (true) {
      _requireRunCurrent(state);
      final rows = await _analysisRepository.getProjectionPage(
        profileId: state.profileId,
        kind: CollectionProjectionKind.peopleIndexMetadata,
        afterProjectionId: cursor,
        limit: _descriptorPageSize,
      );
      if (rows.isEmpty) {
        return;
      }
      for (final row in rows) {
        if (row.key.startsWith(_unnamedAssetManifestPrefix(state.scopeKey)) ||
            row.key.startsWith(
              'people-unnamed-shard-asset:${state.scopeKey}:',
            )) {
          await _analysisRepository.deleteProjection(
            profileId: state.profileId,
            kind: CollectionProjectionKind.peopleIndexMetadata,
            projectionId: row.id,
          );
        }
      }
      if (rows.length < _descriptorPageSize) {
        return;
      }
      cursor = rows.last.id;
    }
  }

  Future<void> _deleteProfileProjections(String profileId) async {
    for (final kind in <CollectionProjectionKind>[
      CollectionProjectionKind.faceGroupSummary,
      CollectionProjectionKind.personSuggestion,
      CollectionProjectionKind.peopleIndexMetadata,
    ]) {
      String? cursor;
      while (true) {
        final rows = await _analysisRepository.getProjectionPage(
          profileId: profileId,
          kind: kind,
          afterProjectionId: cursor,
          limit: 256,
        );
        if (rows.isEmpty) {
          break;
        }
        for (final row in rows) {
          await _analysisRepository.deleteProjection(
            profileId: profileId,
            kind: kind,
            projectionId: row.id,
          );
        }
        if (rows.length < 256) {
          break;
        }
        cursor = rows.last.id;
      }
    }
  }

  Future<void> _removeProfileNativeIndices(String profileId) async {
    final removedScopes = <String>{};
    String? cursor;
    while (true) {
      final rows = await _analysisRepository.getProjectionPage(
        profileId: profileId,
        kind: CollectionProjectionKind.peopleIndexMetadata,
        afterProjectionId: cursor,
        limit: 256,
      );
      if (rows.isEmpty) {
        return;
      }
      for (final row in rows) {
        final isUnnamed = row.key.startsWith('people-unnamed-index:');
        final isNamed = row.key.startsWith('people-index:');
        final isPerson = row.key.startsWith('people-index-person:');
        if (!isUnnamed && !isNamed && !isPerson) {
          continue;
        }
        final String prefix;
        final String scopeKey;
        if (isUnnamed) {
          prefix = 'people-unnamed-index:';
          scopeKey = row.key.substring(prefix.length);
        } else if (isNamed) {
          prefix = 'people-index:';
          scopeKey = row.key.substring(prefix.length);
        } else {
          prefix = 'people-index:';
          scopeKey = row.key
              .substring('people-index-person:'.length)
              .split(':')
              .first;
        }
        if (!removedScopes.add('$prefix$scopeKey')) {
          continue;
        }
        final baseDirectory = await _indexDirectoryResolver(
          profileId,
          scopeKey,
        );
        await _removeShards(
          profileId: profileId,
          directory: prefix == 'people-unnamed-index:'
              ? '$baseDirectory/anonymous'
              : baseDirectory,
          scopeKey: scopeKey,
          kind: prefix == 'people-unnamed-index:' ? 'people-unnamed' : 'people',
        );
      }
      if (rows.length < 256) {
        return;
      }
      cursor = rows.last.id;
    }
  }

  Future<void> _removeShards({
    required String profileId,
    required String directory,
    required String scopeKey,
    required String kind,
  }) async {
    final manifestKey = kind == 'people'
        ? _manifestKey(scopeKey)
        : _unnamedManifestKey(scopeKey);
    final manifest = await _readManifestForKey(profileId, manifestKey);
    if (kind == 'people') {
      for (var index = 0; index < (manifest?.shardCount ?? 0); index++) {
        await _bridge.removeIndexShard(
          directory: directory,
          shardId: _shardId(scopeKey, index),
        );
      }
      await _deletePersonIndexManifests(
        profileId: profileId,
        scopeKey: scopeKey,
        directory: directory,
        removeLegacyNativeShards:
            manifest?.formatVersion != _namedIndexFormatVersion,
      );
      return;
    }
    for (var index = 0; index < (manifest?.shardCount ?? 0); index++) {
      await _bridge.removeIndexShard(
        directory: directory,
        shardId: _unnamedShardId(scopeKey, index),
      );
    }
  }

  Future<_PeopleIndexManifest?> _readManifestForKey(
    String profileId,
    String key,
  ) async {
    if (profileId.isEmpty) {
      return null;
    }
    String? cursor;
    while (true) {
      final page = await _analysisRepository.getProjectionPage(
        profileId: profileId,
        kind: CollectionProjectionKind.peopleIndexMetadata,
        afterProjectionId: cursor,
        limit: 256,
      );
      for (final projection in page) {
        if (projection.key != key) {
          continue;
        }
        final payload = jsonDecode(projection.payload);
        if (payload is! Map<String, dynamic>) {
          return null;
        }
        return _PeopleIndexManifest(
          id: projection.id,
          modelVersion: projection.recipe,
          shardCount: (payload['shardCount'] as num?)?.toInt() ?? 0,
          isComplete: payload['complete'] == true,
          formatVersion: (payload['formatVersion'] as num?)?.toInt(),
          organizationGeneration: (payload['organizationGeneration'] as num?)
              ?.toInt(),
          shardIndex: (payload['shardIndex'] as num?)?.toInt(),
          completedShardCount: (payload['completedShardCount'] as num?)
              ?.toInt(),
          tailEntryCount: (payload['tailEntryCount'] as num?)?.toInt(),
        );
      }
      if (page.length < 256) {
        return null;
      }
      cursor = page.last.id;
    }
  }

  Future<_LoadedGroupSuggestion?> _loadSuggestion(
    String profileId,
    String projectionId,
  ) async {
    String? cursor;
    while (true) {
      final rows = await _analysisRepository.getProjectionPage(
        profileId: profileId,
        kind: CollectionProjectionKind.faceGroupSummary,
        afterProjectionId: cursor,
        limit: 256,
      );
      if (rows.isEmpty) {
        return null;
      }
      for (final row in rows) {
        if (row.id == projectionId) {
          final decoded = _decodeSuggestion(row);
          return decoded == null
              ? null
              : _LoadedGroupSuggestion(projection: row, decoded: decoded);
        }
      }
      if (rows.length < 256 || rows.last.id.compareTo(projectionId) > 0) {
        return null;
      }
      cursor = rows.last.id;
    }
  }

  _DecodedGroupSuggestion? _decodeSuggestion(CollectionProjection row) {
    try {
      final payload = jsonDecode(row.payload);
      if (payload is! Map<String, dynamic> ||
          payload['kind'] != 'unnamedFaceGroup' ||
          payload['faces'] is! List) {
        return null;
      }
      final faces = (payload['faces'] as List)
          .whereType<Map<String, dynamic>>()
          .map(_StoredGroupFace.fromJson)
          .toList(growable: false);
      if (faces.length < 2) {
        return null;
      }
      return _DecodedGroupSuggestion(
        scopeKey: payload['scopeKey'] as String? ?? '',
        seedAnchorId: payload['seedAnchorId'] as String? ?? '',
        confidence: payload['confidence'] as String? ?? 'possible',
        faces: faces,
      );
    } on Object {
      return null;
    }
  }

  _DecodedNamedMatch? _decodeNamedMatch(CollectionProjection row) {
    try {
      final payload = jsonDecode(row.payload);
      if (payload is! Map<String, dynamic> ||
          payload['kind'] != 'namedPersonMatch' ||
          payload['anchorId'] is! String ||
          payload['assetId'] is! String ||
          payload['revision'] is! String ||
          payload['personCollectionId'] != row.collectionId ||
          payload['similarity'] is! num ||
          payload['margin'] is! num) {
        return null;
      }
      final confidence = switch (payload['confidence']) {
        'strong' => PeopleNamedSuggestionConfidence.strong,
        'possible' => PeopleNamedSuggestionConfidence.possible,
        _ => null,
      };
      final similarity = (payload['similarity'] as num).toDouble();
      final margin = (payload['margin'] as num).toDouble();
      if (confidence == null ||
          !similarity.isFinite ||
          !margin.isFinite ||
          similarity < 0 ||
          similarity > 1 ||
          margin < 0 ||
          margin > 1) {
        return null;
      }
      return _DecodedNamedMatch(
        anchorId: payload['anchorId'] as String,
        assetId: payload['assetId'] as String,
        revision: payload['revision'] as String,
        similarity: similarity,
        margin: margin,
        confidence: confidence,
      );
    } on Object {
      return null;
    }
  }

  Future<PeopleGroupSuggestion?> _currentSuggestionWithResolution({
    required String profileId,
    required String scopeKey,
    required CollectionProjection projection,
    required _DecodedGroupSuggestion decoded,
    required Set<String> dismissedPairKeys,
    required Map<String, LibraryCatalogAsset> mediaById,
    required Map<_CatalogSourceValidationKey, bool> sourceValidationCache,
    required Map<String, FaceAssignment?> assignmentCache,
    List<String> directoryPaths = const <String>[],
  }) async {
    final faces = <PeopleGroupSuggestionFace>[];
    final mediaIds = <String>{};
    for (final face in decoded.faces) {
      _requireProfileAvailable(profileId);
      final source = mediaById[face.mediaId];
      if (source == null ||
          source.revision != face.revision ||
          !mediaIds.add(face.mediaId)) {
        continue;
      }
      if (!await _matchesCurrentFileRevisionOnce(
        cache: sourceValidationCache,
        profileId: profileId,
        scopeKey: scopeKey,
        source: source,
      )) {
        _requireProfileAvailable(profileId);
        continue;
      }
      _requireProfileAvailable(profileId);
      if (face.anchorId != decoded.seedAnchorId &&
          dismissedPairKeys.contains(
            _pairKey(decoded.seedAnchorId, face.anchorId),
          )) {
        continue;
      }
      if (await _assignmentCacheValue(
            assignmentCache,
            profileId: profileId,
            anchorId: face.anchorId,
          ) !=
          null) {
        _requireProfileAvailable(profileId);
        continue;
      }
      _requireProfileAvailable(profileId);
      faces.add(_toFaceDto(face, currentPath: source.path));
    }
    if (faces.length < 2) {
      return null;
    }
    final strong = faces
        .skip(1)
        .every((face) => face.similarity >= peopleGroupStrongThreshold);
    final directories = canonicalSubjectDirectoryPaths(directoryPaths);
    final selectedFaces = directories.isEmpty
        ? faces
        : faces
              .where(
                (face) => isPathInCanonicalSubjectDirectoryFilter(
                  face.path,
                  directories,
                ),
              )
              .toList(growable: false);
    if (selectedFaces.isEmpty) {
      return null;
    }
    return PeopleGroupSuggestion(
      projectionId: projection.id,
      recipe: projection.recipe,
      confidence: strong
          ? PeopleGroupSuggestionConfidence.strong
          : PeopleGroupSuggestionConfidence.possible,
      faces: List<PeopleGroupSuggestionFace>.unmodifiable(selectedFaces),
    );
  }

  Future<PeopleGroupSuggestion?> _currentSuggestion({
    required String profileId,
    required List<String> rootDirectoryIds,
    required CollectionProjection projection,
    required _DecodedGroupSuggestion decoded,
    required Set<String> dismissedPairKeys,
    List<String> directoryPaths = const <String>[],
  }) async {
    final visible = await _catalog.resolveMediaIds(
      profileId: profileId,
      mediaIds: decoded.faces.map((face) => face.mediaId).toSet(),
      rootDirectoryIds: rootDirectoryIds,
    );
    _requireProfileAvailable(profileId);
    final roots = rootDirectoryIds.toSet().toList()..sort();
    final scopeKey = _scopeKey(roots);
    final sourceValidationCache = <_CatalogSourceValidationKey, bool>{};
    final assignmentCache = <String, FaceAssignment?>{};
    final faces = <PeopleGroupSuggestionFace>[];
    final mediaIds = <String>{};
    for (final face in decoded.faces) {
      _requireProfileAvailable(profileId);
      final source = visible[face.mediaId];
      if (source == null ||
          source.revision != face.revision ||
          !mediaIds.add(face.mediaId)) {
        continue;
      }
      if (!await _matchesCurrentFileRevisionOnce(
        cache: sourceValidationCache,
        profileId: profileId,
        scopeKey: scopeKey,
        source: source,
      )) {
        _requireProfileAvailable(profileId);
        continue;
      }
      _requireProfileAvailable(profileId);
      if (face.anchorId != decoded.seedAnchorId &&
          dismissedPairKeys.contains(
            _pairKey(decoded.seedAnchorId, face.anchorId),
          )) {
        continue;
      }
      if (await _assignmentCacheValue(
            assignmentCache,
            profileId: profileId,
            anchorId: face.anchorId,
          ) !=
          null) {
        _requireProfileAvailable(profileId);
        continue;
      }
      _requireProfileAvailable(profileId);
      faces.add(_toFaceDto(face, currentPath: source.path));
    }
    if (faces.length < 2) {
      return null;
    }
    final strong = faces
        .skip(1)
        .every((face) => face.similarity >= peopleGroupStrongThreshold);
    final directories = canonicalSubjectDirectoryPaths(directoryPaths);
    final selectedFaces = directories.isEmpty
        ? faces
        : faces
              .where(
                (face) => isPathInCanonicalSubjectDirectoryFilter(
                  face.path,
                  directories,
                ),
              )
              .toList(growable: false);
    if (selectedFaces.isEmpty) {
      return null;
    }
    return PeopleGroupSuggestion(
      projectionId: projection.id,
      recipe: projection.recipe,
      confidence: strong
          ? PeopleGroupSuggestionConfidence.strong
          : PeopleGroupSuggestionConfidence.possible,
      faces: List<PeopleGroupSuggestionFace>.unmodifiable(selectedFaces),
    );
  }

  Future<List<FaceAnchor>> _anchorsForSuggestionAction({
    required String profileId,
    required String suggestionId,
    required List<String> rootDirectoryIds,
    required List<String>? selectedAnchorIds,
    required String? expectedCollectionId,
    List<String> directoryPaths = const <String>[],
  }) async {
    final loaded = await _loadSuggestion(profileId, suggestionId);
    if (loaded == null) {
      throw StateError('The face-group suggestion is no longer available.');
    }
    final decoded = loaded.decoded;
    final directories = canonicalSubjectDirectoryPaths(directoryPaths);
    final current = directories.isEmpty
        ? null
        : await _currentSuggestion(
            profileId: profileId,
            rootDirectoryIds: rootDirectoryIds,
            projection: loaded.projection,
            decoded: decoded,
            dismissedPairKeys: await _reviewDecisions.getDismissedPairKeys(
              profileId: profileId,
            ),
          );
    if (directories.isNotEmpty && current == null) {
      throw StateError('The face-group suggestion is no longer current.');
    }
    final currentFaces =
        current?.faces ??
        <PeopleGroupSuggestionFace>[
          for (final face in decoded.faces) _toFaceDto(face),
        ];
    final selected = selectedAnchorIds?.toSet();
    if (selected != null) {
      final originalAnchorIds = decoded.faces
          .map((face) => face.anchorId)
          .toSet();
      if (selected.any((anchorId) => !originalAnchorIds.contains(anchorId))) {
        throw StateError('A selected face is not part of this suggestion.');
      }
    }
    final candidates = currentFaces.where((face) {
      if (selected != null && !selected.contains(face.anchorId)) {
        return false;
      }
      if (!isPathInCanonicalSubjectDirectoryFilter(face.path, directories)) {
        if (selected?.contains(face.anchorId) ?? false) {
          throw StateError('A selected face is outside the folder filter.');
        }
        return false;
      }
      return true;
    });
    if (selected != null && candidates.length != selected.length) {
      throw StateError('Every selected face must be inside the folder filter.');
    }
    final anchors = <FaceAnchor>[];
    final mediaIds = <String>{};
    for (final face in candidates) {
      if (!mediaIds.add(face.mediaId)) {
        continue;
      }
      final anchor = await _requireCurrentAnchor(
        profileId: profileId,
        anchorId: face.anchorId,
        rootDirectoryIds: rootDirectoryIds,
        directoryPaths: directories,
      );
      final assignment = await _peopleRepository.getFaceAssignment(
        profileId: profileId,
        anchorId: face.anchorId,
      );
      if (assignment != null &&
          assignment.personCollectionId != expectedCollectionId) {
        throw StateError('A selected face already belongs to another person.');
      }
      anchors.add(anchor);
    }
    return anchors;
  }

  Future<FaceAnchor> _requireCurrentAnchor({
    required String profileId,
    required String anchorId,
    required List<String> rootDirectoryIds,
    List<String> directoryPaths = const <String>[],
  }) async {
    final anchor = await _peopleRepository.getFaceAnchor(
      profileId: profileId,
      anchorId: anchorId,
    );
    if (anchor == null) {
      throw StateError('The selected face is no longer available.');
    }
    final visible = await _catalog.resolveMediaIds(
      profileId: profileId,
      mediaIds: <String>[anchor.mediaId],
      rootDirectoryIds: rootDirectoryIds,
    );
    final source = visible[anchor.mediaId];
    if (source == null || source.revision != anchor.revision) {
      throw StateError('The selected face source changed or is unavailable.');
    }
    if (!isPathInSubjectDirectoryFilter(source.path, directoryPaths)) {
      throw StateError('The selected face is outside the folder filter.');
    }
    if (!await _matchesCurrentFileRevision(source)) {
      throw StateError('The selected face source changed or is unavailable.');
    }
    await _collectionsRepository.ensureAsset(
      profileId: profileId,
      asset: _toCollectionAsset(source),
    );
    return anchor;
  }

  Future<void> _verifyCurrentAnchors({
    required String profileId,
    required List<FaceAnchor> anchors,
    required List<String> rootDirectoryIds,
    List<String> directoryPaths = const <String>[],
  }) async {
    final roots = rootDirectoryIds.toSet().toList()..sort();
    final scopeKey = _scopeKey(roots);
    for (var offset = 0; offset < anchors.length; offset += _catalogPageSize) {
      final batch = anchors
          .skip(offset)
          .take(_catalogPageSize)
          .toList(growable: false);
      final resolution = await _resolveVisibleMediaIdsInBatches(
        profileId: profileId,
        rootDirectoryIds: roots,
        mediaIds: batch.map((anchor) => anchor.mediaId),
      );
      if (resolution == null) {
        throw StateError('The selected face source changed or is unavailable.');
      }
      final sourceValidationCache = <_CatalogSourceValidationKey, bool>{};
      for (final anchor in batch) {
        final source = resolution.mediaById[anchor.mediaId];
        if (source == null ||
            source.revision != anchor.revision ||
            source.path != anchor.path ||
            !isPathInSubjectDirectoryFilter(source.path, directoryPaths) ||
            !await _matchesCurrentFileRevisionOnce(
              cache: sourceValidationCache,
              profileId: profileId,
              scopeKey: scopeKey,
              source: source,
            )) {
          throw StateError(
            'The selected face source changed or is unavailable.',
          );
        }
      }
      if (resolution.generation != _catalog.generation) {
        throw StateError('The selected face source changed or is unavailable.');
      }
    }
  }

  Future<CollectionEntity> _requirePerson({
    required String profileId,
    required String personCollectionId,
  }) async {
    final person = await _collectionsRepository.getCollection(
      profileId: profileId,
      collectionId: personCollectionId,
    );
    if (person?.kind != CollectionKind.person) {
      throw StateError('The requested collection is not a person.');
    }
    return person!;
  }

  Future<List<FaceAnchor>> _requireCurrentUnassignedAnchors({
    required String profileId,
    required List<String> anchorIds,
    required List<String> rootDirectoryIds,
    List<String> directoryPaths = const <String>[],
  }) async {
    if (anchorIds.isEmpty) {
      throw ArgumentError.value(anchorIds, 'anchorIds', 'Must not be empty.');
    }
    final uniqueIds = anchorIds.toSet();
    if (uniqueIds.length != anchorIds.length) {
      throw ArgumentError.value(anchorIds, 'anchorIds', 'Must be unique.');
    }
    final anchors = <FaceAnchor>[];
    for (final anchorId in uniqueIds) {
      final anchor = await _requireCurrentAnchor(
        profileId: profileId,
        anchorId: anchorId,
        rootDirectoryIds: rootDirectoryIds,
        directoryPaths: directoryPaths,
      );
      if (await _peopleRepository.getFaceAssignment(
            profileId: profileId,
            anchorId: anchorId,
          ) !=
          null) {
        throw StateError('A selected face is already assigned to a person.');
      }
      anchors.add(anchor);
    }
    return List<FaceAnchor>.unmodifiable(anchors);
  }

  Future<FaceAnchor?> _anchorCacheValue(
    Map<String, FaceAnchor?> cache, {
    required String profileId,
    required String anchorId,
  }) async {
    if (cache.containsKey(anchorId)) {
      return cache[anchorId];
    }
    evictOldestIfFull(cache, _maximumCachedFaceLookups);
    final anchor = await _peopleRepository.getFaceAnchor(
      profileId: profileId,
      anchorId: anchorId,
    );
    cache[anchorId] = anchor;
    return anchor;
  }

  Future<FaceAssignment?> _assignmentCacheValue(
    Map<String, FaceAssignment?> cache, {
    required String profileId,
    required String anchorId,
  }) async {
    if (cache.containsKey(anchorId)) {
      return cache[anchorId];
    }
    evictOldestIfFull(cache, _maximumRequestCacheEntries);
    final assignment = await _peopleRepository.getFaceAssignment(
      profileId: profileId,
      anchorId: anchorId,
    );
    cache[anchorId] = assignment;
    return assignment;
  }

  String _faceProjectionCacheKey({
    required String profileId,
    required String assetId,
    required String revision,
    required String modelVersion,
    required String recipe,
  }) =>
      '$profileId\u0000$assetId\u0000$revision\u0000$modelVersion\u0000$recipe';

  Future<PeopleFaceAnalysisProjection?> _faceProjectionOnce({
    required Map<String, PeopleFaceAnalysisProjection?> cache,
    required String profileId,
    required String assetId,
    required String revision,
    required String modelVersion,
    required String recipe,
  }) async {
    final key = _faceProjectionCacheKey(
      profileId: profileId,
      assetId: assetId,
      revision: revision,
      modelVersion: modelVersion,
      recipe: recipe,
    );
    if (cache.containsKey(key)) {
      return cache[key];
    }
    evictOldestIfFull(cache, _maximumCachedFaceLookups);
    final projection = await _faceCache.get(
      profileId: profileId,
      assetId: assetId,
      revision: revision,
      modelVersion: modelVersion,
      recipe: recipe,
    );
    cache[key] = projection;
    return projection;
  }

  Future<PeopleCachedFace?> _cachedFaceForAnchor({
    required _PeopleRunState state,
    required FaceAnchor anchor,
    required LibraryCatalogAsset source,
    required Map<String, PeopleCachedFace?> cache,
  }) async {
    if (cache.containsKey(anchor.id)) {
      return cache[anchor.id];
    }
    // The cached face is keyed by anchor id and recomputed from the current
    // source on a miss, so entries never go stale across scans: oldest-first
    // eviction only drops the least recently inserted lookup, which the next
    // scan re-derives deterministically from the same inputs.
    evictOldestIfFull(cache, _maximumCachedFaceLookups);
    if (source.mediaId != anchor.mediaId ||
        source.revision != anchor.revision ||
        source.path != anchor.path) {
      cache[anchor.id] = null;
      return null;
    }
    final projection = await _faceCache.get(
      profileId: state.profileId,
      assetId: anchor.assetId,
      revision: anchor.revision,
      modelVersion: state.modelVersion,
      recipe: state.recipe,
    );
    for (final face in projection?.faces ?? const <PeopleCachedFace>[]) {
      if (face.anchor.id == anchor.id) {
        cache[anchor.id] = face;
        return face;
      }
    }
    cache[anchor.id] = null;
    return null;
  }

  PeopleGroupSuggestionFace _faceDto(
    FaceAnchor anchor,
    LibraryCatalogAsset source, {
    required double similarity,
    int sourceWidth = 0,
    int sourceHeight = 0,
  }) => PeopleGroupSuggestionFace(
    anchorId: anchor.id,
    assetId: anchor.assetId,
    mediaId: anchor.mediaId,
    path: source.path,
    revision: anchor.revision,
    sourceWidth: sourceWidth,
    sourceHeight: sourceHeight,
    left: anchor.left,
    top: anchor.top,
    width: anchor.width,
    height: anchor.height,
    similarity: similarity,
  );

  PeopleGroupSuggestionFace _toFaceDto(
    _StoredGroupFace face, {
    String? currentPath,
  }) => PeopleGroupSuggestionFace(
    anchorId: face.anchorId,
    assetId: face.assetId,
    mediaId: face.mediaId,
    path: currentPath ?? face.path,
    revision: face.revision,
    sourceWidth: face.sourceWidth,
    sourceHeight: face.sourceHeight,
    left: face.left,
    top: face.top,
    width: face.width,
    height: face.height,
    similarity: face.similarity,
  );

  String _scopedSuggestionActionId(
    String suggestionId,
    List<String> canonicalDirectoryPaths,
  ) {
    if (canonicalDirectoryPaths.isEmpty) {
      return suggestionId;
    }
    final scopeHash = sha256
        .convert(utf8.encode(canonicalDirectoryPaths.join('\u0000')))
        .toString();
    return '$suggestionId:directory:$scopeHash';
  }

  bool _isDismissedPair(_PeopleRunState state, String first, String second) =>
      state.dismissedPairKeys.contains(_pairKey(first, second));

  String _pairKey(String first, String second) {
    final ordered = first.compareTo(second) <= 0
        ? (first, second)
        : (second, first);
    return _sha256('${ordered.$1}\u0000${ordered.$2}');
  }

  Future<void> _writeNamedSuggestions(
    _PeopleRunState state,
    LibraryCatalogAsset source,
    List<PeopleCachedFace> faces, {
    required bool Function() isStillCurrent,
  }) async {
    final groupable = faces
        .where((face) => face.descriptor != null)
        .toList(growable: false);
    if (groupable.isEmpty) {
      return;
    }
    await _ensureNamedIndexCurrent(state);
    for (var offset = 0; offset < groupable.length; offset += _maximumQueries) {
      if (!isStillCurrent()) {
        throw const MediaAnalysisCancelledException();
      }
      final batch = groupable
          .skip(offset)
          .take(_maximumQueries)
          .toList(growable: false);
      final queryById = <String, PeopleCachedFace>{
        for (final face in batch) face.anchor.id: face,
      };
      final queries = <PeopleIndexQuery>[
        for (final face in batch)
          PeopleIndexQuery(
            queryId: face.anchor.id,
            descriptor: face.descriptor!,
          ),
      ];
      final neighbors = await _searchNamedIndexWithRecovery(state, queries);
      if (!await _matchesCurrentFileRevision(source)) {
        throw const PeopleAnalysisException(
          'stale_source',
          'The indexed photo changed while People suggestions were being searched.',
        );
      }
      final decisions = await _collectionsRepository.getDecisions(
        profileId: state.profileId,
      );
      final rejectedAssignments = <(String, String, String)>{
        for (final decision in decisions)
          if (decision.kind == CollectionDecisionKind.faceRejected &&
              decision.anchorId != null &&
              decision.collectionId != null &&
              decision.revision != null)
            (decision.anchorId!, decision.collectionId!, decision.revision!),
      };
      final differentPeoplePairs = <(String, String)>{
        for (final decision in decisions)
          if (decision.kind == CollectionDecisionKind.differentPeople &&
              decision.collectionId != null &&
              decision.relatedCollectionId != null)
            (decision.collectionId!, decision.relatedCollectionId!),
      };
      final removedMemberKeys = <(String, String, String)>{
        for (final decision in decisions)
          if (decision.kind == CollectionDecisionKind.photoRemoved &&
              decision.collectionId != null &&
              decision.assetId != null &&
              decision.revision != null)
            (decision.collectionId!, decision.assetId!, decision.revision!),
      };
      final neighborsByQuery = <String, List<PeopleIndexNeighbor>>{};
      for (final neighbor in neighbors) {
        neighborsByQuery
            .putIfAbsent(neighbor.queryId, () => <PeopleIndexNeighbor>[])
            .add(neighbor);
      }
      void checkCurrent() {
        _requireRunCurrent(state);
        if (!isStillCurrent()) {
          throw const MediaAnalysisCancelledException();
        }
      }

      final anchorById = <String, FaceAnchor>{};
      for (final neighbor in neighbors) {
        checkCurrent();
        if (neighbor.cosineSimilarity < 0 ||
            queryById.containsKey(neighbor.faceId) ||
            anchorById.containsKey(neighbor.faceId)) {
          continue;
        }
        final anchor = await _peopleRepository.getFaceAnchor(
          profileId: state.profileId,
          anchorId: neighbor.faceId,
        );
        if (anchor != null) {
          anchorById[neighbor.faceId] = anchor;
        }
      }
      final resolution = await _resolveVisibleMediaIdsInBatches(
        profileId: state.profileId,
        rootDirectoryIds: state.roots,
        mediaIds: anchorById.values.map((anchor) => anchor.mediaId),
        checkCurrent: checkCurrent,
      );
      if (resolution == null) {
        continue;
      }
      final anchorsByMediaId = <String, List<FaceAnchor>>{};
      for (final anchor in anchorById.values) {
        anchorsByMediaId
            .putIfAbsent(anchor.mediaId, () => <FaceAnchor>[])
            .add(anchor);
      }
      final sourceValidationCache = <_CatalogSourceValidationKey, bool>{};
      final validatedSourceByMediaId = <String, LibraryCatalogAsset>{};
      for (final entry in anchorsByMediaId.entries) {
        checkCurrent();
        final current = resolution.mediaById[entry.key];
        if (current == null ||
            !entry.value.any(
              (anchor) =>
                  anchor.revision == current.revision &&
                  anchor.path == current.path,
            )) {
          continue;
        }
        if (await _matchesCurrentFileRevisionOnce(
          cache: sourceValidationCache,
          profileId: state.profileId,
          scopeKey: state.scopeKey,
          source: current,
        )) {
          validatedSourceByMediaId[entry.key] = current;
        }
      }
      checkCurrent();
      if (resolution.generation != _catalog.generation) {
        continue;
      }
      for (final entry in queryById.entries) {
        checkCurrent();
        if (await _peopleRepository.getFaceAssignment(
              profileId: state.profileId,
              anchorId: entry.key,
            ) !=
            null) {
          continue;
        }
        final rejectedPersonIds = <String>{
          for (final decision in decisions)
            if (decision.kind == CollectionDecisionKind.faceRejected &&
                decision.anchorId == entry.key &&
                decision.collectionId != null &&
                decision.revision == entry.value.anchor.revision)
              decision.collectionId!,
        };
        final scoresByPerson = <String, double>{};
        final bestAnchorByPerson = <String, FaceAnchor>{};
        for (final neighbor in neighborsByQuery[entry.key] ?? const []) {
          if (neighbor.faceId == entry.key || neighbor.cosineSimilarity < 0) {
            continue;
          }
          final anchor = anchorById[neighbor.faceId];
          final current = anchor == null
              ? null
              : validatedSourceByMediaId[anchor.mediaId];
          if (anchor == null ||
              anchor.mediaId == source.mediaId ||
              current == null ||
              current.revision != anchor.revision) {
            continue;
          }
          final assignment = await _peopleRepository.getFaceAssignment(
            profileId: state.profileId,
            anchorId: anchor.id,
          );
          final personId = assignment?.personCollectionId;
          if (personId == null ||
              rejectedAssignments.contains((
                anchor.id,
                personId,
                anchor.revision,
              )) ||
              removedMemberKeys.contains((
                personId,
                anchor.assetId,
                anchor.revision,
              ))) {
            continue;
          }
          final person = await _collectionsRepository.getCollection(
            profileId: state.profileId,
            collectionId: personId,
          );
          if (person?.kind != CollectionKind.person) {
            continue;
          }
          final previous = scoresByPerson[personId] ?? -1;
          if (neighbor.cosineSimilarity > previous) {
            scoresByPerson[personId] = neighbor.cosineSimilarity;
            bestAnchorByPerson[personId] = anchor;
          }
        }
        final match = classifyNamedPersonMatch(
          similarityByPerson: scoresByPerson,
          differentPeoplePairs: differentPeoplePairs,
          rejectedPersonIds: rejectedPersonIds,
        );
        if (match == null) {
          continue;
        }
        checkCurrent();
        final querySourceStillCurrent = await _isVisibleCurrentSource(
          state: state,
          expected: source,
          checkCurrent: checkCurrent,
        );
        final exemplar = bestAnchorByPerson[match.personCollectionId];
        if (!querySourceStillCurrent || exemplar == null) {
          continue;
        }
        final expectedExemplar = validatedSourceByMediaId[exemplar.mediaId];
        if (expectedExemplar == null ||
            expectedExemplar.revision != exemplar.revision ||
            !await _isVisibleCurrentSource(
              state: state,
              expected: expectedExemplar,
              checkCurrent: checkCurrent,
            )) {
          continue;
        }
        final key = _suggestionKey(
          state.scopeKey,
          entry.key,
          match.personCollectionId,
        );
        await _analysisRepository.upsertProjection(
          CollectionProjection(
            id: key,
            profileId: state.profileId,
            kind: CollectionProjectionKind.personSuggestion,
            key: key,
            recipe: state.recipe,
            assetId: entry.value.anchor.assetId,
            revision: entry.value.anchor.revision,
            collectionId: match.personCollectionId,
            payload: jsonEncode(<String, Object?>{
              'anchorId': entry.key,
              'assetId': entry.value.anchor.assetId,
              'mediaId': entry.value.anchor.mediaId,
              'revision': entry.value.anchor.revision,
              'personCollectionId': match.personCollectionId,
              'similarity': match.similarity,
              'margin': match.margin,
              'confidence': match.confidence.name,
              'kind': 'namedPersonMatch',
            }),
            updatedAt: _clock(),
          ),
        );
      }
    }
  }

  Future<List<PeopleIndexNeighbor>> _searchNamedIndexWithRecovery(
    _PeopleRunState state,
    List<PeopleIndexQuery> queries,
  ) async {
    _requireRunCurrent(state);
    try {
      final results = await _bridge.searchIndex(
        directory: state.indexDirectory,
        modelVersion: state.modelVersion,
        queries: queries,
        limit: _maximumNeighbors,
      );
      _requireRunCurrent(state);
      return results;
    } on PeopleAnalysisException catch (error) {
      if (error.code != 'index_corrupt') {
        rethrow;
      }
      final manifest = await _readManifestForKey(
        state.profileId,
        _manifestKey(state.scopeKey),
      );
      _requireRunCurrent(state);
      final organizationGeneration = await _peopleRepository
          .getPeopleOrganizationGeneration(profileId: state.profileId);
      await _writeManifest(
        state,
        key: _manifestKey(state.scopeKey),
        shardCount: manifest?.shardCount ?? 0,
        isComplete: false,
        formatVersion: _namedIndexFormatVersion,
        organizationGeneration: organizationGeneration,
      );
      await _ensureNamedIndexCurrent(state);
      _requireRunCurrent(state);
      final results = await _bridge.searchIndex(
        directory: state.indexDirectory,
        modelVersion: state.modelVersion,
        queries: queries,
        limit: _maximumNeighbors,
      );
      _requireRunCurrent(state);
      return results;
    }
  }

  Future<void> _ensureNamedIndexCurrent(_PeopleRunState state) {
    _requireRunCurrent(state);
    final lockKey = (state.profileId, state.scopeKey);
    final previous = _namedIndexRefreshes[lockKey];
    final completed = Completer<void>();
    _namedIndexRefreshes[lockKey] = completed.future;
    return _runNamedIndexRefresh(
      state: state,
      previous: previous,
      completed: completed,
      lockKey: lockKey,
    );
  }

  Future<void> _runNamedIndexRefresh({
    required _PeopleRunState state,
    required Future<void>? previous,
    required Completer<void> completed,
    required (String, String) lockKey,
  }) async {
    try {
      if (previous != null) {
        try {
          await previous;
        } on Object {
          // A failed refresh leaves the manifest incomplete for this retry.
        }
      }
      _requireRunCurrent(state);
      await _ensureNamedIndexCurrentUnserialized(state);
    } finally {
      completed.complete();
      if (identical(_namedIndexRefreshes[lockKey], completed.future)) {
        _namedIndexRefreshes.remove(lockKey);
      }
    }
  }

  Future<void> _ensureNamedIndexCurrentUnserialized(
    _PeopleRunState state,
  ) async {
    _requireRunCurrent(state);
    final organizationGeneration = await _peopleRepository
        .getPeopleOrganizationGeneration(profileId: state.profileId);
    _requireRunCurrent(state);
    final key = _manifestKey(state.scopeKey);
    final previous = await _readManifestForKey(state.profileId, key);
    if (previous != null &&
        previous.modelVersion == state.modelVersion &&
        previous.isComplete &&
        previous.formatVersion == _namedIndexFormatVersion &&
        previous.organizationGeneration == organizationGeneration) {
      return;
    }
    await _deletePersonIndexManifests(
      profileId: state.profileId,
      scopeKey: state.scopeKey,
      directory: state.indexDirectory,
      removeLegacyNativeShards:
          previous?.formatVersion != _namedIndexFormatVersion,
      state: state,
    );
    await _writeManifest(
      state,
      key: key,
      shardCount: previous?.shardCount ?? 0,
      isComplete: false,
      formatVersion: _namedIndexFormatVersion,
      organizationGeneration: organizationGeneration,
    );
    for (var index = 0; index < (previous?.shardCount ?? 0); index++) {
      _requireRunCurrent(state);
      await _bridge.removeIndexShard(
        directory: state.indexDirectory,
        shardId: _shardId(state.scopeKey, index),
      );
    }
    final chunkEntries = <PeopleIndexEntry>[];
    var shardCount = 0;
    Future<void> flushChunk() async {
      if (chunkEntries.isEmpty) {
        return;
      }
      _requireRunCurrent(state);
      final shardCountAfterWrite = shardCount + 1;
      await _writeManifest(
        state,
        key: key,
        shardCount: shardCountAfterWrite,
        isComplete: false,
        formatVersion: _namedIndexFormatVersion,
        organizationGeneration: organizationGeneration,
      );
      await _bridge.replaceIndexShard(
        directory: state.indexDirectory,
        shardId: _shardId(state.scopeKey, shardCount),
        modelVersion: state.modelVersion,
        entries: List<PeopleIndexEntry>.unmodifiable(chunkEntries),
      );
      chunkEntries.clear();
      shardCount = shardCountAfterWrite;
      _requireRunCurrent(state);
    }

    String? collectionCursor;
    while (true) {
      _requireRunCurrent(state);
      final page = await _collectionsRepository.pageCollections(
        profileId: state.profileId,
        kind: CollectionKind.person,
        afterCollectionId: collectionCursor,
        limit: 100,
      );
      for (final summary in page.collections) {
        _requireRunCurrent(state);
        final personId = summary.collection.id;
        final exemplars = await _collectPersonExemplars(
          state,
          personCollectionId: personId,
        );
        if (chunkEntries.length + exemplars.length > _maximumShardEntries) {
          await flushChunk();
        }
        final shardIndex = exemplars.isEmpty ? -1 : shardCount;
        for (final face in exemplars) {
          chunkEntries.add(
            PeopleIndexEntry(
              faceId: face.anchor.id,
              descriptor: face.descriptor!,
            ),
          );
        }
        await _writeManifest(
          state,
          key: _personManifestKey(state.scopeKey, personId),
          shardCount: exemplars.isEmpty ? 0 : 1,
          isComplete: true,
          formatVersion: _namedIndexFormatVersion,
          organizationGeneration: organizationGeneration,
          projectionId: _personManifestKey(state.scopeKey, personId),
          shardIndex: shardIndex,
        );
        if (chunkEntries.length == _maximumShardEntries) {
          await flushChunk();
        }
      }
      if (!page.hasMore || page.nextCursor == null) {
        break;
      }
      collectionCursor = page.nextCursor;
    }
    _requireRunCurrent(state);
    await flushChunk();
    final generationAfterBuild = await _peopleRepository
        .getPeopleOrganizationGeneration(profileId: state.profileId);
    _requireRunCurrent(state);
    if (generationAfterBuild != organizationGeneration) {
      await _writeManifest(
        state,
        key: key,
        shardCount: shardCount,
        isComplete: false,
        formatVersion: _namedIndexFormatVersion,
        organizationGeneration: organizationGeneration,
      );
      await _ensureNamedIndexCurrentUnserialized(state);
      return;
    }
    await _writeManifest(
      state,
      key: key,
      shardCount: shardCount,
      isComplete: true,
      formatVersion: _namedIndexFormatVersion,
      organizationGeneration: organizationGeneration,
    );
  }

  Future<List<PeopleCachedFace>> _collectPersonExemplars(
    _PeopleRunState state, {
    required String personCollectionId,
  }) async {
    final exemplars = <PeopleCachedFace>[];
    final seenMediaIds = <String>{};
    String? cursor;
    while (true) {
      final assignments = await _peopleRepository.pageFaceAssignments(
        profileId: state.profileId,
        personCollectionId: personCollectionId,
        afterAnchorId: cursor,
        limit: _descriptorPageSize,
      );
      _requireRunCurrent(state);
      if (assignments.isEmpty) {
        break;
      }
      final anchors = <FaceAnchor>[];
      for (final assignment in assignments) {
        _requireRunCurrent(state);
        final anchor = await _peopleRepository.getFaceAnchor(
          profileId: state.profileId,
          anchorId: assignment.anchorId,
        );
        if (anchor != null) {
          anchors.add(anchor);
        }
      }
      final resolution = await _resolveVisibleMediaIdsInBatches(
        profileId: state.profileId,
        rootDirectoryIds: state.roots,
        mediaIds: anchors.map((anchor) => anchor.mediaId),
        checkCurrent: () => _requireRunCurrent(state),
      );
      if (resolution == null) {
        return <PeopleCachedFace>[];
      }
      final projectionByAsset = <String, PeopleFaceAnalysisProjection?>{};
      final sourceValidationCache = <_CatalogSourceValidationKey, bool>{};
      for (final anchor in anchors) {
        if (seenMediaIds.contains(anchor.mediaId)) {
          continue;
        }
        final source = resolution.mediaById[anchor.mediaId];
        if (source == null ||
            source.revision != anchor.revision ||
            source.path != anchor.path ||
            !await _matchesCurrentFileRevisionOnce(
              cache: sourceValidationCache,
              profileId: state.profileId,
              scopeKey: state.scopeKey,
              source: source,
            )) {
          continue;
        }
        if (!projectionByAsset.containsKey(anchor.assetId)) {
          projectionByAsset[anchor.assetId] = await _faceCache.get(
            profileId: state.profileId,
            assetId: anchor.assetId,
            revision: anchor.revision,
            modelVersion: state.modelVersion,
            recipe: state.recipe,
          );
        }
        PeopleCachedFace? cachedFace;
        for (final face
            in projectionByAsset[anchor.assetId]?.faces ??
                const <PeopleCachedFace>[]) {
          if (face.anchor.id == anchor.id) {
            cachedFace = face;
            break;
          }
        }
        if (cachedFace?.descriptor == null) {
          continue;
        }
        if (exemplars.length >= _maximumExemplarsPerPerson) {
          break;
        }
        final diverse = exemplars.every(
          (item) =>
              cosineSimilarity(item.descriptor!, cachedFace!.descriptor!) <
              0.9999,
        );
        if (!diverse) {
          continue;
        }
        exemplars.add(cachedFace!);
        seenMediaIds.add(anchor.mediaId);
      }
      _requireRunCurrent(state);
      if (resolution.generation != _catalog.generation) {
        return <PeopleCachedFace>[];
      }
      if (exemplars.length >= _maximumExemplarsPerPerson) {
        break;
      }
      cursor = assignments.last.anchorId;
      if (assignments.length < _descriptorPageSize) {
        break;
      }
    }
    return exemplars;
  }

  Future<void> _deletePersonIndexManifests({
    required String profileId,
    required String scopeKey,
    required String directory,
    required bool removeLegacyNativeShards,
    _PeopleRunState? state,
  }) async {
    final prefix = _personManifestPrefix(scopeKey);
    String? cursor;
    while (true) {
      if (state != null) {
        _requireRunCurrent(state);
      }
      final rows = await _analysisRepository.getProjectionPage(
        profileId: profileId,
        kind: CollectionProjectionKind.peopleIndexMetadata,
        afterProjectionId: cursor,
        limit: _descriptorPageSize,
      );
      if (rows.isEmpty) {
        break;
      }
      for (final row in rows) {
        if (state != null) {
          _requireRunCurrent(state);
        }
        if (!row.key.startsWith(prefix)) {
          continue;
        }
        if (removeLegacyNativeShards) {
          final personId = row.key.substring(prefix.length);
          await _bridge.removeIndexShard(
            directory: directory,
            shardId: _personShardId(scopeKey, personId),
          );
        }
        if (state != null) {
          _requireRunCurrent(state);
        }
        await _analysisRepository.deleteProjection(
          profileId: profileId,
          kind: CollectionProjectionKind.peopleIndexMetadata,
          projectionId: row.id,
        );
      }
      if (rows.length < _descriptorPageSize) {
        break;
      }
      cursor = rows.last.id;
    }
  }

  Future<Set<String>> _visibleDirectoryIds(_PeopleRunState state) async {
    final directories = <String>{};
    LibraryCatalogCursor? cursor;
    int? generation;
    while (true) {
      _requireRunCurrent(state);
      final page = await _catalog.pageVisibleMedia(
        profileId: state.profileId,
        rootDirectoryIds: state.roots,
        after: cursor,
        limit: _catalogPageSize,
      );
      _requireRunCurrent(state);
      if (generation != null && generation != page.generation) {
        directories.clear();
        cursor = null;
        generation = page.generation;
        continue;
      }
      generation = page.generation;
      directories.addAll(
        page.assets
            .map((asset) => asset.directoryId)
            .where((id) => id.isNotEmpty),
      );
      if (!page.hasMore || page.nextCursor == null) {
        return directories;
      }
      cursor = page.nextCursor;
    }
  }

  Future<void> _writeManifest(
    _PeopleRunState state, {
    required String key,
    required int shardCount,
    required bool isComplete,
    int? formatVersion,
    int? organizationGeneration,
    String? projectionId,
    int? shardIndex,
    int? completedShardCount,
    int? tailEntryCount,
  }) async {
    _requireRunCurrent(state);
    await _analysisRepository.upsertProjection(
      CollectionProjection(
        id: projectionId ?? key,
        profileId: state.profileId,
        kind: CollectionProjectionKind.peopleIndexMetadata,
        key: key,
        recipe: state.modelVersion,
        payload: jsonEncode(<String, Object?>{
          'scopeKey': state.scopeKey,
          'shardCount': shardCount,
          'complete': isComplete,
          if (formatVersion != null) 'formatVersion': formatVersion,
          if (organizationGeneration != null)
            'organizationGeneration': organizationGeneration,
          if (shardIndex != null) 'shardIndex': shardIndex,
          if (completedShardCount != null)
            'completedShardCount': completedShardCount,
          if (tailEntryCount != null) 'tailEntryCount': tailEntryCount,
        }),
        updatedAt: _clock(),
      ),
    );
  }

  PeopleGroupingOutcome _outcome(
    List<PeopleCachedFace> faces, {
    bool wasCached = false,
  }) => PeopleGroupingOutcome(
    noFace: faces.isEmpty,
    lowQuality: faces.where((face) => face.descriptor == null).length,
    wasCached: wasCached,
  );

  bool _isGroupable(
    PeopleDetectedFace detection, {
    required int sourceWidth,
    required int sourceHeight,
  }) {
    final bounds = detection.bounds;
    final descriptor = detection.descriptor;
    if (descriptor == null ||
        descriptor.length != PeopleIndexEntry.descriptorLength ||
        descriptor.any((value) => !value.isFinite) ||
        detection.landmarks.length != 5 ||
        !detection.confidence.isFinite ||
        detection.confidence < 0 ||
        detection.confidence > 1 ||
        !bounds.left.isFinite ||
        !bounds.top.isFinite ||
        !bounds.width.isFinite ||
        !bounds.height.isFinite ||
        bounds.left < 0 ||
        bounds.top < 0 ||
        bounds.width <= 0 ||
        bounds.height <= 0 ||
        bounds.left + bounds.width > 1.001 ||
        bounds.top + bounds.height > 1.001 ||
        math.min(bounds.width * sourceWidth, bounds.height * sourceHeight) <
            40 ||
        detection.landmarks.any(
          (point) =>
              !point.x.isFinite ||
              !point.y.isFinite ||
              point.x < 0 ||
              point.x > 1 ||
              point.y < 0 ||
              point.y > 1,
        )) {
      return false;
    }
    var normSquared = 0.0;
    for (final value in descriptor) {
      normSquared += value * value;
    }
    return (math.sqrt(normSquared) - 1).abs() <= 0.05;
  }

  FaceAnchor _anchorFor({
    required PeopleAnalysisRequest request,
    required LibraryCatalogAsset media,
    required PeopleDetectedFace detection,
    required int detectionIndex,
    required String modelVersion,
  }) => FaceAnchor(
    id: '${request.assetId}:$detectionIndex:${_uuid.v4()}',
    profileId: request.profileId,
    assetId: request.assetId,
    mediaId: media.mediaId,
    path: media.path,
    revision: media.revision,
    modelVersion: modelVersion,
    left: detection.bounds.left,
    top: detection.bounds.top,
    width: detection.bounds.width,
    height: detection.bounds.height,
    createdAt: _clock(),
  );

  String _suggestionKey(String scopeKey, String anchorId, String personId) =>
      _sha256('$scopeKey\u0000$anchorId\u0000$personId');

  String _manifestKey(String scopeKey) => 'people-index:$scopeKey';

  String _personManifestPrefix(String scopeKey) =>
      'people-index-person:$scopeKey:';

  String _personManifestKey(String scopeKey, String personCollectionId) =>
      '${_personManifestPrefix(scopeKey)}$personCollectionId';

  String _unnamedManifestKey(String scopeKey) =>
      'people-unnamed-index:$scopeKey';

  String _unnamedAssetManifestPrefix(String scopeKey) =>
      'people-unnamed-asset:$scopeKey:';

  String _unnamedAssetManifestKey(String scopeKey, String assetId) =>
      '${_unnamedAssetManifestPrefix(scopeKey)}$assetId';

  String _unnamedShardAssetPrefix(String scopeKey, int shardIndex) =>
      'people-unnamed-shard-asset:$scopeKey:${shardIndex.toString().padLeft(8, '0')}:';

  String _unnamedShardAssetKey(
    String scopeKey,
    int shardIndex,
    String assetId,
  ) => '${_unnamedShardAssetPrefix(scopeKey, shardIndex)}$assetId';

  String _shardId(String scopeKey, int index) =>
      'people-${_sha256(scopeKey).substring(0, 16)}-$index';

  String _personShardId(String scopeKey, String personCollectionId) =>
      'people-person-${_sha256('$scopeKey\u0000$personCollectionId').substring(0, 24)}';

  String _unnamedShardId(String scopeKey, int index) =>
      'people-unnamed-${_sha256(scopeKey).substring(0, 16)}-$index';

  CollectionAsset _toCollectionAsset(LibraryCatalogAsset media) =>
      CollectionAsset(
        mediaId: media.mediaId,
        path: media.path,
        revision: media.revision,
        type: media.type,
        size: media.size,
        lastModified: media.lastModified,
        directoryId: media.directoryId,
        tagIds: media.tagIds,
        bookmarkData: media.bookmarkData,
      );

  String _scopeKey(List<String> roots) =>
      roots.isEmpty ? 'all' : _sha256(roots.join('\u0000'));

  String _sha256(String value) => sha256.convert(utf8.encode(value)).toString();
}

class _PeopleRunState {
  _PeopleRunState({
    required this.profileId,
    required this.roots,
    required this.scopeKey,
    required this.modelVersion,
    required this.recipe,
    required this.indexDirectory,
    required Set<String> dismissedPairKeys,
  }) : dismissedPairKeys = Set<String>.of(dismissedPairKeys);

  final String profileId;
  final List<String> roots;
  final String scopeKey;
  final String modelVersion;
  final String recipe;
  final String indexDirectory;
  final Set<String> dismissedPairKeys;
  final Map<String, _PendingUnnamedAsset> pendingUnnamedAssets =
      <String, _PendingUnnamedAsset>{};
  bool forceUnnamedRebuild = false;
  MediaAnalysisCancellation? cancellation;
  bool Function()? isStillCurrent;
}

class _UnnamedAssetInput {
  const _UnnamedAssetInput({
    required this.assetId,
    required this.media,
    required this.faces,
  });

  final String assetId;
  final LibraryCatalogAsset media;
  final List<PeopleCachedFace> faces;
}

class _PendingUnnamedAsset {
  const _PendingUnnamedAsset({
    required this.assetId,
    required this.mediaId,
    required this.revision,
  });

  final String assetId;
  final String mediaId;
  final String revision;
}

class _UnnamedAssetManifest {
  const _UnnamedAssetManifest({
    required this.assetId,
    required this.mediaId,
    required this.revision,
    required this.directoryId,
    required this.modelVersion,
    required this.recipe,
    required this.anchorIds,
    required this.shardIndex,
  });

  final String assetId;
  final String mediaId;
  final String revision;
  final String directoryId;
  final String modelVersion;
  final String recipe;
  final List<String> anchorIds;
  final int shardIndex;
}

class _EligibleFacePage {
  const _EligibleFacePage({
    required this.faces,
    required this.nextAssetId,
    required this.hasMore,
  });

  final List<PeopleCachedFace> faces;
  final String? nextAssetId;
  final bool hasMore;
}

class _StoredGroupFace {
  const _StoredGroupFace({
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

  factory _StoredGroupFace.fromCachedFace(
    PeopleCachedFace face, {
    required double similarity,
  }) => _StoredGroupFace(
    anchorId: face.anchor.id,
    assetId: face.anchor.assetId,
    mediaId: face.anchor.mediaId,
    path: face.anchor.path,
    revision: face.anchor.revision,
    sourceWidth: face.sourceWidth,
    sourceHeight: face.sourceHeight,
    left: face.anchor.left,
    top: face.anchor.top,
    width: face.anchor.width,
    height: face.anchor.height,
    similarity: similarity,
  );

  factory _StoredGroupFace.fromJson(Map<String, dynamic> json) =>
      _StoredGroupFace(
        anchorId: json['anchorId'] as String,
        assetId: json['assetId'] as String,
        mediaId: json['mediaId'] as String,
        path: json['path'] as String,
        revision: json['revision'] as String,
        sourceWidth: (json['sourceWidth'] as num?)?.toInt() ?? 0,
        sourceHeight: (json['sourceHeight'] as num?)?.toInt() ?? 0,
        left: (json['left'] as num).toDouble(),
        top: (json['top'] as num).toDouble(),
        width: (json['width'] as num).toDouble(),
        height: (json['height'] as num).toDouble(),
        similarity: (json['similarity'] as num).toDouble(),
      );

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

  Map<String, Object?> toJson() => <String, Object?>{
    'anchorId': anchorId,
    'assetId': assetId,
    'mediaId': mediaId,
    'path': path,
    'revision': revision,
    'sourceWidth': sourceWidth,
    'sourceHeight': sourceHeight,
    'left': left,
    'top': top,
    'width': width,
    'height': height,
    'similarity': similarity,
  };
}

class _DecodedGroupSuggestion {
  const _DecodedGroupSuggestion({
    required this.scopeKey,
    required this.seedAnchorId,
    required this.confidence,
    required this.faces,
  });

  final String scopeKey;
  final String seedAnchorId;
  final String confidence;
  final List<_StoredGroupFace> faces;
}

class _LoadedGroupSuggestion {
  const _LoadedGroupSuggestion({
    required this.projection,
    required this.decoded,
  });

  final CollectionProjection projection;
  final _DecodedGroupSuggestion decoded;
}

class _DecodedNamedMatch {
  const _DecodedNamedMatch({
    required this.anchorId,
    required this.assetId,
    required this.revision,
    required this.similarity,
    required this.margin,
    required this.confidence,
  });

  final String anchorId;
  final String assetId;
  final String revision;
  final double similarity;
  final double margin;
  final PeopleNamedSuggestionConfidence confidence;
}

class _PeopleIndexManifest {
  const _PeopleIndexManifest({
    required this.id,
    required this.modelVersion,
    required this.shardCount,
    required this.isComplete,
    this.formatVersion,
    this.organizationGeneration,
    this.shardIndex,
    this.completedShardCount,
    this.tailEntryCount,
  });

  final String id;
  final String modelVersion;
  final int shardCount;
  final bool isComplete;
  final int? formatVersion;
  final int? organizationGeneration;
  final int? shardIndex;
  final int? completedShardCount;
  final int? tailEntryCount;
}
