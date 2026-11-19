import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:isar/isar.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import 'package:media_fast_view/core/services/isar_database.dart';
import 'package:media_fast_view/core/services/isar_id.dart';
import 'package:media_fast_view/features/collections/data/analysis/collection_analysis_issue_record.dart';
import 'package:media_fast_view/features/collections/data/analysis/subject_evidence_record.dart';
import 'package:media_fast_view/features/collections/data/grouping/people_face_analysis_record.dart';
import 'package:media_fast_view/features/collections/data/isar/collection_record_mappers.dart';
import 'package:media_fast_view/features/collections/data/isar/collection_records.dart';
import 'package:media_fast_view/features/collections/domain/catalog/collection_asset_revision.dart';
import 'package:media_fast_view/features/collections/domain/catalog/library_media_catalog.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_asset.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_analysis_records.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_entity.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_transfer_journal_entry.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_types.dart';
import 'package:media_fast_view/features/collections/domain/analysis/subject_evidence.dart';
import 'package:media_fast_view/features/collections/domain/analysis/subject_directory_filter.dart';
import 'package:media_fast_view/features/collections/domain/repositories/collection_projection_repository.dart';
import 'package:media_fast_view/features/collections/domain/repositories/collection_transfer_journal_repository.dart';
import 'package:media_fast_view/features/collections/domain/repositories/collections_repository.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';
import 'package:media_fast_view/features/media_library/data/isar/directory_collection.dart';
import 'package:media_fast_view/features/media_library/data/isar/media_collection.dart';
import 'package:media_fast_view/features/tagging/data/isar/tag_collection.dart';

const String _peopleOrganizationGenerationPrefix =
    'people-organization-generation:';
const String _peopleOrganizationProfileGenerationKey =
    'people-organization-profile-generation';
const String _peopleOrganizationGenerationRecipe =
    'people-organization-generation-v1';

