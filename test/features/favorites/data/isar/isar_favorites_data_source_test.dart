import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/core/error/app_error.dart';
import 'package:media_fast_view/core/services/isar_database.dart';
import 'package:media_fast_view/features/favorites/data/isar/favorite_collection.dart';
import 'package:media_fast_view/features/favorites/data/isar/isar_favorites_data_source.dart';
import 'package:media_fast_view/features/favorites/data/models/favorite_model.dart';
import 'package:media_fast_view/features/favorites/domain/entities/favorite_item_type.dart';
import 'package:media_fast_view/features/media_library/data/isar/directory_collection.dart';
import 'package:media_fast_view/features/media_library/data/isar/media_collection.dart';
import 'package:media_fast_view/features/media_library/data/models/directory_model.dart';
import 'package:media_fast_view/features/media_library/data/models/media_model.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';

import '../../../../helpers/in_memory_isar_stores.dart';

void main() {
  group('IsarFavoritesDataSource', () {
    late FakeIsarDatabase database;
    late InMemoryFavoriteCollectionStore favoriteStore;
    late InMemoryMediaCollectionStore mediaStore;
    late InMemoryDirectoryCollectionStore directoryStore;
    late IsarFavoritesDataSource dataSource;

    setUp(() {
      database = FakeIsarDatabase();
      favoriteStore = InMemoryFavoriteCollectionStore();
      mediaStore = InMemoryMediaCollectionStore();
      directoryStore = InMemoryDirectoryCollectionStore();
      dataSource = IsarFavoritesDataSource(
        database,
        profileId: 'profile-1',
        favoriteStoreBuilder: (_) => favoriteStore,
        mediaStoreBuilder: (_) => mediaStore,
        directoryStoreBuilder: (_) => directoryStore,
      );
    });

    FavoriteModel buildFavorite(
      String id,
      FavoriteItemType type, {
      DateTime? addedAt,
      String profileId = 'profile-1',
    }) {
      return FavoriteModel(
        itemId: id,
        profileId: profileId,
        itemType: type,
        addedAt: addedAt ?? DateTime.utc(2024, 1, 1),
      );
    }

    MediaModel buildMedia(String id, String directoryId) {
      return MediaModel(
        id: id,
        path: '/media/$id',
        name: 'Media $id',
        type: MediaType.image,
        size: 2048,
        lastModified: DateTime.utc(2024, 2, 1),
        directoryId: directoryId,
      );
    }

    DirectoryModel buildDirectory(String id) {
      return DirectoryModel(
        id: id,
        path: '/dir/$id',
        name: 'Directory $id',
        lastModified: DateTime.utc(2024, 2, 1),
      );
    }

    Future<void> seedMedia(List<MediaModel> media) async {
      await mediaStore.putAll(
        media.map((item) => item.toCollection()).toList(),
      );
    }

    Future<void> seedDirectories(List<DirectoryModel> directories) async {
      await directoryStore.putAll(
        directories.map((dir) => dir.toCollection()).toList(),
      );
    }

    test('returns empty list when no favorites persisted', () async {
      final favorites = await dataSource.getFavorites();

      expect(favorites, isEmpty);
    });

    test('addFavorite stores favorite data', () async {
      final favorite = buildFavorite('media-1', FavoriteItemType.media);

      await dataSource.addFavorite(favorite);

      final favorites = await dataSource.getFavorites();
      expect(favorites, equals(<FavoriteModel>[favorite]));
    });

    test('saveFavorites replaces existing entries', () async {
      await dataSource.saveFavorites(<FavoriteModel>[
        buildFavorite('media-1', FavoriteItemType.media),
      ]);

      final replacement = buildFavorite('dir-1', FavoriteItemType.directory);
      await dataSource.saveFavorites(<FavoriteModel>[replacement]);

      final favorites = await dataSource.getFavorites();
      expect(favorites, equals(<FavoriteModel>[replacement]));
    });

    test('toggleFavorite removes existing entry', () async {
      final favorite = buildFavorite('media-1', FavoriteItemType.media);
      await dataSource.addFavorite(favorite);

      await dataSource.toggleFavorite(favorite);

      final favorites = await dataSource.getFavorites();
      expect(favorites, isEmpty);
    });

    test('toggleFavorite adds entry when missing', () async {
      final favorite = buildFavorite('media-1', FavoriteItemType.media);

      await dataSource.toggleFavorite(favorite);

      final favorites = await dataSource.getFavorites();
      expect(favorites, equals(<FavoriteModel>[favorite]));
    });

    test('removeFavorite deletes by type when provided', () async {
      final favoriteA = buildFavorite('item-1', FavoriteItemType.media);
      final favoriteB = buildFavorite('item-1', FavoriteItemType.directory);
      await dataSource.saveFavorites(<FavoriteModel>[favoriteA, favoriteB]);

      await dataSource.removeFavorite('item-1', type: FavoriteItemType.media);

      final favorites = await dataSource.getFavorites();
      expect(favorites, equals(<FavoriteModel>[favoriteB]));
    });

    test(
      'removeFavorites deletes all matching IDs when type omitted',
      () async {
        final favoriteA = buildFavorite('item-1', FavoriteItemType.media);
        final favoriteB = buildFavorite('item-2', FavoriteItemType.media);
        await dataSource.saveFavorites(<FavoriteModel>[favoriteA, favoriteB]);

        await dataSource.removeFavorites(<String>['item-1']);

        final favorites = await dataSource.getFavorites();
        expect(favorites, equals(<FavoriteModel>[favoriteB]));
      },
    );

    test('isFavorite honours optional type parameter', () async {
      final favorite = buildFavorite('media-1', FavoriteItemType.media);
      await dataSource.addFavorite(favorite);

      final anyType = await dataSource.isFavorite('media-1');
      final matchingType = await dataSource.isFavorite(
        'media-1',
        type: FavoriteItemType.media,
      );
      final nonMatchingType = await dataSource.isFavorite(
        'media-1',
        type: FavoriteItemType.directory,
      );

      expect(anyType, isTrue);
      expect(matchingType, isTrue);
      expect(nonMatchingType, isFalse);
    });

    test('getFavoritesByType returns newest first when requested', () async {
      final oldFavorite = buildFavorite(
        'media-1',
        FavoriteItemType.media,
        addedAt: DateTime.utc(2024, 1, 1),
      );
      final newFavorite = buildFavorite(
        'media-2',
        FavoriteItemType.media,
        addedAt: DateTime.utc(2024, 2, 1),
      );
      await dataSource.saveFavorites(<FavoriteModel>[oldFavorite, newFavorite]);

      final favorites = await dataSource.getFavoritesByType(
        FavoriteItemType.media,
        newestFirst: true,
      );

      expect(favorites, equals(<FavoriteModel>[newFavorite, oldFavorite]));
    });

    test('getFavoritesAddedAfter filters by threshold and type', () async {
      final early = buildFavorite(
        'media-1',
        FavoriteItemType.media,
        addedAt: DateTime.utc(2024, 1, 1),
      );
      final lateMedia = buildFavorite(
        'media-2',
        FavoriteItemType.media,
        addedAt: DateTime.utc(2024, 3, 1),
      );
      final lateDirectory = buildFavorite(
        'dir-1',
        FavoriteItemType.directory,
        addedAt: DateTime.utc(2024, 3, 1),
      );
      await dataSource.saveFavorites(<FavoriteModel>[
        early,
        lateMedia,
        lateDirectory,
      ]);

      final favorites = await dataSource.getFavoritesAddedAfter(
        DateTime.utc(2024, 2, 1),
        type: FavoriteItemType.media,
      );

      expect(favorites, equals(<FavoriteModel>[lateMedia]));
    });

    test('getFavoriteMediaIds returns IDs for media favorites', () async {
      final mediaFavorite = buildFavorite('media-1', FavoriteItemType.media);
      final directoryFavorite = buildFavorite(
        'dir-1',
        FavoriteItemType.directory,
      );
      await dataSource.saveFavorites(<FavoriteModel>[
        mediaFavorite,
        directoryFavorite,
      ]);

      final ids = await dataSource.getFavoriteMediaIds();

      expect(ids, equals(<String>['media-1']));
    });

    test('getFavorites returns oldest first', () async {
      final oldFavorite = buildFavorite(
        'media-old',
        FavoriteItemType.media,
        addedAt: DateTime.utc(2024, 1, 1),
      );
      final newFavorite = buildFavorite(
        'media-new',
        FavoriteItemType.media,
        addedAt: DateTime.utc(2024, 3, 1),
      );
      await dataSource.saveFavorites(<FavoriteModel>[newFavorite, oldFavorite]);

      expect(await dataSource.getFavorites(), <FavoriteModel>[
        oldFavorite,
        newFavorite,
      ]);
    });

    test('getFavoritesByType defaults to newest first', () async {
      final oldFavorite = buildFavorite(
        'media-1',
        FavoriteItemType.media,
        addedAt: DateTime.utc(2024, 1, 1),
      );
      final newFavorite = buildFavorite(
        'media-2',
        FavoriteItemType.media,
        addedAt: DateTime.utc(2024, 2, 1),
      );
      await dataSource.saveFavorites(<FavoriteModel>[oldFavorite, newFavorite]);

      expect(
        await dataSource.getFavoritesByType(FavoriteItemType.media),
        <FavoriteModel>[newFavorite, oldFavorite],
      );
      expect(
        await dataSource.getFavoritesByType(
          FavoriteItemType.media,
          newestFirst: false,
        ),
        <FavoriteModel>[oldFavorite, newFavorite],
      );
    });

    test('getFavoritesAddedAfter excludes the threshold itself', () async {
      final threshold = DateTime.utc(2024, 2, 1);
      final atThreshold = buildFavorite(
        'media-1',
        FavoriteItemType.media,
        addedAt: threshold,
      );
      final afterThreshold = buildFavorite(
        'media-2',
        FavoriteItemType.media,
        addedAt: threshold.add(const Duration(milliseconds: 1)),
      );
      await dataSource.saveFavorites(<FavoriteModel>[
        atThreshold,
        afterThreshold,
      ]);

      expect(
        await dataSource.getFavoritesAddedAfter(threshold),
        <FavoriteModel>[afterThreshold],
      );
    });

    test('profiles stay isolated across overlapping ids and types', () async {
      final other = IsarFavoritesDataSource(
        database,
        profileId: 'profile-2',
        favoriteStoreBuilder: (_) => favoriteStore,
        mediaStoreBuilder: (_) => mediaStore,
        directoryStoreBuilder: (_) => directoryStore,
      );
      final moment = DateTime.utc(2024, 3, 1);
      await dataSource.saveFavorites(<FavoriteModel>[
        buildFavorite('shared', FavoriteItemType.media, addedAt: moment),
        buildFavorite('shared', FavoriteItemType.directory, addedAt: moment),
      ]);
      await other.saveFavorites(<FavoriteModel>[
        buildFavorite(
          'shared',
          FavoriteItemType.media,
          profileId: 'profile-2',
          addedAt: moment,
        ),
      ]);

      expect(await dataSource.getFavorites(), hasLength(2));
      expect(await other.getFavorites(), hasLength(1));

      await dataSource.clearFavorites();

      expect(await dataSource.getFavorites(), isEmpty);
      expect(await other.getFavorites(), hasLength(1));

      await other.toggleFavorite(
        buildFavorite(
          'shared',
          FavoriteItemType.media,
          profileId: 'profile-2',
          addedAt: moment,
        ),
      );
      expect(await other.getFavorites(), isEmpty);
      expect(await dataSource.getFavorites(), isEmpty);
    });

    test('saveFavorites replaces only the calling profile', () async {
      final other = IsarFavoritesDataSource(
        database,
        profileId: 'profile-2',
        favoriteStoreBuilder: (_) => favoriteStore,
        mediaStoreBuilder: (_) => mediaStore,
        directoryStoreBuilder: (_) => directoryStore,
      );
      final kept = buildFavorite(
        'media-9',
        FavoriteItemType.media,
        profileId: 'profile-2',
      );
      await other.saveFavorites(<FavoriteModel>[kept]);
      await dataSource.saveFavorites(<FavoriteModel>[
        buildFavorite('media-1', FavoriteItemType.media),
      ]);

      expect(await other.getFavorites(), <FavoriteModel>[kept]);
    });

    test('typeless removeFavorites deletes across types at once', () async {
      await dataSource.saveFavorites(<FavoriteModel>[
        buildFavorite('item-1', FavoriteItemType.media),
        buildFavorite('item-1', FavoriteItemType.directory),
        buildFavorite('item-2', FavoriteItemType.media),
      ]);

      // Duplicated and unknown ids are tolerated, not errors.
      await dataSource.removeFavorites(<String>['item-1', 'item-1', 'nope']);

      expect(await dataSource.getFavorites(), <FavoriteModel>[
        buildFavorite('item-2', FavoriteItemType.media),
      ]);
    });

    test('addFavorites dedupes repeats keeping the last occurrence', () async {
      final first = FavoriteModel(
        itemId: 'media-1',
        profileId: 'profile-1',
        itemType: FavoriteItemType.media,
        addedAt: DateTime.utc(2024, 1, 1),
        metadata: const <String, dynamic>{'v': 1},
      );
      final last = FavoriteModel(
        itemId: 'media-1',
        profileId: 'profile-1',
        itemType: FavoriteItemType.media,
        addedAt: DateTime.utc(2024, 2, 1),
        metadata: const <String, dynamic>{'v': 2},
      );
      await dataSource.addFavorites(<FavoriteModel>[first, last]);

      expect(await dataSource.getFavorites(), <FavoriteModel>[last]);
    });

    test('id accessors fall back to decoded models oldest-first', () async {
      // The injected in-memory store does not offer the id-projection
      // capability, so this exercises the fallback path by construction.
      expect(favoriteStore, isNot(isA<FavoriteItemIdStore>()));
      final moment = DateTime.utc(2024, 3, 1);
      await dataSource.saveFavorites(<FavoriteModel>[
        buildFavorite(
          'm-new',
          FavoriteItemType.media,
          addedAt: moment.add(const Duration(hours: 1)),
        ),
        buildFavorite('m-old', FavoriteItemType.media, addedAt: moment),
        buildFavorite('d-1', FavoriteItemType.directory, addedAt: moment),
      ]);

      expect(await dataSource.getFavoriteMediaIds(), <String>[
        'm-old',
        'm-new',
      ]);
      expect(await dataSource.getFavoriteDirectoryIds(), <String>['d-1']);
    });

    test('isFavorite is scoped to the calling profile', () async {
      final other = IsarFavoritesDataSource(
        database,
        profileId: 'profile-2',
        favoriteStoreBuilder: (_) => favoriteStore,
        mediaStoreBuilder: (_) => mediaStore,
        directoryStoreBuilder: (_) => directoryStore,
      );
      await dataSource.addFavorite(
        buildFavorite('media-1', FavoriteItemType.media),
      );

      expect(await dataSource.isFavorite('media-1'), isTrue);
      expect(await other.isFavorite('media-1'), isFalse);
    });

    test('store failures surface as PersistenceError', () async {
      IsarFavoritesDataSource failing({
        FavoriteCollectionStore Function(IsarDatabase)? favoriteStoreBuilder,
      }) {
        return IsarFavoritesDataSource(
          database,
          profileId: 'profile-1',
          favoriteStoreBuilder: favoriteStoreBuilder,
          mediaStoreBuilder: (_) => mediaStore,
          directoryStoreBuilder: (_) => directoryStore,
        );
      }

      final readFailing = failing(
        favoriteStoreBuilder: (_) => _ThrowingReadsFavoriteStore(),
      );
      await expectLater(
        readFailing.getFavorites(),
        throwsA(isA<PersistenceError>()),
      );
      await expectLater(
        readFailing.getFavoritesByType(FavoriteItemType.media),
        throwsA(isA<PersistenceError>()),
      );
      await expectLater(
        readFailing.getFavoritesAddedAfter(DateTime.utc(2024, 1, 1)),
        throwsA(isA<PersistenceError>()),
      );

      final txnStore = _ThrowingTxnFavoriteStore();
      final txnFailing = IsarFavoritesDataSource(
        database,
        profileId: 'profile-1',
        favoriteStoreBuilder: (_) => txnStore,
        mediaStoreBuilder: (_) => mediaStore,
        directoryStoreBuilder: (_) => directoryStore,
      );
      // Seed past the throwing txn so removal reaches the failing delete.
      await txnStore.put(
        buildFavorite('media-1', FavoriteItemType.media).toCollection(),
      );
      await expectLater(
        txnFailing.saveFavorites(<FavoriteModel>[
          buildFavorite('media-1', FavoriteItemType.media),
        ]),
        throwsA(isA<PersistenceError>()),
      );
      await expectLater(
        txnFailing.addFavorites(<FavoriteModel>[
          buildFavorite('media-1', FavoriteItemType.media),
        ]),
        throwsA(isA<PersistenceError>()),
      );
      await expectLater(
        txnFailing.removeFavorites(<String>['media-1']),
        throwsA(isA<PersistenceError>()),
      );
      await expectLater(
        txnFailing.clearFavorites(),
        throwsA(isA<PersistenceError>()),
      );
      await expectLater(
        txnFailing.toggleFavorite(
          buildFavorite('media-1', FavoriteItemType.media),
        ),
        throwsA(isA<PersistenceError>()),
      );
    });

    test('mapping attaches links when available', () async {
      final directory = buildDirectory('dir-1');
      final media = buildMedia('media-1', directory.id);
      await seedDirectories(<DirectoryModel>[directory]);
      await seedMedia(<MediaModel>[media]);

      final favoriteMedia = buildFavorite('media-1', FavoriteItemType.media);
      final favoriteDirectory = buildFavorite(
        'dir-1',
        FavoriteItemType.directory,
      );

      await dataSource.saveFavorites(<FavoriteModel>[
        favoriteMedia,
        favoriteDirectory,
      ]);

      final stored = await favoriteStore.getAll();

      expect(
        stored
            .firstWhere((fav) => fav.itemType == FavoriteItemType.media)
            .media
            .value,
        isNotNull,
      );
      expect(
        stored
            .firstWhere((fav) => fav.itemType == FavoriteItemType.directory)
            .directory
            .value,
        isNotNull,
      );
    });

    test(
      'addFavorites dedupes before link resolution: repeats never hit link stores',
      () async {
        final countingMedia = _CountingMediaStore();
        final countingDirectory = _CountingDirectoryStore();
        final capturingFavorites = _CapturingFavoriteStore();
        final spyDataSource = IsarFavoritesDataSource(
          database,
          profileId: 'profile-1',
          favoriteStoreBuilder: (_) => capturingFavorites,
          mediaStoreBuilder: (_) => countingMedia,
          directoryStoreBuilder: (_) => countingDirectory,
        );

        FavoriteModel mediaAt(
          String id,
          int version,
          DateTime addedAt, {
          String profileId = 'profile-1',
        }) {
          return FavoriteModel(
            itemId: id,
            profileId: profileId,
            itemType: FavoriteItemType.media,
            addedAt: addedAt,
            metadata: <String, dynamic>{'v': version},
          );
        }

        FavoriteModel directoryAt(String id, int version, DateTime addedAt) {
          return FavoriteModel(
            itemId: id,
            profileId: 'profile-1',
            itemType: FavoriteItemType.directory,
            addedAt: addedAt,
            metadata: <String, dynamic>{'v': version},
          );
        }

        final jan = DateTime.utc(2024, 1, 1);
        final feb = DateTime.utc(2024, 2, 1);
        final mar = DateTime.utc(2024, 3, 1);
        final apr = DateTime.utc(2024, 4, 1);
        // First occurrence carries a stale profile: dedupe keys on the
        // target profile, so it still collapses and is stamped on write.
        final aFirst = mediaAt('m-dup', 1, jan, profileId: 'stale-profile');
        final bFirst = directoryAt('d-dup', 1, jan);
        final aSecond = mediaAt('m-dup', 2, feb);
        final cSingle = mediaAt('m-single', 1, mar);
        final bSecond = directoryAt('d-dup', 2, apr);
        final aThird = mediaAt('m-dup', 3, apr);

        await spyDataSource.addFavorites(<FavoriteModel>[
          aFirst,
          bFirst,
          aSecond,
          cSingle,
          bSecond,
          aThird,
        ]);

        // 6 inputs collapse to 3 survivors: without dedupe-first this would
        // be 4 media + 2 directory link reads; with it, one per unique key.
        expect(countingMedia.getByMediaIdCalls, equals(2));
        expect(countingDirectory.getByDirectoryIdCalls, equals(1));
        expect(
          countingMedia.requestedIds.toSet(),
          equals(<String>{'m-dup', 'm-single'}),
        );
        expect(
          countingDirectory.requestedIds.toSet(),
          equals(<String>{'d-dup'}),
        );

        // Last-value-wins per key ...
        final persisted = await spyDataSource.getFavorites();
        expect(persisted, hasLength(3));
        FavoriteModel byId(String id, FavoriteItemType type) {
          return persisted.firstWhere(
            (fav) => fav.itemId == id && fav.itemType == type,
          );
        }

        expect(
          byId('m-dup', FavoriteItemType.media).metadata,
          equals(<String, dynamic>{'v': 3}),
        );
        expect(
          byId('d-dup', FavoriteItemType.directory).metadata,
          equals(<String, dynamic>{'v': 2}),
        );
        expect(
          byId('m-single', FavoriteItemType.media).metadata,
          equals(<String, dynamic>{'v': 1}),
        );
        // ... stamped with the target profile even for the stale input.
        for (final fav in persisted) {
          expect(fav.profileId, equals('profile-1'));
        }

        // ... and first-key position retained in the batch write order.
        final written = capturingFavorites.lastPutAll;
        expect(written, isNotNull);
        expect(written, hasLength(3));
        expect(
          written!.map((row) => row.itemId).toList(),
          equals(<String>['m-dup', 'd-dup', 'm-single']),
        );
      },
    );

    test('typeless resolution batches reads and dedupes repeats', () async {
      final tracking = _TrackingFavoriteStore();
      final batched = IsarFavoritesDataSource(
        database,
        profileId: 'profile-1',
        favoriteStoreBuilder: (_) => tracking,
        mediaStoreBuilder: (_) => mediaStore,
        directoryStoreBuilder: (_) => directoryStore,
      );
      final moment = DateTime.utc(2024, 5, 1);
      for (var i = 0; i < 5; i++) {
        await tracking.put(
          buildFavorite(
            'item-$i',
            FavoriteItemType.media,
            addedAt: moment,
          ).toCollection(),
        );
        await tracking.put(
          buildFavorite(
            'item-$i',
            FavoriteItemType.directory,
            addedAt: moment,
          ).toCollection(),
        );
      }
      tracking.resetCounters();

      // 5 ids x 2 types = 10 rows; repeats collapse to one read per id.
      await batched.removeFavorites(<String>[
        'item-0',
        'item-1',
        'item-2',
        'item-3',
        'item-4',
        'item-0',
        'item-1',
        'missing',
      ]);

      expect(tracking.getByItemIdCalls, equals(6));
      expect(tracking.maxInFlight, greaterThan(1));
      expect(await batched.getFavorites(), isEmpty);
    });

    test('large typeless removal batches reads within the window', () async {
      expect(IsarFavoritesDataSource.resolveBatchSize, equals(32));
      final tracking = _TrackingFavoriteStore();
      final batched = IsarFavoritesDataSource(
        database,
        profileId: 'profile-1',
        favoriteStoreBuilder: (_) => tracking,
        mediaStoreBuilder: (_) => mediaStore,
        directoryStoreBuilder: (_) => directoryStore,
      );
      final moment = DateTime.utc(2024, 5, 1);
      const count = 70;
      for (var i = 0; i < count; i++) {
        await tracking.put(
          buildFavorite(
            'item-$i',
            FavoriteItemType.media,
            addedAt: moment,
          ).toCollection(),
        );
        await tracking.put(
          buildFavorite(
            'item-$i',
            FavoriteItemType.directory,
            addedAt: moment,
          ).toCollection(),
        );
      }
      tracking.resetCounters();

      // 71 inputs collapse to 70 unique reads; unbounded fan-out would peak
      // at 70 concurrent reads, chunked windows cap the peak at 32.
      await batched.removeFavorites(<String>[
        for (var i = 0; i < count; i++) 'item-$i',
        'item-0',
      ]);

      expect(tracking.getByItemIdCalls, equals(count));
      expect(tracking.maxInFlight, greaterThan(1));
      expect(
        tracking.maxInFlight,
        lessThanOrEqualTo(IsarFavoritesDataSource.resolveBatchSize),
      );
      expect(await batched.getFavorites(), isEmpty);
    });

    test('large addFavorites batches link lookups within the window', () async {
      final trackingMedia = _TrackingLinkMediaStore();
      final trackingDirectory = _TrackingLinkDirectoryStore();
      final capturing = _CapturingFavoriteStore();
      final batched = IsarFavoritesDataSource(
        database,
        profileId: 'profile-1',
        favoriteStoreBuilder: (_) => capturing,
        mediaStoreBuilder: (_) => trackingMedia,
        directoryStoreBuilder: (_) => trackingDirectory,
      );
      final jan = DateTime.utc(2024, 1, 1);
      FavoriteModel mediaAt(String id, int version, DateTime addedAt) {
        return FavoriteModel(
          itemId: id,
          profileId: 'profile-1',
          itemType: FavoriteItemType.media,
          addedAt: addedAt,
          metadata: <String, dynamic>{'v': version},
        );
      }

      FavoriteModel directoryAt(String id, DateTime addedAt) {
        return FavoriteModel(
          itemId: id,
          profileId: 'profile-1',
          itemType: FavoriteItemType.directory,
          addedAt: addedAt,
        );
      }

      // 70 inputs with one duplicate key ('m-dup' at positions 5 and 40):
      // 35 media + 35 directory rows, so unbounded fan-out would peak at 35
      // concurrent media reads — above the window of 32.
      final inputs = <FavoriteModel>[];
      for (var i = 0; i < 70; i++) {
        if (i == 5) {
          inputs.add(mediaAt('m-dup', 1, jan));
        } else if (i == 40) {
          inputs.add(mediaAt('m-dup', 2, jan.add(const Duration(hours: 1))));
        } else if (i.isEven) {
          inputs.add(mediaAt('m-$i', 0, jan.add(Duration(seconds: i))));
        } else {
          inputs.add(directoryAt('d-$i', jan.add(Duration(seconds: i))));
        }
      }

      await batched.addFavorites(inputs);

      expect(
        trackingMedia.maxInFlight,
        lessThanOrEqualTo(IsarFavoritesDataSource.resolveBatchSize),
      );
      expect(
        trackingDirectory.maxInFlight,
        lessThanOrEqualTo(IsarFavoritesDataSource.resolveBatchSize),
      );
      // Full correctness: 70 inputs collapse to 69 survivors, all written
      // with last-wins intact.
      final persisted = await batched.getFavorites();
      expect(persisted, hasLength(69));
      final dup = persisted.firstWhere((fav) => fav.itemId == 'm-dup');
      expect(dup.metadata, equals(<String, dynamic>{'v': 2}));
      // Order-preserving: first-key position retained in the batch write.
      final written = capturing.lastPutAll;
      expect(written, isNotNull);
      expect(written, hasLength(69));
      final expectedIds = <String>[];
      for (var i = 0; i < 70; i++) {
        if (i == 40) {
          continue;
        }
        expectedIds.add(i == 5 ? 'm-dup' : (i.isEven ? 'm-$i' : 'd-$i'));
      }
      expect(written!.map((row) => row.itemId).toList(), equals(expectedIds));
    });

    test('typeless removal with empty input is a no-op', () async {
      final tracking = _TrackingFavoriteStore();
      final batched = IsarFavoritesDataSource(
        database,
        profileId: 'profile-1',
        favoriteStoreBuilder: (_) => tracking,
        mediaStoreBuilder: (_) => mediaStore,
        directoryStoreBuilder: (_) => directoryStore,
      );
      await batched.removeFavorites(<String>[]);

      expect(tracking.getByItemIdCalls, equals(0));
      expect(await batched.getFavorites(), isEmpty);
    });
  });
}

