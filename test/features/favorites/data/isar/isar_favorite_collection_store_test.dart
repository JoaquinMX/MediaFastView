import 'dart:ffi';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:isar/isar.dart';
import 'package:media_fast_view/core/error/app_error.dart';
import 'package:media_fast_view/core/services/isar_database.dart';
import 'package:media_fast_view/core/services/isar_schemas.dart';
import 'package:media_fast_view/features/favorites/data/isar/favorite_collection.dart';
import 'package:media_fast_view/features/favorites/data/isar/isar_favorites_data_source.dart';
import 'package:media_fast_view/features/favorites/data/models/favorite_model.dart';
import 'package:media_fast_view/features/favorites/domain/entities/favorite_item_type.dart';
import 'package:media_fast_view/features/media_library/data/isar/directory_collection.dart';
import 'package:media_fast_view/features/media_library/data/isar/isar_directory_data_source.dart';
import 'package:media_fast_view/features/media_library/data/isar/isar_media_data_source.dart';
import 'package:media_fast_view/features/media_library/data/isar/media_collection.dart';
import 'package:media_fast_view/features/media_library/data/models/directory_model.dart';
import 'package:media_fast_view/features/media_library/data/models/media_model.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';

const String _corePath =
    'macos/Flutter/ephemeral/.symlinks/plugins/'
    'isar_flutter_libs/macos/libisar.dylib';

