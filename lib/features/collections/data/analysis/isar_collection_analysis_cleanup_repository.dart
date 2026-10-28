import 'package:isar/isar.dart';

import 'package:media_fast_view/core/services/isar_database.dart';
import 'package:media_fast_view/features/collections/data/analysis/collection_analysis_issue_record.dart';
import 'package:media_fast_view/features/collections/data/analysis/subject_evidence_record.dart';
import 'package:media_fast_view/features/collections/data/isar/collection_records.dart';
import 'package:media_fast_view/features/collections/domain/analysis/collection_analysis_cleanup_repository.dart';

/// Deletes profile-owned analysis jobs and projections without touching people,
/// collection membership, assets, anchors, or user decisions.
final class IsarCollectionAnalysisCleanupRepository
    implements CollectionAnalysisCleanupRepository {
  IsarCollectionAnalysisCleanupRepository({required IsarDatabase database})
    : _database = database;

  final IsarDatabase _database;

  @override
  Future<void> clearProfile({required String profileId}) async {
    if (!_database.isOpen) {
      await _database.open();
    }
    final isar = _database.instance;
    final jobs = isar.collection<CollectionAnalysisJobRecord>();
    final projections = isar.collection<CollectionProjectionRecord>();
    final evidence = isar.collection<SubjectEvidenceRecord>();
    final issues = isar.collection<CollectionAnalysisIssueRecord>();
    await isar.writeTxn(() async {
      await jobs.filter().profileIdEqualTo(profileId).deleteAll();
      await projections.filter().profileIdEqualTo(profileId).deleteAll();
      await evidence.filter().profileIdEqualTo(profileId).deleteAll();
      await issues.filter().profileIdEqualTo(profileId).deleteAll();
    });
  }
}
