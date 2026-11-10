import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/core/services/isar_database.dart';
import 'package:media_fast_view/features/tagging/data/isar/isar_saved_filter_data_source.dart';
import 'package:media_fast_view/features/tagging/data/isar/saved_filter_collection.dart';
import 'package:media_fast_view/features/tagging/data/models/saved_filter_model.dart';
import 'package:media_fast_view/features/tagging/domain/enums/tag_filter_mode.dart';
import 'package:media_fast_view/features/tagging/domain/enums/tag_media_type_filter.dart';

import 'real_isar_test_support.dart';

/// Executes the real [IsarSavedFilterCollectionStore] adapter against a real
/// Isar instance: the in-memory stores used elsewhere never run the
/// `where().profileIdEqualTo` query clauses, so only these tests prove the
/// indexed read and scoped-delete paths return and remove the right rows.
void main() {
  setUpAll(ensureIsarCoreInitialized);

  late Directory directory;
  late IsarDatabase database;
  late IsarSavedFilterCollectionStore store;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('saved-filter-store-');
    database = IsarDatabase(
      schemas: const [SavedFilterCollectionSchema],
      name: 'saved-filter-store',
      directoryResolver: () async => directory,
    );
    await database.open();
    store = IsarSavedFilterCollectionStore(database);
  });

  tearDown(() async {
    await database.close();
    if (await directory.exists()) {
      await directory.delete(recursive: true);
    }
  });

  SavedFilterCollection filter(
    String filterId,
    String profileId, {
    String? name,
  }) {
    return SavedFilterModel(
      id: filterId,
      profileId: profileId,
      name: name ?? 'Filter $filterId',
      requiredTagIds: const ['tag-a'],
      optionalTagIds: const ['tag-b'],
      excludedTagIds: const ['tag-c'],
      filterMode: TagFilterMode.all,
      mediaTypeFilter: TagMediaTypeFilter.images,
      directoryPaths: const ['/Photos'],
      createdAt: DateTime.utc(2024, 1, 1),
      updatedAt: DateTime.utc(2024, 6, 1),
    ).toCollection();
  }

  test('getByProfileId returns only rows owned by the profile', () async {
    await store.writeTxn(() async {
      await store.putAll([
        filter('filter-a1', 'profile-a'),
        filter('filter-a2', 'profile-a'),
        filter('filter-b1', 'profile-b'),
      ]);
    });

    final rows = await store.getByProfileId('profile-a');

    expect(
      rows.map((row) => row.filterId).toSet(),
      {'filter-a1', 'filter-a2'},
    );
    expect(
      rows.map((row) => row.profileId).toSet(),
      {'profile-a'},
    );
  });

  test('getByProfileId returns empty when the profile owns nothing', () async {
    await store.writeTxn(() async {
      await store.put(filter('filter-b1', 'profile-b'));
    });

    expect(await store.getByProfileId('profile-a'), isEmpty);
  });

  test('getById round-trips the row and misses unknown ids', () async {
    await store.writeTxn(() async {
      await store.put(filter('filter-1', 'profile-a', name: 'Trips'));
    });

    final found = await store.getById(savedFilterCollectionId('filter-1'));
    expect(found, isNotNull);
    expect(found!.filterId, 'filter-1');
    expect(found.name, 'Trips');

    expect(await store.getById(savedFilterCollectionId('missing')), isNull);
  });

  test('deleteByProfileId removes only that profile rows', () async {
    await store.writeTxn(() async {
      await store.putAll([
        filter('filter-a1', 'profile-a'),
        filter('filter-a2', 'profile-a'),
        filter('filter-b1', 'profile-b'),
      ]);
    });

    await store.writeTxn(() async {
      await store.deleteByProfileId('profile-a');
    });

    expect(await store.getByProfileId('profile-a'), isEmpty);
    expect(
      (await store.getByProfileId('profile-b'))
          .map((row) => row.filterId)
          .toList(),
      ['filter-b1'],
    );
    expect(
      (await store.getAll()).map((row) => row.filterId).toList(),
      ['filter-b1'],
    );
  });

  test('deleteById removes exactly one row', () async {
    await store.writeTxn(() async {
      await store.putAll([
        filter('filter-1', 'profile-a'),
        filter('filter-2', 'profile-a'),
      ]);
    });

    await store.writeTxn(() async {
      await store.deleteById(savedFilterCollectionId('filter-1'));
    });

    expect(
      (await store.getAll()).map((row) => row.filterId).toList(),
      ['filter-2'],
    );
  });

  test('put replaces the row stored under the same filter id', () async {
    await store.writeTxn(() async {
      await store.put(filter('filter-1', 'profile-a', name: 'Before'));
      await store.put(filter('filter-1', 'profile-a', name: 'After'));
    });

    final rows = await store.getAll();
    expect(rows, hasLength(1));
    expect(rows.single.name, 'After');
  });
}