class _ThrowingReadsFavoriteStore extends InMemoryFavoriteCollectionStore {
  @override
  Future<List<FavoriteCollection>> getByProfileId(String profileId) {
    throw StateError('disk gone');
  }

  @override
  Future<List<FavoriteCollection>> getByType(
    String profileId,
    FavoriteItemType type,
  ) {
    throw StateError('disk gone');
  }

  @override
  Future<List<FavoriteCollection>> getAddedAfter(
    String profileId,
    DateTime threshold, {
    FavoriteItemType? type,
  }) {
    throw StateError('disk gone');
  }
}

class _ThrowingTxnFavoriteStore extends InMemoryFavoriteCollectionStore {
  @override
  Future<T> writeTxn<T>(Future<T> Function() action) {
    throw StateError('txn failed');
  }
}

/// Counts link-store reads to prove deduped inputs never resolve links.
class _CountingMediaStore extends InMemoryMediaCollectionStore {
  int getByMediaIdCalls = 0;
  final List<String> requestedIds = <String>[];

  @override
  Future<MediaCollection?> getByMediaId(String mediaId) async {
    getByMediaIdCalls++;
    requestedIds.add(mediaId);
    return super.getByMediaId(mediaId);
  }
}

/// Counts link-store reads to prove deduped inputs never resolve links.
class _CountingDirectoryStore extends InMemoryDirectoryCollectionStore {
  int getByDirectoryIdCalls = 0;
  final List<String> requestedIds = <String>[];

