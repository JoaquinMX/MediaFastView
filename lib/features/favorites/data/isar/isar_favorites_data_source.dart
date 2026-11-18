import 'package:isar/isar.dart';

import '../../../../core/error/app_error.dart';
import '../../../../core/services/isar_database.dart';
import '../../../media_library/data/isar/isar_directory_data_source.dart';
import '../../../media_library/data/isar/isar_media_data_source.dart';
import '../../domain/entities/favorite_item_type.dart';
import '../models/favorite_model.dart';
import 'favorite_collection.dart';

/// Signature for constructing a [FavoriteCollectionStore] bound to Isar.
typedef FavoriteCollectionStoreBuilder =
    FavoriteCollectionStore Function(IsarDatabase database);

/// Data source that persists favorites using Isar collections.
///
/// Bound to a single profile: every read is scoped to [profileId] and every
/// write is stamped with it, so a favorite cannot land in the wrong profile.
class IsarFavoritesDataSource {
  IsarFavoritesDataSource(
    this._database, {
    required this.profileId,
    FavoriteCollectionStoreBuilder? favoriteStoreBuilder,
    MediaCollectionStoreBuilder? mediaStoreBuilder,
    DirectoryCollectionStoreBuilder? directoryStoreBuilder,
  }) : _favoriteStoreBuilder =
           favoriteStoreBuilder ?? _defaultFavoriteStoreBuilder,
       _mediaStoreBuilder = mediaStoreBuilder ?? _defaultMediaStoreBuilder,
       _directoryStoreBuilder =
           directoryStoreBuilder ?? _defaultDirectoryStoreBuilder;

  final IsarDatabase _database;

  /// The profile this data source reads and writes favorites for.
  final String profileId;

  final FavoriteCollectionStoreBuilder _favoriteStoreBuilder;
  final MediaCollectionStoreBuilder _mediaStoreBuilder;
  final DirectoryCollectionStoreBuilder _directoryStoreBuilder;

  /// Maximum concurrent link/resolution reads issued in one window.
  ///
  /// Both [_mapModels] and [_resolveFavoriteIds] fan out independent reads;
  /// they proceed in sequential chunks of at most this size so a large batch
  /// (e.g. thousands of ids via clear-all flows) cannot open unbounded
  /// concurrent queries. Within each chunk reads still run concurrently via
  /// [Future.wait]; chunks concatenate in order.
  static const int resolveBatchSize = 32;

  late final FavoriteCollectionStore _favoriteStore = _favoriteStoreBuilder(
    _database,
  );
  late final MediaCollectionStore _mediaStore = _mediaStoreBuilder(_database);
  late final DirectoryCollectionStore _directoryStore = _directoryStoreBuilder(
    _database,
  );

  /// Retrieves this profile's favorites sorted by creation time.
  Future<List<FavoriteModel>> getFavorites() async {
    await _ensureReady();
    try {
      final collections = await _favoriteStore.getByProfileId(profileId);
      collections.sort((a, b) => a.addedAt.compareTo(b.addedAt));
      return collections
          .map((collection) => collection.toModel())
          .toList(growable: false);
    } catch (error, stackTrace) {
      Error.throwWithStackTrace(
        PersistenceError('Failed to load favorites: $error'),
        stackTrace,
      );
    }
  }

  /// Persists [favorites], replacing this profile's existing records.
  ///
  /// Deletes by profile rather than clearing the collection — a bare `clear()`
  /// here would wipe every other profile's favorites too.
  Future<void> saveFavorites(List<FavoriteModel> favorites) async {
    final deduped = _dedupeByNaturalKey(favorites, profileId);
    final collections = await _mapModels(deduped);
    await _executeSafely(() async {
      await _favoriteStore.writeTxn(() async {
        await _favoriteStore.deleteByProfileId(profileId);
        if (collections.isNotEmpty) {
          await _favoriteStore.putAll(collections);
        }
      });
    }, 'Failed to save favorites');
  }

  /// Adds a new [favorite] entry.
  Future<void> addFavorite(FavoriteModel favorite) {
    return addFavorites(<FavoriteModel>[favorite]);
  }

  /// Adds multiple [favorites] ensuring existing entries are replaced.
  ///
  /// Inputs are deduped by the target profile's natural key *before* link
  /// resolution, so repeats never pay for media/directory lookups: only
  /// survivors are mapped. First-key position is retained with last-value
  /// wins, matching sequential-put equivalence while touching each row once.
  Future<void> addFavorites(List<FavoriteModel> favorites) async {
    if (favorites.isEmpty) {
      return;
    }

    final deduped = _dedupeByNaturalKey(favorites, profileId);
    final collections = await _mapModels(deduped);
    await _executeSafely(() async {
      await _favoriteStore.writeTxn(() async {
        await _favoriteStore.putAll(collections);
      });
    }, 'Failed to add favorites');
  }

