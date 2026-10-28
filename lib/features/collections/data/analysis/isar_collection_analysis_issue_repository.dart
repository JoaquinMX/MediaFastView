import 'package:isar/isar.dart';

import 'package:media_fast_view/core/services/isar_database.dart';
import 'package:media_fast_view/features/collections/domain/analysis/collection_analysis_issue.dart';
import 'package:media_fast_view/features/collections/domain/analysis/collection_analysis_issue_repository.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_types.dart';
import 'collection_analysis_issue_record.dart';

/// Persists analysis issues without making transient per-file errors stop jobs.
final class IsarCollectionAnalysisIssueRepository
    implements CollectionAnalysisIssueRepository {
  IsarCollectionAnalysisIssueRepository({required IsarDatabase database})
    : _database = database;

  final IsarDatabase _database;

  Future<IsarCollection<CollectionAnalysisIssueRecord>> _records() async {
    if (!_database.isOpen) {
      await _database.open();
    }
    return _database.instance.collection<CollectionAnalysisIssueRecord>();
  }

  @override
  Future<void> upsertIssue(CollectionAnalysisIssue issue) async {
    final records = await _records();
    await _database.instance.writeTxn(() async {
      await records.put(
        CollectionAnalysisIssueRecord(
          issueId: issue.id,
          profileId: issue.profileId,
          jobKind: issue.jobKind,
          stage: issue.stage,
          message: issue.message,
          retryable: issue.retryable,
          assetId: issue.assetId,
          mediaId: issue.mediaId,
          revision: issue.revision,
          path: issue.path,
          updatedAt: issue.updatedAt,
        ),
      );
    });
  }

  @override
  Future<void> resolveIssue({
    required String profileId,
    required CollectionAnalysisJobKind jobKind,
    required String? assetId,
    required String? revision,
    required String stage,
  }) async {
    final records = await _records();
    final candidates = await records
        .filter()
        .profileIdEqualTo(profileId)
        .jobKindEqualTo(jobKind)
        .stageEqualTo(stage)
        .findAll();
    final matches = candidates
        .where(
          (record) => record.assetId == assetId && record.revision == revision,
        )
        .toList(growable: false);
    if (matches.isEmpty) {
      return;
    }
    await _database.instance.writeTxn(() async {
      await records.deleteAll(matches.map((record) => record.id).toList());
    });
  }

  @override
  Future<CollectionAnalysisIssuePage> pageIssues({
    required String profileId,
    CollectionAnalysisJobKind? jobKind,
    String? afterIssueId,
    int limit = 100,
  }) async {
    if (limit < 1) {
      throw ArgumentError.value(limit, 'limit', 'Must be positive.');
    }
    final records = await _records();
    var profileQuery = records.filter().profileIdEqualTo(profileId);
    if (jobKind != null) {
      profileQuery = profileQuery.jobKindEqualTo(jobKind);
    }
    if (afterIssueId != null) {
      profileQuery = profileQuery.issueIdGreaterThan(afterIssueId);
    }
    final boundedLimit = limit.clamp(1, 256);
    final found = await profileQuery
        .sortByIssueId()
        .limit(boundedLimit + 1)
        .findAll();
    final hasMore = found.length > boundedLimit;
    final page = hasMore ? found.take(boundedLimit).toList() : found;
    return CollectionAnalysisIssuePage(
      issues: page.map(_toIssue).toList(growable: false),
      nextIssueId: page.isEmpty ? null : page.last.issueId,
      hasMore: hasMore,
    );
  }

  @override
  Future<void> deleteProfileIssues({required String profileId}) async {
    final records = await _records();
    await _database.instance.writeTxn(() async {
      await records.where().profileIdEqualTo(profileId).deleteAll();
    });
  }

  CollectionAnalysisIssue _toIssue(CollectionAnalysisIssueRecord record) =>
      CollectionAnalysisIssue(
        id: record.issueId,
        profileId: record.profileId,
        jobKind: record.jobKind,
        stage: record.stage,
        message: record.message,
        retryable: record.retryable,
        assetId: record.assetId,
        mediaId: record.mediaId,
        revision: record.revision,
        path: record.path,
        updatedAt: record.updatedAt,
      );
}
