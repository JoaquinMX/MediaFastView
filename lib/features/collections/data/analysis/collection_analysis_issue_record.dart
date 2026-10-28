import 'package:isar/isar.dart';

import 'package:media_fast_view/core/services/isar_id.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_types.dart';

part 'collection_analysis_issue_record.g.dart';

/// Isar storage for one retryable stage issue tied to an optional asset revision.
@collection
class CollectionAnalysisIssueRecord {
  CollectionAnalysisIssueRecord({
    required this.issueId,
    required this.profileId,
    required this.jobKind,
    required this.stage,
    required this.message,
    required this.retryable,
    required this.updatedAt,
    this.assetId,
    this.mediaId,
    this.revision,
    this.path,
  });

  Id get id => isarIdFromKey('collection-analysis-issue:$issueId');
  set id(Id value) {}

  @Index(unique: true, replace: true)
  String issueId;

  @Index(type: IndexType.hash)
  String profileId;

  @Enumerated(EnumType.name)
  CollectionAnalysisJobKind jobKind;

  String stage;
  String message;
  bool retryable;
  @Index(type: IndexType.hash)
  String? assetId;
  String? mediaId;
  String? revision;
  String? path;
  DateTime updatedAt;
}