  /// Removes the favorite identified by [itemId].
  Future<void> removeFavorite(String itemId, {FavoriteItemType? type}) async {
    await removeFavorites(<String>[itemId], type: type);
  }

  /// Removes favorites for the provided [itemIds].
  Future<void> removeFavorites(
    List<String> itemIds, {
    FavoriteItemType? type,
  }) async {
    if (itemIds.isEmpty) {
      return;
    }

    await _executeSafely(() async {
      // Resolve every primary id first, outside the write txn, so the txn
      // itself is a single uninterrupted delete with no reads inside it.
      final ids = await _resolveFavoriteIds(itemIds, type);
      if (ids.isEmpty) {
        return;
      }
      await _favoriteStore.writeTxn(() async {
        await _favoriteStore.deleteByIds(ids);
      });
    }, 'Failed to remove favorites');
  }

  /// Resolves the Isar primary ids for [itemIds] ahead of the deleting txn.
  ///
  /// A typed removal addresses rows directly through the deterministic
  /// composite id; a typeless one fans out across both types first, so the
  /// write txn never has to read. Inputs are deduplicated either way. The
  /// typeless fan-out is processed in sequential chunks of at most
  /// [resolveBatchSize]: lookups within a chunk run concurrently and the
  /// results are unioned (order-independent), while chunks run one after
  /// another to bound peak concurrency.
  ///
  /// Read-your-write note: ids resolved here can go stale if a concurrent
  /// writer adds the same natural key between resolution and `deleteByIds`
  /// (the added row survives) or re-adds a row resolved for deletion (the
  /// fresh row is deleted). Scoping stays correct — both paths always carry
  /// the profile — and view-model mutations are serialized above this layer,
  /// so the window only matters to independent concurrent repository users.
  /// Re-reading inside the txn would close it at the cost of the
  /// read-free batch delete this method exists to provide.
  Future<List<Id>> _resolveFavoriteIds(
    List<String> itemIds,
    FavoriteItemType? type,
  ) async {
    await _ensureReady();
    if (type != null) {
      return itemIds
          .toSet()
          .map((itemId) => favoriteCollectionId(profileId, itemId, type))
          .toList(growable: false);
    }
    final uniqueIds = itemIds.toSet();
    if (uniqueIds.isEmpty) {
      return const <Id>[];
    }
    final uniqueList = uniqueIds.toList(growable: false);
    final ids = <Id>{};
    for (var start = 0; start < uniqueList.length; start += resolveBatchSize) {
      final end = (start + resolveBatchSize < uniqueList.length)
          ? start + resolveBatchSize
          : uniqueList.length;
      final chunk = uniqueList.sublist(start, end);
      final matches = await Future.wait(
        chunk.map((itemId) => _favoriteStore.getByItemId(profileId, itemId)),
      );
      for (final rows in matches) {
        ids.addAll(rows.map((collection) => collection.id));
      }
    }
    return ids.toList(growable: false);
  }

  /// Removes this profile's favorites, leaving other profiles' alone.
  Future<void> clearFavorites() async {
    await _executeSafely(() async {
      await _favoriteStore.writeTxn(() async {
        await _favoriteStore.deleteByProfileId(profileId);
      });
    }, 'Failed to clear favorites');
  }

  /// Toggles [favorite] by removing it when already persisted or adding it otherwise.
  Future<void> toggleFavorite(FavoriteModel favorite) async {
    await _executeSafely(() async {
      await _favoriteStore.writeTxn(() async {
        final existing = await _favoriteStore.getByCompositeId(
          profileId,
          favorite.itemId,
          favorite.itemType,
        );
        if (existing != null) {
          await _favoriteStore.deleteById(existing.id);
          return;
        }
        final collection = await _mapModel(favorite);
        await _favoriteStore.put(collection);
      });
    }, 'Failed to toggle favorite');
  }

  /// Checks whether [itemId] is marked as favorite optionally scoping by [type].
  Future<bool> isFavorite(String itemId, {FavoriteItemType? type}) async {
    await _ensureReady();
    if (type != null) {
      final existing = await _favoriteStore.getByCompositeId(
        profileId,
        itemId,
        type,
      );
      return existing != null;
    }
    final matches = await _favoriteStore.getByItemId(profileId, itemId);
    return matches.isNotEmpty;
  }

