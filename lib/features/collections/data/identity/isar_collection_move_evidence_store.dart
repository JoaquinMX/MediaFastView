import 'package:isar/isar.dart';
import 'package:media_fast_view/core/services/isar_database.dart';
import 'package:media_fast_view/features/collections/application/collection_move_evidence_store.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_asset.dart';

import 'collection_move_evidence_record.dart';

/// Keeps journal evidence bounded to 256 references per read or write.
final class IsarCollectionMoveEvidenceStore
    implements CollectionMoveEvidenceStore {
  const IsarCollectionMoveEvidenceStore(this._database);

  final IsarDatabase _database;

  Future<Isar> _open() => _database.open();

  @override
  Future<void> saveVerifiedAssets(
    String operationId,
    List<CollectionAssetRef> assets,
  ) async {
    _checkBatch(assets);
    final isar = await _open();
    await isar.writeTxn(() async {
      await isar
          .collection<CollectionMoveEvidenceRecord>()
          .putAll(<CollectionMoveEvidenceRecord>[
            for (final asset in assets)
              CollectionMoveEvidenceRecord(
                operationId: operationId,
                assetId: asset.assetId,
                profileId: asset.profileId,
                revision: asset.revision,
              ),
          ]);
    });
  }

  @override
  Future<Set<String>> verifiedAssetIds(
    String operationId,
    List<CollectionAssetRef> assets,
  ) async {
    _checkBatch(assets);
    final isar = await _open();
    final records = await isar
        .collection<CollectionMoveEvidenceRecord>()
        .getAll(
          assets
              .map(
                (asset) => collectionMoveEvidenceId(operationId, asset.assetId),
              )
              .toList(growable: false),
        );
    return <String>{
      for (var index = 0; index < records.length; index++)
        if (records[index] case final record?)
          if (record.operationId == operationId &&
              record.assetId == assets[index].assetId &&
              record.profileId == assets[index].profileId &&
              record.revision == assets[index].revision)
            record.assetId,
    };
  }

  @override
  Future<void> deleteOperation(String operationId) async {
    final isar = await _open();
    await isar.writeTxn(
      () async => isar
          .collection<CollectionMoveEvidenceRecord>()
          .where()
          .operationIdEqualTo(operationId)
          .deleteAll(),
    );
  }

  @override
  Future<void> deleteProfile(String profileId) async {
    final isar = await _open();
    await isar.writeTxn(
      () async => isar
          .collection<CollectionMoveEvidenceRecord>()
          .where()
          .profileIdEqualTo(profileId)
          .deleteAll(),
    );
  }

  void _checkBatch(List<CollectionAssetRef> assets) {
    if (assets.length > 256) {
      throw ArgumentError(
        'Move evidence batches may contain at most 256 references',
      );
    }
  }
}
