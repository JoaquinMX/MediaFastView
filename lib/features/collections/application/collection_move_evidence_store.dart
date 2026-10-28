import 'package:media_fast_view/features/collections/domain/entities/collection_asset.dart';

/// Durably records which original file revisions were verified before a move.
abstract interface class CollectionMoveEvidenceStore {
  Future<void> saveVerifiedAssets(
    String operationId,
    List<CollectionAssetRef> assets,
  );

  Future<Set<String>> verifiedAssetIds(
    String operationId,
    List<CollectionAssetRef> assets,
  );

  Future<void> deleteOperation(String operationId);

  Future<void> deleteProfile(String profileId);
}