  /// Retrieves favorites filtered by [type].
  Future<List<FavoriteModel>> getFavoritesByType(
    FavoriteItemType type, {
    bool newestFirst = true,
  }) async {
    await _ensureReady();
    try {
      final collections = await _favoriteStore.getByType(profileId, type);
      collections.sort(
        (a, b) => newestFirst
            ? b.addedAt.compareTo(a.addedAt)
            : a.addedAt.compareTo(b.addedAt),
      );
      return collections
          .map((collection) => collection.toModel())
          .toList(growable: false);
    } catch (error, stackTrace) {
      Error.throwWithStackTrace(
        PersistenceError('Failed to load favorites by type: $error'),
        stackTrace,
      );
    }
  }

  /// Retrieves favorites created after [threshold].
  Future<List<FavoriteModel>> getFavoritesAddedAfter(
    DateTime threshold, {
    FavoriteItemType? type,
  }) async {
    await _ensureReady();
    try {
      final collections = await _favoriteStore.getAddedAfter(
        profileId,
        threshold,
        type: type,
      );
      collections.sort((a, b) => a.addedAt.compareTo(b.addedAt));
      return collections
          .map((collection) => collection.toModel())
          .toList(growable: false);
    } catch (error, stackTrace) {
      Error.throwWithStackTrace(
        PersistenceError('Failed to load recent favorites: $error'),
        stackTrace,
      );
    }
  }

  /// Convenience accessor returning IDs for all favorited media items.
  ///
  /// Projects only the item ids when the injected store offers that
  /// capability, so rows are never decoded; otherwise falls back to mapping
  /// the full models. Either way the order is oldest-first.
  Future<List<String>> getFavoriteMediaIds() =>
      _getFavoriteItemIds(FavoriteItemType.media);

  /// Convenience accessor returning IDs for all favorited directories.
  ///
  /// Projects only the item ids when the injected store offers that
  /// capability, so rows are never decoded; otherwise falls back to mapping
  /// the full models. Either way the order is oldest-first.
  Future<List<String>> getFavoriteDirectoryIds() =>
      _getFavoriteItemIds(FavoriteItemType.directory);

  Future<List<String>> _getFavoriteItemIds(FavoriteItemType type) async {
    await _ensureReady();
    // `is` does not promote across unrelated interfaces here, so bind the
    // capability with a pattern instead of relying on promotion.
    if (_favoriteStore case final FavoriteItemIdStore projection) {
      try {
        return await projection.getItemIdsByType(
          profileId,
          type,
          newestFirst: false,
        );
      } catch (error, stackTrace) {
        Error.throwWithStackTrace(
          PersistenceError('Failed to load favorite ids: $error'),
          stackTrace,
        );
      }
    }
    final favorites = await getFavoritesByType(type, newestFirst: false);
    // Match the projection path's deterministic (addedAt, itemId, itemType)
    // order so both ID-accessor implementations agree on equal timestamps.
    favorites.sort((a, b) {
      final byDate = a.addedAt.compareTo(b.addedAt);
      if (byDate != 0) {
        return byDate;
      }
      final byId = a.itemId.compareTo(b.itemId);
      if (byId != 0) {
        return byId;
      }
      return a.itemType.index.compareTo(b.itemType.index);
    });
    return favorites.map((favorite) => favorite.itemId).toList(growable: false);
  }

  /// Collapses repeats of one natural key to the last occurrence.
  ///
  /// Runs on the input models *before* link resolution so duplicates never
  /// pay for media/directory lookups. Keyed by the target [profileId] —
  /// not the model's own field — because writes are stamped with the data
  /// source's profile on mapping. The composite unique index would replace
  /// repeats on write anyway; deduping first keeps the batch to one row per
  /// key with last-wins semantics, the same outcome sequential puts produced.
  /// First-key position is retained (a re-assignment does not move the key),
  /// so the surviving rows stay in first-seen order.
  static List<FavoriteModel> _dedupeByNaturalKey(
    List<FavoriteModel> favorites,
    String profileId,
  ) {
    if (favorites.length < 2) {
      return favorites;
    }
    final unique = <String, FavoriteModel>{};
    for (final favorite in favorites) {
      unique[favoriteKey(profileId, favorite.itemId, favorite.itemType)] =
          favorite;
    }
    return unique.values.toList(growable: false);
  }