/// Isar implementation of durable collection organization and analysis state.
class IsarCollectionsRepository
    implements
        CollectionsRepository,
        PeopleOrganizationRepository,
        CollectionAnalysisRepository,
        CollectionProjectionRepository,
        CollectionTransferJournalRepository {
  IsarCollectionsRepository(
    this._database, {
    LibraryMediaCatalog? catalog,
    Uuid? uuid,
    Future<void> Function(int committedPageNumber)?
    afterSubjectCandidateBootstrapPage,
  }) : _catalog = catalog,
       _uuid = uuid ?? const Uuid(),
       _afterSubjectCandidateBootstrapPage = afterSubjectCandidateBootstrapPage;

  final IsarDatabase _database;
  final LibraryMediaCatalog? _catalog;
  final Uuid _uuid;
  final Future<void> Function(int committedPageNumber)?
  _afterSubjectCandidateBootstrapPage;
  final Set<String> _activeSubjectCandidateBootstraps = <String>{};
  final Set<String> _rescheduledSubjectCandidateBootstraps = <String>{};
  Future<void> _subjectCandidateBootstrapTail = Future<void>.value();
  final Map<String, String> _runtimeSubjectCandidateBootstrapErrors =
      <String, String>{};
  final StreamController<void> _subjectCandidateBootstrapChanges =
      StreamController<void>.broadcast();

  /// Diagnostic storage-read counters for people-summary query-count tests.
  ///
  /// Each increment corresponds to one real Isar read issued by the
  /// collection-summary path (`pageCollections`, [_summaryFor],
  /// [_filteredPeopleSummary], and pending people-suggestion validation).
  /// Setup/write paths never touch these counters, so tests can measure the
  /// summary path without a reset even though one is provided.
  @visibleForTesting
  int collectionReads = 0;
  @visibleForTesting
  int memberCountReads = 0;
  @visibleForTesting
  int memberPageReads = 0;
  @visibleForTesting
  int projectionPageReads = 0;
  @visibleForTesting
  int assetBulkReads = 0;
  @visibleForTesting
  int anchorBulkReads = 0;
  @visibleForTesting
  int assignmentBulkReads = 0;
  @visibleForTesting
  int faceRejectionBulkReads = 0;
  @visibleForTesting
  int photoRemovalBulkReads = 0;
  @visibleForTesting
  int assetSingleReads = 0;
  @visibleForTesting
  int anchorSingleReads = 0;
  @visibleForTesting
  int assignmentSingleReads = 0;
  @visibleForTesting
  int decisionSingleReads = 0;

  /// Total storage reads observed through the summary-path counters.
  @visibleForTesting
  int get totalStorageReads =>
      collectionReads +
      memberCountReads +
      memberPageReads +
      projectionPageReads +
      assetBulkReads +
      anchorBulkReads +
      assignmentBulkReads +
      faceRejectionBulkReads +
      photoRemovalBulkReads +
      assetSingleReads +
      anchorSingleReads +
      assignmentSingleReads +
      decisionSingleReads;

  /// Resets the summary-path query counters observed by tests.
  @visibleForTesting
  void resetQueryCounts() {
    collectionReads = 0;
    memberCountReads = 0;
    memberPageReads = 0;
    projectionPageReads = 0;
    assetBulkReads = 0;
    anchorBulkReads = 0;
    assignmentBulkReads = 0;
    faceRejectionBulkReads = 0;
    photoRemovalBulkReads = 0;
    assetSingleReads = 0;
    anchorSingleReads = 0;
    assignmentSingleReads = 0;
    decisionSingleReads = 0;
  }

  Isar get _isar => _database.instance;

  IsarCollection<CollectionRecord> get _collections =>
      _isar.collection<CollectionRecord>();
  IsarCollection<CollectionAssetRecord> get _assets =>
      _isar.collection<CollectionAssetRecord>();
  IsarCollection<CollectionContributionRecord> get _contributions =>
      _isar.collection<CollectionContributionRecord>();
  IsarCollection<CollectionMemberRecord> get _members =>
      _isar.collection<CollectionMemberRecord>();
  IsarCollection<FaceAnchorRecord> get _anchors =>
      _isar.collection<FaceAnchorRecord>();
  IsarCollection<FaceAssignmentRecord> get _assignments =>
      _isar.collection<FaceAssignmentRecord>();
  IsarCollection<CollectionDecisionRecord> get _decisions =>
      _isar.collection<CollectionDecisionRecord>();
  IsarCollection<CollectionProjectionRecord> get _projections =>
      _isar.collection<CollectionProjectionRecord>();
  IsarCollection<CollectionAnalysisJobRecord> get _jobs =>
      _isar.collection<CollectionAnalysisJobRecord>();
  IsarCollection<CollectionTransferJournalRecord> get _transfers =>
      _isar.collection<CollectionTransferJournalRecord>();
  IsarCollection<SubjectEvidenceRecord> get _subjectEvidence =>
      _isar.collection<SubjectEvidenceRecord>();
  IsarCollection<CollectionAnalysisIssueRecord> get _issues =>
      _isar.collection<CollectionAnalysisIssueRecord>();
  IsarCollection<SubjectCandidateBootstrapRecord>
  get _subjectCandidateBootstraps =>
      _isar.collection<SubjectCandidateBootstrapRecord>();

  @override
  Future<CollectionSummaryPage> pageCollections({
    required String profileId,
    String? afterCollectionId,
    CollectionKind? kind,
    String? nameQuery,
    int limit = 100,
  }) async {
    await _ensureReady();
    final pageLimit = _boundedLimit(limit, maximum: 100);
    final afterId = afterCollectionId == null
        ? null
        : _collectionRecordId(afterCollectionId);
    final QueryBuilder<
      CollectionRecord,
      CollectionRecord,
      QAfterFilterCondition
    >
    query;
    if (afterId == null) {
      query = _collections.where().anyId().filter().profileIdEqualTo(profileId);
    } else {
      query = _collections
          .where()
          .idGreaterThan(afterId)
          .filter()
          .profileIdEqualTo(profileId);
    }

    var filtered = query;
    if (kind != null) {
      filtered = filtered.kindEqualTo(kind);
    }
    final normalizedQuery = nameQuery?.trim();
    if (normalizedQuery != null && normalizedQuery.isNotEmpty) {
      filtered = filtered.nameContains(normalizedQuery, caseSensitive: false);
    }

    final records = await filtered.limit(pageLimit + 1).findAll();
    collectionReads += 1;
    final hasMore = records.length > pageLimit;
    final visible = records.take(pageLimit).toList(growable: false);
    final summaries = <CollectionSummary>[];
    for (final record in visible) {
      summaries.add(await _summaryFor(record));
    }

    return CollectionSummaryPage(
      collections: List<CollectionSummary>.unmodifiable(summaries),
      nextCursor: hasMore && visible.isNotEmpty
          ? visible.last.collectionId
          : null,
      hasMore: hasMore,
    );
  }

  @override
  Future<CollectionSummaryPage> pagePeopleCollections({
    required String profileId,
    String? afterCollectionId,
    String? nameQuery,
    int limit = 100,
    List<String> directoryPaths = const <String>[],
  }) async {
    final directories = canonicalSubjectDirectoryPaths(directoryPaths);
    if (directories.isEmpty) {
      return pageCollections(
        profileId: profileId,
        afterCollectionId: afterCollectionId,
        kind: CollectionKind.person,
        nameQuery: nameQuery,
        limit: limit,
      );
    }

    await _ensureReady();
    final pageLimit = _boundedLimit(limit, maximum: 100);
    final afterId = afterCollectionId == null
        ? null
        : _collectionRecordId(afterCollectionId);
    final QueryBuilder<
      CollectionRecord,
      CollectionRecord,
      QAfterFilterCondition
    >
    query;
    if (afterId == null) {
      query = _collections.where().anyId().filter().profileIdEqualTo(profileId);
    } else {
      query = _collections
          .where()
          .idGreaterThan(afterId)
          .filter()
          .profileIdEqualTo(profileId);
    }

    var filtered = query.kindEqualTo(CollectionKind.person);
    final normalizedQuery = nameQuery?.trim();
    if (normalizedQuery != null && normalizedQuery.isNotEmpty) {
      filtered = filtered.nameContains(normalizedQuery, caseSensitive: false);
    }

    const rawPageSize = 256;
    final records = await filtered.limit(rawPageSize + 1).findAll();
    collectionReads += 1;
    final pageRecords = records.take(rawPageSize).toList(growable: false);
    final summaries = <CollectionSummary>[];
    String? cursor;
    var hasMore = records.length > rawPageSize;
    for (final record in pageRecords) {
      final previousCursor = cursor;
      cursor = record.collectionId;
      final summary = await _filteredPeopleSummary(
        record,
        directoryPaths: directories,
      );
      if (summary == null) {
        continue;
      }
      if (summaries.length == pageLimit) {
        cursor = previousCursor;
        hasMore = true;
        break;
      }
      summaries.add(summary);
    }

    return CollectionSummaryPage(
      collections: List<CollectionSummary>.unmodifiable(summaries),
      nextCursor: hasMore ? cursor : null,
      hasMore: hasMore,
    );
  }

  @override
  Future<CollectionEntity?> getCollection({
    required String profileId,
    required String collectionId,
  }) async {
    await _ensureReady();
    final record = await _collections.get(_collectionRecordId(collectionId));
    if (record == null || record.collectionId != collectionId) {
      return null;
    }
    if (record.profileId != profileId) {
      return null;
    }
    return _collectionDomain(record);
  }

  @override
  Future<bool> hasSavedSubjectRule({
    required String profileId,
    required String visionLabel,
    List<String> directoryPaths = const <String>[],
  }) async {
    await _ensureReady();
    final normalizedLabel = visionLabel.trim();
    if (normalizedLabel.isEmpty) {
      return false;
    }
    final requestedPaths = canonicalSubjectDirectoryPaths(directoryPaths);
    String? afterCollectionId;
    while (true) {
      var query = _collections
          .where()
          .profileIdKindSubjectLabelEqualTo(
            profileId,
            CollectionKind.subject,
            normalizedLabel,
          )
          .filter()
          // Refine the indexed match so Isar exposes the post-filter sort
          // stage for stable bounded paging.
          .subjectLabelEqualTo(normalizedLabel);
      if (afterCollectionId != null) {
        query = query.collectionIdGreaterThan(afterCollectionId);
      }
      final rows = await query.sortByCollectionId().limit(129).findAll();
      if (rows.isEmpty) {
        return false;
      }
      for (final rule in rows.take(128)) {
        final savedPaths = canonicalSubjectDirectoryPaths(
          rule.subjectDirectoryPaths,
        );
        if (savedPaths.isEmpty ||
            _sameStringLists(savedPaths, requestedPaths)) {
          return true;
        }
      }
      if (rows.length <= 128) {
        return false;
      }
      afterCollectionId = rows[127].collectionId;
    }
  }

  @override
  Stream<void> watchCollectionChanges({required String profileId}) async* {
    await _ensureReady();
    final changes = StreamController<void>();
    final subscriptions = <StreamSubscription<void>>[];
    void publishChange() => changes.add(null);
    try {
      subscriptions.add(
        _collections
            .filter()
            .profileIdEqualTo(profileId)
            .watchLazy(fireImmediately: true)
            .listen((_) => publishChange()),
      );
      subscriptions.add(
        _assets
            .filter()
            .profileIdEqualTo(profileId)
            .watchLazy()
            .listen((_) => publishChange()),
      );
      subscriptions.add(
        _members
            .filter()
            .profileIdEqualTo(profileId)
            .watchLazy()
            .listen((_) => publishChange()),
      );
      subscriptions.add(
        _contributions
            .filter()
            .profileIdEqualTo(profileId)
            .watchLazy()
            .listen((_) => publishChange()),
      );
      subscriptions.add(
        _anchors
            .filter()
            .profileIdEqualTo(profileId)
            .watchLazy()
            .listen((_) => publishChange()),
      );
      subscriptions.add(
        _assignments
            .filter()
            .profileIdEqualTo(profileId)
            .watchLazy()
            .listen((_) => publishChange()),
      );
      subscriptions.add(
        _projections
            .filter()
            .profileIdEqualTo(profileId)
            .watchLazy()
            .listen((_) => publishChange()),
      );
      subscriptions.add(
        _subjectCandidateBootstrapChanges.stream.listen((_) => publishChange()),
      );
      await for (final _ in changes.stream) {
        yield null;
      }
    } finally {
      for (final subscription in subscriptions) {
        await subscription.cancel();
      }
      await changes.close();
    }
  }

  @override
  Future<void> resumePendingSubjectCandidateBootstraps({
    required String profileId,
  }) async {
    await _ensureReady();
    String? afterCollectionId;
    while (true) {
      var query = _subjectCandidateBootstraps.filter().profileIdEqualTo(
        profileId,
      );
      if (afterCollectionId != null) {
        query = query.collectionIdGreaterThan(afterCollectionId);
      }
      final rows = await query.sortByCollectionId().limit(33).findAll();
      if (rows.isEmpty) {
        return;
      }
      final page = rows.take(32);
      for (final bootstrap in page) {
        await _clearSubjectCandidateBootstrapError(
          profileId: profileId,
          collectionId: bootstrap.collectionId,
        );
        _scheduleSubjectCandidateBootstrap(
          profileId: profileId,
          collectionId: bootstrap.collectionId,
        );
      }
      if (rows.length <= 32) {
        return;
      }
      afterCollectionId = rows[31].collectionId;
    }
  }

  @override
  Future<CollectionEntity> createCollection({
    required String profileId,
    required String name,
    required CollectionKind kind,
    SubjectCollectionRule? subjectRule,
    String? subjectRecipe,
    String? subjectRootScopeKey,
  }) async {
    if ((subjectRecipe == null) != (subjectRootScopeKey == null)) {
      throw ArgumentError(
        'Subject bootstrap recipe and root scope must be provided together.',
      );
    }
    if (kind != CollectionKind.subject && subjectRecipe != null) {
      throw ArgumentError('Only subject collections can bootstrap candidates.');
    }
    final shouldBootstrap =
        kind == CollectionKind.subject && subjectRecipe != null;
    final collectionId = _uuid.v4();
    final now = DateTime.now();
    final collection = CollectionEntity(
      id: collectionId,
      profileId: profileId,
      kind: kind,
      name: _validatedName(name),
      subjectRule: _validateRule(kind, subjectRule),
      isInitializingSubjectCandidates: shouldBootstrap,
      createdAt: now,
      updatedAt: now,
    );
    await _write(() async {
      await _collections.put(collection.toRecord());
      if (shouldBootstrap) {
        await _subjectCandidateBootstraps.put(
          SubjectCandidateBootstrapRecord(
            collectionId: collectionId,
            profileId: profileId,
            recipe: subjectRecipe,
            rootScopeKey: subjectRootScopeKey!,
          ),
        );
      }
    });
    if (shouldBootstrap) {
      _scheduleSubjectCandidateBootstrap(
        profileId: profileId,
        collectionId: collectionId,
      );
    }
    return collection;
  }

  void _scheduleSubjectCandidateBootstrap({
    required String profileId,
    required String collectionId,
  }) {
    final key = '$profileId\u001f$collectionId';
    if (!_activeSubjectCandidateBootstraps.add(key)) {
      _rescheduledSubjectCandidateBootstraps.add(key);
      return;
    }
    _subjectCandidateBootstrapTail = _subjectCandidateBootstrapTail.then((
      _,
    ) async {
      try {
        await _runSubjectCandidateBootstrap(
          profileId: profileId,
          collectionId: collectionId,
        );
      } finally {
        _activeSubjectCandidateBootstraps.remove(key);
        if (_rescheduledSubjectCandidateBootstraps.remove(key)) {
          _scheduleSubjectCandidateBootstrap(
            profileId: profileId,
            collectionId: collectionId,
          );
        }
      }
    });
  }

  Future<void> _runSubjectCandidateBootstrap({
    required String profileId,
    required String collectionId,
  }) async {
    var committedPageNumber = 0;
    try {
      while (true) {
        final hasMore = await _commitSubjectCandidateBootstrapPage(
          profileId: profileId,
          collectionId: collectionId,
        );
        _clearRuntimeSubjectCandidateBootstrapError(profileId, collectionId);
        committedPageNumber += 1;
        await _afterSubjectCandidateBootstrapPage?.call(committedPageNumber);
        if (!hasMore) {
          return;
        }
        await Future<void>.delayed(const Duration(milliseconds: 1));
      }
    } catch (_) {
      await _recordSubjectCandidateBootstrapFailure(
        profileId: profileId,
        collectionId: collectionId,
      );
    }
  }

  Future<bool> _commitSubjectCandidateBootstrapPage({
    required String profileId,
    required String collectionId,
  }) {
    return _write(() async {
      final bootstrap = await _subjectCandidateBootstraps
          .filter()
          .collectionIdEqualTo(collectionId)
          .findFirst();
      if (bootstrap == null || bootstrap.profileId != profileId) {
        return false;
      }
      final collection = await _collections.get(
        _collectionRecordId(collectionId),
      );
      if (collection == null || collection.profileId != profileId) {
        await _subjectCandidateBootstraps.delete(bootstrap.id);
        return false;
      }
      final rule = collection.toDomain().subjectRule;
      if (collection.kind != CollectionKind.subject ||
          rule == null ||
          !collection.isInitializingSubjectCandidates) {
        await _subjectCandidateBootstraps.delete(bootstrap.id);
        if (collection.isInitializingSubjectCandidates) {
          collection.isInitializingSubjectCandidates = false;
          collection.subjectCandidateBootstrapRevision += 1;
          await _collections.put(collection);
        }
        return false;
      }

      var query = _subjectEvidence
          .filter()
          .profileIdEqualTo(profileId)
          .and()
          .recipeEqualTo(bootstrap.recipe)
          .and()
          .rootScopeKeyEqualTo(bootstrap.rootScopeKey)
          .and()
          .visionLabelEqualTo(rule.visionLabel)
          .and()
          .confidenceGreaterThan(rule.possibleConfidence, include: true);
      final afterAssetId = bootstrap.afterAssetId;
      if (afterAssetId != null) {
        query = query.assetIdGreaterThan(afterAssetId);
      }
      final rows = await query.sortByAssetId().limit(257).findAll();
      final page = rows.take(256).toList(growable: false);
      for (final evidence in page) {
        await _upsertSubjectCandidateRecord(
          profileId: profileId,
          collectionId: collectionId,
          assetId: evidence.assetId,
          revision: evidence.revision,
          recipe: evidence.recipe,
          rootScopeKey: evidence.rootScopeKey,
          visionLabel: evidence.visionLabel,
          confidence: evidence.confidence,
          bestVideoTimestampMs: evidence.bestVideoTimestampMs,
          updatedAt: evidence.updatedAt,
        );
      }

      final hasMore = rows.length > 256;
      collection.subjectCandidateBootstrapError = null;
      if (hasMore) {
        bootstrap.afterAssetId = page.last.assetId;
        await _subjectCandidateBootstraps.put(bootstrap);
      } else {
        await _subjectCandidateBootstraps.delete(bootstrap.id);
        collection.isInitializingSubjectCandidates = false;
      }
      collection.subjectCandidateBootstrapRevision += 1;
      await _collections.put(collection);
      return hasMore;
    });
  }

  Future<void> _clearSubjectCandidateBootstrapError({
    required String profileId,
    required String collectionId,
  }) async {
    final collection = await _collections.get(
      _collectionRecordId(collectionId),
    );
    if (collection == null ||
        collection.profileId != profileId ||
        collection.subjectCandidateBootstrapError == null) {
      _clearRuntimeSubjectCandidateBootstrapError(profileId, collectionId);
      return;
    }
    await _write(() async {
      final bootstrap = await _subjectCandidateBootstraps
          .filter()
          .collectionIdEqualTo(collectionId)
          .findFirst();
      final current = await _collections.get(_collectionRecordId(collectionId));
      if (bootstrap == null ||
          bootstrap.profileId != profileId ||
          current == null ||
          current.profileId != profileId ||
          current.subjectCandidateBootstrapError == null) {
        return;
      }
      current.subjectCandidateBootstrapError = null;
      current.subjectCandidateBootstrapRevision += 1;
      await _collections.put(current);
    });
    _clearRuntimeSubjectCandidateBootstrapError(profileId, collectionId);
  }

  Future<void> _recordSubjectCandidateBootstrapFailure({
    required String profileId,
    required String collectionId,
  }) async {
    const message = 'Could not finish initializing review. Retry to continue.';
    try {
      await _write(() async {
        final bootstrap = await _subjectCandidateBootstraps
            .filter()
            .collectionIdEqualTo(collectionId)
            .findFirst();
        final collection = await _collections.get(
          _collectionRecordId(collectionId),
        );
        if (bootstrap == null ||
            bootstrap.profileId != profileId ||
            collection == null ||
            collection.profileId != profileId ||
            !collection.isInitializingSubjectCandidates ||
            collection.subjectCandidateBootstrapError == message) {
          return;
        }
        collection.subjectCandidateBootstrapError = message;
        collection.subjectCandidateBootstrapRevision += 1;
        await _collections.put(collection);
      });
      _clearRuntimeSubjectCandidateBootstrapError(profileId, collectionId);
    } catch (_) {
      _runtimeSubjectCandidateBootstrapErrors[_subjectCandidateBootstrapKey(
            profileId,
            collectionId,
          )] =
          message;
      if (!_subjectCandidateBootstrapChanges.isClosed) {
        _subjectCandidateBootstrapChanges.add(null);
      }
    }
  }

  void _clearRuntimeSubjectCandidateBootstrapError(
    String profileId,
    String collectionId,
  ) {
    if (_runtimeSubjectCandidateBootstrapErrors.remove(
              _subjectCandidateBootstrapKey(profileId, collectionId),
            ) !=
            null &&
        !_subjectCandidateBootstrapChanges.isClosed) {
      _subjectCandidateBootstrapChanges.add(null);
    }
  }

  void _clearRuntimeSubjectCandidateBootstrapErrorsForProfile(
    String profileId,
  ) {
    final prefix = '$profileId\u001f';
    final keys = _runtimeSubjectCandidateBootstrapErrors.keys
        .where((key) => key.startsWith(prefix))
        .toList(growable: false);
    for (final key in keys) {
      _runtimeSubjectCandidateBootstrapErrors.remove(key);
    }
    if (keys.isNotEmpty && !_subjectCandidateBootstrapChanges.isClosed) {
      _subjectCandidateBootstrapChanges.add(null);
    }
  }

  CollectionEntity _collectionDomain(CollectionRecord record) {
    final entity = record.toDomain();
    final runtimeError =
        _runtimeSubjectCandidateBootstrapErrors[_subjectCandidateBootstrapKey(
          record.profileId,
          record.collectionId,
        )];
    if (!entity.isInitializingSubjectCandidates ||
        entity.subjectCandidateBootstrapError != null ||
        runtimeError == null) {
      return entity;
    }
    return CollectionEntity(
      id: entity.id,
      profileId: entity.profileId,
      kind: entity.kind,
      name: entity.name,
      coverAssetId: entity.coverAssetId,
      coverFaceAnchorId: entity.coverFaceAnchorId,
      subjectRule: entity.subjectRule,
      isInitializingSubjectCandidates: entity.isInitializingSubjectCandidates,
      subjectCandidateBootstrapRevision:
          entity.subjectCandidateBootstrapRevision,
      subjectCandidateBootstrapError: runtimeError,
      createdAt: entity.createdAt,
      updatedAt: entity.updatedAt,
    );
  }

  String _subjectCandidateBootstrapKey(String profileId, String collectionId) =>
      '$profileId\u001f$collectionId';

  Future<void> dispose() async {
    await _subjectCandidateBootstrapChanges.close();
  }

  @override
  Future<CollectionEntity> saveManualCollection({
    required String profileId,
    String? collectionId,
    String? name,
    required List<CollectionAsset> assets,
    required String provenance,
    Map<String, int> videoTimestampMillisecondsByPath = const <String, int>{},
  }) async {
    final now = DateTime.now();
    late CollectionEntity saved;
    await _write(() async {
      final existing = collectionId == null
          ? null
          : await _requireCollection(profileId, collectionId);
      if (existing != null && existing.kind != CollectionKind.manual) {
        throw StateError('Only manual collections accept this save action.');
      }

      final entity =
          existing?.toDomain() ??
          CollectionEntity(
            id: collectionId ?? _uuid.v4(),
            profileId: profileId,
            kind: CollectionKind.manual,
            name: _validatedName(name ?? ''),
            createdAt: now,
            updatedAt: now,
          );
      final updated = CollectionEntity(
        id: entity.id,
        profileId: entity.profileId,
        kind: entity.kind,
        name: name == null ? entity.name : _validatedName(name),
        coverAssetId: entity.coverAssetId,
        coverFaceAnchorId: entity.coverFaceAnchorId,
        subjectRule: null,
        createdAt: entity.createdAt,
        updatedAt: now,
      );
      await _collections.put(updated.toRecord());
      for (final asset in _uniqueAssets(assets)) {
        _validateAssetKind(CollectionKind.manual, asset.type);
        final reference = await _ensureAssetRecord(
          profileId: profileId,
          asset: asset,
        );
        final timestamp = videoTimestampMillisecondsByPath[asset.path];
        final provenancePayload = jsonEncode(<String, Object?>{
          'source': provenance,
          if (timestamp != null) 'videoTimestampMs': timestamp,
        });
        await _upsertContribution(
          profileId: profileId,
          collectionId: updated.id,
          assetId: reference.assetId,
          source: CollectionContributionSource.explicit,
          sourceId: provenance,
          revision: asset.revision,
          provenance: provenancePayload,
          createdAt: now,
        );
      }
      saved = updated;
    });
    return saved;
  }

  @override
  Future<CollectionEntity> saveManualCollectionPages({
    required String profileId,
    String? collectionId,
    String? name,
    required Stream<ManualCollectionSavePage> pages,
    required int expectedAssetCount,
    required String provenance,
    required bool Function() isSnapshotCurrent,
  }) async {
    if (expectedAssetCount < 1) {
      throw ArgumentError.value(
        expectedAssetCount,
        'expectedAssetCount',
        'Must be positive.',
      );
    }
    if (!isSnapshotCurrent()) {
      throw StateError('The library changed after this selection was shown.');
    }

    final now = DateTime.now();
    late CollectionEntity saved;
    await _write(() async {
      if (!isSnapshotCurrent()) {
        throw StateError('The library changed after this selection was shown.');
      }
      final visibleRoots = await _isar
          .collection<DirectoryCollection>()
          .filter()
          .profileIdsElementEqualTo(profileId)
          .findAll();
      final existing = collectionId == null
          ? null
          : await _requireCollection(profileId, collectionId);
      if (existing != null && existing.kind != CollectionKind.manual) {
        throw StateError('Only manual collections accept this save action.');
      }

      final entity =
          existing?.toDomain() ??
          CollectionEntity(
            id: collectionId ?? _uuid.v4(),
            profileId: profileId,
            kind: CollectionKind.manual,
            name: _validatedName(name ?? ''),
            createdAt: now,
            updatedAt: now,
          );
      final updated = CollectionEntity(
        id: entity.id,
        profileId: entity.profileId,
        kind: entity.kind,
        name: name == null ? entity.name : _validatedName(name),
        coverAssetId: entity.coverAssetId,
        coverFaceAnchorId: entity.coverFaceAnchorId,
        subjectRule: null,
        createdAt: entity.createdAt,
        updatedAt: now,
      );
      await _collections.put(updated.toRecord());

      var savedAssetCount = 0;
      await for (final page in pages) {
        if (page.assets.length > 256) {
          throw ArgumentError('Manual collection pages are limited to 256.');
        }
        final catalogAssets = await _resolveCurrentCatalogAssets(
          profileId: profileId,
          assets: page.assets,
        );
        for (final asset in page.assets) {
          savedAssetCount += 1;
          if (savedAssetCount > expectedAssetCount) {
            throw StateError('The selection page source yielded extra files.');
          }
          _validateAssetKind(CollectionKind.manual, asset.type);
          await _validateCurrentVisibleAsset(
            profileId: profileId,
            asset: asset,
            visibleRoots: visibleRoots,
            catalogAssets: catalogAssets,
          );
          final reference = await _ensureAssetRecord(
            profileId: profileId,
            asset: asset,
          );
          final timestamp = page.videoTimestampMillisecondsByPath[asset.path];
          final provenancePayload = jsonEncode(<String, Object?>{
            'source': provenance,
            if (timestamp != null) 'videoTimestampMs': timestamp,
          });
          await _upsertContribution(
            profileId: profileId,
            collectionId: updated.id,
            assetId: reference.assetId,
            source: CollectionContributionSource.explicit,
            sourceId: provenance,
            revision: asset.revision,
            provenance: provenancePayload,
            createdAt: now,
          );
        }
      }
      if (savedAssetCount != expectedAssetCount) {
        throw StateError(
          'The selection page source yielded $savedAssetCount of '
          '$expectedAssetCount files.',
        );
      }
      if (!isSnapshotCurrent()) {
        throw StateError(
          'The library changed while this collection was being saved.',
        );
      }
      saved = updated;
    });
    return saved;
  }

  @override
  Future<void> renameCollection({
    required String profileId,
    required String collectionId,
    required String name,
  }) async {
    await _write(() async {
      final record = await _requireCollection(profileId, collectionId);
      record.name = _validatedName(name);
      record.updatedAt = DateTime.now();
      await _collections.put(record);
      if (record.kind == CollectionKind.person) {
        await _bumpPeopleOrganizationGenerations(profileId, <String>{
          collectionId,
        });
      }
    });
  }

  @override
  Future<void> setCoverAsset({
    required String profileId,
    required String collectionId,
    required String? assetId,
    String? faceAnchorId,
  }) async {
    await _write(() async {
      final record = await _requireCollection(profileId, collectionId);
      CollectionAssetRecord? coverAsset;
      if (assetId != null) {
        coverAsset = await _getAsset(profileId, assetId);
        if (coverAsset == null) {
          throw StateError('The requested cover asset is not profile-owned.');
        }
      }
      if (faceAnchorId != null) {
        if (record.kind != CollectionKind.person || assetId == null) {
          throw StateError(
            'Face covers require an asset in a person collection.',
          );
        }
        final anchor = await _anchors.get(_anchorRecordId(faceAnchorId));
        final assignment = await _assignments.get(
          _assignmentRecordId(faceAnchorId),
        );
        final selectedAsset = coverAsset;
        if (anchor == null ||
            anchor.anchorId != faceAnchorId ||
            anchor.profileId != profileId ||
            anchor.assetId != assetId ||
            assignment == null ||
            assignment.anchorId != faceAnchorId ||
            assignment.profileId != profileId ||
            assignment.personCollectionId != collectionId ||
            selectedAsset == null ||
            selectedAsset.availability !=
                CollectionAssetAvailability.available ||
            selectedAsset.type != MediaType.image ||
            selectedAsset.revision != anchor.revision ||
            selectedAsset.mediaId != anchor.mediaId ||
            p.normalize(selectedAsset.path) != p.normalize(anchor.path)) {
          throw StateError(
            'The requested face is no longer assigned to this person.',
          );
        }

        final media = await _isar.collection<MediaCollection>().get(
          mediaCollectionIdFromMediaId(anchor.mediaId),
        );
        if (media == null ||
            media.mediaId != anchor.mediaId ||
            media.type != MediaType.image ||
            p.normalize(media.path) != p.normalize(anchor.path) ||
            media.type != selectedAsset.type ||
            media.size != selectedAsset.size ||
            !media.lastModified.isAtSameMomentAs(selectedAsset.lastModified) ||
            collectionAssetRevision(
                  size: media.size,
                  lastModified: media.lastModified,
                ) !=
                anchor.revision) {
          throw StateError('The requested face belongs to a stale photo.');
        }
        final visibleRoots = await _isar
            .collection<DirectoryCollection>()
            .filter()
            .profileIdsElementEqualTo(profileId)
            .findAll();
        final normalizedPath = p.normalize(media.path);
        final isProfileVisible = visibleRoots.any((root) {
          return root.path.isNotEmpty &&
              p.isWithin(p.normalize(root.path), normalizedPath);
        });
        if (!isProfileVisible) {
          throw StateError('The requested face is no longer profile-visible.');
        }
      }
      record.coverAssetId = assetId;
      // A plain asset cover intentionally clears any previously selected crop.
      record.coverFaceAnchorId = faceAnchorId;
      record.updatedAt = DateTime.now();
      await _collections.put(record);
    });
  }

  @override
  Future<CollectionMemberPage> getMembers({
    required String profileId,
    required String collectionId,
    String? afterAssetId,
    int limit = 100,
  }) async {
    await _ensureReady();
    await _requireCollection(profileId, collectionId);
    final pageLimit = _boundedLimit(limit, maximum: 100);
    // Ordered paging on the `assetId` value index keeps the range scan
    // ordered and lets Isar expose the post-filter sort stage; the
    // profile/collection predicates stay as filters for isolation.
    final rows = afterAssetId == null
        ? await _members
              .where()
              .anyAssetId()
              .filter()
              .profileIdEqualTo(profileId)
              .and()
              .collectionIdEqualTo(collectionId)
              .sortByAssetId()
              .limit(pageLimit + 1)
              .findAll()
        : await _members
              .where()
              .assetIdGreaterThan(afterAssetId)
              .filter()
              .profileIdEqualTo(profileId)
              .and()
              .collectionIdEqualTo(collectionId)
              .sortByAssetId()
              .limit(pageLimit + 1)
              .findAll();
    final hasMore = rows.length > pageLimit;
    final visibleRows = rows.take(pageLimit).toList(growable: false);
    final members = await _hydrateMembers(visibleRows);
    // Prefix equality on the composite index scopes both counts without a
    // full filter scan.
    final totalCount = await _members
        .where()
        .collectionIdProfileIdEqualToAnyAssetId(collectionId, profileId)
        .count();
    final availableCount = await _members
        .where()
        .collectionIdProfileIdEqualToAnyAssetId(collectionId, profileId)
        .filter()
        .availabilityEqualTo(CollectionAssetAvailability.available)
        .count();
    return CollectionMemberPage(
      members: List<CollectionMember>.unmodifiable(members),
      nextCursor: hasMore && visibleRows.isNotEmpty
          ? visibleRows.last.assetId
          : null,
      hasMore: hasMore,
      totalCount: totalCount,
      availableCount: availableCount,
    );
  }

  @override
  Future<CollectionMember?> getMember({
    required String profileId,
    required String collectionId,
    required String assetId,
  }) async {
    await _ensureReady();
    await _requireCollection(profileId, collectionId);
    final row = await _members.get(_memberRecordId(collectionId, assetId));
    if (row == null ||
        row.profileId != profileId ||
        row.collectionId != collectionId ||
        row.assetId != assetId) {
      return null;
    }
    return _toMember(row);
  }

  @override
  Future<CollectionMemberWindow> getMemberWindow({
    required String profileId,
    required String collectionId,
    required String anchorAssetId,
    int before = 100,
    int after = 100,
  }) async {
    await _ensureReady();
    await _requireCollection(profileId, collectionId);
    final beforeLimit = _boundedLimit(before, maximum: 100);
    final afterLimit = _boundedLimit(after, maximum: 100);
    final anchor = await _members.get(
      _memberRecordId(collectionId, anchorAssetId),
    );
    if (anchor == null ||
        anchor.profileId != profileId ||
        anchor.collectionId != collectionId) {
      return const CollectionMemberWindow(
        members: <CollectionMember>[],
        anchorIndex: -1,
        hasEarlier: false,
        hasLater: false,
      );
    }

    // Isar query builders are mutable. Each directional range needs its own
    // builder or the second range can inherit the first range's predicate.
    final previousQuery = _members
        .where()
        .assetIdLessThan(anchorAssetId)
        .filter()
        .profileIdEqualTo(profileId)
        .and()
        .collectionIdEqualTo(collectionId);
    final nextQuery = _members
        .where()
        .assetIdGreaterThan(anchorAssetId)
        .filter()
        .profileIdEqualTo(profileId)
        .and()
        .collectionIdEqualTo(collectionId);
    final previousRows = beforeLimit == 0
        ? <CollectionMemberRecord>[]
        : await previousQuery
              .sortByAssetIdDesc()
              .limit(beforeLimit + 1)
              .findAll();
    final nextRows = afterLimit == 0
        ? <CollectionMemberRecord>[]
        : await nextQuery.sortByAssetId().limit(afterLimit + 1).findAll();
    final hasEarlier = previousRows.length > beforeLimit;
    final hasLater = nextRows.length > afterLimit;
    final previous = previousRows.take(beforeLimit).toList(growable: false);
    previous.sort((left, right) => left.assetId.compareTo(right.assetId));
    final following = nextRows.take(afterLimit).toList(growable: false);
    final rows = <CollectionMemberRecord>[...previous, anchor, ...following];
    final members = await _hydrateMembers(rows);
    return CollectionMemberWindow(
      members: List<CollectionMember>.unmodifiable(members),
      anchorIndex: previous.length,
      hasEarlier: hasEarlier,
      hasLater: hasLater,
    );
  }

  @override
  Future<void> addExplicitMembers({
    required String profileId,
    required String collectionId,
    required List<CollectionAsset> assets,
    required String provenance,
  }) async {
    await _write(() async {
      final collection = await _requireCollection(profileId, collectionId);
      for (final asset in _uniqueAssets(assets)) {
        _validateAssetKind(collection.kind, asset.type);
        final reference = await _ensureAssetRecord(
          profileId: profileId,
          asset: asset,
        );
        await _upsertContribution(
          profileId: profileId,
          collectionId: collectionId,
          assetId: reference.assetId,
          source: CollectionContributionSource.explicit,
          sourceId: provenance,
          revision: asset.revision,
          provenance: provenance,
          createdAt: DateTime.now(),
        );
      }
    });
  }

  @override
  Future<void> addExplicitMemberPages({
    required String profileId,
    required String collectionId,
    required Stream<ManualCollectionSavePage> pages,
    required int expectedAssetCount,
    required String provenance,
    required bool Function() isSnapshotCurrent,
  }) async {
    if (expectedAssetCount < 1) {
      throw ArgumentError.value(
        expectedAssetCount,
        'expectedAssetCount',
        'Must be positive.',
      );
    }
    if (!isSnapshotCurrent()) {
      throw StateError('The library changed after this selection was shown.');
    }

    final now = DateTime.now();
    await _write(() async {
      if (!isSnapshotCurrent()) {
        throw StateError('The library changed after this selection was shown.');
      }
      final collection = await _requireCollection(profileId, collectionId);
      final visibleRoots = await _isar
          .collection<DirectoryCollection>()
          .filter()
          .profileIdsElementEqualTo(profileId)
          .findAll();
      final seenPaths = <String>{};
      var savedAssetCount = 0;
      await for (final page in pages) {
        if (!isSnapshotCurrent()) {
          throw StateError(
            'The library changed after this selection was shown.',
          );
        }
        if (page.assets.length > 256) {
          throw ArgumentError('Explicit member pages are limited to 256.');
        }
        final catalogAssets = await _resolveCurrentCatalogAssets(
          profileId: profileId,
          assets: page.assets,
        );
        for (final asset in page.assets) {
          savedAssetCount += 1;
          if (savedAssetCount > expectedAssetCount) {
            throw StateError('The selection page source yielded extra files.');
          }
          _validateAssetKind(collection.kind, asset.type);
          if (!seenPaths.add(p.normalize(asset.path))) {
            throw StateError('The selection page source yielded a duplicate.');
          }
          await _validateCurrentVisibleAsset(
            profileId: profileId,
            asset: asset,
            visibleRoots: visibleRoots,
            catalogAssets: catalogAssets,
          );
          final reference = await _ensureAssetRecord(
            profileId: profileId,
            asset: asset,
          );
          await _upsertContribution(
            profileId: profileId,
            collectionId: collectionId,
            assetId: reference.assetId,
            source: CollectionContributionSource.explicit,
            sourceId: provenance,
            revision: asset.revision,
            provenance: provenance,
            createdAt: now,
          );
        }
      }
      if (savedAssetCount != expectedAssetCount) {
        throw StateError(
          'The selection page source yielded $savedAssetCount of '
          '$expectedAssetCount files.',
        );
      }
      if (!isSnapshotCurrent()) {
        throw StateError(
          'The library changed while these files were being added.',
        );
      }
    });
  }

  @override
  Future<void> removeExplicitMember({
    required String profileId,
    required String collectionId,
    required String assetId,
  }) async {
    await _write(() async {
      await _requireCollection(profileId, collectionId);
      final records = await _contributions
          .filter()
          .profileIdEqualTo(profileId)
          .and()
          .collectionIdEqualTo(collectionId)
          .and()
          .assetIdEqualTo(assetId)
          .and()
          .sourceEqualTo(CollectionContributionSource.explicit)
          .findAll();
      if (records.isNotEmpty) {
        await _contributions.deleteAll(records.map((row) => row.id).toList());
        await _syncMember(profileId, collectionId, assetId);
      }
    });
  }

  @override
  Future<void> removeMember({
    required String profileId,
    required String collectionId,
    required String assetId,
    required String revision,
  }) => removeMembers(
    profileId: profileId,
    collectionId: collectionId,
    revisionsByAssetId: <String, String>{assetId: revision},
  );

  @override
  Future<void> removeMembers({
    required String profileId,
    required String collectionId,
    required Map<String, String> revisionsByAssetId,
  }) async {
    if (revisionsByAssetId.isEmpty) {
      return;
    }
    if (revisionsByAssetId.keys.any((assetId) => assetId.isEmpty) ||
        revisionsByAssetId.values.any((revision) => revision.isEmpty)) {
      throw ArgumentError('Asset ids and revisions must not be empty.');
    }
    await _write(() async {
      final collection = await _requireCollection(profileId, collectionId);
      final changedPersonIds = <String>{};
      for (final entry in revisionsByAssetId.entries) {
        final assetId = entry.key;
        final revision = entry.value;
        final asset = await _getAsset(profileId, assetId);
        if (asset == null || asset.revision != revision) {
          throw StateError('A selected collection file changed.');
        }
        if (collection.kind == CollectionKind.person) {
          final unassigned = await _unassignPersonPhotoAtRevision(
            profileId: profileId,
            collectionId: collectionId,
            assetId: assetId,
            revision: revision,
          );
          if (unassigned) {
            changedPersonIds.add(collectionId);
          }
        }
        final records = await _contributions
            .filter()
            .profileIdEqualTo(profileId)
            .and()
            .collectionIdEqualTo(collectionId)
            .and()
            .assetIdEqualTo(assetId)
            .findAll();
        if (records.isNotEmpty) {
          await _contributions.deleteAll(records.map((row) => row.id).toList());
        }
        await _syncMember(profileId, collectionId, assetId);
        await _putDecision(
          CollectionDecisionRecord(
            decisionId: _photoRemovalDecisionId(
              profileId,
              collectionId,
              assetId,
              revision,
            ),
            profileId: profileId,
            kind: CollectionDecisionKind.photoRemoved,
            collectionId: collection.collectionId,
            assetId: assetId,
            revision: revision,
            reason: 'member removed',
            createdAt: DateTime.now(),
          ),
        );
        await _removeSubjectCandidateForCollectionAsset(
          profileId,
          collectionId,
          assetId,
        );
        await _prunePersonSuggestionsForAsset(
          profileId: profileId,
          collectionId: collectionId,
          assetId: assetId,
        );
      }
      await _bumpPeopleOrganizationGenerations(profileId, changedPersonIds);
    });
  }

  @override
  Future<void> confirmSubjectSuggestion({
    required String profileId,
    required String collectionId,
    required String name,
    required SubjectCollectionRule rule,
    required List<CollectionAsset> assets,
    required String recipe,
  }) async {
    final now = DateTime.now();
    await _write(() async {
      final existing = await _collections.get(
        _collectionRecordId(collectionId),
      );
      if (existing != null &&
          (existing.profileId != profileId ||
              existing.kind != CollectionKind.subject)) {
        throw StateError('Subject collection id is already in use.');
      }
      final collection = CollectionEntity(
        id: collectionId,
        profileId: profileId,
        kind: CollectionKind.subject,
        name: existing?.name ?? _validatedName(name),
        coverAssetId: existing?.coverAssetId,
        coverFaceAnchorId: existing?.coverFaceAnchorId,
        isInitializingSubjectCandidates:
            existing?.isInitializingSubjectCandidates ?? false,
        subjectCandidateBootstrapRevision:
            existing?.subjectCandidateBootstrapRevision ?? 0,
        subjectCandidateBootstrapError:
            existing?.subjectCandidateBootstrapError,
        subjectRule:
            existing?.toDomain().subjectRule ??
            _validateRule(CollectionKind.subject, rule),
        createdAt: existing?.createdAt ?? now,
        updatedAt: now,
      );
      if (existing != null &&
          existing.subjectLabel != rule.visionLabel.trim()) {
        throw StateError('A subject collection cannot change its Vision rule.');
      }
      await _collections.put(collection.toRecord());
      for (final asset in _uniqueAssets(assets)) {
        _validateAssetKind(CollectionKind.subject, asset.type);
        final reference = await _ensureAssetRecord(
          profileId: profileId,
          asset: asset,
        );
        await _upsertContribution(
          profileId: profileId,
          collectionId: collectionId,
          assetId: reference.assetId,
          source: CollectionContributionSource.subject,
          sourceId: rule.visionLabel,
          revision: asset.revision,
          provenance: jsonEncode(<String, Object?>{
            'recipe': recipe,
            'visionLabel': rule.visionLabel,
          }),
          createdAt: now,
        );
        await _removeSubjectCandidateForCollectionAsset(
          profileId,
          collectionId,
          reference.assetId,
        );
      }
    });
  }

  @override
  Future<void> confirmSubjectSuggestionFromEvidence({
    required String profileId,
    required String collectionId,
    required String name,
    required SubjectCollectionRule rule,
    required String recipe,
    required String rootScopeKey,
  }) async {
    final now = DateTime.now();
    await _write(() async {
      final existing = await _collections.get(
        _collectionRecordId(collectionId),
      );
      if (existing != null &&
          (existing.profileId != profileId ||
              existing.kind != CollectionKind.subject)) {
        throw StateError('Subject collection id is already in use.');
      }
      final validRule = _validateRule(CollectionKind.subject, rule)!;
      if (existing != null &&
          existing.subjectLabel != validRule.visionLabel.trim()) {
        throw StateError('A subject collection cannot change its Vision rule.');
      }
      final collection = CollectionEntity(
        id: collectionId,
        profileId: profileId,
        kind: CollectionKind.subject,
        name: existing?.name ?? _validatedName(name),
        coverAssetId: existing?.coverAssetId,
        coverFaceAnchorId: existing?.coverFaceAnchorId,
        isInitializingSubjectCandidates:
            existing?.isInitializingSubjectCandidates ?? false,
        subjectCandidateBootstrapRevision:
            existing?.subjectCandidateBootstrapRevision ?? 0,
        subjectCandidateBootstrapError:
            existing?.subjectCandidateBootstrapError,
        subjectRule: existing?.toDomain().subjectRule ?? validRule,
        createdAt: existing?.createdAt ?? now,
        updatedAt: now,
      );
      await _collections.put(collection.toRecord());

      final sourceId = '$recipe\u001f${validRule.visionLabel}';
      String? afterAssetId;
      var strongFileCount = 0;
      while (true) {
        var query = _subjectEvidence
            .filter()
            .profileIdEqualTo(profileId)
            .and()
            .recipeEqualTo(recipe)
            .and()
            .rootScopeKeyEqualTo(rootScopeKey)
            .and()
            .visionLabelEqualTo(validRule.visionLabel)
            .and()
            .confidenceGreaterThan(validRule.strongConfidence, include: true);
        if (afterAssetId != null) {
          query = query.assetIdGreaterThan(afterAssetId);
        }
        final evidenceRows = await query.sortByAssetId().limit(256).findAll();
        if (evidenceRows.isEmpty) {
          break;
        }
        for (final evidence in evidenceRows) {
          afterAssetId = evidence.assetId;
          final asset = await _getAsset(profileId, evidence.assetId);
          if (asset == null ||
              asset.revision != evidence.revision ||
              asset.availability != CollectionAssetAvailability.available ||
              !isPathInSubjectDirectoryFilter(
                asset.path,
                collection.subjectRule!.directoryPaths,
              )) {
            continue;
          }
          _validateAssetKind(CollectionKind.subject, asset.type);
          strongFileCount += 1;
          await _upsertContribution(
            profileId: profileId,
            collectionId: collectionId,
            assetId: asset.assetId,
            source: CollectionContributionSource.subject,
            sourceId: sourceId,
            revision: evidence.revision,
            provenance: jsonEncode(<String, Object?>{
              'recipe': recipe,
              'visionLabel': validRule.visionLabel,
              'confidence': evidence.confidence,
              'rootScopeKey': rootScopeKey,
            }),
            createdAt: now,
          );
        }
        if (evidenceRows.length < 256) {
          break;
        }
      }
      if (strongFileCount < validRule.minimumStrongFiles) {
        throw StateError(
          'Too few current strong matches to confirm this subject.',
        );
      }

      // Persist possible matches as bounded, one-row-per-file review candidates.
      afterAssetId = null;
      while (true) {
        var query = _subjectEvidence
            .filter()
            .profileIdEqualTo(profileId)
            .and()
            .recipeEqualTo(recipe)
            .and()
            .rootScopeKeyEqualTo(rootScopeKey)
            .and()
            .visionLabelEqualTo(validRule.visionLabel)
            .and()
            .confidenceGreaterThan(validRule.possibleConfidence, include: true);
        if (afterAssetId != null) {
          query = query.assetIdGreaterThan(afterAssetId);
        }
        final evidenceRows = await query.sortByAssetId().limit(256).findAll();
        if (evidenceRows.isEmpty) {
          break;
        }
        for (final evidence in evidenceRows) {
          afterAssetId = evidence.assetId;
          await _upsertSubjectCandidateRecord(
            profileId: profileId,
            collectionId: collectionId,
            assetId: evidence.assetId,
            revision: evidence.revision,
            recipe: recipe,
            rootScopeKey: rootScopeKey,
            visionLabel: validRule.visionLabel,
            confidence: evidence.confidence,
            bestVideoTimestampMs: evidence.bestVideoTimestampMs,
            updatedAt: evidence.updatedAt,
          );
        }
        if (evidenceRows.length < 256) {
          break;
        }
      }
    });
  }

  @override
  Future<void> reconcileSubjectCandidatesForAsset({
    required SubjectAssetEvidence evidence,
  }) async {
    if (evidence.profileId.isEmpty ||
        evidence.assetId.isEmpty ||
        evidence.revision.isEmpty ||
        evidence.recipe.isEmpty) {
      throw ArgumentError('Subject candidate evidence identity is incomplete.');
    }
    await _write(() async {
      final asset = await _getAsset(evidence.profileId, evidence.assetId);
      if (asset == null ||
          asset.revision != evidence.revision ||
          asset.availability != CollectionAssetAvailability.available) {
        await _removeSubjectCandidatesForAssetInTxn(
          evidence.profileId,
          evidence.assetId,
        );
        return;
      }
      final labelsByName = <String, SubjectLabelEvidence>{};
      for (final label in evidence.labels) {
        if (label.visionLabel.isEmpty ||
            !label.confidence.isFinite ||
            label.confidence < 0 ||
            label.confidence > 1) {
          continue;
        }
        final previous = labelsByName[label.visionLabel];
        if (previous == null || label.confidence > previous.confidence) {
          labelsByName[label.visionLabel] = label;
        }
      }

      String? afterCollectionId;
      while (true) {
        var query = _collections
            .where()
            .anyId()
            .filter()
            .profileIdEqualTo(evidence.profileId)
            .and()
            .kindEqualTo(CollectionKind.subject);
        if (afterCollectionId != null) {
          query = query.collectionIdGreaterThan(afterCollectionId);
        }
        final rows = await query.sortByCollectionId().limit(257).findAll();
        if (rows.isEmpty) {
          break;
        }
        for (final collection in rows.take(256)) {
          afterCollectionId = collection.collectionId;
          final label = labelsByName[collection.subjectLabel];
          if (collection.subjectLabel == null ||
              label == null ||
              label.confidence < (collection.possibleConfidence ?? 0.20)) {
            await _removeSubjectCandidateForCollectionAsset(
              evidence.profileId,
              collection.collectionId,
              evidence.assetId,
            );
            continue;
          }
          await _upsertSubjectCandidateRecord(
            profileId: evidence.profileId,
            collectionId: collection.collectionId,
            assetId: evidence.assetId,
            revision: evidence.revision,
            recipe: evidence.recipe,
            rootScopeKey: evidence.rootScopeKey,
            visionLabel: label.visionLabel,
            confidence: label.confidence,
            bestVideoTimestampMs: label.bestVideoTimestampMs,
            updatedAt: evidence.updatedAt,
          );
        }
        if (rows.length <= 256) {
          break;
        }
      }
    });
  }

  @override
  Future<void> removeSubjectCandidatesForAsset({
    required String profileId,
    required String assetId,
    String? recipe,
    String? rootScopeKey,
  }) async {
    if (profileId.isEmpty || assetId.isEmpty) {
      throw ArgumentError('Subject candidate identity is incomplete.');
    }
    await _write(
      () => _removeSubjectCandidatesForAssetInTxn(
        profileId,
        assetId,
        recipe: recipe,
        rootScopeKey: rootScopeKey,
      ),
    );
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
    if (candidates.isEmpty) {
      return;
    }
    final uniqueCandidates = <String, SubjectEvidenceSelection>{};
    for (final candidate in candidates) {
      if (candidate.assetId.isEmpty ||
          candidate.revision.isEmpty ||
          !candidate.confidence.isFinite ||
          candidate.confidence < 0 ||
          candidate.confidence > 1 ||
          (candidate.bestVideoTimestampMs != null &&
              candidate.bestVideoTimestampMs! < 0)) {
        throw ArgumentError('Subject evidence selection is invalid.');
      }
      uniqueCandidates[candidate.assetId] = candidate;
    }

    final now = DateTime.now();
    await _write(() async {
      final collection = await _requireCollection(profileId, collectionId);
      if (collection.kind != CollectionKind.subject ||
          collection.subjectLabel != visionLabel.trim()) {
        throw StateError('Selected evidence does not match this subject rule.');
      }
      final rule = collection.toDomain().subjectRule!;
      for (final candidate in uniqueCandidates.values) {
        final asset = await _getAsset(profileId, candidate.assetId);
        if (asset == null ||
            asset.availability != CollectionAssetAvailability.available ||
            asset.revision != candidate.revision) {
          throw StateError(
            'A selected subject file changed or is unavailable.',
          );
        }
        _validateAssetKind(CollectionKind.subject, asset.type);
        final evidence = await _subjectEvidence
            .filter()
            .profileIdEqualTo(profileId)
            .and()
            .assetIdEqualTo(candidate.assetId)
            .and()
            .recipeEqualTo(recipe)
            .and()
            .rootScopeKeyEqualTo(rootScopeKey)
            .and()
            .visionLabelEqualTo(visionLabel.trim())
            .and()
            .revisionEqualTo(candidate.revision)
            .findFirst();
        if (evidence == null ||
            evidence.confidence < rule.possibleConfidence ||
            evidence.confidence != candidate.confidence) {
          throw StateError('Selected subject evidence is no longer current.');
        }
        final rejected = await _decisions
            .filter()
            .profileIdEqualTo(profileId)
            .and()
            .collectionIdEqualTo(collectionId)
            .and()
            .assetIdEqualTo(candidate.assetId)
            .and()
            .revisionEqualTo(candidate.revision)
            .and()
            .kindEqualTo(CollectionDecisionKind.photoRemoved)
            .findFirst();
        if (rejected?.reason?.startsWith('subject candidate rejected:') ==
            true) {
          throw StateError('A selected subject file was already rejected.');
        }
        await _upsertContribution(
          profileId: profileId,
          collectionId: collectionId,
          assetId: candidate.assetId,
          source: CollectionContributionSource.subject,
          sourceId: '$recipe\u001f${visionLabel.trim()}',
          revision: candidate.revision,
          provenance: jsonEncode(<String, Object?>{
            'recipe': recipe,
            'visionLabel': visionLabel.trim(),
            'confidence': candidate.confidence,
            'rootScopeKey': rootScopeKey,
            if (candidate.bestVideoTimestampMs != null)
              'bestVideoTimestampMs': candidate.bestVideoTimestampMs,
          }),
          createdAt: now,
        );
        await _removeSubjectCandidateForCollectionAsset(
          profileId,
          collectionId,
          candidate.assetId,
        );
      }
      collection.updatedAt = now;
      await _collections.put(collection);
    });
  }

  @override
  Future<void> rejectSubjectCandidates({
    required String profileId,
    required String collectionId,
    required String visionLabel,
    required Map<String, String> revisionsByAssetId,
  }) async {
    if (revisionsByAssetId.isEmpty) {
      return;
    }
    if (revisionsByAssetId.keys.any((assetId) => assetId.isEmpty) ||
        revisionsByAssetId.values.any((revision) => revision.isEmpty)) {
      throw ArgumentError('Asset ids and revisions must not be empty.');
    }
    await _write(() async {
      final collection = await _requireCollection(profileId, collectionId);
      if (collection.kind != CollectionKind.subject ||
          collection.subjectLabel != visionLabel.trim()) {
        throw StateError('Selected evidence does not match this subject rule.');
      }
      final now = DateTime.now();
      for (final entry in revisionsByAssetId.entries) {
        final asset = await _getAsset(profileId, entry.key);
        if (asset == null ||
            asset.availability != CollectionAssetAvailability.available ||
            asset.revision != entry.value) {
          throw StateError(
            'A selected subject file changed or is unavailable.',
          );
        }
        await _putDecision(
          CollectionDecisionRecord(
            decisionId: _photoRemovalDecisionId(
              profileId,
              collectionId,
              entry.key,
              entry.value,
            ),
            profileId: profileId,
            kind: CollectionDecisionKind.photoRemoved,
            collectionId: collectionId,
            assetId: entry.key,
            revision: entry.value,
            reason: 'subject candidate rejected: ${visionLabel.trim()}',
            createdAt: now,
          ),
        );
        await _removeSubjectCandidateForCollectionAsset(
          profileId,
          collectionId,
          entry.key,
        );
      }
      collection.updatedAt = now;
      await _collections.put(collection);
    });
  }

  @override
  Future<Set<String>> getRejectedSubjectAssetIds({
    required String profileId,
    required String collectionId,
    required Map<String, String> revisionsByAssetId,
  }) async {
    await _ensureReady();
    if (revisionsByAssetId.isEmpty) {
      return const <String>{};
    }
    final collection = await getCollection(
      profileId: profileId,
      collectionId: collectionId,
    );
    if (collection?.kind != CollectionKind.subject) {
      return const <String>{};
    }
    final rejected = <String>{};
    for (final entry in revisionsByAssetId.entries) {
      final decision = await _decisions.get(
        _decisionRecordId(
          _photoRemovalDecisionId(
            profileId,
            collectionId,
            entry.key,
            entry.value,
          ),
        ),
      );
      if (decision?.profileId == profileId &&
          decision?.kind == CollectionDecisionKind.photoRemoved &&
          decision?.reason?.startsWith('subject candidate rejected:') == true) {
        rejected.add(entry.key);
      }
    }
    return Set<String>.unmodifiable(rejected);
  }

  @override
  Future<void> dismissSubjectSuggestion({
    required String profileId,
    required String visionLabel,
    required String recipe,
  }) async {
    final reason = '$recipe\u001f$visionLabel';
    await _write(() async {
      await _putDecision(
        CollectionDecisionRecord(
          decisionId: _subjectDismissalDecisionId(profileId, reason),
          profileId: profileId,
          kind: CollectionDecisionKind.subjectDismissed,
          reason: reason,
          createdAt: DateTime.now(),
        ),
      );
    });
  }

  @override
  Future<void> restoreSubjectSuggestion({
    required String profileId,
    required String visionLabel,
  }) async {
    final label = visionLabel.trim();
    if (label.isEmpty) {
      throw ArgumentError.value(visionLabel, 'visionLabel', 'Cannot be empty.');
    }
    await _write(() async {
      final dismissed = await _decisions
          .filter()
          .profileIdEqualTo(profileId)
          .and()
          .kindEqualTo(CollectionDecisionKind.subjectDismissed)
          .and()
          .reasonEndsWith('\u001f$label')
          .findAll();
      if (dismissed.isNotEmpty) {
        await _decisions.deleteAll(dismissed.map((row) => row.id).toList());
      }
    });
  }

  @override
  Future<void> deleteCollection({
    required String profileId,
    required String collectionId,
  }) async {
    await _write(() async {
      final collection = await _requireCollection(profileId, collectionId);
      if (collection.kind == CollectionKind.person) {
        await _bumpPeopleOrganizationGenerations(
          profileId,
          <String>{collectionId},
          deletedPersonCollectionIds: <String>{collectionId},
        );
      }
      await _contributions
          .filter()
          .profileIdEqualTo(profileId)
          .and()
          .collectionIdEqualTo(collectionId)
          .deleteAll();
      await _members
          .filter()
          .profileIdEqualTo(profileId)
          .and()
          .collectionIdEqualTo(collectionId)
          .deleteAll();
      await _assignments
          .filter()
          .profileIdEqualTo(profileId)
          .and()
          .personCollectionIdEqualTo(collectionId)
          .deleteAll();
      await _projections
          .filter()
          .profileIdEqualTo(profileId)
          .and()
          .collectionIdEqualTo(collectionId)
          .deleteAll();
      await _decisions
          .filter()
          .profileIdEqualTo(profileId)
          .and()
          .collectionIdEqualTo(collectionId)
          .deleteAll();
      await _decisions
          .filter()
          .profileIdEqualTo(profileId)
          .and()
          .relatedCollectionIdEqualTo(collectionId)
          .deleteAll();
      await _subjectCandidateBootstraps
          .filter()
          .profileIdEqualTo(profileId)
          .and()
          .collectionIdEqualTo(collectionId)
          .deleteAll();
      await _collections.delete(_collectionRecordId(collectionId));
    });
    _clearRuntimeSubjectCandidateBootstrapError(profileId, collectionId);
  }

  @override
  Future<List<CollectionDecision>> getDecisions({
    required String profileId,
    CollectionDecisionKind? kind,
  }) async {
    await _ensureReady();
    var query = _decisions.filter().profileIdEqualTo(profileId);
    if (kind != null) {
      query = query.kindEqualTo(kind);
    }
    final records = await query.sortByCreatedAt().findAll();
    return List<CollectionDecision>.unmodifiable(
      records.map((record) => record.toDomain()),
    );
  }

  @override
  Future<void> clearDerivedData({required String profileId}) async {
    await _write(() async {
      await _projections.filter().profileIdEqualTo(profileId).deleteAll();
      await _subjectEvidence.filter().profileIdEqualTo(profileId).deleteAll();
      await _issues.filter().profileIdEqualTo(profileId).deleteAll();
      await _subjectCandidateBootstraps
          .filter()
          .profileIdEqualTo(profileId)
          .deleteAll();
      final initializingCollections = await _collections
          .filter()
          .profileIdEqualTo(profileId)
          .and()
          .isInitializingSubjectCandidatesEqualTo(true)
          .findAll();
      for (final collection in initializingCollections) {
        collection.isInitializingSubjectCandidates = false;
        collection.subjectCandidateBootstrapRevision += 1;
        collection.subjectCandidateBootstrapError = null;
        await _collections.put(collection);
      }
      final activeJobs = await _jobs
          .filter()
          .profileIdEqualTo(profileId)
          .and()
          .statusEqualTo(CollectionAnalysisJobStatus.queued)
          .findAll();
      for (final job in activeJobs) {
        job.status = CollectionAnalysisJobStatus.paused;
        job.updatedAt = DateTime.now();
        await _jobs.put(job);
      }
      final runningJobs = await _jobs
          .filter()
          .profileIdEqualTo(profileId)
          .and()
          .statusEqualTo(CollectionAnalysisJobStatus.running)
          .findAll();
      for (final job in runningJobs) {
        job.status = CollectionAnalysisJobStatus.paused;
        job.updatedAt = DateTime.now();
        await _jobs.put(job);
      }
    });
    _clearRuntimeSubjectCandidateBootstrapErrorsForProfile(profileId);
  }

  @override
  Future<void> deleteProfile({required String profileId}) async {
    await _write(() async {
      final transfers = await _transfers
          .filter()
          .profileIdsElementEqualTo(profileId)
          .findAll();
      for (final transfer in transfers) {
        final remainingProfiles = transfer.profileIds
            .where((id) => id != profileId)
            .toList(growable: false);
        if (remainingProfiles.isEmpty) {
          await _transfers.delete(transfer.id);
          continue;
        }
        transfer.profileIds = remainingProfiles;
        if (transfer.initiatingProfileId == profileId) {
          transfer.initiatingProfileId = remainingProfiles.first;
        }
        transfer.updatedAt = DateTime.now();
        await _transfers.put(transfer);
      }

      await _collections.filter().profileIdEqualTo(profileId).deleteAll();
      await _subjectCandidateBootstraps
          .filter()
          .profileIdEqualTo(profileId)
          .deleteAll();
      await _assets.filter().profileIdEqualTo(profileId).deleteAll();
      await _contributions.filter().profileIdEqualTo(profileId).deleteAll();
      await _members.filter().profileIdEqualTo(profileId).deleteAll();
      await _anchors.filter().profileIdEqualTo(profileId).deleteAll();
      await _assignments.filter().profileIdEqualTo(profileId).deleteAll();
      await _decisions.filter().profileIdEqualTo(profileId).deleteAll();
      await _projections.filter().profileIdEqualTo(profileId).deleteAll();
      await _jobs.filter().profileIdEqualTo(profileId).deleteAll();
      await _subjectEvidence.filter().profileIdEqualTo(profileId).deleteAll();
      await _issues.filter().profileIdEqualTo(profileId).deleteAll();
    });
    _clearRuntimeSubjectCandidateBootstrapErrorsForProfile(profileId);
  }

  @override
  Future<CollectionAssetRef> ensureAsset({
    required String profileId,
    required CollectionAsset asset,
  }) async {
    late CollectionAssetRecord saved;
    await _write(() async {
      saved = await _ensureAssetRecord(profileId: profileId, asset: asset);
    });
    return saved.toDomain();
  }

  @override
  Future<CollectionAssetRefPage> pageAssetRefs({
    CollectionAssetRefCursor? after,
    String? path,
    bool includeDescendants = false,
    int limit = 256,
  }) async {
    await _ensureReady();
    final pageLimit = _boundedLimit(limit, maximum: 256);
    final normalizedPath = path == null ? null : p.normalize(path);
    var scanCursor = after?.isarId;
    var exhausted = false;
    var hasMore = false;
    var scanned = 0;
    const maximumScannedRows = 4096;
    final references = <CollectionAssetRef>[];

    while (!exhausted && scanned < maximumScannedRows) {
      final batchLimit = (maximumScannedRows - scanned).clamp(1, 256);
      final query = scanCursor == null
          ? _assets.where().anyId()
          : _assets.where().idGreaterThan(scanCursor);
      final batch = await query.limit(batchLimit).findAll();
      if (batch.isEmpty) {
        exhausted = true;
        break;
      }
      for (final record in batch) {
        if (!_matchesPath(record.path, normalizedPath, includeDescendants)) {
          scanCursor = record.id;
          scanned += 1;
          continue;
        }
        if (references.length == pageLimit) {
          hasMore = true;
          exhausted = true;
          break;
        }
        references.add(record.toDomain());
        scanCursor = record.id;
        scanned += 1;
      }
      if (exhausted) {
        break;
      }
      if (batch.length < batchLimit) {
        exhausted = true;
      }
    }
    if (!exhausted && scanned >= maximumScannedRows) {
      hasMore = true;
    }

    return CollectionAssetRefPage(
      references: List<CollectionAssetRef>.unmodifiable(references),
      nextCursor: scanCursor == null || (!hasMore && references.isEmpty)
          ? null
          : CollectionAssetRefCursor(scanCursor),
      hasMore: hasMore,
    );
  }

  @override
  Future<void> updateAssetRefs({
    required String profileId,
    required List<CollectionAssetRef> references,
    bool preserveEvidence = false,
  }) async {
    await _write(() async {
      final changedPersonIds = <String>{};
      for (final reference in references) {
        if (reference.profileId != profileId) {
          throw StateError('Cannot update another profile’s asset reference.');
        }
        final existing = await _assets.get(_assetRecordId(reference.assetId));
        if (existing == null || existing.assetId != reference.assetId) {
          throw StateError('Asset reference not found: ${reference.assetId}');
        }
        if (existing.profileId != profileId) {
          throw StateError('Asset reference is not profile-owned.');
        }
        final filteredTags = await _profileTagIds(profileId, reference.tagIds);
        final updated = CollectionAssetRecord(
          assetId: reference.assetId,
          profileId: profileId,
          mediaId: reference.mediaId,
          path: reference.path,
          name: reference.name,
          revision: reference.revision,
          type: reference.type,
          size: reference.size,
          lastModified: reference.lastModified,
          directoryId: reference.directoryId,
          tagIds: filteredTags,
          availability: reference.availability,
          lastObservedAt: reference.lastObservedAt,
          bookmarkData: reference.bookmarkData,
        );
        if (_assetSourceChanged(existing, updated)) {
          changedPersonIds.addAll(
            await _assignedPeopleForAsset(profileId, reference.assetId),
          );
        }
        await _assets.put(updated);
        if (preserveEvidence) {
          await _preserveAssetEvidenceRevision(
            previous: existing,
            updated: updated,
          );
        }
        await _updateAnchorLocations(
          updated,
          preserveRevision: preserveEvidence,
        );
        if (existing.revision != updated.revision ||
            existing.availability != updated.availability) {
          if (!(preserveEvidence &&
              updated.availability == CollectionAssetAvailability.available)) {
            await _removeSubjectCandidatesForAssetInTxn(
              profileId,
              reference.assetId,
            );
            await _prunePersonSuggestionsForAsset(
              profileId: profileId,
              assetId: reference.assetId,
              currentRevision:
                  updated.availability == CollectionAssetAvailability.available
                  ? updated.revision
                  : null,
            );
          }
        }
        await _updateMemberAvailability(
          profileId,
          reference.assetId,
          reference.availability,
        );
      }
      await _bumpPeopleOrganizationGenerations(profileId, changedPersonIds);
    });
  }

  @override
  Future<void> remapSubjectDirectoryPaths({
    required String sourcePath,
    required String destinationPath,
  }) async {
    if (!p.isAbsolute(sourcePath) || !p.isAbsolute(destinationPath)) {
      throw ArgumentError('Subject directory remaps require absolute paths.');
    }
    final normalizedSourcePath = p.normalize(sourcePath);
    final normalizedDestinationPath = p.normalize(destinationPath);
    if (normalizedSourcePath == normalizedDestinationPath) {
      return;
    }

    await _write(() async {
      String? afterCollectionId;
      while (true) {
        var query = _collections.where().anyId().filter().kindEqualTo(
          CollectionKind.subject,
        );
        if (afterCollectionId != null) {
          query = query.collectionIdGreaterThan(afterCollectionId);
        }
        final rows = await query.sortByCollectionId().limit(257).findAll();
        if (rows.isEmpty) {
          return;
        }

        for (final collection in rows.take(256)) {
          afterCollectionId = collection.collectionId;
          final currentPaths = canonicalSubjectDirectoryPaths(
            collection.subjectDirectoryPaths,
          );
          if (currentPaths.isEmpty) {
            continue;
          }

          final rebasedPaths = canonicalSubjectDirectoryPaths(
            currentPaths.map((directoryPath) {
              if (directoryPath != normalizedSourcePath &&
                  !p.isWithin(normalizedSourcePath, directoryPath)) {
                return directoryPath;
              }
              final relativePath = p.relative(
                directoryPath,
                from: normalizedSourcePath,
              );
              return relativePath == '.'
                  ? normalizedDestinationPath
                  : p.normalize(
                      p.join(normalizedDestinationPath, relativePath),
                    );
            }),
          );
          if (_sameStringLists(currentPaths, rebasedPaths)) {
            continue;
          }
          collection
            ..subjectDirectoryPaths = List<String>.of(rebasedPaths)
            ..updatedAt = DateTime.now();
          await _collections.put(collection);
        }

        if (rows.length <= 256) {
          return;
        }
      }
    });
  }

  @override
  Future<void> markAssetUnavailable({
    required String profileId,
    required String assetId,
    required CollectionAssetAvailability reason,
  }) async {
    if (reason == CollectionAssetAvailability.available) {
      throw ArgumentError.value(reason, 'reason', 'Must indicate unavailable.');
    }
    await _write(() async {
      final record = await _getAsset(profileId, assetId);
      if (record == null) {
        return;
      }
      final changedPersonIds = record.availability == reason
          ? <String>{}
          : await _assignedPeopleForAsset(profileId, assetId);
      record.availability = reason;
      record.lastObservedAt = DateTime.now();
      await _assets.put(record);
      await _updateMemberAvailability(profileId, assetId, reason);
      await _removeSubjectCandidatesForAssetInTxn(profileId, assetId);
      await _prunePersonSuggestionsForAsset(
        profileId: profileId,
        assetId: assetId,
      );
      await _bumpPeopleOrganizationGenerations(profileId, changedPersonIds);
    });
  }

  @override
  Future<String> locateAsset({
    required String profileId,
    required String assetId,
    required CollectionAsset currentAsset,
  }) async {
    if (assetId.isEmpty ||
        currentAsset.mediaId.isEmpty ||
        currentAsset.path.trim().isEmpty ||
        currentAsset.revision.isEmpty ||
        currentAsset.size < 0) {
      throw ArgumentError('The selected indexed file is incomplete.');
    }
    final normalizedPath = p.normalize(currentAsset.path.trim());
    return _write(() async {
      final previous = await _getAsset(profileId, assetId);
      if (previous == null) {
        throw StateError('The unavailable collection asset was not found.');
      }
      final pathMatches = await _assets
          .filter()
          .profileIdEqualTo(profileId)
          .and()
          .pathEqualTo(normalizedPath, caseSensitive: true)
          .findAll();
      if (pathMatches.length > 1) {
        throw StateError(
          'Several collection identities already point to this file. '
          'Resolve the duplicate before locating it.',
        );
      }
      final existingTarget = pathMatches.isEmpty ? null : pathMatches.single;
      final targetAssetId = existingTarget?.assetId ?? assetId;
      final changedPersonIds = await _assignedPeopleForAsset(
        profileId,
        assetId,
      );
      if (targetAssetId != assetId) {
        changedPersonIds.addAll(
          await _assignedPeopleForAsset(profileId, targetAssetId),
        );
      }
      if (currentAsset.assetId != null &&
          currentAsset.assetId != targetAssetId &&
          currentAsset.assetId != assetId) {
        throw StateError(
          'The selected file identity changed. Reload and retry.',
        );
      }

      final sourceContributions = await _contributions
          .filter()
          .profileIdEqualTo(profileId)
          .and()
          .assetIdEqualTo(assetId)
          .findAll();
      final collectionIds = sourceContributions
          .map((contribution) => contribution.collectionId)
          .toSet();
      for (final collectionId in collectionIds) {
        final collection = await _requireCollection(profileId, collectionId);
        _validateAssetKind(collection.kind, currentAsset.type);
      }

      final tags = await _profileTagIds(profileId, currentAsset.tagIds);
      final target = CollectionAssetRecord(
        assetId: targetAssetId,
        profileId: profileId,
        mediaId: currentAsset.mediaId,
        path: normalizedPath,
        name: p.basename(normalizedPath).isEmpty
            ? previous.name
            : p.basename(normalizedPath),
        revision: currentAsset.revision,
        type: currentAsset.type,
        size: currentAsset.size,
        lastModified: currentAsset.lastModified,
        directoryId: currentAsset.directoryId.isEmpty
            ? existingTarget?.directoryId ?? previous.directoryId
            : currentAsset.directoryId,
        tagIds: tags,
        availability: CollectionAssetAvailability.available,
        lastObservedAt: DateTime.now(),
        bookmarkData: currentAsset.bookmarkData,
      );
      await _assets.put(target);

      if (targetAssetId == assetId) {
        await _updateAnchorLocations(target);
        if (previous.revision != target.revision ||
            previous.availability != target.availability) {
          await _removeSubjectCandidatesForAssetInTxn(profileId, assetId);
          await _prunePersonSuggestionsForAsset(
            profileId: profileId,
            assetId: assetId,
          );
        }
        await _updateMemberAvailability(
          profileId,
          assetId,
          CollectionAssetAvailability.available,
        );
        if (_assetSourceChanged(previous, target)) {
          await _bumpPeopleOrganizationGenerations(profileId, changedPersonIds);
        }
        return assetId;
      }

      for (final contribution in sourceContributions) {
        final duplicate = await _contributions
            .filter()
            .profileIdEqualTo(profileId)
            .and()
            .collectionIdEqualTo(contribution.collectionId)
            .and()
            .assetIdEqualTo(targetAssetId)
            .and()
            .sourceEqualTo(contribution.source)
            .and()
            .sourceIdEqualTo(contribution.sourceId)
            .findFirst();
        if (duplicate != null &&
            contribution.source == CollectionContributionSource.face) {
          throw StateError(
            'The located file already has this face assignment. '
            'Review the duplicate person reference first.',
          );
        }
        final sourceId = duplicate == null
            ? contribution.sourceId
            : '${contribution.sourceId}\u001flocated-from:$assetId';
        await _contributions.put(
          CollectionContributionRecord(
            contributionId: _contributionStableId(
              profileId,
              contribution.collectionId,
              targetAssetId,
              contribution.source,
              sourceId,
            ),
            profileId: profileId,
            collectionId: contribution.collectionId,
            assetId: targetAssetId,
            source: contribution.source,
            sourceId: sourceId,
            revision: contribution.revision,
            provenance: contribution.provenance,
            createdAt: contribution.createdAt,
          ),
        );
      }
      if (sourceContributions.isNotEmpty) {
        await _contributions.deleteAll(
          sourceContributions.map((row) => row.id).toList(growable: false),
        );
      }

      final anchors = await _anchors
          .filter()
          .profileIdEqualTo(profileId)
          .and()
          .assetIdEqualTo(assetId)
          .findAll();
      for (final anchor in anchors) {
        anchor
          ..assetId = targetAssetId
          ..mediaId = currentAsset.mediaId
          ..path = normalizedPath;
      }
      if (anchors.isNotEmpty) {
        await _anchors.putAll(anchors);
      }
      await _removeSubjectCandidatesForAssetInTxn(profileId, assetId);
      await _prunePersonSuggestionsForAsset(
        profileId: profileId,
        assetId: assetId,
      );

      final sourceDecisions = await _decisions
          .filter()
          .profileIdEqualTo(profileId)
          .and()
          .assetIdEqualTo(assetId)
          .findAll();
      for (final decision in sourceDecisions) {
        final oldId = decision.decisionId;
        decision.assetId = targetAssetId;
        if (decision.kind == CollectionDecisionKind.photoRemoved &&
            decision.collectionId != null &&
            decision.revision != null) {
          decision.decisionId = _photoRemovalDecisionId(
            profileId,
            decision.collectionId!,
            targetAssetId,
            decision.revision!,
          );
        }
        final collision = await _decisions.get(
          _decisionRecordId(decision.decisionId),
        );
        if (collision != null && collision.id != decision.id) {
          await _decisions.delete(decision.id);
        } else {
          await _decisions.put(decision);
          if (oldId != decision.decisionId) {
            await _decisions.delete(_decisionRecordId(oldId));
          }
        }
      }

      final coveredCollections = await _collections
          .filter()
          .profileIdEqualTo(profileId)
          .and()
          .coverAssetIdEqualTo(assetId)
          .findAll();
      for (final collection in coveredCollections) {
        collection
          ..coverAssetId = targetAssetId
          ..coverFaceAnchorId = null
          ..updatedAt = DateTime.now();
      }
      if (coveredCollections.isNotEmpty) {
        await _collections.putAll(coveredCollections);
      }

      await _members
          .filter()
          .profileIdEqualTo(profileId)
          .and()
          .assetIdEqualTo(assetId)
          .deleteAll();
      await _assets.delete(previous.id);
      for (final collectionId in collectionIds) {
        await _syncMember(profileId, collectionId, targetAssetId);
      }
      await _updateMemberAvailability(
        profileId,
        targetAssetId,
        CollectionAssetAvailability.available,
      );
      await _bumpPeopleOrganizationGenerations(profileId, changedPersonIds);
      return targetAssetId;
    });
  }

  @override
  Future<List<FaceAnchor>> reconcileFaceAnchors({
    required String profileId,
    required String assetId,
    required String mediaId,
    required String path,
    required String revision,
    required String modelVersion,
    required List<FaceAnchor> detectedAnchors,
  }) async {
    late List<FaceAnchor> reconciled;
    await _write(() async {
      final asset = await _getAsset(profileId, assetId);
      if (asset == null) {
        throw StateError('Face anchor asset is not profile-owned.');
      }
      final detections = detectedAnchors.toList(growable: false);
      for (final detection in detections) {
        if (detection.profileId != profileId ||
            detection.assetId != assetId ||
            detection.mediaId != mediaId ||
            detection.revision != revision ||
            detection.modelVersion != modelVersion) {
          throw ArgumentError('Detected face anchor context does not match.');
        }
        _validateFaceAnchor(detection);
      }

      final previousRecords = await _anchors
          .filter()
          .profileIdEqualTo(profileId)
          .and()
          .assetIdEqualTo(assetId)
          .findAll();
      final previous = previousRecords
          .map((record) => record.toDomain())
          .toList(growable: false);
      final previousCandidates = <int, List<int>>{};
      final detectionCandidates = <int, List<int>>{};
      for (
        var previousIndex = 0;
        previousIndex < previous.length;
        previousIndex += 1
      ) {
        for (
          var detectionIndex = 0;
          detectionIndex < detections.length;
          detectionIndex += 1
        ) {
          if (_intersectionOverUnion(
                previous[previousIndex],
                detections[detectionIndex],
              ) >=
              0.70) {
            previousCandidates
                .putIfAbsent(previousIndex, () => <int>[])
                .add(detectionIndex);
            detectionCandidates
                .putIfAbsent(detectionIndex, () => <int>[])
                .add(previousIndex);
          }
        }
      }

      final retainedIds = <int, String>{};
      for (final entry in previousCandidates.entries) {
        final candidates = entry.value;
        if (candidates.length != 1) {
          continue;
        }
        final detectionIndex = candidates.single;
        if (detectionCandidates[detectionIndex]?.length == 1) {
          retainedIds[detectionIndex] = previous[entry.key].id;
        }
      }

      final now = DateTime.now();
      reconciled = <FaceAnchor>[
        for (var index = 0; index < detections.length; index += 1)
          FaceAnchor(
            id: retainedIds[index] ?? detections[index].id,
            profileId: profileId,
            assetId: assetId,
            mediaId: mediaId,
            path: path,
            revision: revision,
            modelVersion: modelVersion,
            left: detections[index].left,
            top: detections[index].top,
            width: detections[index].width,
            height: detections[index].height,
            createdAt: retainedIds.containsKey(index)
                ? previous
                      .firstWhere((anchor) => anchor.id == retainedIds[index])
                      .createdAt
                : now,
          ),
      ];

      final ids = <String>{};
      final changedPersonIds = <String>{};
      for (final anchor in reconciled) {
        if (!ids.add(anchor.id)) {
          throw StateError('Detected face IDs are not unique.');
        }
        final previousAnchor = await _anchors.get(_anchorRecordId(anchor.id));
        if (previousAnchor != null &&
            (previousAnchor.profileId != profileId ||
                previousAnchor.assetId != assetId)) {
          throw StateError('Face anchor id is already used by another asset.');
        }
        await _anchors.put(_anchorToRecord(anchor));
        final assignment = await _assignments.get(
          _assignmentRecordId(anchor.id),
        );
        if (assignment != null && assignment.profileId != profileId) {
          throw StateError('Face anchor is assigned in another profile.');
        }
        if (assignment != null &&
            (previousAnchor == null ||
                _anchorSourceChanged(previousAnchor.toDomain(), anchor))) {
          changedPersonIds.add(assignment.personCollectionId);
        }
      }
      await _removeSubjectCandidatesForAssetInTxn(profileId, assetId);
      await _prunePersonSuggestionsForAsset(
        profileId: profileId,
        assetId: assetId,
      );
      await _bumpPeopleOrganizationGenerations(profileId, changedPersonIds);
    });
    return List<FaceAnchor>.unmodifiable(reconciled);
  }

  @override
  Future<int> getPeopleOrganizationGeneration({
    required String profileId,
  }) async {
    await _ensureReady();
    final projectionId = _projectionStableId(
      profileId,
      CollectionProjectionKind.peopleIndexMetadata,
      _peopleOrganizationProfileGenerationKey,
    );
    final record = await _projections.get(_projectionRecordId(projectionId));
    if (record == null) {
      return 0;
    }
    if (record.profileId != profileId ||
        record.kind != CollectionProjectionKind.peopleIndexMetadata ||
        record.key != _peopleOrganizationProfileGenerationKey ||
        record.recipe != _peopleOrganizationGenerationRecipe) {
      throw StateError('The people organization profile epoch is invalid.');
    }
    final decoded = jsonDecode(record.payload);
    if (decoded is! Map<String, dynamic> || decoded['generation'] is! int) {
      throw StateError('The people organization profile epoch is invalid.');
    }
    final generation = decoded['generation'] as int;
    if (generation < 1) {
      throw StateError('The people organization profile epoch is invalid.');
    }
    return generation;
  }

  @override
  Future<PeopleOrganizationGenerationPage> pagePeopleOrganizationGenerations({
    required String profileId,
    String? afterPersonCollectionId,
    int limit = 256,
  }) async {
    await _ensureReady();
    final pageLimit = _boundedLimit(limit, maximum: 256);
    var query = _projections
        .where()
        .anyId()
        .filter()
        .profileIdEqualTo(profileId)
        .and()
        .kindEqualTo(CollectionProjectionKind.peopleIndexMetadata)
        .and()
        .keyStartsWith(_peopleOrganizationGenerationPrefix);
    if (afterPersonCollectionId != null) {
      query = query.keyGreaterThan(
        '$_peopleOrganizationGenerationPrefix$afterPersonCollectionId',
      );
    }
    final rows = await query.sortByKey().limit(pageLimit + 1).findAll();
    final hasMore = rows.length > pageLimit;
    final visible = rows.take(pageLimit).toList(growable: false);
    final generations = <String, int>{};
    final deleted = <String>{};
    for (final row in visible) {
      final personCollectionId = row.key.substring(
        _peopleOrganizationGenerationPrefix.length,
      );
      final decoded = jsonDecode(row.payload);
      if (personCollectionId.isEmpty || decoded is! Map<String, dynamic>) {
        throw StateError('A people organization generation row is invalid.');
      }
      final generation = decoded['generation'];
      final isDeleted = decoded['isDeleted'];
      if (generation is! int || generation < 1 || isDeleted is! bool) {
        throw StateError('A people organization generation row is invalid.');
      }
      generations[personCollectionId] = generation;
      if (isDeleted) {
        deleted.add(personCollectionId);
      }
    }
    return PeopleOrganizationGenerationPage(
      generations: Map<String, int>.unmodifiable(generations),
      deletedPersonCollectionIds: Set<String>.unmodifiable(deleted),
      nextCursor: hasMore && visible.isNotEmpty
          ? visible.last.key.substring(
              _peopleOrganizationGenerationPrefix.length,
            )
          : null,
      hasMore: hasMore,
    );
  }

  @override
  Future<void> confirmPerson({
    required String profileId,
    required String collectionId,
    required String name,
    required List<FaceAnchor> anchors,
    List<String> directoryPaths = const <String>[],
  }) async {
    final now = DateTime.now();
    final directories = canonicalSubjectDirectoryPaths(directoryPaths);
    await _write(() async {
      final existing = await _collections.get(
        _collectionRecordId(collectionId),
      );
      if (existing != null &&
          (existing.profileId != profileId ||
              existing.kind != CollectionKind.person)) {
        throw StateError('Person collection id is already in use.');
      }
      final currentAnchors = <FaceAnchor>[];
      for (final anchor in anchors) {
        if (anchor.profileId != profileId) {
          throw StateError('A face anchor belongs to another profile.');
        }
        _validateFaceAnchor(anchor);
        final asset = await _getAsset(profileId, anchor.assetId);
        if (asset == null) {
          throw StateError('Face anchor asset is not profile-owned.');
        }
        _requireFaceSourceInDirectoryFilter(
          profileId: profileId,
          anchor: anchor,
          asset: asset,
          expectedRevision: anchor.revision,
          directoryPaths: directories,
        );
        currentAnchors.add(_faceAnchorAtAssetLocation(anchor, asset));
      }
      final person =
          existing?.toDomain() ??
          CollectionEntity(
            id: collectionId,
            profileId: profileId,
            kind: CollectionKind.person,
            name: _validatedName(name),
            createdAt: now,
            updatedAt: now,
          );
      await _collections.put(
        CollectionEntity(
          id: person.id,
          profileId: profileId,
          kind: CollectionKind.person,
          name: _validatedName(name),
          coverAssetId: person.coverAssetId,
          coverFaceAnchorId: person.coverFaceAnchorId,
          createdAt: person.createdAt,
          updatedAt: now,
        ).toRecord(),
      );

      final changedPersonIds = <String>{collectionId};
      for (final anchor in currentAnchors) {
        final previousAssignment = await _assignments.get(
          _assignmentRecordId(anchor.id),
        );
        final previousAnchor = await _anchors.get(_anchorRecordId(anchor.id));
        if (previousAnchor != null &&
            (previousAnchor.profileId != profileId ||
                previousAnchor.assetId != anchor.assetId)) {
          throw StateError('Face anchor id is already used by another asset.');
        }
        if (previousAssignment != null &&
            (previousAssignment.profileId != profileId ||
                previousAssignment.personCollectionId != collectionId)) {
          if (previousAssignment.profileId != profileId) {
            throw StateError(
              'Face anchor assignment belongs to another profile.',
            );
          }
          changedPersonIds.add(previousAssignment.personCollectionId);
          await _clearFaceCoverForAnchor(
            previousAssignment.profileId,
            anchor.id,
          );
          final pair = _normalizedPair(
            previousAssignment.personCollectionId,
            collectionId,
          );
          final conflict = await _decisions.get(
            _decisionRecordId(
              _differentPeopleDecisionId(profileId, pair.$1, pair.$2),
            ),
          );
          if (conflict != null) {
            throw StateError('These people are marked as different.');
          }
          await _removeFaceContribution(
            profileId,
            previousAssignment.personCollectionId,
            anchor.assetId,
            anchor.id,
          );
        }
        await _anchors.put(_anchorToRecord(anchor));
        await _assignments.put(
          FaceAssignmentRecord(
            anchorId: anchor.id,
            profileId: profileId,
            personCollectionId: collectionId,
            assignedAt: now,
          ),
        );
        await _upsertContribution(
          profileId: profileId,
          collectionId: collectionId,
          assetId: anchor.assetId,
          source: CollectionContributionSource.face,
          sourceId: anchor.id,
          revision: anchor.revision,
          provenance: jsonEncode(<String, Object?>{
            'anchorId': anchor.id,
            'modelVersion': anchor.modelVersion,
          }),
          createdAt: now,
        );
        await _deleteDecisionById(
          _faceRejectionDecisionId(
            profileId,
            collectionId,
            anchor.id,
            anchor.revision,
          ),
        );
        await _prunePersonSuggestionsForAnchor(
          profileId: profileId,
          assetId: anchor.assetId,
          anchorId: anchor.id,
        );
      }
      await _putDecision(
        CollectionDecisionRecord(
          decisionId: _personConfirmedDecisionId(profileId, collectionId),
          profileId: profileId,
          kind: CollectionDecisionKind.personConfirmed,
          collectionId: collectionId,
          createdAt: now,
        ),
      );
      await _bumpPeopleOrganizationGenerations(profileId, changedPersonIds);
    });
  }

  @override
  Future<void> rejectFace({
    required String profileId,
    required String collectionId,
    required String anchorId,
    required String revision,
    List<String> directoryPaths = const <String>[],
  }) => rejectFaces(
    profileId: profileId,
    collectionId: collectionId,
    revisionsByAnchorId: <String, String>{anchorId: revision},
    directoryPaths: directoryPaths,
  );

  @override
  Future<void> rejectFaces({
    required String profileId,
    required String collectionId,
    required Map<String, String> revisionsByAnchorId,
    List<String> directoryPaths = const <String>[],
  }) async {
    if (revisionsByAnchorId.isEmpty) {
      return;
    }
    if (revisionsByAnchorId.keys.any((anchorId) => anchorId.isEmpty) ||
        revisionsByAnchorId.values.any((revision) => revision.isEmpty)) {
      throw ArgumentError('Face anchor ids and revisions must not be empty.');
    }
    final directories = canonicalSubjectDirectoryPaths(directoryPaths);
    await _write(() async {
      final person = await _requireCollection(profileId, collectionId);
      if (person.kind != CollectionKind.person) {
        throw StateError('Face rejection requires a person collection.');
      }
      final now = DateTime.now();
      var assignmentsChanged = false;
      for (final entry in revisionsByAnchorId.entries) {
        final anchor = await _anchors.get(_anchorRecordId(entry.key));
        if (anchor == null || anchor.profileId != profileId) {
          throw StateError('Face anchor is not profile-owned.');
        }
        if (anchor.revision != entry.value) {
          throw StateError(
            'A selected face changed and must be reviewed again.',
          );
        }
        final asset = await _getAsset(profileId, anchor.assetId);
        if (asset == null ||
            asset.availability != CollectionAssetAvailability.available ||
            asset.revision != entry.value) {
          throw StateError('A selected face is no longer profile-visible.');
        }
        if (directories.isNotEmpty) {
          _requireFaceSourceInDirectoryFilter(
            profileId: profileId,
            anchor: anchor.toDomain(),
            asset: asset,
            expectedRevision: entry.value,
            directoryPaths: directories,
          );
        }
        final assignment = await _assignments.get(
          _assignmentRecordId(entry.key),
        );
        if (assignment != null &&
            assignment.profileId == profileId &&
            assignment.personCollectionId == collectionId) {
          await _assignments.delete(assignment.id);
          await _clearFaceCoverForAnchor(profileId, entry.key);
          assignmentsChanged = true;
          await _removeFaceContribution(
            profileId,
            collectionId,
            anchor.assetId,
            entry.key,
          );
        }
        await _putDecision(
          CollectionDecisionRecord(
            decisionId: _faceRejectionDecisionId(
              profileId,
              collectionId,
              entry.key,
              entry.value,
            ),
            profileId: profileId,
            kind: CollectionDecisionKind.faceRejected,
            collectionId: collectionId,
            assetId: anchor.assetId,
            anchorId: entry.key,
            revision: entry.value,
            createdAt: now,
          ),
        );
        await _prunePersonSuggestionsForAnchor(
          profileId: profileId,
          assetId: anchor.assetId,
          anchorId: entry.key,
          targetCollectionId: collectionId,
        );
      }
      if (assignmentsChanged) {
        await _bumpPeopleOrganizationGenerations(profileId, <String>{
          collectionId,
        });
      }
    });
  }

  @override
  Future<FaceAnchor?> getFaceAnchor({
    required String profileId,
    required String anchorId,
  }) async {
    await _ensureReady();
    final record = await _anchors.get(_anchorRecordId(anchorId));
    return record == null || record.profileId != profileId
        ? null
        : record.toDomain();
  }

  @override
  Future<FaceAssignment?> getFaceAssignment({
    required String profileId,
    required String anchorId,
  }) async {
    await _ensureReady();
    final record = await _assignments.get(_assignmentRecordId(anchorId));
    return record == null || record.profileId != profileId
        ? null
        : record.toDomain();
  }

  @override
  Future<List<FaceAnchor>> pageFaceAnchors({
    required String profileId,
    String? afterAnchorId,
    String? mediaId,
    int limit = 256,
  }) async {
    await _ensureReady();
    final pageLimit = _boundedLimit(limit, maximum: 256);
    var query = _anchors.filter().profileIdEqualTo(profileId);
    if (mediaId != null) {
      query = query.mediaIdEqualTo(mediaId);
    }
    if (afterAnchorId != null) {
      query = query.anchorIdGreaterThan(afterAnchorId);
    }
    final rows = await query.sortByAnchorId().limit(pageLimit).findAll();
    return List<FaceAnchor>.unmodifiable(
      rows.map((record) => record.toDomain()),
    );
  }

  @override
  Future<List<FaceAssignment>> pageFaceAssignments({
    required String profileId,
    required String personCollectionId,
    String? afterAnchorId,
    int limit = 256,
    List<String> directoryPaths = const <String>[],
  }) async {
    await _ensureReady();
    await _requireCollection(profileId, personCollectionId);
    final pageLimit = _boundedLimit(limit, maximum: 256);
    final directories = canonicalSubjectDirectoryPaths(directoryPaths);
    if (directories.isNotEmpty) {
      final assignments = <FaceAssignment>[];
      var cursor = afterAnchorId;
      while (assignments.length < pageLimit) {
        var filteredQuery = _assignments
            .filter()
            .profileIdEqualTo(profileId)
            .and()
            .personCollectionIdEqualTo(personCollectionId);
        if (cursor != null) {
          filteredQuery = filteredQuery.anchorIdGreaterThan(cursor);
        }
        final rows = await filteredQuery.sortByAnchorId().limit(256).findAll();
        if (rows.isEmpty) {
          break;
        }
        final anchors = await _anchors.getAll(
          rows
              .map((row) => _anchorRecordId(row.anchorId))
              .toList(growable: false),
        );
        final anchorsById = <String, FaceAnchorRecord>{
          for (final anchor in anchors)
            if (anchor != null) anchor.anchorId: anchor,
        };
        final assets = await _assets.getAll(
          anchors
              .whereType<FaceAnchorRecord>()
              .map((anchor) => _assetRecordId(anchor.assetId))
              .toList(growable: false),
        );
        final assetsById = <String, CollectionAssetRecord>{
          for (final asset in assets)
            if (asset != null) asset.assetId: asset,
        };
        for (final row in rows) {
          final anchor = anchorsById[row.anchorId];
          final asset = anchor == null ? null : assetsById[anchor.assetId];
          if (anchor == null ||
              anchor.profileId != profileId ||
              asset == null ||
              asset.profileId != profileId ||
              asset.availability != CollectionAssetAvailability.available ||
              asset.revision != anchor.revision ||
              asset.mediaId != anchor.mediaId ||
              !isPathInCanonicalSubjectDirectoryFilter(
                asset.path,
                directories,
              )) {
            continue;
          }
          assignments.add(row.toDomain());
          if (assignments.length == pageLimit) {
            break;
          }
        }
        cursor = rows.last.anchorId;
        if (rows.length < 256 || assignments.length == pageLimit) {
          break;
        }
      }
      return List<FaceAssignment>.unmodifiable(assignments);
    }
    var query = _assignments
        .filter()
        .profileIdEqualTo(profileId)
        .and()
        .personCollectionIdEqualTo(personCollectionId);
    if (afterAnchorId != null) {
      query = query.anchorIdGreaterThan(afterAnchorId);
    }
    final rows = await query.sortByAnchorId().limit(pageLimit).findAll();
    return List<FaceAssignment>.unmodifiable(
      rows.map((record) => record.toDomain()),
    );
  }

  @override
  Future<void> removePhotoFromPerson({
    required String profileId,
    required String collectionId,
    required String assetId,
    required String revision,
    List<String> directoryPaths = const <String>[],
  }) => removePersonPhotos(
    profileId: profileId,
    collectionId: collectionId,
    revisionsByAssetId: <String, String>{assetId: revision},
    directoryPaths: directoryPaths,
  );

  @override
  Future<void> removePersonPhotos({
    required String profileId,
    required String collectionId,
    required Map<String, String> revisionsByAssetId,
    List<String> directoryPaths = const <String>[],
  }) async {
    if (revisionsByAssetId.isEmpty) {
      return;
    }
    if (revisionsByAssetId.keys.any((assetId) => assetId.isEmpty) ||
        revisionsByAssetId.values.any((revision) => revision.isEmpty)) {
      throw ArgumentError('Asset ids and revisions must not be empty.');
    }
    final directories = canonicalSubjectDirectoryPaths(directoryPaths);
    await _write(() async {
      final person = await _requireCollection(profileId, collectionId);
      if (person.kind != CollectionKind.person) {
        throw StateError('Photo exclusion requires a person collection.');
      }
      final now = DateTime.now();
      for (final entry in revisionsByAssetId.entries) {
        final asset = await _getAsset(profileId, entry.key);
        if (asset == null ||
            asset.availability != CollectionAssetAvailability.available) {
          throw StateError('A selected person photo changed.');
        }
        if (directories.isNotEmpty) {
          _requireAssetInDirectoryFilter(
            profileId: profileId,
            asset: asset,
            expectedRevision: entry.value,
            directoryPaths: directories,
          );
        }
      }
      var assignmentsChanged = false;
      for (final entry in revisionsByAssetId.entries) {
        assignmentsChanged =
            await _unassignPersonPhotoAtRevision(
              profileId: profileId,
              collectionId: collectionId,
              assetId: entry.key,
              revision: entry.value,
            ) ||
            assignmentsChanged;
        await _putDecision(
          CollectionDecisionRecord(
            decisionId: _photoRemovalDecisionId(
              profileId,
              collectionId,
              entry.key,
              entry.value,
            ),
            profileId: profileId,
            kind: CollectionDecisionKind.photoRemoved,
            collectionId: collectionId,
            assetId: entry.key,
            revision: entry.value,
            reason: 'photo removed from person',
            createdAt: now,
          ),
        );
      }
      if (assignmentsChanged) {
        await _bumpPeopleOrganizationGenerations(profileId, <String>{
          collectionId,
        });
      }
    });
  }

  @override
  Future<void> markDifferentPeople({
    required String profileId,
    required String firstCollectionId,
    required String secondCollectionId,
  }) async {
    if (firstCollectionId == secondCollectionId) {
      throw ArgumentError('A person cannot be different from itself.');
    }
    await _write(() async {
      final first = await _requireCollection(profileId, firstCollectionId);
      final second = await _requireCollection(profileId, secondCollectionId);
      if (first.kind != CollectionKind.person ||
          second.kind != CollectionKind.person) {
        throw StateError('Different-person constraints require people.');
      }
      final pair = _normalizedPair(firstCollectionId, secondCollectionId);
      await _putDecision(
        CollectionDecisionRecord(
          decisionId: _differentPeopleDecisionId(profileId, pair.$1, pair.$2),
          profileId: profileId,
          kind: CollectionDecisionKind.differentPeople,
          collectionId: pair.$1,
          relatedCollectionId: pair.$2,
          createdAt: DateTime.now(),
        ),
      );
      await _bumpPeopleOrganizationGenerations(profileId, <String>{
        firstCollectionId,
        secondCollectionId,
      });
    });
  }

  @override
  Future<void> mergePeople({
    required String profileId,
    required String sourceCollectionId,
    required String targetCollectionId,
    required bool overrideDifferentPersonConflicts,
  }) async {
    if (sourceCollectionId == targetCollectionId) {
      throw ArgumentError('Cannot merge a person into itself.');
    }
    await _write(() async {
      final source = await _requireCollection(profileId, sourceCollectionId);
      final target = await _requireCollection(profileId, targetCollectionId);
      if (source.kind != CollectionKind.person ||
          target.kind != CollectionKind.person) {
        throw StateError('Only person collections can be merged.');
      }
      final pair = _normalizedPair(sourceCollectionId, targetCollectionId);
      final conflictId = _differentPeopleDecisionId(
        profileId,
        pair.$1,
        pair.$2,
      );
      final conflict = await _decisions.get(_decisionRecordId(conflictId));
      if (conflict != null && !overrideDifferentPersonConflicts) {
        throw StateError('These people are marked as different.');
      }

      final assignments = await _assignments
          .filter()
          .profileIdEqualTo(profileId)
          .and()
          .personCollectionIdEqualTo(sourceCollectionId)
          .findAll();
      final now = DateTime.now();
      for (final assignment in assignments) {
        final anchor = await _anchors.get(_anchorRecordId(assignment.anchorId));
        assignment.personCollectionId = targetCollectionId;
        assignment.assignedAt = now;
        await _assignments.put(assignment);
        if (anchor != null && anchor.profileId == profileId) {
          await _prunePersonSuggestionsForAnchor(
            profileId: profileId,
            assetId: anchor.assetId,
            anchorId: anchor.anchorId,
          );
        }
      }

      final sourceContributions = await _contributions
          .filter()
          .profileIdEqualTo(profileId)
          .and()
          .collectionIdEqualTo(sourceCollectionId)
          .and()
          .sourceEqualTo(CollectionContributionSource.face)
          .findAll();
      for (final contribution in sourceContributions) {
        await _upsertContribution(
          profileId: profileId,
          collectionId: targetCollectionId,
          assetId: contribution.assetId,
          source: contribution.source,
          sourceId: contribution.sourceId,
          revision: contribution.revision,
          provenance: contribution.provenance,
          createdAt: contribution.createdAt,
        );
        await _contributions.delete(contribution.id);
        await _syncMember(profileId, sourceCollectionId, contribution.assetId);
        await _syncMember(profileId, targetCollectionId, contribution.assetId);
      }
      final sourceConstraints = await _decisionsForCollection(
        profileId,
        sourceCollectionId,
        kind: CollectionDecisionKind.differentPeople,
      );
      for (final constraint in sourceConstraints) {
        final otherId = constraint.collectionId == sourceCollectionId
            ? constraint.relatedCollectionId
            : constraint.collectionId;
        if (otherId == null || otherId == targetCollectionId) {
          continue;
        }
        final replacementPair = _normalizedPair(targetCollectionId, otherId);
        await _putDecision(
          CollectionDecisionRecord(
            decisionId: _differentPeopleDecisionId(
              profileId,
              replacementPair.$1,
              replacementPair.$2,
            ),
            profileId: profileId,
            kind: CollectionDecisionKind.differentPeople,
            collectionId: replacementPair.$1,
            relatedCollectionId: replacementPair.$2,
            reason: constraint.reason,
            createdAt: constraint.createdAt,
          ),
        );
      }
      if (conflict != null) {
        await _decisions.delete(conflict.id);
      }
      await _deleteCollectionRows(profileId, sourceCollectionId);
      await _bumpPeopleOrganizationGenerations(
        profileId,
        <String>{sourceCollectionId, targetCollectionId},
        deletedPersonCollectionIds: <String>{sourceCollectionId},
      );
    });
  }

  @override
  Future<void> splitPerson({
    required String profileId,
    required String sourceCollectionId,
    required String newCollectionId,
    required String newName,
    required List<String> anchorIds,
    List<String> directoryPaths = const <String>[],
  }) async {
    if (sourceCollectionId == newCollectionId) {
      throw ArgumentError('A split needs a distinct destination person.');
    }
    final now = DateTime.now();
    final directories = canonicalSubjectDirectoryPaths(directoryPaths);
    await _write(() async {
      final source = await _requireCollection(profileId, sourceCollectionId);
      if (source.kind != CollectionKind.person) {
        throw StateError('Only person collections can be split.');
      }
      if (await _collections.get(_collectionRecordId(newCollectionId)) !=
          null) {
        throw StateError('New person collection id is already in use.');
      }
      await _collections.put(
        CollectionEntity(
          id: newCollectionId,
          profileId: profileId,
          kind: CollectionKind.person,
          name: _validatedName(newName),
          createdAt: now,
          updatedAt: now,
        ).toRecord(),
      );
      final sourceConstraints = await _decisionsForCollection(
        profileId,
        sourceCollectionId,
        kind: CollectionDecisionKind.differentPeople,
      );
      for (final constraint in sourceConstraints) {
        final otherId = constraint.collectionId == sourceCollectionId
            ? constraint.relatedCollectionId
            : constraint.collectionId;
        if (otherId == null || otherId == newCollectionId) {
          continue;
        }
        final pair = _normalizedPair(newCollectionId, otherId);
        await _putDecision(
          CollectionDecisionRecord(
            decisionId: _differentPeopleDecisionId(profileId, pair.$1, pair.$2),
            profileId: profileId,
            kind: CollectionDecisionKind.differentPeople,
            collectionId: pair.$1,
            relatedCollectionId: pair.$2,
            reason: constraint.reason,
            createdAt: constraint.createdAt,
          ),
        );
      }
      final splitPair = _normalizedPair(sourceCollectionId, newCollectionId);
      await _putDecision(
        CollectionDecisionRecord(
          decisionId: _differentPeopleDecisionId(
            profileId,
            splitPair.$1,
            splitPair.$2,
          ),
          profileId: profileId,
          kind: CollectionDecisionKind.differentPeople,
          collectionId: splitPair.$1,
          relatedCollectionId: splitPair.$2,
          createdAt: now,
        ),
      );
      await _putDecision(
        CollectionDecisionRecord(
          decisionId: _personConfirmedDecisionId(profileId, newCollectionId),
          profileId: profileId,
          kind: CollectionDecisionKind.personConfirmed,
          collectionId: newCollectionId,
          createdAt: now,
        ),
      );
      for (final anchorId in anchorIds.toSet()) {
        final assignment = await _assignments.get(
          _assignmentRecordId(anchorId),
        );
        if (assignment == null ||
            assignment.profileId != profileId ||
            assignment.personCollectionId != sourceCollectionId) {
          throw StateError(
            'Selected face is not assigned to the source person.',
          );
        }
        final anchor = await _anchors.get(_anchorRecordId(anchorId));
        if (anchor == null || anchor.profileId != profileId) {
          throw StateError('Selected face anchor is unavailable.');
        }
        final asset = await _getAsset(profileId, anchor.assetId);
        if (asset == null) {
          throw StateError('A selected face is no longer profile-visible.');
        }
        _requireFaceSourceInDirectoryFilter(
          profileId: profileId,
          anchor: anchor.toDomain(),
          asset: asset,
          expectedRevision: anchor.revision,
          directoryPaths: directories,
        );
        assignment.personCollectionId = newCollectionId;
        assignment.assignedAt = now;
        await _assignments.put(assignment);
        await _clearFaceCoverForAnchor(profileId, anchorId);
        await _prunePersonSuggestionsForAnchor(
          profileId: profileId,
          assetId: anchor.assetId,
          anchorId: anchorId,
        );
        final contribution = await _contributions
            .filter()
            .profileIdEqualTo(profileId)
            .and()
            .collectionIdEqualTo(sourceCollectionId)
            .and()
            .assetIdEqualTo(anchor.assetId)
            .and()
            .sourceEqualTo(CollectionContributionSource.face)
            .and()
            .sourceIdEqualTo(anchorId)
            .findFirst();
        if (contribution != null) {
          await _upsertContribution(
            profileId: profileId,
            collectionId: newCollectionId,
            assetId: anchor.assetId,
            source: CollectionContributionSource.face,
            sourceId: anchorId,
            revision: contribution.revision,
            provenance: contribution.provenance,
            createdAt: contribution.createdAt,
          );
          await _contributions.delete(contribution.id);
        }
        await _syncMember(profileId, sourceCollectionId, anchor.assetId);
        await _syncMember(profileId, newCollectionId, anchor.assetId);
      }
      await _bumpPeopleOrganizationGenerations(profileId, <String>{
        sourceCollectionId,
        newCollectionId,
      });
    });
  }

  @override
  Future<void> moveFaceAnchorsToPerson({
    required String profileId,
    required String sourceCollectionId,
    required String targetCollectionId,
    required Map<String, String> revisionsByAnchorId,
    bool overrideDifferentPersonConflict = false,
    List<String> directoryPaths = const <String>[],
  }) async {
    if (sourceCollectionId == targetCollectionId) {
      throw ArgumentError('Source and destination people must be different.');
    }
    if (revisionsByAnchorId.isEmpty) {
      return;
    }
    if (revisionsByAnchorId.keys.any((anchorId) => anchorId.isEmpty) ||
        revisionsByAnchorId.values.any((revision) => revision.isEmpty)) {
      throw ArgumentError('Face anchor ids and revisions must not be empty.');
    }
    final directories = canonicalSubjectDirectoryPaths(directoryPaths);
    final now = DateTime.now();
    await _write(() async {
      final source = await _requireCollection(profileId, sourceCollectionId);
      final target = await _requireCollection(profileId, targetCollectionId);
      if (source.kind != CollectionKind.person ||
          target.kind != CollectionKind.person) {
        throw StateError('Selected faces can move only between people.');
      }
      final pair = _normalizedPair(sourceCollectionId, targetCollectionId);
      final differentConstraint = await _decisions.get(
        _decisionRecordId(
          _differentPeopleDecisionId(profileId, pair.$1, pair.$2),
        ),
      );
      if (differentConstraint != null && !overrideDifferentPersonConflict) {
        throw StateError(
          'These people are marked as different. Confirm explicitly to '
          'reassign the selected faces; neither person will be merged.',
        );
      }

      for (final entry in revisionsByAnchorId.entries) {
        final anchor = await _anchors.get(_anchorRecordId(entry.key));
        final assignment = await _assignments.get(
          _assignmentRecordId(entry.key),
        );
        if (anchor == null || anchor.profileId != profileId) {
          throw StateError('A selected face is unavailable.');
        }
        if (anchor.revision != entry.value ||
            assignment?.profileId != profileId ||
            assignment?.personCollectionId != sourceCollectionId) {
          throw StateError(
            'A selected face changed or left the source person.',
          );
        }
        final asset = await _getAsset(profileId, anchor.assetId);
        if (asset == null ||
            asset.availability != CollectionAssetAvailability.available ||
            asset.revision != entry.value) {
          throw StateError('A selected face is no longer profile-visible.');
        }
        if (directories.isNotEmpty) {
          _requireFaceSourceInDirectoryFilter(
            profileId: profileId,
            anchor: anchor.toDomain(),
            asset: asset,
            expectedRevision: entry.value,
            directoryPaths: directories,
          );
        }

        final sourceContribution = await _contributions
            .filter()
            .profileIdEqualTo(profileId)
            .and()
            .collectionIdEqualTo(sourceCollectionId)
            .and()
            .assetIdEqualTo(anchor.assetId)
            .and()
            .sourceEqualTo(CollectionContributionSource.face)
            .and()
            .sourceIdEqualTo(anchor.anchorId)
            .findFirst();
        await _assignments.put(
          FaceAssignmentRecord(
            anchorId: anchor.anchorId,
            profileId: profileId,
            personCollectionId: targetCollectionId,
            assignedAt: now,
          ),
        );
        await _clearFaceCoverForAnchor(profileId, anchor.anchorId);
        await _upsertContribution(
          profileId: profileId,
          collectionId: targetCollectionId,
          assetId: anchor.assetId,
          source: CollectionContributionSource.face,
          sourceId: anchor.anchorId,
          revision: sourceContribution?.revision ?? entry.value,
          provenance:
              sourceContribution?.provenance ??
              jsonEncode(<String, Object?>{
                'anchorId': anchor.anchorId,
                'modelVersion': anchor.modelVersion,
                'sourcePersonId': sourceCollectionId,
              }),
          createdAt: sourceContribution?.createdAt ?? now,
        );
        if (sourceContribution != null) {
          await _contributions.delete(sourceContribution.id);
        }
        await _deleteDecisionById(
          _faceRejectionDecisionId(
            profileId,
            targetCollectionId,
            anchor.anchorId,
            entry.value,
          ),
        );
        await _syncMember(profileId, sourceCollectionId, anchor.assetId);
        await _syncMember(profileId, targetCollectionId, anchor.assetId);
      }
      source.updatedAt = now;
      target.updatedAt = now;
      await _collections.putAll(<CollectionRecord>[source, target]);
      await _bumpPeopleOrganizationGenerations(profileId, <String>{
        sourceCollectionId,
        targetCollectionId,
      });
    });
  }

  @override
  Future<CollectionAnalysisJob?> getAnalysisJob({
    required String profileId,
    required String jobId,
  }) async {
    await _ensureReady();
    final record = await _jobs.get(_analysisJobRecordId(jobId));
    return record == null || record.profileId != profileId
        ? null
        : record.toDomain();
  }

  @override
  Future<void> saveAnalysisJob(CollectionAnalysisJob job) async {
    await _write(() async {
      final existing = await _jobs.get(_analysisJobRecordId(job.id));
      if (existing != null && existing.profileId != job.profileId) {
        throw StateError(
          'Analysis job id is already owned by another profile.',
        );
      }
      await _jobs.put(_analysisJobToRecord(job));
    });
  }

  @override
  Future<void> deleteAnalysisJobs({required String profileId}) async {
    await _write(() async {
      await _jobs.filter().profileIdEqualTo(profileId).deleteAll();
    });
  }

  @override
  Future<void> deleteAnalysisJobsByIds({
    required String profileId,
    required List<String> jobIds,
  }) async {
    final ids = jobIds.toSet();
    if (ids.isEmpty) {
      return;
    }
    await _write(() async {
      for (final jobId in ids) {
        final recordId = _analysisJobRecordId(jobId);
        final record = await _jobs.get(recordId);
        if (record?.profileId == profileId) {
          await _jobs.delete(recordId);
        }
      }
    });
  }

  @override
  Future<List<CollectionAnalysisJob>> getActiveAnalysisJobs({
    required String profileId,
  }) async {
    await _ensureReady();
    final rows = <CollectionAnalysisJobRecord>[
      ...await _jobs
          .filter()
          .profileIdEqualTo(profileId)
          .and()
          .statusEqualTo(CollectionAnalysisJobStatus.queued)
          .findAll(),
      ...await _jobs
          .filter()
          .profileIdEqualTo(profileId)
          .and()
          .statusEqualTo(CollectionAnalysisJobStatus.running)
          .findAll(),
      ...await _jobs
          .filter()
          .profileIdEqualTo(profileId)
          .and()
          .statusEqualTo(CollectionAnalysisJobStatus.paused)
          .findAll(),
    ]..sort((left, right) => left.updatedAt.compareTo(right.updatedAt));
    return List<CollectionAnalysisJob>.unmodifiable(
      rows.map((record) => record.toDomain()),
    );
  }

  @override
  Future<void> upsertProjection(CollectionProjection projection) async {
    await _write(() async {
      final projectionId = _projectionStableId(
        projection.profileId,
        projection.kind,
        projection.key,
      );
      await _projections.put(
        CollectionProjectionRecord(
          projectionId: projectionId,
          profileId: projection.profileId,
          kind: projection.kind,
          key: projection.key,
          recipe: projection.recipe,
          payload: projection.payload,
          assetId: projection.assetId,
          mediaId: projection.mediaId,
          collectionId: projection.collectionId,
          revision: projection.revision,
          updatedAt: projection.updatedAt,
        ),
      );
    });
  }

  @override
  Future<List<CollectionProjection>> getProjectionPage({
    required String profileId,
    required CollectionProjectionKind kind,
    String? afterProjectionId,
    int limit = 256,
  }) async {
    await _ensureReady();
    final pageLimit = _boundedLimit(limit, maximum: 256);
    var query = _projections
        .where()
        .anyId()
        .filter()
        .profileIdEqualTo(profileId)
        .and()
        .kindEqualTo(kind);
    if (afterProjectionId != null) {
      query = query.projectionIdGreaterThan(afterProjectionId);
    }
    final rows = await query.sortByProjectionId().limit(pageLimit).findAll();
    return List<CollectionProjection>.unmodifiable(
      rows.map((record) => record.toDomain()),
    );
  }

  @override
  Future<List<CollectionProjection>> getCollectionProjectionPage({
    required String profileId,
    required String collectionId,
    required CollectionProjectionKind kind,
    String? afterProjectionId,
    int limit = 100,
  }) async {
    await _ensureReady();
    await _requireCollection(profileId, collectionId);
    final pageLimit = _boundedLimit(limit, maximum: 100);
    var query = _projections
        .where()
        .anyId()
        .filter()
        .profileIdEqualTo(profileId)
        .and()
        .collectionIdEqualTo(collectionId)
        .and()
        .kindEqualTo(kind);
    if (afterProjectionId != null) {
      query = query.projectionIdGreaterThan(afterProjectionId);
    }
    final rows = await query.sortByProjectionId().limit(pageLimit).findAll();
    return List<CollectionProjection>.unmodifiable(
      rows.map((record) => record.toDomain()),
    );
  }

  @override
  Future<void> deleteProjection({
    required String profileId,
    required CollectionProjectionKind kind,
    required String projectionId,
  }) async {
    await _write(() async {
      final record = await _projections.get(_projectionRecordId(projectionId));
      if (record != null &&
          record.profileId == profileId &&
          record.kind == kind) {
        await _projections.delete(record.id);
      }
    });
  }

  @override
  Future<void> upsertSubjectProjection(
    SubjectClassificationProjection projection,
  ) async {
    await _write(() async {
      final key = <String>[
        projection.assetId,
        projection.revision,
        projection.recipe,
      ].join('\u0000');
      // This ID is also the public keyset cursor used by reconciliation.
      // Keep it aligned with profile + asset + revision + recipe identity.
      final projectionId = sha256
          .convert(
            utf8.encode(
              '${projection.profileId}\u0000${projection.assetId}'
              '\u0000${projection.revision}\u0000${projection.recipe}',
            ),
          )
          .toString();
      await _projections.put(
        CollectionProjectionRecord(
          projectionId: projectionId,
          profileId: projection.profileId,
          kind: CollectionProjectionKind.subjectClassification,
          key: key,
          recipe: projection.recipe,
          payload: projection.payload,
          assetId: projection.assetId,
          mediaId: projection.mediaId,
          revision: projection.revision,
          updatedAt: projection.updatedAt,
        ),
      );
    });
  }

  @override
  Future<List<SubjectClassificationProjection>> pageSubjectProjections({
    required String profileId,
    String? afterProjectionId,
    int limit = 256,
  }) async {
    await _ensureReady();
    final pageLimit = _boundedLimit(limit, maximum: 256);
    var query = _projections
        .where()
        .anyId()
        .filter()
        .profileIdEqualTo(profileId)
        .and()
        .kindEqualTo(CollectionProjectionKind.subjectClassification);
    if (afterProjectionId != null) {
      query = query.projectionIdGreaterThan(afterProjectionId);
    }
    final rows = await query.sortByProjectionId().limit(pageLimit).findAll();
    return List<SubjectClassificationProjection>.unmodifiable(
      rows.map(
        (record) => SubjectClassificationProjection(
          profileId: record.profileId,
          assetId: record.assetId ?? '',
          mediaId: record.mediaId ?? '',
          revision: record.revision ?? '',
          recipe: record.recipe,
          payload: record.payload,
          updatedAt: record.updatedAt,
        ),
      ),
    );
  }

  @override
  Future<void> beginTransfer(CollectionTransferJournalEntry entry) async {
    final profiles = entry.profileIds.toSet().toList(growable: false);
    if (profiles.isEmpty || !profiles.contains(entry.initiatingProfileId)) {
      throw ArgumentError('Transfer journal must include its owning profile.');
    }
    await _write(() async {
      final existing = await _transfers.get(_transferRecordId(entry.id));
      if (existing != null &&
          (existing.sourcePath != entry.sourcePath ||
              existing.destinationPath != entry.destinationPath)) {
        throw StateError('Transfer operation id is already in use.');
      }
      await _transfers.put(_transferToRecord(entry, profiles));
    });
  }

  @override
  Future<CollectionTransferJournalPage> pagePendingTransfers({
    required String profileId,
    String? afterOperationId,
    int limit = 256,
  }) async {
    await _ensureReady();
    final pageLimit = _boundedLimit(limit, maximum: 256);
    Future<List<CollectionTransferJournalRecord>> rowsForStatus(
      CollectionTransferStatus status,
    ) async {
      var query = _transfers
          .filter()
          .profileIdsElementEqualTo(profileId)
          .and()
          .statusEqualTo(status);
      if (afterOperationId != null) {
        query = query.operationIdGreaterThan(afterOperationId);
      }
      return query.sortByOperationId().limit(pageLimit + 1).findAll();
    }

    final byId = <String, CollectionTransferJournalRecord>{};
    for (final status in <CollectionTransferStatus>[
      CollectionTransferStatus.prepared,
      CollectionTransferStatus.moved,
    ]) {
      for (final record in await rowsForStatus(status)) {
        byId[record.operationId] = record;
      }
    }
    final rows = byId.values.toList()
      ..sort((left, right) => left.operationId.compareTo(right.operationId));
    final hasMore = rows.length > pageLimit;
    final visible = rows.take(pageLimit).toList(growable: false);
    return CollectionTransferJournalPage(
      entries: List<CollectionTransferJournalEntry>.unmodifiable(
        visible.map((record) => record.toDomain()),
      ),
      nextCursor: hasMore && visible.isNotEmpty
          ? visible.last.operationId
          : null,
      hasMore: hasMore,
    );
  }

  @override
  Future<void> updateTransfer({
    required String profileId,
    required CollectionTransferJournalEntry entry,
  }) async {
    await _write(() async {
      final existing = await _transfers.get(_transferRecordId(entry.id));
      if (existing == null || !existing.profileIds.contains(profileId)) {
        throw StateError('Transfer journal is not visible to this profile.');
      }
      if (entry.status != CollectionTransferStatus.settled &&
          !entry.profileIds.contains(profileId)) {
        throw StateError(
          'A pending transfer must retain the requesting profile.',
        );
      }
      final profiles = entry.status == CollectionTransferStatus.settled
          ? existing.profileIds
          : entry.profileIds.toSet().toList(growable: false);
      await _transfers.put(_transferToRecord(entry, profiles));
    });
  }

  Future<void> _ensureReady() async {
    if (!_database.isOpen) {
      await _database.open();
    }
  }

  Future<T> _write<T>(Future<T> Function() operation) async {
    await _ensureReady();
    return _isar.writeTxn(operation);
  }

  Future<CollectionSummary> _summaryFor(CollectionRecord record) async {
    final members = _members.where().collectionIdProfileIdEqualToAnyAssetId(
      record.collectionId,
      record.profileId,
    );
    final total = await members.count();
    memberCountReads += 1;
    final available = await members
        .filter()
        .availabilityEqualTo(CollectionAssetAvailability.available)
        .count();
    memberCountReads += 1;
    final pendingSubjects = record.kind == CollectionKind.subject
        ? await _projections
              .filter()
              .profileIdEqualTo(record.profileId)
              .and()
              .collectionIdEqualTo(record.collectionId)
              .and()
              .kindEqualTo(CollectionProjectionKind.collectionCandidate)
              .count()
        : 0;
    final pendingPeople = record.kind == CollectionKind.person
        ? await _countPendingPeopleSuggestions(record)
        : 0;
    return CollectionSummary(
      collection: _collectionDomain(record),
      memberCount: total,
      availableCount: available,
      pendingCount: pendingSubjects + pendingPeople,
      unavailableCount: total - available,
    );
  }

  Future<CollectionSummary?> _filteredPeopleSummary(
    CollectionRecord record, {
    required List<String> directoryPaths,
  }) async {
    var memberCount = 0;
    var availableCount = 0;
    String? firstAvailableAssetId;
    String? storedCoverAssetId;
    String? afterAssetId;
    while (true) {
      var query = _members
          .filter()
          .profileIdEqualTo(record.profileId)
          .and()
          .collectionIdEqualTo(record.collectionId);
      if (afterAssetId != null) {
        query = query.assetIdGreaterThan(afterAssetId);
      }
      final rows = await query.sortByAssetId().limit(257).findAll();
      memberPageReads += 1;
      if (rows.isEmpty) {
        break;
      }
      final page = rows.take(256).toList(growable: false);
      assetBulkReads += 1;
      final assets = await _assets.getAll(
        page.map((row) => _assetRecordId(row.assetId)).toList(growable: false),
      );
      final assetsById = <String, CollectionAssetRecord>{
        for (final asset in assets)
          if (asset != null) asset.assetId: asset,
      };
      for (final member in page) {
        final asset = assetsById[member.assetId];
        if (asset == null ||
            asset.profileId != record.profileId ||
            !isPathInCanonicalSubjectDirectoryFilter(
              asset.path,
              directoryPaths,
            )) {
          continue;
        }
        memberCount++;
        if (member.availability != CollectionAssetAvailability.available ||
            asset.availability != CollectionAssetAvailability.available) {
          continue;
        }
        availableCount++;
        firstAvailableAssetId ??= asset.assetId;
        if (asset.assetId == record.coverAssetId) {
          storedCoverAssetId = asset.assetId;
        }
      }
      final lastAssetId = page.last.assetId;
      if (rows.length < 257) {
        break;
      }
      afterAssetId = lastAssetId;
    }

    final pendingCount = await _countPendingPeopleSuggestions(
      record,
      directoryPaths: directoryPaths,
    );
    if (memberCount == 0 && pendingCount == 0) {
      return null;
    }

    final coverAssetId = storedCoverAssetId ?? firstAvailableAssetId;
    final coverFaceAnchorId = await _filteredPeopleCoverAnchorId(
      record: record,
      coverAssetId: coverAssetId,
      directoryPaths: directoryPaths,
      storedCoverFaceAnchorId: coverAssetId == storedCoverAssetId
          ? record.coverFaceAnchorId
          : null,
    );
    final entity = _collectionDomain(record);
    final filteredEntity = CollectionEntity(
      id: entity.id,
      profileId: entity.profileId,
      kind: entity.kind,
      name: entity.name,
      coverAssetId: coverAssetId,
      coverFaceAnchorId: coverFaceAnchorId,
      subjectRule: entity.subjectRule,
      isInitializingSubjectCandidates: entity.isInitializingSubjectCandidates,
      subjectCandidateBootstrapRevision:
          entity.subjectCandidateBootstrapRevision,
      subjectCandidateBootstrapError: entity.subjectCandidateBootstrapError,
      createdAt: entity.createdAt,
      updatedAt: entity.updatedAt,
    );
    return CollectionSummary(
      collection: filteredEntity,
      memberCount: memberCount,
      availableCount: availableCount,
      pendingCount: pendingCount,
      unavailableCount: memberCount - availableCount,
    );
  }

  Future<String?> _filteredPeopleCoverAnchorId({
    required CollectionRecord record,
    required String? coverAssetId,
    required List<String> directoryPaths,
    required String? storedCoverFaceAnchorId,
  }) async {
    if (coverAssetId == null || storedCoverFaceAnchorId == null) {
      return null;
    }
    final anchor = await _anchors.get(_anchorRecordId(storedCoverFaceAnchorId));
    anchorSingleReads += 1;
    if (anchor == null ||
        anchor.profileId != record.profileId ||
        anchor.assetId != coverAssetId) {
      return null;
    }
    final asset = await _getAsset(record.profileId, coverAssetId);
    assetSingleReads += 1;
    if (asset == null ||
        asset.availability != CollectionAssetAvailability.available ||
        asset.revision != anchor.revision ||
        !isPathInCanonicalSubjectDirectoryFilter(asset.path, directoryPaths)) {
      return null;
    }
    final assignment = await _assignments.get(
      _assignmentRecordId(storedCoverFaceAnchorId),
    );
    assignmentSingleReads += 1;
    if (assignment?.profileId != record.profileId ||
        assignment?.personCollectionId != record.collectionId) {
      return null;
    }
    return storedCoverFaceAnchorId;
  }

  void _requireFaceSourceInDirectoryFilter({
    required String profileId,
    required FaceAnchor anchor,
    required CollectionAssetRecord asset,
    required String expectedRevision,
    required List<String> directoryPaths,
  }) {
    if (anchor.revision != expectedRevision) {
      throw StateError(
        'A selected face changed or moved outside the folder filter.',
      );
    }
    _requireAssetInDirectoryFilter(
      profileId: profileId,
      asset: asset,
      expectedRevision: expectedRevision,
      directoryPaths: directoryPaths,
    );
  }

  void _requireAssetInDirectoryFilter({
    required String profileId,
    required CollectionAssetRecord asset,
    required String expectedRevision,
    required List<String> directoryPaths,
  }) {
    if (asset.profileId != profileId ||
        asset.availability != CollectionAssetAvailability.available ||
        asset.revision != expectedRevision ||
        !isPathInCanonicalSubjectDirectoryFilter(asset.path, directoryPaths)) {
      throw StateError(
        'A selected person photo changed or moved outside the folder filter.',
      );
    }
  }

  FaceAnchor _faceAnchorAtAssetLocation(
    FaceAnchor anchor,
    CollectionAssetRecord asset,
  ) => FaceAnchor(
    id: anchor.id,
    profileId: anchor.profileId,
    assetId: anchor.assetId,
    mediaId: asset.mediaId,
    path: asset.path,
    revision: anchor.revision,
    modelVersion: anchor.modelVersion,
    left: anchor.left,
    top: anchor.top,
    width: anchor.width,
    height: anchor.height,
    createdAt: anchor.createdAt,
  );

  /// Bounded pending people-suggestion validation shared by ordinary and
  /// directory-filtered people summaries.
  ///
  /// Projections are traversed in `(assetId, projectionId)` order with at
  /// most 256 work rows plus one lookahead row per fetch. An asset group that
  /// straddles a page boundary is validated incrementally per chunk and only
  /// its identity plus whether an eligible suggestion was already found is
  /// carried forward, so a giant single-asset group never retains unbounded
  /// rows. Eligibility is per asset (at least one live unassigned unrejected
  /// row with no photo removal), so OR-ing per-chunk verdicts matches the
  /// whole-group verdict exactly. All reference data (assets, anchors,
  /// assignments, face rejections, photo removals) resolves through `getAll`
  /// batches of at most 256 keys; this path issues no point reads and no
  /// per-asset projection rescans.
  Future<int> _countPendingPeopleSuggestions(
    CollectionRecord collection, {
    List<String> directoryPaths = const <String>[],
  }) async {
    // Canonicalizing once is equivalent to the previous per-asset
    // `isPathInSubjectDirectoryFilter` check.
    final canonicalDirectories = canonicalSubjectDirectoryPaths(directoryPaths);
    var count = 0;
    String? afterAssetId;
    String? afterProjectionId;
    // Identity of the trailing asset group carried forward while its
    // completeness is undecided (the lookahead row belonged to the same
    // asset), plus whether any chunk validated so far was already eligible.
    // Stored rows are dropped once the chunk verdict is folded in.
    String? carriedAssetId;
    var carriedEligible = false;
    while (true) {
      var query = _projections
          .where()
          .anyId()
          .filter()
          .profileIdEqualTo(collection.profileId)
          .and()
          .collectionIdEqualTo(collection.collectionId)
          .and()
          .kindEqualTo(CollectionProjectionKind.personSuggestion)
          .and()
          .assetIdIsNotNull();
      if (afterAssetId != null && afterProjectionId != null) {
        final cursorAssetId = afterAssetId;
        final cursorProjectionId = afterProjectionId;
        query = query.and().group(
          (grouped) => grouped
              .assetIdGreaterThan(cursorAssetId)
              .or()
              .assetIdEqualTo(cursorAssetId)
              .and()
              .projectionIdGreaterThan(cursorProjectionId),
        );
      }
      final fetched = await query
          .sortByAssetId()
          .thenByProjectionId()
          .limit(257)
          .findAll();
      projectionPageReads += 1;
      if (fetched.isEmpty) {
        if (carriedAssetId != null && carriedEligible) {
          count += 1;
        }
        break;
      }
      final hasMore = fetched.length > 256;
      final workRows = fetched.take(256).toList(growable: false);
      final lookahead = hasMore ? fetched[256] : null;
      final groups = <String, List<CollectionProjectionRecord>>{};
      final groupOrder = <String>[];
      for (final row in workRows) {
        final assetId = row.assetId;
        if (assetId == null) {
          continue;
        }
        final list = groups[assetId];
        if (list == null) {
          groups[assetId] = <CollectionProjectionRecord>[row];
          groupOrder.add(assetId);
        } else {
          list.add(row);
        }
      }
      final trailingIncomplete =
          hasMore &&
          lookahead?.assetId != null &&
          groupOrder.isNotEmpty &&
          groupOrder.last == lookahead!.assetId;
      final trailingAssetId = trailingIncomplete ? groupOrder.last : null;
      final headContinues =
          carriedAssetId != null &&
          groupOrder.isNotEmpty &&
          groupOrder.first == carriedAssetId;
      if (carriedAssetId != null && !headContinues) {
        // Defensive: the carried asset did not continue, so its verdict is
        // final.
        if (carriedEligible) {
          count += 1;
        }
        carriedAssetId = null;
        carriedEligible = false;
      }
      var completeOrder = trailingIncomplete && groupOrder.isNotEmpty
          ? groupOrder.sublist(0, groupOrder.length - 1)
          : groupOrder;
      // One validation call per page. The head chunk, the complete groups,
      // and the trailing chunk hold disjoint row sets, and eligibility is
      // monotone per asset (any eligible chunk decides it), so the single
      // call's per-asset verdicts fold with the carried flag: the head
      // chunk ORs into `carriedEligible`, complete groups count directly,
      // and the trailing chunk seeds the next carry. Disjoint chunks keep
      // every group counted exactly once.
      final pageGroups = <String, List<CollectionProjectionRecord>>{};
      final headAssetId = headContinues ? groupOrder.first : null;
      if (headAssetId != null) {
        pageGroups[headAssetId] = groups[headAssetId]!;
      }
      for (final assetId in completeOrder) {
        pageGroups.putIfAbsent(assetId, () => groups[assetId]!);
      }
      if (trailingAssetId != null) {
        pageGroups.putIfAbsent(trailingAssetId, () => groups[trailingAssetId]!);
      }
      final eligibleIds = pageGroups.isEmpty
          ? const <String>{}
          : await _eligiblePendingGroupIds(
              pageGroups,
              collection: collection,
              canonicalDirectories: canonicalDirectories,
            );
      if (headContinues) {
        final headEligible =
            carriedEligible || eligibleIds.contains(headAssetId);
        if (trailingAssetId == headAssetId) {
          // The whole page belongs to the carried asset: fold this chunk's
          // verdict in and carry only the flag.
          carriedAssetId = headAssetId;
          carriedEligible = headEligible;
          completeOrder = const <String>[];
        } else {
          // The carried asset completes in this page: fold the head chunk
          // verdict in.
          if (headEligible) {
            count += 1;
          }
          carriedAssetId = null;
          carriedEligible = false;
          completeOrder = completeOrder
              .where((assetId) => assetId != headAssetId)
              .toList(growable: false);
        }
      }
      if (trailingAssetId != null && trailingAssetId != carriedAssetId) {
        // A new trailing asset starts here: carry only the verdict flag.
        carriedAssetId = trailingAssetId;
        carriedEligible = eligibleIds.contains(trailingAssetId);
        completeOrder = completeOrder
            .where((assetId) => assetId != trailingAssetId)
            .toList(growable: false);
      }
      for (final assetId in completeOrder) {
        if (eligibleIds.contains(assetId)) {
          count += 1;
        }
      }
      if (!hasMore) {
        break;
      }
      if (trailingAssetId == null) {
        carriedAssetId = null;
        carriedEligible = false;
      }
      final lastWork = workRows.last;
      final lastAssetId = lastWork.assetId;
      if (lastAssetId == null) {
        break;
      }
      afterAssetId = lastAssetId;
      afterProjectionId = lastWork.projectionId;
    }
    return count;
  }

  /// Returns the ids of the given asset groups holding at least one eligible
  /// pending suggestion. Every reference lookup below is a bounded `getAll`
  /// batch of at most 256 keys. Chunk row sets validated across pages stay
  /// disjoint, so per-asset verdicts are monotone and safe to OR-fold with a
  /// carried flag from earlier chunks.
  Future<Set<String>> _eligiblePendingGroupIds(
    Map<String, List<CollectionProjectionRecord>> groups, {
    required CollectionRecord collection,
    required List<String> canonicalDirectories,
  }) async {
    if (groups.isEmpty) {
      return const <String>{};
    }
    final assetIds = groups.keys.toList(growable: false);
    final assetsById = <String, CollectionAssetRecord>{};
    for (var start = 0; start < assetIds.length; start += 256) {
      var end = start + 256;
      if (end > assetIds.length) {
        end = assetIds.length;
      }
      final chunk = assetIds.sublist(start, end);
      assetBulkReads += 1;
      final rows = await _assets.getAll(
        chunk.map(_assetRecordId).toList(growable: false),
      );
      for (var index = 0; index < chunk.length; index += 1) {
        final record = rows[index];
        if (record != null) {
          assetsById[chunk[index]] = record;
        }
      }
    }
    // Structurally valid anchor ids per surviving asset.
    final anchorsByAsset = <String, Set<String>>{};
    for (final entry in groups.entries) {
      final assetId = entry.key;
      final asset = assetsById[assetId];
      if (asset == null ||
          asset.assetId != assetId ||
          asset.profileId != collection.profileId ||
          asset.availability != CollectionAssetAvailability.available ||
          !isPathInCanonicalSubjectDirectoryFilter(
            asset.path,
            canonicalDirectories,
          )) {
        continue;
      }
      final anchorIds = <String>{};
      for (final projection in entry.value) {
        if (projection.revision != asset.revision) {
          continue;
        }
        Map<String, dynamic>? decoded;
        try {
          final value = jsonDecode(projection.payload);
          if (value is Map<String, dynamic>) {
            decoded = value;
          }
        } on FormatException {
          // Derived proposals are disposable; ignore malformed stale rows.
          continue;
        }
        if (decoded == null ||
            decoded['kind'] != 'namedPersonMatch' ||
            decoded['assetId'] != assetId ||
            decoded['revision'] != asset.revision) {
          continue;
        }
        final anchorId = decoded['anchorId'];
        if (anchorId is! String || anchorId.isEmpty) {
          continue;
        }
        anchorIds.add(anchorId);
      }
      if (anchorIds.isNotEmpty) {
        anchorsByAsset[assetId] = anchorIds;
      }
    }
    if (anchorsByAsset.isEmpty) {
      return const <String>{};
    }
    final allAnchorIds = <String>{
      for (final anchorIds in anchorsByAsset.values) ...anchorIds,
    }.toList(growable: false);
    final anchorsById = <String, FaceAnchorRecord>{};
    for (var start = 0; start < allAnchorIds.length; start += 256) {
      var end = start + 256;
      if (end > allAnchorIds.length) {
        end = allAnchorIds.length;
      }
      final chunk = allAnchorIds.sublist(start, end);
      anchorBulkReads += 1;
      final rows = await _anchors.getAll(
        chunk.map(_anchorRecordId).toList(growable: false),
      );
      for (var index = 0; index < chunk.length; index += 1) {
        final record = rows[index];
        if (record != null) {
          anchorsById[chunk[index]] = record;
        }
      }
    }
    final liveAnchorsByAsset = <String, Set<String>>{};
    for (final entry in anchorsByAsset.entries) {
      final asset = assetsById[entry.key]!;
      final live = <String>{};
      for (final anchorId in entry.value) {
        final anchor = anchorsById[anchorId];
        if (anchor == null ||
            anchor.anchorId != anchorId ||
            anchor.profileId != collection.profileId ||
            anchor.assetId != entry.key ||
            anchor.revision != asset.revision) {
          continue;
        }
        live.add(anchorId);
      }
      if (live.isNotEmpty) {
        liveAnchorsByAsset[entry.key] = live;
      }
    }
    if (liveAnchorsByAsset.isEmpty) {
      return const <String>{};
    }
    // Any existing assignment blocks the suggestion, matching the previous
    // per-asset validation semantics.
    final assignmentAnchorIds = <String>{
      for (final anchorIds in liveAnchorsByAsset.values) ...anchorIds,
    }.toList(growable: false);
    final assignedAnchors = <String>{};
    for (var start = 0; start < assignmentAnchorIds.length; start += 256) {
      var end = start + 256;
      if (end > assignmentAnchorIds.length) {
        end = assignmentAnchorIds.length;
      }
      final chunk = assignmentAnchorIds.sublist(start, end);
      assignmentBulkReads += 1;
      final rows = await _assignments.getAll(
        chunk.map(_assignmentRecordId).toList(growable: false),
      );
      for (var index = 0; index < chunk.length; index += 1) {
        if (rows[index] != null) {
          assignedAnchors.add(chunk[index]);
        }
      }
    }
    final unassignedByAsset = <String, Set<String>>{};
    for (final entry in liveAnchorsByAsset.entries) {
      final unassigned = entry.value
          .where((anchorId) => !assignedAnchors.contains(anchorId))
          .toSet();
      if (unassigned.isNotEmpty) {
        unassignedByAsset[entry.key] = unassigned;
      }
    }
    if (unassignedByAsset.isEmpty) {
      return const <String>{};
    }
    final rejectionAnchorIds = <String>{
      for (final anchorIds in unassignedByAsset.values) ...anchorIds,
    }.toList(growable: false);
    final rejectedAnchors = <String>{};
    final rejectionKeyByAnchor = <String, String>{};
    for (final entry in unassignedByAsset.entries) {
      final asset = assetsById[entry.key]!;
      for (final anchorId in entry.value) {
        rejectionKeyByAnchor[anchorId] ??= _faceRejectionDecisionId(
          collection.profileId,
          collection.collectionId,
          anchorId,
          asset.revision,
        );
      }
    }
    for (var start = 0; start < rejectionAnchorIds.length; start += 256) {
      var end = start + 256;
      if (end > rejectionAnchorIds.length) {
        end = rejectionAnchorIds.length;
      }
      final chunk = rejectionAnchorIds.sublist(start, end);
      faceRejectionBulkReads += 1;
      final rows = await _decisions.getAll(
        chunk
            .map(
              (anchorId) => _decisionRecordId(rejectionKeyByAnchor[anchorId]!),
            )
            .toList(growable: false),
      );
      for (var index = 0; index < chunk.length; index += 1) {
        final record = rows[index];
        if (record != null &&
            record.profileId == collection.profileId &&
            record.kind == CollectionDecisionKind.faceRejected) {
          rejectedAnchors.add(chunk[index]);
        }
      }
    }
    final keptByAsset = <String, Set<String>>{};
    for (final entry in unassignedByAsset.entries) {
      final kept = entry.value
          .where((anchorId) => !rejectedAnchors.contains(anchorId))
          .toSet();
      if (kept.isNotEmpty) {
        keptByAsset[entry.key] = kept;
      }
    }
    if (keptByAsset.isEmpty) {
      return const <String>{};
    }
    final removalAssetIds = keptByAsset.keys.toList(growable: false);
    final removedAssets = <String>{};
    for (var start = 0; start < removalAssetIds.length; start += 256) {
      var end = start + 256;
      if (end > removalAssetIds.length) {
        end = removalAssetIds.length;
      }
      final chunk = removalAssetIds.sublist(start, end);
      photoRemovalBulkReads += 1;
      final rows = await _decisions.getAll(
        chunk
            .map(
              (assetId) => _decisionRecordId(
                _photoRemovalDecisionId(
                  collection.profileId,
                  collection.collectionId,
                  assetId,
                  assetsById[assetId]!.revision,
                ),
              ),
            )
            .toList(growable: false),
      );
      for (var index = 0; index < chunk.length; index += 1) {
        final record = rows[index];
        if (record != null &&
            record.profileId == collection.profileId &&
            record.kind == CollectionDecisionKind.photoRemoved) {
          removedAssets.add(chunk[index]);
        }
      }
    }
    final eligible = <String>{};
    for (final assetId in keptByAsset.keys) {
      if (!removedAssets.contains(assetId)) {
        eligible.add(assetId);
      }
    }
    return eligible;
  }

  Future<CollectionRecord> _requireCollection(
    String profileId,
    String collectionId,
  ) async {
    final record = await _collections.get(_collectionRecordId(collectionId));
    if (record == null ||
        record.collectionId != collectionId ||
        record.profileId != profileId) {
      throw StateError('Collection is not owned by this profile.');
    }
    return record;
  }

  Future<CollectionAssetRecord?> _getAsset(
    String profileId,
    String assetId,
  ) async {
    final record = await _assets.get(_assetRecordId(assetId));
    if (record == null ||
        record.assetId != assetId ||
        record.profileId != profileId) {
      return null;
    }
    return record;
  }

  Future<Map<String, LibraryCatalogAsset>?> _resolveCurrentCatalogAssets({
    required String profileId,
    required List<CollectionAsset> assets,
  }) async {
    final catalog = _catalog;
    if (catalog == null) {
      return null;
    }
    return catalog.resolveMediaIds(
      profileId: profileId,
      mediaIds: assets.map((asset) => asset.mediaId),
    );
  }

  Future<void> _validateCurrentVisibleAsset({
    required String profileId,
    required CollectionAsset asset,
    required List<DirectoryCollection> visibleRoots,
    required Map<String, LibraryCatalogAsset>? catalogAssets,
  }) async {
    final media = await _isar.collection<MediaCollection>().get(
      mediaCollectionIdFromMediaId(asset.mediaId),
    );
    if (media == null ||
        media.mediaId != asset.mediaId ||
        p.normalize(media.path) != p.normalize(asset.path) ||
        media.type != asset.type ||
        media.size != asset.size ||
        !media.lastModified.isAtSameMomentAs(asset.lastModified) ||
        collectionAssetRevision(
              size: media.size,
              lastModified: media.lastModified,
            ) !=
            asset.revision) {
      throw StateError(
        'A selected file changed after it was shown in the collection dialog.',
      );
    }

    final mediaPath = p.normalize(media.path);
    if (catalogAssets != null) {
      final current = catalogAssets[asset.mediaId];
      if (current == null) {
        throw StateError(
          'A selected file is no longer visible to this profile.',
        );
      }
      if (current.mediaId != asset.mediaId ||
          p.normalize(current.path) != mediaPath ||
          p.normalize(current.path) != p.normalize(asset.path) ||
          current.type != media.type ||
          current.size != media.size ||
          !current.lastModified.isAtSameMomentAs(media.lastModified) ||
          current.revision != asset.revision ||
          current.bookmarkData != asset.bookmarkData) {
        throw StateError(
          'A selected file changed after it was shown in the collection dialog.',
        );
      }
      return;
    }

    final containingRoots = visibleRoots.where((root) {
      return root.profileIds.contains(profileId) &&
          root.path.isNotEmpty &&
          p.isWithin(p.normalize(root.path), mediaPath);
    }).toList();
    if (containingRoots.isEmpty) {
      throw StateError('A selected file is no longer visible to this profile.');
    }

    containingRoots.sort((left, right) {
      final leftHasBookmark = left.bookmarkData != null;
      final rightHasBookmark = right.bookmarkData != null;
      if (leftHasBookmark != rightHasBookmark) {
        return rightHasBookmark ? 1 : -1;
      }
      final leftDepth = p.split(p.normalize(left.path)).length;
      final rightDepth = p.split(p.normalize(right.path)).length;
      if (leftDepth != rightDepth) {
        return rightDepth.compareTo(leftDepth);
      }
      return left.directoryId.compareTo(right.directoryId);
    });
    // Legacy callers without the production catalog still validate the
    // profile-owned root grant, never the possibly foreign media-row grant.
    if (asset.bookmarkData != containingRoots.first.bookmarkData) {
      throw StateError(
        'The selected file access grant changed after it was shown.',
      );
    }
  }

  Future<CollectionAssetRecord> _ensureAssetRecord({
    required String profileId,
    required CollectionAsset asset,
  }) async {
    if (asset.mediaId.isEmpty || asset.path.trim().isEmpty) {
      throw ArgumentError('A media id and path are required for an asset.');
    }
    if (asset.size < 0) {
      throw ArgumentError.value(asset.size, 'size', 'Cannot be negative.');
    }
    CollectionAssetRecord? existing;
    final normalizedPath = p.normalize(asset.path.trim());
    final requestedAssetId = asset.assetId;
    if (requestedAssetId != null) {
      existing = await _assets.get(_assetRecordId(requestedAssetId));
      if (existing != null && existing.profileId != profileId) {
        throw StateError('Asset reference is owned by another profile.');
      }
    }
    existing ??= await _assets
        .filter()
        .profileIdEqualTo(profileId)
        .and()
        .pathEqualTo(normalizedPath, caseSensitive: true)
        .findFirst();

    final assetId = requestedAssetId ?? existing?.assetId ?? _uuid.v4();
    if (existing != null && existing.assetId != assetId) {
      throw StateError(
        'Stable asset id does not match its existing reference.',
      );
    }
    final suppliedTags = asset.tagIds.isEmpty && existing != null
        ? existing.tagIds
        : asset.tagIds;
    final saved = CollectionAssetRecord(
      assetId: assetId,
      profileId: profileId,
      mediaId: asset.mediaId,
      path: normalizedPath,
      name: p.basename(asset.path).isEmpty
          ? existing?.name ?? asset.path
          : p.basename(asset.path),
      revision: asset.revision,
      type: asset.type,
      size: asset.size,
      lastModified: asset.lastModified,
      directoryId: asset.directoryId.isEmpty
          ? existing?.directoryId ?? ''
          : asset.directoryId,
      tagIds: await _profileTagIds(profileId, suppliedTags),
      availability: CollectionAssetAvailability.available,
      lastObservedAt: DateTime.now(),
      bookmarkData: asset.bookmarkData ?? existing?.bookmarkData,
    );
    final changedPersonIds =
        existing != null && _assetSourceChanged(existing, saved)
        ? await _assignedPeopleForAsset(profileId, existing.assetId)
        : <String>{};
    await _assets.put(saved);
    await _updateAnchorLocations(saved);
    await _updateMemberAvailability(
      profileId,
      assetId,
      CollectionAssetAvailability.available,
    );
    if (existing != null &&
        (existing.revision != saved.revision ||
            existing.availability != CollectionAssetAvailability.available)) {
      await _removeSubjectCandidatesForAssetInTxn(profileId, assetId);
      await _prunePersonSuggestionsForAsset(
        profileId: profileId,
        assetId: assetId,
      );
    }
    await _bumpPeopleOrganizationGenerations(profileId, changedPersonIds);
    return saved;
  }

  Future<List<String>> _profileTagIds(
    String profileId,
    Iterable<String> requested,
  ) async {
    final requestedIds = requested.toSet();
    if (requestedIds.isEmpty) {
      return const <String>[];
    }
    final tags = await _isar
        .collection<TagCollection>()
        .filter()
        .profileIdEqualTo(profileId)
        .findAll();
    final knownIds = tags.map((tag) => tag.tagId).toSet();
    final result = requestedIds.intersection(knownIds).toList()..sort();
    return result;
  }

  Future<void> _updateAnchorLocations(
    CollectionAssetRecord asset, {
    bool preserveRevision = false,
  }) async {
    final anchors = await _anchors
        .filter()
        .profileIdEqualTo(asset.profileId)
        .and()
        .assetIdEqualTo(asset.assetId)
        .findAll();
    if (anchors.isEmpty) {
      return;
    }
    for (final anchor in anchors) {
      if (!preserveRevision && anchor.revision != asset.revision) {
        await _clearFaceCoverForAnchor(asset.profileId, anchor.anchorId);
      }
      anchor.mediaId = asset.mediaId;
      anchor.path = asset.path;
      if (preserveRevision) {
        anchor.revision = asset.revision;
      }
    }
    await _anchors.putAll(anchors);
  }

  Future<void> _preserveAssetEvidenceRevision({
    required CollectionAssetRecord previous,
    required CollectionAssetRecord updated,
  }) async {
    final contributions = await _contributions
        .filter()
        .profileIdEqualTo(updated.profileId)
        .and()
        .assetIdEqualTo(updated.assetId)
        .findAll();
    for (final contribution in contributions) {
      contribution.revision = updated.revision;
    }
    if (contributions.isNotEmpty) {
      await _contributions.putAll(contributions);
    }

    final anchors = await _anchors
        .filter()
        .profileIdEqualTo(updated.profileId)
        .and()
        .assetIdEqualTo(updated.assetId)
        .findAll();
    final anchorIds = anchors.map((anchor) => anchor.anchorId).toList();
    for (final anchorId in anchorIds) {
      final decisions = await _decisions
          .filter()
          .profileIdEqualTo(updated.profileId)
          .and()
          .anchorIdEqualTo(anchorId)
          .findAll();
      for (final decision in decisions) {
        decision.revision = updated.revision;
      }
      if (decisions.isNotEmpty) {
        await _decisions.putAll(decisions);
      }
    }
    for (final anchor in anchors) {
      anchor.revision = updated.revision;
      anchor.mediaId = updated.mediaId;
      anchor.path = updated.path;
    }
    if (anchors.isNotEmpty) {
      await _anchors.putAll(anchors);
    }

    final assetDecisions = await _decisions
        .filter()
        .profileIdEqualTo(updated.profileId)
        .and()
        .assetIdEqualTo(updated.assetId)
        .findAll();
    for (final decision in assetDecisions) {
      decision.revision = updated.revision;
    }
    if (assetDecisions.isNotEmpty) {
      await _decisions.putAll(assetDecisions);
    }

    final evidence = await _subjectEvidence
        .filter()
        .profileIdEqualTo(updated.profileId)
        .and()
        .assetIdEqualTo(updated.assetId)
        .findAll();
    for (final row in evidence) {
      row.mediaId = updated.mediaId;
      row.revision = updated.revision;
    }
    if (evidence.isNotEmpty) {
      await _subjectEvidence.putAll(evidence);
    }

    final issues = await _issues
        .filter()
        .profileIdEqualTo(updated.profileId)
        .and()
        .assetIdEqualTo(updated.assetId)
        .findAll();
    for (final issue in issues) {
      issue.mediaId = updated.mediaId;
      issue.revision = updated.revision;
      issue.path = updated.path;
    }
    if (issues.isNotEmpty) {
      await _issues.putAll(issues);
    }

    if (previous.revision != updated.revision ||
        previous.mediaId != updated.mediaId) {
      await _rebaseSubjectProjections(updated);
      await _rebasePeopleCache(updated);
      await _rebaseSubjectCandidateProjections(updated);
      await _rebasePersonSuggestions(updated);
    } else if (previous.path != updated.path ||
        previous.directoryId != updated.directoryId) {
      await _relocatePeopleCache(updated);
    }
  }

  Future<void> _rebaseSubjectProjections(CollectionAssetRecord asset) async {
    final rows = await _projections
        .filter()
        .profileIdEqualTo(asset.profileId)
        .and()
        .assetIdEqualTo(asset.assetId)
        .and()
        .kindEqualTo(CollectionProjectionKind.subjectClassification)
        .findAll();
    for (final row in rows) {
      await _projections.delete(row.id);
      final key = <String>[
        asset.assetId,
        asset.revision,
        row.recipe,
      ].join('\u0000');
      final projectionId = _subjectProjectionId(
        asset.profileId,
        asset.assetId,
        asset.revision,
        row.recipe,
      );
      await _projections.put(
        CollectionProjectionRecord(
          projectionId: projectionId,
          profileId: row.profileId,
          kind: row.kind,
          key: key,
          recipe: row.recipe,
          payload: row.payload,
          assetId: asset.assetId,
          mediaId: asset.mediaId,
          collectionId: row.collectionId,
          revision: asset.revision,
          updatedAt: row.updatedAt,
        ),
      );
    }
  }

  Future<void> _rebaseSubjectCandidateProjections(
    CollectionAssetRecord asset,
  ) async {
    final rows = await _projections
        .filter()
        .profileIdEqualTo(asset.profileId)
        .and()
        .assetIdEqualTo(asset.assetId)
        .and()
        .kindEqualTo(CollectionProjectionKind.collectionCandidate)
        .findAll();
    for (final row in rows) {
      final collectionId = row.collectionId;
      if (collectionId == null) {
        await _projections.delete(row.id);
        continue;
      }
      final collection = await _collections.get(
        _collectionRecordId(collectionId),
      );
      final member = await _members.get(
        _memberRecordId(collectionId, asset.assetId),
      );
      final reviewableMember = member == null
          ? true
          : await _hasOnlyStaleSubjectMembership(
              profileId: asset.profileId,
              collectionId: collectionId,
              assetId: asset.assetId,
              revision: asset.revision,
            );
      final rejected = await _decisions.get(
        _decisionRecordId(
          _photoRemovalDecisionId(
            asset.profileId,
            collectionId,
            asset.assetId,
            asset.revision,
          ),
        ),
      );
      if (collection == null ||
          collection.profileId != asset.profileId ||
          collection.kind != CollectionKind.subject ||
          !reviewableMember ||
          rejected?.kind == CollectionDecisionKind.photoRemoved) {
        await _projections.delete(row.id);
        continue;
      }
      final decoded = jsonDecode(row.payload);
      if (decoded is! Map<String, dynamic>) {
        await _projections.delete(row.id);
        continue;
      }
      decoded['revision'] = asset.revision;
      final key = _subjectCandidateKey(
        collectionId,
        asset.assetId,
        asset.revision,
      );
      final projectionId = _projectionStableId(
        asset.profileId,
        CollectionProjectionKind.collectionCandidate,
        key,
      );
      if (projectionId != row.projectionId) {
        await _projections.delete(row.id);
      }
      await _projections.put(
        CollectionProjectionRecord(
          projectionId: projectionId,
          profileId: asset.profileId,
          kind: CollectionProjectionKind.collectionCandidate,
          key: key,
          recipe: row.recipe,
          payload: jsonEncode(decoded),
          assetId: asset.assetId,
          mediaId: asset.mediaId,
          collectionId: collectionId,
          revision: asset.revision,
          updatedAt: row.updatedAt,
        ),
      );
    }
  }

  Future<void> _rebasePersonSuggestions(CollectionAssetRecord asset) async {
    final rows = await _projections
        .filter()
        .profileIdEqualTo(asset.profileId)
        .and()
        .assetIdEqualTo(asset.assetId)
        .and()
        .kindEqualTo(CollectionProjectionKind.personSuggestion)
        .findAll();
    for (final row in rows) {
      final decoded = jsonDecode(row.payload);
      final collectionId = row.collectionId;
      final anchorId = decoded is Map<String, dynamic>
          ? decoded['anchorId']
          : null;
      if (collectionId == null || anchorId is! String || anchorId.isEmpty) {
        await _projections.delete(row.id);
        continue;
      }
      final collection = await _collections.get(
        _collectionRecordId(collectionId),
      );
      final anchor = await _anchors.get(_anchorRecordId(anchorId));
      final assignment = await _assignments.get(_assignmentRecordId(anchorId));
      final rejected = await _decisions.get(
        _decisionRecordId(
          _faceRejectionDecisionId(
            asset.profileId,
            collectionId,
            anchorId,
            asset.revision,
          ),
        ),
      );
      if (decoded is! Map<String, dynamic> ||
          decoded['kind'] != 'namedPersonMatch' ||
          collection == null ||
          collection.profileId != asset.profileId ||
          collection.kind != CollectionKind.person ||
          anchor == null ||
          anchor.profileId != asset.profileId ||
          anchor.assetId != asset.assetId ||
          anchor.revision != asset.revision ||
          assignment != null ||
          rejected?.kind == CollectionDecisionKind.faceRejected) {
        await _projections.delete(row.id);
        continue;
      }
      decoded['revision'] = asset.revision;
      decoded['mediaId'] = asset.mediaId;
      row
        ..revision = asset.revision
        ..mediaId = asset.mediaId
        ..payload = jsonEncode(decoded);
      await _projections.put(row);
    }
  }

  Future<void> _removeSubjectCandidateForCollectionAsset(
    String profileId,
    String collectionId,
    String assetId,
  ) async {
    final rows = await _projections
        .filter()
        .profileIdEqualTo(profileId)
        .and()
        .collectionIdEqualTo(collectionId)
        .and()
        .assetIdEqualTo(assetId)
        .and()
        .kindEqualTo(CollectionProjectionKind.collectionCandidate)
        .findAll();
    if (rows.isNotEmpty) {
      await _projections.deleteAll(rows.map((row) => row.id).toList());
    }
  }

  Future<void> _removeSubjectCandidatesForAssetInTxn(
    String profileId,
    String assetId, {
    String? recipe,
    String? rootScopeKey,
  }) async {
    int? afterId;
    while (true) {
      var filtered = _projections
          .where()
          .anyId()
          .filter()
          .profileIdEqualTo(profileId)
          .and()
          .assetIdEqualTo(assetId)
          .and()
          .kindEqualTo(CollectionProjectionKind.collectionCandidate);
      if (afterId != null) {
        filtered = filtered.idGreaterThan(afterId);
      }
      if (recipe != null) {
        filtered = filtered.recipeEqualTo(recipe);
      }
      final rows = await filtered.limit(257).findAll();
      if (rows.isEmpty) {
        break;
      }
      final page = rows.take(256).toList(growable: false);
      final deleteIds = <int>[
        for (final row in page)
          if (_matchesSubjectCandidateScope(row, rootScopeKey)) row.id,
      ];
      if (deleteIds.isNotEmpty) {
        await _projections.deleteAll(deleteIds);
      }
      afterId = page.last.id;
      if (rows.length <= 256) {
        break;
      }
    }
  }

  bool _matchesSubjectCandidateScope(
    CollectionProjectionRecord record,
    String? rootScopeKey,
  ) {
    if (rootScopeKey == null) {
      return true;
    }
    try {
      final payload = jsonDecode(record.payload);
      return payload is Map<String, dynamic> &&
          payload['rootScopeKey'] == rootScopeKey;
    } on FormatException {
      return false;
    }
  }

  Future<void> _upsertSubjectCandidateRecord({
    required String profileId,
    required String collectionId,
    required String assetId,
    required String revision,
    required String recipe,
    required String rootScopeKey,
    required String visionLabel,
    required double confidence,
    required int? bestVideoTimestampMs,
    required DateTime updatedAt,
  }) async {
    final asset = await _getAsset(profileId, assetId);
    final collection = await _collections.get(
      _collectionRecordId(collectionId),
    );
    if (asset == null ||
        asset.revision != revision ||
        asset.availability != CollectionAssetAvailability.available ||
        collection == null ||
        collection.profileId != profileId ||
        collection.kind != CollectionKind.subject ||
        collection.subjectLabel != visionLabel ||
        confidence < (collection.possibleConfidence ?? 0.20) ||
        !isPathInSubjectDirectoryFilter(
          asset.path,
          collection.subjectDirectoryPaths,
        )) {
      await _removeSubjectCandidateForCollectionAsset(
        profileId,
        collectionId,
        assetId,
      );
      return;
    }
    final member = await _members.get(_memberRecordId(collectionId, assetId));
    final reviewableMember = member == null
        ? true
        : await _hasOnlyStaleSubjectMembership(
            profileId: profileId,
            collectionId: collectionId,
            assetId: assetId,
            revision: revision,
          );
    final rejected = await _decisions.get(
      _decisionRecordId(
        _photoRemovalDecisionId(profileId, collectionId, assetId, revision),
      ),
    );
    if (!reviewableMember ||
        rejected?.kind == CollectionDecisionKind.photoRemoved) {
      await _removeSubjectCandidateForCollectionAsset(
        profileId,
        collectionId,
        assetId,
      );
      return;
    }
    await _removeSubjectCandidateForCollectionAsset(
      profileId,
      collectionId,
      assetId,
    );
    final key = _subjectCandidateKey(collectionId, assetId, revision);
    final projectionId = _projectionStableId(
      profileId,
      CollectionProjectionKind.collectionCandidate,
      key,
    );
    await _projections.put(
      CollectionProjectionRecord(
        projectionId: projectionId,
        profileId: profileId,
        kind: CollectionProjectionKind.collectionCandidate,
        key: key,
        recipe: recipe,
        payload: jsonEncode(<String, Object?>{
          'source': 'subject',
          'visionLabel': visionLabel,
          'confidence': confidence,
          'rootScopeKey': rootScopeKey,
          'revision': revision,
          if (bestVideoTimestampMs != null)
            'bestVideoTimestampMs': bestVideoTimestampMs,
        }),
        assetId: assetId,
        mediaId: asset.mediaId,
        collectionId: collectionId,
        revision: revision,
        updatedAt: updatedAt,
      ),
    );
  }

  Future<bool> _hasOnlyStaleSubjectMembership({
    required String profileId,
    required String collectionId,
    required String assetId,
    required String revision,
  }) async {
    final contributions = await _contributions
        .filter()
        .profileIdEqualTo(profileId)
        .and()
        .collectionIdEqualTo(collectionId)
        .and()
        .assetIdEqualTo(assetId)
        .findAll();
    return hasOnlyStaleSubjectContributionsAtRevision(
      contributions: contributions.map(
        (contribution) => contribution.toDomain(),
      ),
      revision: revision,
    );
  }

  Future<void> _prunePersonSuggestionsForAsset({
    required String profileId,
    required String assetId,
    String? collectionId,
    String? currentRevision,
  }) async {
    var query = _projections
        .filter()
        .profileIdEqualTo(profileId)
        .and()
        .assetIdEqualTo(assetId)
        .and()
        .kindEqualTo(CollectionProjectionKind.personSuggestion);
    if (collectionId != null) {
      query = query.collectionIdEqualTo(collectionId);
    }
    final rows = await query.findAll();
    final stale = rows
        .where(
          (row) => currentRevision == null || row.revision != currentRevision,
        )
        .toList(growable: false);
    if (stale.isNotEmpty) {
      await _projections.deleteAll(stale.map((row) => row.id).toList());
    }
  }

  Future<void> _prunePersonSuggestionsForAnchor({
    required String profileId,
    required String assetId,
    required String anchorId,
    String? targetCollectionId,
  }) async {
    var query = _projections
        .filter()
        .profileIdEqualTo(profileId)
        .and()
        .assetIdEqualTo(assetId)
        .and()
        .kindEqualTo(CollectionProjectionKind.personSuggestion);
    if (targetCollectionId != null) {
      query = query.collectionIdEqualTo(targetCollectionId);
    }
    final rows = await query.findAll();
    final stale = <CollectionProjectionRecord>[];
    for (final row in rows) {
      final decoded = jsonDecode(row.payload);
      if (decoded is Map<String, dynamic> && decoded['anchorId'] == anchorId) {
        stale.add(row);
      }
    }
    if (stale.isNotEmpty) {
      await _projections.deleteAll(stale.map((row) => row.id).toList());
    }
  }

  String _subjectCandidateKey(
    String collectionId,
    String assetId,
    String revision,
  ) => '$collectionId\u0000$assetId\u0000$revision';

  Future<void> _rebasePeopleCache(CollectionAssetRecord asset) async {
    final records = _isar
        .collection<PeopleFaceAnalysisRecord>()
        .filter()
        .profileIdEqualTo(asset.profileId)
        .and()
        .assetIdEqualTo(asset.assetId);
    final cached = await records.findAll();
    if (cached.isEmpty) {
      return;
    }
    await _isar.collection<PeopleFaceAnalysisRecord>().deleteAll(
      cached.map((record) => record.id).toList(),
    );
    for (final record in cached) {
      record.mediaId = asset.mediaId;
      record.path = asset.path;
      record.directoryId = asset.directoryId;
      record.revision = asset.revision;
      record.recordKey = _peopleCacheRecordKey(record);
      record.facesJson = _relocatedFacesJson(record.facesJson, asset);
    }
    await _isar.collection<PeopleFaceAnalysisRecord>().putAll(cached);
  }

  Future<void> _relocatePeopleCache(CollectionAssetRecord asset) async {
    final records = _isar
        .collection<PeopleFaceAnalysisRecord>()
        .filter()
        .profileIdEqualTo(asset.profileId)
        .and()
        .assetIdEqualTo(asset.assetId);
    final cached = await records.findAll();
    for (final record in cached) {
      record.mediaId = asset.mediaId;
      record.path = asset.path;
      record.directoryId = asset.directoryId;
      record.facesJson = _relocatedFacesJson(record.facesJson, asset);
    }
    if (cached.isNotEmpty) {
      await _isar.collection<PeopleFaceAnalysisRecord>().putAll(cached);
    }
  }

  String _peopleCacheRecordKey(PeopleFaceAnalysisRecord record) => _hash(
    '${record.profileId}\u0000${record.assetId}\u0000${record.revision}'
    '\u0000${record.modelVersion}\u0000${record.recipe}',
  );

  String _relocatedFacesJson(String serialized, CollectionAssetRecord asset) {
    final decoded = jsonDecode(serialized);
    if (decoded is! List) {
      throw const FormatException('Cached People face data must be a list.');
    }
    for (final entry in decoded) {
      if (entry is! Map<String, dynamic> || entry['anchor'] is! Map) {
        throw const FormatException('Cached People face entry is malformed.');
      }
      final anchor = Map<String, dynamic>.from(entry['anchor'] as Map);
      anchor['mediaId'] = asset.mediaId;
      anchor['path'] = asset.path;
      anchor['revision'] = asset.revision;
      entry['anchor'] = anchor;
    }
    return jsonEncode(decoded);
  }

  String _subjectProjectionId(
    String profileId,
    String assetId,
    String revision,
    String recipe,
  ) => _hash('$profileId\u0000$assetId\u0000$revision\u0000$recipe');

  Future<void> _updateMemberAvailability(
    String profileId,
    String assetId,
    CollectionAssetAvailability availability,
  ) async {
    final rows = await _members
        .filter()
        .profileIdEqualTo(profileId)
        .and()
        .assetIdEqualTo(assetId)
        .findAll();
    for (final row in rows) {
      row.availability = availability;
    }
    if (rows.isNotEmpty) {
      await _members.putAll(rows);
    }
  }

  Future<void> _upsertContribution({
    required String profileId,
    required String collectionId,
    required String assetId,
    required CollectionContributionSource source,
    required String sourceId,
    required String revision,
    required String? provenance,
    required DateTime createdAt,
  }) async {
    final collection = await _requireCollection(profileId, collectionId);
    final asset = await _getAsset(profileId, assetId);
    if (asset == null) {
      throw StateError('Membership asset is not profile-owned.');
    }
    if (source == CollectionContributionSource.subject &&
        (collection.kind != CollectionKind.subject ||
            collection.subjectLabel == null ||
            !isPathInSubjectDirectoryFilter(
              asset.path,
              collection.subjectDirectoryPaths,
            ))) {
      throw StateError('Subject asset is outside its saved directory scope.');
    }
    final contributionId = _contributionStableId(
      profileId,
      collectionId,
      assetId,
      source,
      sourceId,
    );
    await _contributions.put(
      CollectionContributionRecord(
        contributionId: contributionId,
        profileId: profileId,
        collectionId: collectionId,
        assetId: assetId,
        source: source,
        sourceId: sourceId,
        revision: revision,
        provenance: provenance,
        createdAt: createdAt,
      ),
    );
    await _syncMember(profileId, collectionId, assetId);
  }

  Future<void> _syncMember(
    String profileId,
    String collectionId,
    String assetId,
  ) async {
    final contributions = await _contributions
        .filter()
        .profileIdEqualTo(profileId)
        .and()
        .collectionIdEqualTo(collectionId)
        .and()
        .assetIdEqualTo(assetId)
        .findAll();
    final memberRecordId = _memberRecordId(collectionId, assetId);
    if (contributions.isEmpty) {
      await _members.delete(memberRecordId);
      return;
    }
    final asset = await _getAsset(profileId, assetId);
    if (asset == null) {
      throw StateError('Cannot project membership without an asset reference.');
    }
    await _members.put(
      CollectionMemberRecord(
        memberId: '$collectionId:$assetId',
        profileId: profileId,
        collectionId: collectionId,
        assetId: assetId,
        contributionCount: contributions.length,
        availability: asset.availability,
      ),
    );
  }

  Future<CollectionMember> _toMember(CollectionMemberRecord record) async {
    final asset = await _getAsset(record.profileId, record.assetId);
    if (asset == null) {
      throw StateError('Collection member has no stable asset reference.');
    }
    final contributions = await _contributions
        .filter()
        .profileIdEqualTo(record.profileId)
        .and()
        .collectionIdEqualTo(record.collectionId)
        .and()
        .assetIdEqualTo(record.assetId)
        .sortByCreatedAt()
        .findAll();
    return CollectionMember(
      asset: asset.toDomain(),
      contributions: List<CollectionMembershipContribution>.unmodifiable(
        contributions.map((contribution) => contribution.toDomain()),
      ),
    );
  }

  /// Throws if a member page mixes profiles or collections.
  ///
  /// Internal invariant check used by [_hydrateMembers]: all hydration
  /// callers filter by a single (profileId, collectionId), so mixed pages
  /// indicate a query bug. Failing loudly beats silently dropping the
  /// foreign rows' contributions. Kept public (rather than private) so
  /// tests can exercise the invariant directly.
  static void assertUniformMemberPage(
    List<CollectionMemberRecord> rows,
    String profileId,
    String collectionId,
  ) {
    for (final row in rows) {
      if (row.profileId != profileId || row.collectionId != collectionId) {
        throw StateError(
          'Collection member page mixes profiles or collections.',
        );
      }
    }
  }

  /// Hydrates one page of member rows with bounded bulk reads.
  ///
  /// Assets resolve with a single [IsarCollection.getAll] over the page's
  /// distinct ids and contributions resolve with one grouped `anyOf` query,
  /// so a page of N members costs 2 reads instead of 2N. Ordering, profile
  /// isolation, and missing-asset failures match [_toMember].
  Future<List<CollectionMember>> _hydrateMembers(
    List<CollectionMemberRecord> rows,
  ) async {
    if (rows.isEmpty) {
      return const <CollectionMember>[];
    }
    // Validate uniformity before any asset read so a mixed page fails
    // without issuing point reads for foreign rows.
    final profileId = rows.first.profileId;
    final collectionId = rows.first.collectionId;
    assertUniformMemberPage(rows, profileId, collectionId);
    final assetIds = <String>[];
    final seenAssetIds = <String>{};
    for (final row in rows) {
      if (seenAssetIds.add(row.assetId)) {
        assetIds.add(row.assetId);
      }
    }
    final assetRecords = await _assets.getAll(
      assetIds.map(_assetRecordId).toList(growable: false),
    );
    final assetsById = <String, CollectionAssetRecord>{};
    for (var index = 0; index < assetIds.length; index += 1) {
      final record = assetRecords[index];
      if (record != null) {
        assetsById[assetIds[index]] = record;
      }
    }
    final contributionRows = await _contributions
        .filter()
        .profileIdEqualTo(profileId)
        .and()
        .collectionIdEqualTo(collectionId)
        .and()
        .group(
          (query) => query.anyOf(
            assetIds,
            (inner, assetId) => inner.assetIdEqualTo(assetId),
          ),
        )
        .sortByCreatedAt()
        .findAll();
    final contributionsByAssetId =
        <String, List<CollectionContributionRecord>>{};
    for (final contribution in contributionRows) {
      if (contribution.profileId != profileId ||
          contribution.collectionId != collectionId) {
        throw StateError(
          'Collection contributions mix profiles or collections.',
        );
      }
      (contributionsByAssetId[contribution.assetId] ??=
              <CollectionContributionRecord>[])
          .add(contribution);
    }
    final members = <CollectionMember>[];
    for (final row in rows) {
      final asset = assetsById[row.assetId];
      if (asset == null ||
          asset.assetId != row.assetId ||
          asset.profileId != row.profileId) {
        throw StateError('Collection member has no stable asset reference.');
      }
      final contributions =
          contributionsByAssetId[row.assetId] ??
          const <CollectionContributionRecord>[];
      members.add(
        CollectionMember(
          asset: asset.toDomain(),
          contributions: List<CollectionMembershipContribution>.unmodifiable(
            contributions.map((contribution) => contribution.toDomain()),
          ),
        ),
      );
    }
    return members;
  }

  Future<void> _removeFaceContribution(
    String profileId,
    String collectionId,
    String assetId,
    String anchorId,
  ) async {
    final rows = await _contributions
        .filter()
        .profileIdEqualTo(profileId)
        .and()
        .collectionIdEqualTo(collectionId)
        .and()
        .assetIdEqualTo(assetId)
        .and()
        .sourceEqualTo(CollectionContributionSource.face)
        .and()
        .sourceIdEqualTo(anchorId)
        .findAll();
    if (rows.isNotEmpty) {
      await _contributions.deleteAll(rows.map((row) => row.id).toList());
    }
    await _syncMember(profileId, collectionId, assetId);
  }

  Future<void> _clearFaceCoverForAnchor(
    String profileId,
    String anchorId,
  ) async {
    final collections = await _collections
        .filter()
        .profileIdEqualTo(profileId)
        .and()
        .coverFaceAnchorIdEqualTo(anchorId)
        .findAll();
    if (collections.isEmpty) {
      return;
    }
    for (final collection in collections) {
      collection
        ..coverFaceAnchorId = null
        ..updatedAt = DateTime.now();
    }
    await _collections.putAll(collections);
  }

  Future<bool> _unassignPersonPhotoAtRevision({
    required String profileId,
    required String collectionId,
    required String assetId,
    required String revision,
  }) async {
    final anchors = await _anchors
        .filter()
        .profileIdEqualTo(profileId)
        .and()
        .assetIdEqualTo(assetId)
        .and()
        .revisionEqualTo(revision)
        .findAll();
    if (anchors.isEmpty) {
      return false;
    }
    final anchorsById = <String, FaceAnchorRecord>{
      for (final anchor in anchors) anchor.anchorId: anchor,
    };
    final assignments = await _assignments
        .filter()
        .profileIdEqualTo(profileId)
        .and()
        .personCollectionIdEqualTo(collectionId)
        .findAll();
    final selected = assignments
        .where((assignment) => anchorsById.containsKey(assignment.anchorId))
        .toList(growable: false);
    final now = DateTime.now();
    for (final assignment in selected) {
      final anchor = anchorsById[assignment.anchorId]!;
      await _assignments.delete(assignment.id);
      await _clearFaceCoverForAnchor(profileId, anchor.anchorId);
      await _removeFaceContribution(
        profileId,
        collectionId,
        assetId,
        anchor.anchorId,
      );
      await _putDecision(
        CollectionDecisionRecord(
          decisionId: _faceRejectionDecisionId(
            profileId,
            collectionId,
            anchor.anchorId,
            revision,
          ),
          profileId: profileId,
          kind: CollectionDecisionKind.faceRejected,
          collectionId: collectionId,
          assetId: assetId,
          anchorId: anchor.anchorId,
          revision: revision,
          reason: 'photo removed from person',
          createdAt: now,
        ),
      );
      await _prunePersonSuggestionsForAsset(
        profileId: profileId,
        collectionId: collectionId,
        assetId: assetId,
      );
    }
    return selected.isNotEmpty;
  }

  Future<void> _putDecision(CollectionDecisionRecord decision) async {
    await _decisions.put(decision);
  }

  Future<void> _deleteDecisionById(String decisionId) async {
    await _decisions.delete(_decisionRecordId(decisionId));
  }

  Future<List<CollectionDecisionRecord>> _decisionsForCollection(
    String profileId,
    String collectionId, {
    CollectionDecisionKind? kind,
  }) async {
    var owned = _decisions
        .filter()
        .profileIdEqualTo(profileId)
        .and()
        .collectionIdEqualTo(collectionId);
    var related = _decisions
        .filter()
        .profileIdEqualTo(profileId)
        .and()
        .relatedCollectionIdEqualTo(collectionId);
    if (kind != null) {
      owned = owned.kindEqualTo(kind);
      related = related.kindEqualTo(kind);
    }
    final rows = <int, CollectionDecisionRecord>{};
    for (final row in await owned.findAll()) {
      rows[row.id] = row;
    }
    for (final row in await related.findAll()) {
      rows[row.id] = row;
    }
    return rows.values.toList(growable: false);
  }

  Future<void> _deleteDecisionsForCollection(
    String profileId,
    String collectionId,
  ) async {
    await _decisions
        .filter()
        .profileIdEqualTo(profileId)
        .and()
        .collectionIdEqualTo(collectionId)
        .deleteAll();
    await _decisions
        .filter()
        .profileIdEqualTo(profileId)
        .and()
        .relatedCollectionIdEqualTo(collectionId)
        .deleteAll();
  }

  Future<void> _deleteCollectionRows(
    String profileId,
    String collectionId,
  ) async {
    await _contributions
        .filter()
        .profileIdEqualTo(profileId)
        .and()
        .collectionIdEqualTo(collectionId)
        .deleteAll();
    await _members
        .filter()
        .profileIdEqualTo(profileId)
        .and()
        .collectionIdEqualTo(collectionId)
        .deleteAll();
    await _assignments
        .filter()
        .profileIdEqualTo(profileId)
        .and()
        .personCollectionIdEqualTo(collectionId)
        .deleteAll();
    await _projections
        .filter()
        .profileIdEqualTo(profileId)
        .and()
        .collectionIdEqualTo(collectionId)
        .deleteAll();
    await _subjectCandidateBootstraps
        .filter()
        .profileIdEqualTo(profileId)
        .and()
        .collectionIdEqualTo(collectionId)
        .deleteAll();
    await _deleteDecisionsForCollection(profileId, collectionId);
    await _collections.delete(_collectionRecordId(collectionId));
  }

  String _validatedName(String value) {
    final name = value.trim();
    if (name.isEmpty || name.length > 100) {
      throw ArgumentError.value(
        value,
        'name',
        'Must contain 1 to 100 characters.',
      );
    }
    return name;
  }

  SubjectCollectionRule? _validateRule(
    CollectionKind kind,
    SubjectCollectionRule? rule,
  ) {
    if (kind != CollectionKind.subject) {
      if (rule != null) {
        throw ArgumentError('Only subject collections have a label rule.');
      }
      return null;
    }
    if (rule == null || rule.visionLabel.trim().isEmpty) {
      throw ArgumentError('Subject collections require a Vision label.');
    }
    if (!rule.strongConfidence.isFinite ||
        !rule.possibleConfidence.isFinite ||
        rule.possibleConfidence < 0 ||
        rule.strongConfidence > 1 ||
        rule.possibleConfidence > rule.strongConfidence ||
        rule.minimumStrongFiles < 1) {
      throw ArgumentError('Subject collection thresholds are invalid.');
    }
    return SubjectCollectionRule(
      visionLabel: rule.visionLabel.trim(),
      strongConfidence: rule.strongConfidence,
      possibleConfidence: rule.possibleConfidence,
      minimumStrongFiles: rule.minimumStrongFiles,
      directoryPaths: canonicalSubjectDirectoryPaths(rule.directoryPaths),
    );
  }

  bool _sameStringLists(List<String> first, List<String> second) {
    if (first.length != second.length) {
      return false;
    }
    for (var index = 0; index < first.length; index += 1) {
      if (first[index] != second[index]) {
        return false;
      }
    }
    return true;
  }

  void _validateAssetKind(CollectionKind kind, MediaType type) {
    final isValid = switch (kind) {
      CollectionKind.manual || CollectionKind.subject =>
        type == MediaType.image || type == MediaType.video,
      CollectionKind.person => type == MediaType.image,
    };
    if (!isValid) {
      throw ArgumentError('This collection kind cannot contain $type media.');
    }
  }

  List<CollectionAsset> _uniqueAssets(List<CollectionAsset> assets) {
    final unique = <String, CollectionAsset>{};
    for (final asset in assets) {
      final key = asset.assetId == null
          ? 'path:${p.normalize(asset.path)}'
          : 'asset:${asset.assetId}';
      unique[key] = asset;
    }
    return unique.values.toList(growable: false);
  }

  int _boundedLimit(int requested, {required int maximum}) {
    if (requested < 1) {
      throw ArgumentError.value(requested, 'limit', 'Must be positive.');
    }
    return requested > maximum ? maximum : requested;
  }

  bool _matchesPath(String candidate, String? path, bool descendants) {
    if (path == null) {
      return true;
    }
    final normalizedCandidate = p.normalize(candidate);
    final normalizedPath = p.normalize(path);
    return descendants
        ? p.isWithin(normalizedPath, normalizedCandidate)
        : normalizedCandidate == normalizedPath;
  }

  int _collectionRecordId(String id) => isarIdFromKey('collection:$id');
  int _assetRecordId(String id) => isarIdFromKey('collection-asset:$id');
  int _memberRecordId(String collectionId, String assetId) =>
      isarIdFromKey('collection-member:$collectionId:$assetId');
  int _anchorRecordId(String id) => isarIdFromKey('face-anchor:$id');
  int _assignmentRecordId(String id) => isarIdFromKey('face-assignment:$id');
  int _decisionRecordId(String id) => isarIdFromKey('collection-decision:$id');
  int _projectionRecordId(String id) =>
      isarIdFromKey('collection-projection:$id');
  int _analysisJobRecordId(String id) =>
      isarIdFromKey('collection-analysis-job:$id');
  int _transferRecordId(String id) => isarIdFromKey('collection-transfer:$id');

  String _hash(String value) => sha256.convert(utf8.encode(value)).toString();

  String _contributionStableId(
    String profileId,
    String collectionId,
    String assetId,
    CollectionContributionSource source,
    String sourceId,
  ) => _hash(
    '$profileId\u0000$collectionId\u0000$assetId'
    '\u0000${source.name}\u0000$sourceId',
  );

  String _projectionStableId(
    String profileId,
    CollectionProjectionKind kind,
    String key,
  ) => _hash('$profileId\u0000${kind.name}\u0000$key');

  bool _anchorSourceChanged(FaceAnchor previous, FaceAnchor updated) =>
      previous.assetId != updated.assetId ||
      previous.mediaId != updated.mediaId ||
      previous.path != updated.path ||
      previous.revision != updated.revision ||
      previous.modelVersion != updated.modelVersion ||
      previous.left != updated.left ||
      previous.top != updated.top ||
      previous.width != updated.width ||
      previous.height != updated.height;

  bool _assetSourceChanged(
    CollectionAssetRecord previous,
    CollectionAssetRecord updated,
  ) =>
      previous.mediaId != updated.mediaId ||
      previous.path != updated.path ||
      previous.revision != updated.revision ||
      previous.type != updated.type ||
      previous.directoryId != updated.directoryId ||
      previous.availability != updated.availability ||
      previous.bookmarkData != updated.bookmarkData;

  Future<Set<String>> _assignedPeopleForAsset(
    String profileId,
    String assetId,
  ) async {
    final anchors = await _anchors
        .filter()
        .profileIdEqualTo(profileId)
        .and()
        .assetIdEqualTo(assetId)
        .findAll();
    final people = <String>{};
    for (final anchor in anchors) {
      final assignment = await _assignments.get(
        _assignmentRecordId(anchor.anchorId),
      );
      if (assignment?.profileId == profileId) {
        people.add(assignment!.personCollectionId);
      }
    }
    return people;
  }

  /// Increments per-person tokens inside the current Isar write transaction.
  Future<void> _bumpPeopleOrganizationGenerations(
    String profileId,
    Iterable<String> personCollectionIds, {
    Set<String> deletedPersonCollectionIds = const <String>{},
  }) async {
    final uniqueIds = personCollectionIds.where((id) => id.isNotEmpty).toSet();
    for (final personCollectionId in uniqueIds) {
      final key = '$_peopleOrganizationGenerationPrefix$personCollectionId';
      final projectionId = _projectionStableId(
        profileId,
        CollectionProjectionKind.peopleIndexMetadata,
        key,
      );
      final previous = await _projections.get(
        _projectionRecordId(projectionId),
      );
      var generation = 0;
      var wasDeleted = false;
      if (previous != null) {
        if (previous.profileId != profileId ||
            previous.kind != CollectionProjectionKind.peopleIndexMetadata ||
            previous.key != key ||
            previous.recipe != _peopleOrganizationGenerationRecipe) {
          throw StateError('A people organization generation key collided.');
        }
        final decoded = jsonDecode(previous.payload);
        if (decoded is! Map<String, dynamic> ||
            decoded['generation'] is! int ||
            decoded['isDeleted'] is! bool) {
          throw StateError('A people organization generation row is invalid.');
        }
        generation = decoded['generation'] as int;
        wasDeleted = decoded['isDeleted'] as bool;
        if (generation < 1) {
          throw StateError('A people organization generation is invalid.');
        }
      }
      final isDeleted = deletedPersonCollectionIds.contains(personCollectionId);
      // A deleted ID cannot be silently resurrected by a stale assignment
      // write. Only explicit confirmation clears its tombstone.
      if (wasDeleted && !isDeleted) {
        final person = await _collections.get(
          _collectionRecordId(personCollectionId),
        );
        if (person == null || person.profileId != profileId) {
          throw StateError(
            'A deleted person must be explicitly recreated before use.',
          );
        }
      }
      final payload = jsonEncode(<String, Object?>{
        'generation': generation + 1,
        'isDeleted': isDeleted,
      });
      await _projections.put(
        CollectionProjectionRecord(
          projectionId: projectionId,
          profileId: profileId,
          kind: CollectionProjectionKind.peopleIndexMetadata,
          key: key,
          recipe: _peopleOrganizationGenerationRecipe,
          payload: payload,
          updatedAt: DateTime.now(),
        ),
      );
    }
    if (uniqueIds.isNotEmpty) {
      final key = _peopleOrganizationProfileGenerationKey;
      final projectionId = _projectionStableId(
        profileId,
        CollectionProjectionKind.peopleIndexMetadata,
        key,
      );
      final previous = await _projections.get(
        _projectionRecordId(projectionId),
      );
      var generation = 0;
      if (previous != null) {
        if (previous.profileId != profileId ||
            previous.kind != CollectionProjectionKind.peopleIndexMetadata ||
            previous.key != key ||
            previous.recipe != _peopleOrganizationGenerationRecipe) {
          throw StateError('The people organization profile epoch collided.');
        }
        final decoded = jsonDecode(previous.payload);
        if (decoded is! Map<String, dynamic> || decoded['generation'] is! int) {
          throw StateError('The people organization profile epoch is invalid.');
        }
        generation = decoded['generation'] as int;
        if (generation < 1) {
          throw StateError('The people organization profile epoch is invalid.');
        }
      }
      await _projections.put(
        CollectionProjectionRecord(
          projectionId: projectionId,
          profileId: profileId,
          kind: CollectionProjectionKind.peopleIndexMetadata,
          key: key,
          recipe: _peopleOrganizationGenerationRecipe,
          payload: jsonEncode(<String, int>{'generation': generation + 1}),
          updatedAt: DateTime.now(),
        ),
      );
    }
  }

  String _photoRemovalDecisionId(
    String profileId,
    String collectionId,
    String assetId,
    String revision,
  ) => _hash(
    'photoRemoved\u0000$profileId\u0000$collectionId\u0000$assetId\u0000$revision',
  );

  String _faceRejectionDecisionId(
    String profileId,
    String collectionId,
    String anchorId,
    String revision,
  ) => _hash(
    'faceRejected\u0000$profileId\u0000$collectionId\u0000$anchorId\u0000$revision',
  );

  String _personConfirmedDecisionId(String profileId, String collectionId) =>
      _hash('personConfirmed\u0000$profileId\u0000$collectionId');

  String _subjectDismissalDecisionId(String profileId, String reason) =>
      _hash('subjectDismissed\u0000$profileId\u0000$reason');

  String _differentPeopleDecisionId(
    String profileId,
    String firstCollectionId,
    String secondCollectionId,
  ) => _hash(
    'differentPeople\u0000$profileId\u0000'
    '$firstCollectionId\u0000$secondCollectionId',
  );

  (String, String) _normalizedPair(String first, String second) =>
      first.compareTo(second) < 0 ? (first, second) : (second, first);

  void _validateFaceAnchor(FaceAnchor anchor) {
    final bounds = <double>[
      anchor.left,
      anchor.top,
      anchor.width,
      anchor.height,
    ];
    if (bounds.any((value) => !value.isFinite) ||
        anchor.left < 0 ||
        anchor.top < 0 ||
        anchor.width <= 0 ||
        anchor.height <= 0 ||
        anchor.left + anchor.width > 1.00001 ||
        anchor.top + anchor.height > 1.00001) {
      throw ArgumentError(
        'Face anchor bounds must be normalized to the image.',
      );
    }
  }

  double _intersectionOverUnion(FaceAnchor first, FaceAnchor second) {
    final left = first.left > second.left ? first.left : second.left;
    final top = first.top > second.top ? first.top : second.top;
    final rightA = first.left + first.width;
    final rightB = second.left + second.width;
    final bottomA = first.top + first.height;
    final bottomB = second.top + second.height;
    final right = rightA < rightB ? rightA : rightB;
    final bottom = bottomA < bottomB ? bottomA : bottomB;
    final intersectionWidth = (right - left).clamp(0.0, 1.0);
    final intersectionHeight = (bottom - top).clamp(0.0, 1.0);
    final intersection = intersectionWidth * intersectionHeight;
    final union =
        first.width * first.height +
        second.width * second.height -
        intersection;
    return union <= 0 ? 0 : intersection / union;
  }

  FaceAnchorRecord _anchorToRecord(FaceAnchor anchor) => FaceAnchorRecord(
    anchorId: anchor.id,
    profileId: anchor.profileId,
    assetId: anchor.assetId,
    mediaId: anchor.mediaId,
    path: anchor.path,
    revision: anchor.revision,
    modelVersion: anchor.modelVersion,
    left: anchor.left,
    top: anchor.top,
    width: anchor.width,
    height: anchor.height,
    createdAt: anchor.createdAt,
  );

  CollectionAnalysisJobRecord _analysisJobToRecord(CollectionAnalysisJob job) =>
      CollectionAnalysisJobRecord(
        jobId: job.id,
        profileId: job.profileId,
        kind: job.kind,
        status: job.status,
        rootDirectoryIds: List<String>.of(job.rootDirectoryIds),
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
        updatedAt: job.updatedAt,
      );

  CollectionTransferJournalRecord _transferToRecord(
    CollectionTransferJournalEntry entry,
    List<String> profileIds,
  ) => CollectionTransferJournalRecord(
    operationId: entry.id,
    initiatingProfileId: entry.initiatingProfileId,
    profileIds: List<String>.of(profileIds),
    sourceMediaId: entry.sourceMediaId,
    destinationMediaId: entry.destinationMediaId,
    sourcePath: entry.sourcePath,
    destinationPath: entry.destinationPath,
    transferKind: entry.transferKind,
    sourceRevision: entry.sourceRevision,
    destinationRevision: entry.destinationRevision,
    sourceMetadata: entry.sourceMetadata,
    destinationMetadata: entry.destinationMetadata,
    sourceBookmarkData: entry.sourceBookmarkData,
    destinationBookmarkData: entry.destinationBookmarkData,
    affectedAssetIds: List<String>.of(entry.affectedAssetIds),
    status: entry.status,
    attemptCount: entry.attemptCount,
    lastError: entry.lastError,
    createdAt: entry.createdAt,
    updatedAt: entry.updatedAt,
  );
}
