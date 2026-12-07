import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/core/services/isar_database.dart';
import 'package:media_fast_view/features/tagging/data/isar/isar_saved_filter_data_source.dart';
import 'package:media_fast_view/features/tagging/data/isar/saved_filter_collection.dart';
import 'package:media_fast_view/features/tagging/data/models/saved_filter_model.dart';
import 'package:media_fast_view/features/tagging/domain/enums/tag_filter_mode.dart';
import 'package:media_fast_view/features/tagging/domain/enums/tag_media_type_filter.dart';

import '../../../../helpers/in_memory_isar_stores.dart';
import '../../../../helpers/isar_id.dart';
import 'real_isar_test_support.dart';

SavedFilterModel _filter(
  String id, {
  String name = 'Trips',
  DateTime? createdAt,
}) {
  return SavedFilterModel(
    id: id,
    profileId: 'profile-1',
    name: name,
    requiredTagIds: const ['tag-beach'],
    optionalTagIds: const ['tag-family'],
    excludedTagIds: const ['tag-blurry'],
    filterMode: TagFilterMode.hybrid,
    mediaTypeFilter: TagMediaTypeFilter.images,
    directoryPaths: const ['/Photos/2024/Trips'],
    createdAt: createdAt ?? DateTime(2024),
    updatedAt: DateTime(2024, 6),
  );
}