  @override
  Future<DirectoryCollection?> getByDirectoryId(String directoryId) async {
    getByDirectoryIdCalls++;
    requestedIds.add(directoryId);
    return super.getByDirectoryId(directoryId);
  }
}

/// Captures the batch write order to prove first-key position is retained.
class _CapturingFavoriteStore extends InMemoryFavoriteCollectionStore {
  List<FavoriteCollection>? lastPutAll;

  @override
  Future<void> putAll(List<FavoriteCollection> favorites) async {
    lastPutAll = List<FavoriteCollection>.of(favorites);
    await super.putAll(favorites);
  }
}

/// Tracks typeless fan-out reads: call counts and peak concurrency.
class _TrackingFavoriteStore extends InMemoryFavoriteCollectionStore {
  int getByItemIdCalls = 0;
  int inFlight = 0;
  int maxInFlight = 0;

  void resetCounters() {
    getByItemIdCalls = 0;
    inFlight = 0;
    maxInFlight = 0;
  }

  @override
  Future<List<FavoriteCollection>> getByItemId(
    String profileId,
    String itemId,
  ) async {
    getByItemIdCalls++;
    inFlight++;
    if (inFlight > maxInFlight) {
      maxInFlight = inFlight;
    }
    try {
      await Future<void>.delayed(const Duration(milliseconds: 20));
      return await super.getByItemId(profileId, itemId);
    } finally {
      inFlight--;
    }
  }
}

/// Tracks link-store read concurrency for the chunked [_mapModels] fan-out.
class _TrackingLinkMediaStore extends InMemoryMediaCollectionStore {
  int inFlight = 0;
  int maxInFlight = 0;

  @override
  Future<MediaCollection?> getByMediaId(String mediaId) async {
    inFlight++;
    if (inFlight > maxInFlight) {
      maxInFlight = inFlight;
    }
    try {
      await Future<void>.delayed(const Duration(milliseconds: 5));
      return await super.getByMediaId(mediaId);
    } finally {
      inFlight--;
    }
  }
}

/// Tracks link-store read concurrency for the chunked [_mapModels] fan-out.
class _TrackingLinkDirectoryStore extends InMemoryDirectoryCollectionStore {
  int inFlight = 0;
  int maxInFlight = 0;

  @override
  Future<DirectoryCollection?> getByDirectoryId(String directoryId) async {
    inFlight++;
    if (inFlight > maxInFlight) {
      maxInFlight = inFlight;
    }
    try {
      await Future<void>.delayed(const Duration(milliseconds: 5));
      return await super.getByDirectoryId(directoryId);
    } finally {
      inFlight--;
    }
  }
}
