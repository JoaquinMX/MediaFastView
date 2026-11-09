import 'package:isar/isar.dart';

import '../../../../core/services/isar_database.dart';
import '../isar/image_lookup_history_collection.dart';

/// Persistence boundary for saved image-lookup snapshots.
abstract interface class ImageLookupHistoryDataSource {
  Future<List<ImageLookupHistoryCollection>> getForProfile(String profileId);

  Future<void> put(ImageLookupHistoryCollection session);

  Future<void> delete(String sessionId);

  Future<void> clearProfile(String profileId);
}

/// Optional all-profile read capability used by cleanup paths.
abstract interface class ImageLookupHistoryAllRowsDataSource {
  Future<List<ImageLookupHistoryCollection>> getAll();
}

/// Isar-backed lookup-history persistence.
class IsarImageLookupHistoryDataSource
    implements
        ImageLookupHistoryDataSource,
        ImageLookupHistoryAllRowsDataSource {
  IsarImageLookupHistoryDataSource(this._database);

  final IsarDatabase _database;

  IsarCollection<ImageLookupHistoryCollection> get _collection =>
      _database.instance.collection<ImageLookupHistoryCollection>();

  Future<void> _ensureReady() async {
    if (!_database.isOpen) {
      await _database.open();
    }
  }

  @override
  Future<List<ImageLookupHistoryCollection>> getAll() async {
    await _ensureReady();
    return _collection.where().findAll();
  }

  @override
  Future<List<ImageLookupHistoryCollection>> getForProfile(
    String profileId,
  ) async {
    await _ensureReady();
    // Scoped index read: only rows for this profile leave the engine, already
    // newest-first. The previous implementation hydrated every profile's
    // payloads and filtered in memory.
    return _collection
        .where()
        .profileIdEqualTo(profileId)
        .sortByCreatedAtDesc()
        .findAll();
  }

  @override
  Future<void> put(ImageLookupHistoryCollection session) async {
    await _ensureReady();
    await _database.instance.writeTxn(() => _collection.put(session));
  }

  @override
  Future<void> delete(String sessionId) async {
    await _ensureReady();
    await _database.instance.writeTxn(
      () => _collection.delete(imageLookupHistoryCollectionId(sessionId)),
    );
  }

  @override
  Future<void> clearProfile(String profileId) async {
    await _ensureReady();
    // Index-scoped id read: resolves only this profile's primary keys without
    // hydrating history payloads, then deletes exactly those rows.
    final ids = await _collection
        .where()
        .profileIdEqualTo(profileId)
        .idProperty()
        .findAll();
    if (ids.isEmpty) {
      return;
    }
    await _database.instance.writeTxn(() => _collection.deleteAll(ids));
  }
}