  /// Maps models to collections, resolving media/directory links.
  ///
  /// Link lookups are independent per row, so each chunk of at most
  /// [resolveBatchSize] rows runs concurrently via [Future.wait] while chunks
  /// run sequentially to bound peak concurrency. Chunk results concatenate
  /// in input order, so output order is preserved exactly as a single
  /// unbounded [Future.wait] would produce.
  Future<List<FavoriteCollection>> _mapModels(
    List<FavoriteModel> favorites,
  ) async {
    if (favorites.isEmpty) {
      return const <FavoriteCollection>[];
    }
    await _ensureReady();
    final mapped = <FavoriteCollection>[];
    for (var start = 0; start < favorites.length; start += resolveBatchSize) {
      final end = (start + resolveBatchSize < favorites.length)
          ? start + resolveBatchSize
          : favorites.length;
      final chunk = await Future.wait(
        favorites.sublist(start, end).map(_mapModel),
      );
      mapped.addAll(chunk);
    }
    return mapped;
  }

  Future<FavoriteCollection> _mapModel(FavoriteModel favorite) async {
    await _ensureReady();
    // Stamped here rather than trusted from the caller: the profile is part of
    // the row's primary key, so a model that arrived without one — or with a
    // stale one — would be written under the wrong id.
    final collection = favorite.copyWith(profileId: profileId).toCollection();
    switch (favorite.itemType) {
      case FavoriteItemType.media:
        collection.media.value = await _mediaStore.getByMediaId(
          favorite.itemId,
        );
        break;
      case FavoriteItemType.directory:
        collection.directory.value = await _directoryStore.getByDirectoryId(
          favorite.itemId,
        );
        break;
    }
    return collection;
  }

  Future<void> _executeSafely(
    Future<void> Function() action,
    String errorMessage,
  ) async {
    try {
      await _ensureReady();
      await action();
    } catch (error, stackTrace) {
      Error.throwWithStackTrace(
        PersistenceError('$errorMessage: $error'),
        stackTrace,
      );
    }
  }

  Future<void> _ensureReady() async {
    if (!_database.isOpen) {
      await _database.open();
    }
  }

  static FavoriteCollectionStore _defaultFavoriteStoreBuilder(
    IsarDatabase database,
  ) {
    return IsarFavoriteCollectionStore(database);
  }

  static MediaCollectionStore _defaultMediaStoreBuilder(IsarDatabase database) {
    return IsarMediaCollectionStore(database);
  }

  static DirectoryCollectionStore _defaultDirectoryStoreBuilder(
    IsarDatabase database,
  ) {
    return IsarDirectoryCollectionStore(database);
  }
}

/// Contract abstracting access to persisted [FavoriteCollection] records.
abstract interface class FavoriteCollectionStore {
  /// Every row in the collection, across all profiles.
  ///
  /// For the migrations, which have to see and re-key rows regardless of which
  /// profile owns them. Application reads want [getByProfileId].
  Future<List<FavoriteCollection>> getAll();

  Future<List<FavoriteCollection>> getByProfileId(String profileId);

  Future<void> putAll(List<FavoriteCollection> favorites);

  Future<void> put(FavoriteCollection favorite);

  Future<void> clear();

  Future<void> deleteById(Id id);

  Future<void> deleteByIds(List<Id> ids);

  /// Deletes every favorite owned by [profileId].
  Future<void> deleteByProfileId(String profileId);

  /// Looks a row up by its Isar primary key.
  ///
  /// Used by the key migration to tell a row stored under the legacy id from one
  /// already stored under the current one.
  Future<FavoriteCollection?> getById(Id id);

  Future<FavoriteCollection?> getByCompositeId(
    String profileId,
    String itemId,
    FavoriteItemType type,
  );

  Future<List<FavoriteCollection>> getByItemId(String profileId, String itemId);

  Future<List<FavoriteCollection>> getByType(
    String profileId,
    FavoriteItemType type,
  );

  Future<List<FavoriteCollection>> getAddedAfter(
    String profileId,
    DateTime threshold, {
    FavoriteItemType? type,
  });

  Future<T> writeTxn<T>(Future<T> Function() action);
}

/// Optional capability a [FavoriteCollectionStore] can offer to project only
/// the favorited item ids for a profile and type, without decoding full rows.
///
/// The data source prefers it when the injected store provides it and falls
/// back to mapping full models otherwise, so pre-existing implementers keep
/// working unchanged.
abstract interface class FavoriteItemIdStore {
  /// Item ids for [profileId] and [type], oldest-first unless [newestFirst].
  Future<List<String>> getItemIdsByType(
    String profileId,
    FavoriteItemType type, {
    required bool newestFirst,
  });
}