void main() {
  final canRun = Platform.isMacOS && File(_corePath).existsSync();

  setUpAll(() async {
    if (canRun) {
      await Isar.initializeIsarCore(
        libraries: <Abi, String>{
          Abi.macosArm64: File(_corePath).absolute.path,
          Abi.macosX64: File(_corePath).absolute.path,
        },
      );
    }
  });

  /// Opens a fresh native database in a temp directory that is closed and
  /// deleted after the test, mirroring the production open path.
  Future<IsarDatabase> openDatabase() async {
    final directory = await Directory.systemTemp.createTemp('fav-store-');
    final database = IsarDatabase(
      schemas: isarCollectionSchemas,
      directoryResolver: () async => directory,
    );
    await database.open(directory: directory);
    addTearDown(() async {
      await database.close();
      await directory.delete(recursive: true);
    });
    return database;
  }

  FavoriteModel favorite(
    String itemId,
    FavoriteItemType type, {
    String profileId = 'profile-a',
    required DateTime addedAt,
  }) {
    return FavoriteModel(
      itemId: itemId,
      profileId: profileId,
      itemType: type,
      addedAt: addedAt,
    );
  }

  group('IsarFavoriteCollectionStore (native)', () {
    test(
      'profile reads use the profile index and come back oldest-first',
      skip: !canRun
          ? 'requires macOS with the Isar native library present'
          : false,
      () async {
        final database = await openDatabase();
        final store = IsarFavoriteCollectionStore(database);
        final moment = DateTime.utc(2024, 3, 1);
        await store.writeTxn(() async {
          await store.putAll(<FavoriteCollection>[
            favorite(
              'm-new',
              FavoriteItemType.media,
              addedAt: moment,
            ).toCollection(),
            favorite(
              'm-old',
              FavoriteItemType.media,
              addedAt: moment.subtract(const Duration(days: 1)),
            ).toCollection(),
            // Same item in another profile must not leak into this read.
            favorite(
              'm-new',
              FavoriteItemType.media,
              profileId: 'profile-b',
              addedAt: moment,
            ).toCollection(),
          ]);
        });

        final rows = await store.getByProfileId('profile-a');

        expect(
          rows.map((row) => row.itemId).toList(),
          equals(<String>['m-old', 'm-new']),
        );
        expect(
          rows.map((row) => row.profileId).toSet(),
          equals(<String>{'profile-a'}),
        );
      },
    );

    test(
      'equal timestamps resolve in deterministic id order',
      skip: !canRun
          ? 'requires macOS with the Isar native library present'
          : false,
      () async {
        final database = await openDatabase();
        final store = IsarFavoriteCollectionStore(database);
        final moment = DateTime.utc(2024, 3, 1);
        await store.writeTxn(() async {
          await store.putAll(<FavoriteCollection>[
            favorite(
              'm-b',
              FavoriteItemType.media,
              addedAt: moment,
            ).toCollection(),
            favorite(
              'm-a',
              FavoriteItemType.media,
              addedAt: moment,
            ).toCollection(),
            favorite(
              'm-c',
              FavoriteItemType.media,
              addedAt: moment,
            ).toCollection(),
          ]);
        });

        final first = await store.getByProfileId('profile-a');
        final second = await store.getByProfileId('profile-a');

        expect(first.map((row) => row.itemId), hasLength(3));
        // Repeated reads agree: the tiebreak does not depend on read order.
        expect(
          second.map((row) => row.itemId).toList(),
          equals(first.map((row) => row.itemId).toList()),
        );
        // Ascending (itemId, itemType) order within the tied timestamp: the
        // composite key is unique per profile, so this is a total order.
        expect(
          first.map((row) => row.itemId).toList(),
          equals(<String>['m-a', 'm-b', 'm-c']),
        );
      },
    );

    test(
      'overlapping ids stay isolated across profiles and types',
      skip: !canRun
          ? 'requires macOS with the Isar native library present'
          : false,
      () async {
        final database = await openDatabase();
        final store = IsarFavoriteCollectionStore(database);
        final moment = DateTime.utc(2024, 3, 1);
        await store.writeTxn(() async {
          await store.putAll(<FavoriteCollection>[
            favorite(
              'shared',
              FavoriteItemType.media,
              addedAt: moment,
            ).toCollection(),
            favorite(
              'shared',
              FavoriteItemType.directory,
              addedAt: moment,
            ).toCollection(),
            favorite(
              'shared',
              FavoriteItemType.media,
              profileId: 'profile-b',
              addedAt: moment,
            ).toCollection(),
          ]);
        });

        final bothTypes = await store.getByItemId('profile-a', 'shared');
        expect(bothTypes, hasLength(2));
        expect(
          bothTypes.map((row) => row.itemType).toSet(),
          equals(<FavoriteItemType>{
            FavoriteItemType.media,
            FavoriteItemType.directory,
          }),
        );
        expect(await store.getByItemId('profile-b', 'shared'), hasLength(1));
        expect(await store.getByItemId('profile-a', 'missing'), isEmpty);

        // The primary-key fast path still addresses one exact row.
        final exact = await store.getByCompositeId(
          'profile-a',
          'shared',
          FavoriteItemType.directory,
        );
        expect(exact, isNotNull);
        expect(exact!.itemType, FavoriteItemType.directory);
        expect(
          await store.getByCompositeId(
            'profile-a',
            'shared',
            FavoriteItemType.media,
          ),
          isNotNull,
        );
      },
    );

    test(
      'getByType and getAddedAfter apply type and strict threshold',
      skip: !canRun
          ? 'requires macOS with the Isar native library present'
          : false,
      () async {
        final database = await openDatabase();
        final store = IsarFavoriteCollectionStore(database);
        final early = DateTime.utc(2024, 1, 1);
        final middle = DateTime.utc(2024, 2, 1);
        final late = DateTime.utc(2024, 3, 1);
        await store.writeTxn(() async {
          await store.putAll(<FavoriteCollection>[
            favorite(
              'm-early',
              FavoriteItemType.media,
              addedAt: early,
            ).toCollection(),
            favorite(
              'm-middle',
              FavoriteItemType.media,
              addedAt: middle,
            ).toCollection(),
            favorite(
              'd-late',
              FavoriteItemType.directory,
              addedAt: late,
            ).toCollection(),
          ]);
        });

        // The threshold itself is excluded: strictly after only.
        final afterMiddle = await store.getAddedAfter('profile-a', middle);
        expect(
          afterMiddle.map((row) => row.itemId).toList(),
          equals(<String>['d-late']),
        );
        final typed = await store.getAddedAfter(
          'profile-a',
          early,
          type: FavoriteItemType.media,
        );
        expect(
          typed.map((row) => row.itemId).toList(),
          equals(<String>['m-middle']),
        );
        final media = await store.getByType(
          'profile-a',
          FavoriteItemType.media,
        );
        expect(
          media.map((row) => row.itemId).toList(),
          equals(<String>['m-early', 'm-middle']),
        );
      },
    );

    test(
      'deleteByProfileId removes only that profile',
      skip: !canRun
          ? 'requires macOS with the Isar native library present'
          : false,
      () async {
        final database = await openDatabase();
        final store = IsarFavoriteCollectionStore(database);
        final moment = DateTime.utc(2024, 3, 1);
        await store.writeTxn(() async {
          await store.putAll(<FavoriteCollection>[
            favorite(
              'm-a',
              FavoriteItemType.media,
              addedAt: moment,
            ).toCollection(),
            favorite(
              'm-b',
              FavoriteItemType.media,
              profileId: 'profile-b',
              addedAt: moment,
            ).toCollection(),
          ]);
        });

        await store.writeTxn(() async {
          await store.deleteByProfileId('profile-a');
        });

        expect(await store.getByProfileId('profile-a'), isEmpty);
        expect(await store.getByProfileId('profile-b'), hasLength(1));
      },
    );

    test(
      'putAll upserts in one batch with last-wins dedupe',
      skip: !canRun
          ? 'requires macOS with the Isar native library present'
          : false,
      () async {
        final database = await openDatabase();
        final store = IsarFavoriteCollectionStore(database);
        final first = DateTime.utc(2024, 1, 1);
        final second = DateTime.utc(2024, 2, 1);
        await store.writeTxn(() async {
          await store.putAll(<FavoriteCollection>[
            favorite(
              'm-1',
              FavoriteItemType.media,
              addedAt: first,
            ).toCollection(),
            favorite(
              'm-1',
              FavoriteItemType.media,
              addedAt: second,
            ).toCollection(),
          ]);
        });

        final rows = await store.getByProfileId('profile-a');
        expect(rows, hasLength(1));
        // Native Isar round-trips timestamps as local-zone DateTimes, so
        // compare instants rather than the wall-clock representation.
        expect(
          rows.single.addedAt.millisecondsSinceEpoch,
          second.millisecondsSinceEpoch,
        );
      },
    );

    test(
      'aborted write txn rolls back the batch',
      skip: !canRun
          ? 'requires macOS with the Isar native library present'
          : false,
      () async {
        final database = await openDatabase();
        final store = IsarFavoriteCollectionStore(database);
        final moment = DateTime.utc(2024, 3, 1);

        await expectLater(
          store.writeTxn(() async {
            await store.putAll(<FavoriteCollection>[
              favorite(
                'm-1',
                FavoriteItemType.media,
                addedAt: moment,
              ).toCollection(),
            ]);
            throw StateError('boom');
          }),
          throwsStateError,
        );

        expect(await store.getByProfileId('profile-a'), isEmpty);
        expect(await store.getAll(), isEmpty);
      },
    );

    test(
      'item id projection skips row decoding',
      skip: !canRun
          ? 'requires macOS with the Isar native library present'
          : false,
      () async {
        final database = await openDatabase();
        final store = IsarFavoriteCollectionStore(database);
        final moment = DateTime.utc(2024, 3, 1);
        await store.writeTxn(() async {
          await store.putAll(<FavoriteCollection>[
            favorite(
              'm-new',
              FavoriteItemType.media,
              addedAt: moment.add(const Duration(hours: 1)),
            ).toCollection(),
            favorite(
              'm-old',
              FavoriteItemType.media,
              addedAt: moment,
            ).toCollection(),
            favorite(
              'd-1',
              FavoriteItemType.directory,
              addedAt: moment,
            ).toCollection(),
          ]);
        });

        // Oldest-first by default, newest-first on request, directories
        // excluded either way — all without decoding a single row.
        expect(
          await store.getItemIdsByType(
            'profile-a',
            FavoriteItemType.media,
            newestFirst: false,
          ),
          equals(<String>['m-old', 'm-new']),
        );
        expect(
          await store.getItemIdsByType(
            'profile-a',
            FavoriteItemType.media,
            newestFirst: true,
          ),
          equals(<String>['m-new', 'm-old']),
        );
      },
    );

    test(
      'projection survives malformed metadata that breaks model decode',
      skip: !canRun
          ? 'requires macOS with the Isar native library present'
          : false,
      () async {
        final database = await openDatabase();
        final store = IsarFavoriteCollectionStore(database);
        final moment = DateTime.utc(2024, 3, 1);
        final broken = FavoriteCollection(
          itemId: 'm-broken',
          profileId: 'profile-a',
          itemType: FavoriteItemType.media,
          addedAt: moment,
          metadataJson: '{not-json',
        );
        await store.writeTxn(() async {
          await store.putAll(<FavoriteCollection>[broken]);
        });

        // The projection only reads the indexed itemId property, so corrupt
        // metadata cannot break it ...
        expect(
          await store.getItemIdsByType(
            'profile-a',
            FavoriteItemType.media,
            newestFirst: false,
          ),
          equals(<String>['m-broken']),
        );
        // ... while the full model read still fails loudly on the same row.
        final rows = await store.getByProfileId('profile-a');
        expect(rows, hasLength(1));
        expect(() => rows.single.toModel(), throwsFormatException);
      },
    );
  });

  group('IsarFavoritesDataSource over native Isar', () {
    Future<IsarDatabase> seedMediaAndDirectories(IsarDatabase database) async {
      final mediaStore = IsarMediaCollectionStore(database);
      final directoryStore = IsarDirectoryCollectionStore(database);
      final media = MediaModel(
        id: 'media-1',
        path: '/media/media-1.jpg',
        name: 'media-1.jpg',
        type: MediaType.image,
        size: 2048,
        lastModified: DateTime.utc(2024, 2, 1),
        directoryId: 'dir-1',
      ).toCollection();
      final directory = DirectoryModel(
        id: 'dir-1',
        path: '/dir/dir-1',
        name: 'dir-1',
        lastModified: DateTime.utc(2024, 2, 1),
      ).toCollection();
      await database.instance.writeTxn(() async {
        await mediaStore.putAll(<MediaCollection>[media]);
        await directoryStore.putAll(<DirectoryCollection>[directory]);
      });
      return database;
    }

    test(
      'links persist across close and reopen',
      skip: !canRun
          ? 'requires macOS with the Isar native library present'
          : false,
      () async {
        final holder = await Directory.systemTemp.createTemp('fav-links-');
        addTearDown(() async {
          await holder.delete(recursive: true);
        });
        Future<IsarDatabase> open() {
          final database = IsarDatabase(
            schemas: isarCollectionSchemas,
            directoryResolver: () async => holder,
          );
          return database.open(directory: holder).then((_) => database);
        }

        final first = await open();
        await seedMediaAndDirectories(first);
        final writer = IsarFavoritesDataSource(first, profileId: 'profile-a');
        await writer.saveFavorites(<FavoriteModel>[
          favorite(
            'media-1',
            FavoriteItemType.media,
            addedAt: DateTime.utc(2024, 3, 1),
          ),
          favorite(
            'dir-1',
            FavoriteItemType.directory,
            addedAt: DateTime.utc(2024, 3, 2),
          ),
        ]);
        await first.close();

        final second = await open();
        addTearDown(second.close);
        final store = IsarFavoriteCollectionStore(second);
        final rows = await store.getByProfileId('profile-a');
        expect(rows, hasLength(2));

        final mediaRow = rows.firstWhere(
          (row) => row.itemType == FavoriteItemType.media,
        );
        final directoryRow = rows.firstWhere(
          (row) => row.itemType == FavoriteItemType.directory,
        );
        await mediaRow.media.load();
        await directoryRow.directory.load();
        expect(mediaRow.media.value, isNotNull);
        expect(mediaRow.media.value!.mediaId, 'media-1');
        expect(directoryRow.directory.value, isNotNull);
        expect(directoryRow.directory.value!.directoryId, 'dir-1');
      },
    );

    test(
      'addFavorites writes one batch and typeless removal deletes across types',
      skip: !canRun
          ? 'requires macOS with the Isar native library present'
          : false,
      () async {
        final database = await openDatabase();
        final dataSource = IsarFavoritesDataSource(
          database,
          profileId: 'profile-a',
        );
        final moment = DateTime.utc(2024, 3, 1);
        await dataSource.addFavorites(<FavoriteModel>[
          favorite('item-1', FavoriteItemType.media, addedAt: moment),
          // Repeat of the same key with newer metadata wins the batch.
          favorite(
            'item-1',
            FavoriteItemType.media,
            addedAt: moment.add(const Duration(hours: 1)),
          ),
          favorite('item-1', FavoriteItemType.directory, addedAt: moment),
        ]);

        expect(
          (await dataSource.getFavorites()).map((f) => f.itemId).toList(),
          equals(<String>['item-1', 'item-1']),
        );

        await dataSource.removeFavorites(<String>['item-1', 'item-1']);
        expect(await dataSource.getFavorites(), isEmpty);
      },
    );

    test(
      'typed removal keeps the other type and the other profile',
      skip: !canRun
          ? 'requires macOS with the Isar native library present'
          : false,
      () async {
        final database = await openDatabase();
        final dataSource = IsarFavoritesDataSource(
          database,
          profileId: 'profile-a',
        );
        final other = IsarFavoritesDataSource(database, profileId: 'profile-b');
        final moment = DateTime.utc(2024, 3, 1);
        await dataSource.saveFavorites(<FavoriteModel>[
          favorite('item-1', FavoriteItemType.media, addedAt: moment),
          favorite('item-1', FavoriteItemType.directory, addedAt: moment),
        ]);
        await other.saveFavorites(<FavoriteModel>[
          favorite(
            'item-1',
            FavoriteItemType.media,
            profileId: 'profile-b',
            addedAt: moment,
          ),
        ]);

        await dataSource.removeFavorite('item-1', type: FavoriteItemType.media);

        expect(
          (await dataSource.getFavorites()).map((f) => f.itemType).toList(),
          equals(<FavoriteItemType>[FavoriteItemType.directory]),
        );
        expect(await other.getFavorites(), hasLength(1));
      },
    );

    test(
      'id accessors project without decoding and stay oldest-first',
      skip: !canRun
          ? 'requires macOS with the Isar native library present'
          : false,
      () async {
        final database = await openDatabase();
        final dataSource = IsarFavoritesDataSource(
          database,
          profileId: 'profile-a',
        );
        final moment = DateTime.utc(2024, 3, 1);
        await dataSource.saveFavorites(<FavoriteModel>[
          favorite(
            'm-new',
            FavoriteItemType.media,
            addedAt: moment.add(const Duration(hours: 1)),
          ),
          favorite('m-old', FavoriteItemType.media, addedAt: moment),
          favorite('d-1', FavoriteItemType.directory, addedAt: moment),
        ]);

        expect(
          await dataSource.getFavoriteMediaIds(),
          equals(<String>['m-old', 'm-new']),
        );
        expect(
          await dataSource.getFavoriteDirectoryIds(),
          equals(<String>['d-1']),
        );
      },
    );

    test(
      'malformed metadata surfaces as PersistenceError on model reads',
      skip: !canRun
          ? 'requires macOS with the Isar native library present'
          : false,
      () async {
        final database = await openDatabase();
        final store = IsarFavoriteCollectionStore(database);
        final dataSource = IsarFavoritesDataSource(
          database,
          profileId: 'profile-a',
        );
        await store.writeTxn(() async {
          await store.putAll(<FavoriteCollection>[
            FavoriteCollection(
              itemId: 'm-broken',
              profileId: 'profile-a',
              itemType: FavoriteItemType.media,
              addedAt: DateTime.utc(2024, 3, 1),
              metadataJson: '{not-json',
            ),
          ]);
        });

        // Projection still answers; model reads wrap the decode failure.
        expect(
          await dataSource.getFavoriteMediaIds(),
          equals(<String>['m-broken']),
        );
        await expectLater(
          dataSource.getFavorites(),
          throwsA(isA<PersistenceError>()),
        );
      },
    );

    test(
      'duplicate-heavy addFavorites persists last-wins over native Isar',
      skip: !canRun
          ? 'requires macOS with the Isar native library present'
          : false,
      () async {
        final database = await openDatabase();
        final dataSource = IsarFavoritesDataSource(
          database,
          profileId: 'profile-a',
        );
        FavoriteModel versioned(String itemId, int version, DateTime addedAt) {
          return FavoriteModel(
            itemId: itemId,
            profileId: 'profile-a',
            itemType: FavoriteItemType.media,
            addedAt: addedAt,
            metadata: <String, dynamic>{'v': version},
          );
        }

        final jan = DateTime.utc(2024, 1, 1);
        final feb = DateTime.utc(2024, 2, 1);
        await dataSource.addFavorites(<FavoriteModel>[
          versioned('m-dup', 1, jan),
          versioned('m-other', 1, jan),
          versioned('m-dup', 2, jan),
          versioned('m-dup', 3, feb),
          versioned('m-dup', 3, feb),
        ]);

        final rows = await dataSource.getFavorites();
        expect(rows, hasLength(2));
        final dup = rows.firstWhere((fav) => fav.itemId == 'm-dup');
        expect(dup.metadata, equals(<String, dynamic>{'v': 3}));
      },
    );

    test(
      'typeless removal dedupes repeats over native Isar',
      skip: !canRun
          ? 'requires macOS with the Isar native library present'
          : false,
      () async {
        final database = await openDatabase();
        final dataSource = IsarFavoritesDataSource(
          database,
          profileId: 'profile-a',
        );
        final moment = DateTime.utc(2024, 3, 1);
        await dataSource.saveFavorites(<FavoriteModel>[
          favorite('item-1', FavoriteItemType.media, addedAt: moment),
          favorite('item-1', FavoriteItemType.directory, addedAt: moment),
          favorite('item-2', FavoriteItemType.media, addedAt: moment),
        ]);

        await dataSource.removeFavorites(<String>['item-1', 'item-1']);
        await dataSource.removeFavorites(<String>[]);

        // Native Isar round-trips timestamps as local-zone DateTimes, so
        // compare ids rather than full models (see the putAll test above).
        expect(
          (await dataSource.getFavorites()).map((fav) => fav.itemId).toList(),
          equals(<String>['item-2']),
        );
      },
    );
  });
}
