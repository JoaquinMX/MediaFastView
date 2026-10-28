import 'package:isar/isar.dart';
import 'package:media_fast_view/core/services/isar_id.dart';

part 'collection_move_evidence_record.g.dart';

/// Durable bounded source-revision proof belonging to a reconciliation journal.
@collection
class CollectionMoveEvidenceRecord {
  CollectionMoveEvidenceRecord({
    required this.operationId,
    required this.assetId,
    required this.profileId,
    required this.revision,
  });

  Id get id => collectionMoveEvidenceId(operationId, assetId);
  set id(Id value) {}

  @Index(type: IndexType.hash)
  String operationId;

  @Index(type: IndexType.hash)
  String profileId;

  String assetId;
  String revision;
}

int collectionMoveEvidenceId(String operationId, String assetId) =>
    isarIdFromKey('collection-move-evidence:$operationId:$assetId');
