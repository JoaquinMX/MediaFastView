import 'package:isar/isar.dart';

import 'package:media_fast_view/core/services/isar_id.dart';

part 'subject_evidence_record.g.dart';

/// One indexed Vision label for a profile asset and selected-root scope.
@collection
class SubjectEvidenceRecord {
  SubjectEvidenceRecord({
    required this.evidenceId,
    required this.profileId,
    required this.assetId,
    required this.assetEvidenceKey,
    required this.scopeLabelKey,
    required this.mediaId,
    required this.revision,
    required this.recipe,
    required this.rootScopeKey,
    required this.visionLabel,
    required this.confidence,
    required this.isStrong,
    required this.isPossible,
    required this.updatedAt,
    this.bestVideoTimestampMs,
  });

  Id get id => isarIdFromKey('subject-evidence:$evidenceId');
  set id(Id value) {}

  @Index(unique: true, replace: true)
  String evidenceId;

  @Index(type: IndexType.hash)
  String profileId;

  @Index(composite: <CompositeIndex>[CompositeIndex('assetId')])
  String scopeLabelKey;

  @Index(type: IndexType.hash)
  String assetEvidenceKey;

  String assetId;

  String mediaId;
  String revision;
  String recipe;
  String rootScopeKey;
  String visionLabel;
  double confidence;
  bool isStrong;
  bool isPossible;
  int? bestVideoTimestampMs;
  DateTime updatedAt;
}