void main() {
  setUpAll(ensureIsarCoreInitialized);

  late FakeIsarDatabase database;
  late InMemorySavedFilterCollectionStore store;
  late IsarSavedFilterDataSource dataSource;

  setUp(() {
    database = FakeIsarDatabase();
    store = InMemorySavedFilterCollectionStore();
    dataSource = IsarSavedFilterDataSource(
      database,
      profileId: 'profile-1',
      storeBuilder: (_) => store,
    );
  });

  group('IsarSavedFilterDataSource', () {
    test('round-trips every field', () async {
      await dataSource.saveFilter(_filter('filter-1'));

      final loaded = (await dataSource.getFilters()).single;

      expect(loaded.id, 'filter-1');
      expect(loaded.name, 'Trips');
      expect(loaded.requiredTagIds, ['tag-beach']);
      expect(loaded.optionalTagIds, ['tag-family']);
      expect(loaded.excludedTagIds, ['tag-blurry']);
      expect(loaded.filterMode, TagFilterMode.hybrid);
      expect(loaded.mediaTypeFilter, TagMediaTypeFilter.images);
      expect(loaded.directoryPaths, ['/Photos/2024/Trips']);
      expect(loaded.createdAt, DateTime(2024));
      expect(loaded.updatedAt, DateTime(2024, 6));
    });

    test('saving the same id replaces rather than duplicates', () async {
      await dataSource.saveFilter(_filter('filter-1', name: 'Trips'));
      await dataSource.saveFilter(_filter('filter-1', name: 'Renamed'));

      final filters = await dataSource.getFilters();
      expect(filters, hasLength(1));
      expect(filters.single.name, 'Renamed');
    });

    test('returns filters oldest first', () async {
      await dataSource.saveFilters([
        _filter('b', name: 'Second', createdAt: DateTime(2024, 2)),
        _filter('a', name: 'First', createdAt: DateTime(2024, 1)),
      ]);

      expect((await dataSource.getFilters()).map((filter) => filter.name), [
        'First',
        'Second',
      ]);
    });

    test('removeFilter deletes by the key the row was stored under', () async {
      // The delete path recomputes the id; if it ever diverged from the
      // collection's own getter it would delete nothing, or the wrong row.
      await dataSource.saveFilter(_filter('filter-1'));
      await dataSource.saveFilter(_filter('filter-2', name: 'Other'));

      await dataSource.removeFilter('filter-1');

      expect((await dataSource.getFilters()).map((filter) => filter.id), [
        'filter-2',
      ]);
    });

    test('is empty to start, and clears', () async {
      expect(await dataSource.getFilters(), isEmpty);

      await dataSource.saveFilter(_filter('filter-1'));
      await dataSource.clearFilters();

      expect(await dataSource.getFilters(), isEmpty);
    });

    test('getFilterById returns the stored filter', () async {
      await dataSource.saveFilter(_filter('filter-1', name: 'Trips'));

      final found = await dataSource.getFilterById('filter-1');

      expect(found, isNotNull);
      expect(found!.id, 'filter-1');
      expect(found.name, 'Trips');
      expect(found.profileId, 'profile-1');
    });

    test('getFilterById returns null for an unknown id', () async {
      await dataSource.saveFilter(_filter('filter-1'));

      expect(await dataSource.getFilterById('missing'), isNull);
    });

    test('getFilterById returns null for another profile filter', () async {
      await store.put(
        _filter(
          'filter-foreign',
        ).copyWith(profileId: 'profile-2').toCollection(),
      );

      expect(await dataSource.getFilterById('filter-foreign'), isNull);
    });

    test('saveFilter stamps the caller profile', () async {
      await dataSource.saveFilter(
        _filter('filter-1').copyWith(profileId: 'profile-2'),
      );

      expect((await dataSource.getFilters()).map((filter) => filter.id), [
        'filter-1',
      ]);
      expect(await store.getByProfileId('profile-2'), isEmpty);
    });

    test(
      'saveFilters with an empty list leaves existing filters untouched',
      () async {
        await dataSource.saveFilter(_filter('filter-1'));

        await dataSource.saveFilters(const []);

        expect((await dataSource.getFilters()).map((filter) => filter.id), [
          'filter-1',
        ]);
      },
    );

    test('clearFilters preserves another profile filters', () async {
      await dataSource.saveFilter(_filter('filter-1'));
      await store.put(
        _filter(
          'filter-foreign',
        ).copyWith(profileId: 'profile-2').toCollection(),
      );

      await dataSource.clearFilters();

      expect(await dataSource.getFilters(), isEmpty);
      expect(
        (await store.getByProfileId(
          'profile-2',
        )).map((filter) => filter.filterId).toList(),
        ['filter-foreign'],
      );
    });
  });

  group(
    'IsarSavedFilterDataSource removeFilter ownership guard (real Isar)',
    () {
      late Directory directory;
      late IsarDatabase database;
      late IsarSavedFilterDataSource dataSource;
      late IsarSavedFilterDataSource foreignDataSource;

      setUp(() async {
        directory = await Directory.systemTemp.createTemp(
          'saved-filter-remove-guard-',
        );
        database = IsarDatabase(
          schemas: const [SavedFilterCollectionSchema],
          name: 'saved-filter-remove-guard',
          directoryResolver: () async => directory,
        );
        dataSource = IsarSavedFilterDataSource(
          database,
          profileId: 'profile-1',
        );
        foreignDataSource = IsarSavedFilterDataSource(
          database,
          profileId: 'profile-2',
        );
      });

      tearDown(() async {
        await database.close();
        if (await directory.exists()) {
          await directory.delete(recursive: true);
        }
      });

      test('removes a filter owned by this profile', () async {
        await dataSource.saveFilter(_filter('filter-own'));
        await dataSource.saveFilter(_filter('filter-keep', name: 'Keep'));

        await dataSource.removeFilter('filter-own');

        expect(
          (await dataSource.getFilters()).map((filter) => filter.id).toList(),
          ['filter-keep'],
        );
      });

      test('leaves a foreign-profile filter intact', () async {
        await foreignDataSource.saveFilter(_filter('filter-foreign'));

        await dataSource.removeFilter('filter-foreign');

        expect(
          (await foreignDataSource.getFilters())
              .map((filter) => filter.id)
              .toList(),
          ['filter-foreign'],
        );
        expect(await dataSource.getFilters(), isEmpty);
      });

      test('missing id is a no-op that keeps existing filters', () async {
        await dataSource.saveFilter(_filter('filter-own'));

        await dataSource.removeFilter('missing');

        expect(
          (await dataSource.getFilters()).map((filter) => filter.id).toList(),
          ['filter-own'],
        );
      });
    },
  );

  group('SavedFilterCollection', () {
    test('keys on the shared Isar id helper', () async {
      final collection = _filter('filter-1').toCollection();

      expect(collection.id, isarIdForString('filter-1'));
      expect(collection.id, savedFilterCollectionId('filter-1'));
      expect(collection.id, isNonNegative);
    });

    test('round-trips back to an equal model', () {
      final model = _filter('filter-1');

      expect(model.toCollection().toModel(), model);
    });
  });
}