class IsarFavoriteCollectionStore
    implements FavoriteCollectionStore, FavoriteItemIdStore {
  IsarFavoriteCollectionStore(IsarDatabase database)
    : _resolveIsar = (() => database.instance);

  /// Binds to an already-open [Isar] directly.
  ///
  /// For the key migration, which runs inside `IsarDatabase.open()` before the
  /// instance is published — so `database.instance` would still throw.
  IsarFavoriteCollectionStore.forIsar(Isar isar) : _resolveIsar = (() => isar);

  final Isar Function() _resolveIsar;

  Isar get _isar => _resolveIsar();

  IsarCollection<FavoriteCollection> get _collection =>
      _isar.collection<FavoriteCollection>();

  @override
  Future<List<FavoriteCollection>> getAll() {
    return _collection.where().findAll();
  }

  @override
  Future<List<FavoriteCollection>> getByProfileId(String profileId) {
    return _collection
        .where()
        .profileIdEqualTo(profileId)
        .sortByAddedAt()
        .thenByItemId()
        .thenByItemType()
        .findAll();
  }

  @override
  Future<void> putAll(List<FavoriteCollection> favorites) async {
    if (favorites.isEmpty) {
      return;
    }
    await _collection.putAll(favorites);
    // The async bulk path persists rows but never their links — only the sync
    // put does — so save them explicitly while still in the caller's write
    // txn. Covered by the close/reopen link tests: without this the rows
    // survive but every link reads back null.
    for (final favorite in favorites) {
      await favorite.media.save();
      await favorite.directory.save();
    }
  }

  @override
  Future<void> put(FavoriteCollection favorite) {
    return putAll(<FavoriteCollection>[favorite]);
  }

  @override
  Future<void> clear() async {
    await _collection.clear();
  }

  @override
  Future<void> deleteById(Id id) async {
    await _collection.delete(id);
  }

  @override
  Future<void> deleteByIds(List<Id> ids) async {
    if (ids.isEmpty) {
      return;
    }
    await _collection.deleteAll(ids);
  }

  @override
  Future<void> deleteByProfileId(String profileId) async {
    await _collection.where().profileIdEqualTo(profileId).deleteAll();
  }

  @override
  Future<FavoriteCollection?> getById(Id id) => _collection.get(id);

  @override
  Future<FavoriteCollection?> getByCompositeId(
    String profileId,
    String itemId,
    FavoriteItemType type,
  ) {
    return _collection.get(favoriteCollectionId(profileId, itemId, type));
  }

  @override
  Future<List<FavoriteCollection>> getByItemId(
    String profileId,
    String itemId,
  ) {
    // Leads with the composite unique index on itemId, then scopes the few
    // rows sharing that content-derived id down to this profile.
    return _collection
        .where()
        .itemIdEqualToAnyItemTypeProfileId(itemId)
        .filter()
        .profileIdEqualTo(profileId)
        .findAll();
  }

  @override
  Future<List<FavoriteCollection>> getByType(
    String profileId,
    FavoriteItemType type,
  ) {
    return _collection
        .where()
        .profileIdEqualTo(profileId)
        .filter()
        .itemTypeEqualTo(type)
        .sortByAddedAt()
        .thenByItemId()
        .thenByItemType()
        .findAll();
  }

  @override
  Future<List<FavoriteCollection>> getAddedAfter(
    String profileId,
    DateTime threshold, {
    FavoriteItemType? type,
  }) {
    var query = _collection
        .where()
        .profileIdEqualTo(profileId)
        .filter()
        .addedAtGreaterThan(threshold, include: false);
    if (type != null) {
      query = query.itemTypeEqualTo(type);
    }
    return query.sortByAddedAt().thenByItemId().thenByItemType().findAll();
  }

  @override
  Future<List<String>> getItemIdsByType(
    String profileId,
    FavoriteItemType type, {
    required bool newestFirst,
  }) {
    // Projects the indexed itemId property straight from the query, so no row
    // — and in particular no metadataJson — is ever decoded on this path. The
    // itemId/itemType tiebreak matches the model reads: equal timestamps keep
    // the same deterministic order in both directions, mirroring the old
    // stable-sort behavior.
    final filtered = _collection
        .where()
        .profileIdEqualTo(profileId)
        .filter()
        .itemTypeEqualTo(type);
    if (newestFirst) {
      return filtered
          .sortByAddedAtDesc()
          .thenByItemId()
          .thenByItemType()
          .itemIdProperty()
          .findAll();
    }
    return filtered
        .sortByAddedAt()
        .thenByItemId()
        .thenByItemType()
        .itemIdProperty()
        .findAll();
  }

  @override
  Future<T> writeTxn<T>(Future<T> Function() action) {
    return _isar.writeTxn(action);
  }
}
