import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:isar/isar.dart';
import 'package:media_fast_view/core/services/isar_database.dart';
import 'package:media_fast_view/features/tagging/data/isar/isar_saved_filter_data_source.dart';
import 'package:media_fast_view/features/tagging/data/isar/saved_filter_collection.dart';
import 'package:media_fast_view/features/tagging/data/models/saved_filter_model.dart';
import 'package:media_fast_view/features/tagging/data/repositories/saved_filter_repository_impl.dart';
import 'package:media_fast_view/features/tagging/domain/entities/saved_filter_entity.dart';
import 'package:media_fast_view/features/tagging/domain/enums/tag_filter_mode.dart';
import 'package:media_fast_view/features/tagging/domain/enums/tag_media_type_filter.dart';

import '../isar/real_isar_test_support.dart';

/// Delegates to a real [IsarSavedFilterCollectionStore] while counting calls,
/// so tests prove the repository issues the expected number of batch writes
/// alongside asserting the persisted outcomes.
class _CountingSavedFilterStore implements SavedFilterCollectionStore {
  _CountingSavedFilterStore(this._inner);

  final SavedFilterCollectionStore _inner;

  int getAllCalls = 0;
  int getByProfileIdCalls = 0;
  int getByIdCalls = 0;
  int putCalls = 0;
  int putAllCalls = 0;

  @override
  Future<List<SavedFilterCollection>> getAll() {
    getAllCalls++;
    return _inner.getAll();
  }

  @override
  Future<List<SavedFilterCollection>> getByProfileId(String profileId) {
    getByProfileIdCalls++;
    return _inner.getByProfileId(profileId);
  }

  @override
  Future<SavedFilterCollection?> getById(Id id) {
    getByIdCalls++;
    return _inner.getById(id);
  }

  @override
  Future<void> put(SavedFilterCollection filter) {
    putCalls++;
    return _inner.put(filter);
  }

  @override
  Future<void> putAll(List<SavedFilterCollection> filters) {
    putAllCalls++;
    return _inner.putAll(filters);
  }

  @override
  Future<void> clear() => _inner.clear();

  @override
  Future<void> deleteById(Id id) => _inner.deleteById(id);

  @override
  Future<void> deleteByProfileId(String profileId) =>
      _inner.deleteByProfileId(profileId);

  @override
  Future<T> writeTxn<T>(Future<T> Function() action) => _inner.writeTxn(action);
}

SavedFilterEntity _entity(
  String id, {
  Set<String> required = const {},
  Set<String> optional = const {},
  Set<String> excluded = const {},
  DateTime? createdAt,
}) {
  final created = createdAt ?? DateTime.utc(2024, 1, 1);
  return SavedFilterEntity(
    id: id,
    name: 'Filter $id',
    definition: SavedFilterDefinition(
      requiredTagIds: required,
      optionalTagIds: optional,
      excludedTagIds: excluded,
      filterMode: TagFilterMode.any,
      mediaTypeFilter: TagMediaTypeFilter.all,
      directoryPaths: const {'/Photos'},
    ),
    createdAt: created,
    updatedAt: created,
  );
}

/// Exercises the real [SavedFilterRepositoryImpl] over a real data source and
/// a real Isar instance: the only stand-in is the directory the database file
/// lives in. A counting store decorator proves the single-row lookup and
/// single-batch rewrite paths by operation count, next to output assertions.
void main() {
  setUpAll(ensureIsarCoreInitialized);

  late Directory directory;
  late IsarDatabase database;
  late _CountingSavedFilterStore store;
  late IsarSavedFilterDataSource dataSource;
  late SavedFilterRepositoryImpl repository;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('saved-filter-repo-');
    database = IsarDatabase(
      schemas: const [SavedFilterCollectionSchema],
      name: 'saved-filter-repo',
      directoryResolver: () async => directory,
    );
    store = _CountingSavedFilterStore(IsarSavedFilterCollectionStore(database));
    dataSource = IsarSavedFilterDataSource(
      database,
      profileId: 'profile-1',
      storeBuilder: (_) => store,
    );
    repository = SavedFilterRepositoryImpl(dataSource);
  });

  tearDown(() async {
    await database.close();
    if (await directory.exists()) {
      await directory.delete(recursive: true);
    }
  });

  test(
    'getFilterById loads the stored filter through one primary-key read',
    () async {
      await repository.saveFilter(
        _entity('filter-1', required: {'tag-a'}, excluded: {'tag-b'}),
      );
      store.getByIdCalls = 0;
      store.getByProfileIdCalls = 0;

      final found = await repository.getFilterById('filter-1');

      expect(found, isNotNull);
      expect(found!.id, 'filter-1');
      expect(found.name, 'Filter filter-1');
      expect(found.definition.requiredTagIds, {'tag-a'});
      expect(found.definition.excludedTagIds, {'tag-b'});
      expect(found.definition.directoryPaths, {'/Photos'});
      expect(store.getByIdCalls, 1);
      expect(store.getByProfileIdCalls, 0);
    },
  );

  test('getFilterById returns null for a missing id', () async {
    await repository.saveFilter(_entity('filter-1'));

    expect(await repository.getFilterById('missing'), isNull);
  });

  test('getFilterById returns null for another profile row', () async {
    final foreign = IsarSavedFilterDataSource(
      database,
      profileId: 'profile-2',
      storeBuilder: (_) => store,
    );
    await foreign.saveFilter(
      SavedFilterModel(
        id: 'filter-foreign',
        profileId: 'profile-2',
        name: 'Foreign',
        requiredTagIds: const ['tag-a'],
        optionalTagIds: const [],
        excludedTagIds: const [],
        filterMode: TagFilterMode.any,
        mediaTypeFilter: TagMediaTypeFilter.all,
        directoryPaths: const [],
        createdAt: DateTime.utc(2024, 1, 1),
        updatedAt: DateTime.utc(2024, 1, 1),
      ),
    );

    expect(await repository.getFilterById('filter-foreign'), isNull);
  });

  test(
    'rewriteTagId rewrites all three reference sets with target dedup',
    () async {
      await repository.saveFilter(
        _entity(
          'filter-1',
          required: {'tag-source'},
          optional: {'tag-source', 'tag-target', 'tag-keep'},
          excluded: {'tag-source'},
        ),
      );

      await repository.rewriteTagId(
        sourceTagId: 'tag-source',
        targetTagId: 'tag-target',
      );

      final updated = await repository.getFilterById('filter-1');
      expect(updated, isNotNull);
      expect(updated!.definition.requiredTagIds, {'tag-target'});
      // The filter already named the target in `optional`: it must appear once.
      expect(updated.definition.optionalTagIds, {'tag-target', 'tag-keep'});
      expect(updated.definition.excludedTagIds, {'tag-target'});
    },
  );

  test('rewriteTagId skips untouched filters and writes one batch', () async {
    await repository.saveFilter(
      _entity(
        'changed',
        required: {'tag-source'},
        createdAt: DateTime.utc(2024),
      ),
    );
    await repository.saveFilter(
      _entity(
        'untouched',
        required: {'tag-other'},
        optional: {'tag-else'},
        createdAt: DateTime.utc(2023),
      ),
    );
    final beforeChanged = (await repository.getFilters()).firstWhere(
      (filter) => filter.id == 'changed',
    );
    final beforeUntouched = (await repository.getFilters()).firstWhere(
      (filter) => filter.id == 'untouched',
    );
    store.putAllCalls = 0;
    store.putCalls = 0;

    await repository.rewriteTagId(
      sourceTagId: 'tag-source',
      targetTagId: 'tag-target',
    );

    final after = await repository.getFilters();
    expect(after, hasLength(2));
    final changed = after.firstWhere((filter) => filter.id == 'changed');
    expect(changed.definition.requiredTagIds, {'tag-target'});
    // The rewrite stamps the filter it touched: its updatedAt never moves
    // backwards relative to its own pre-rewrite value.
    expect(
      changed.updatedAt.microsecondsSinceEpoch,
      greaterThanOrEqualTo(beforeChanged.updatedAt.microsecondsSinceEpoch),
    );
    // The untouched filter is re-read byte-identical: same instant, same
    // definition, same name — no silent rewrite.
    final untouched = after.firstWhere((filter) => filter.id == 'untouched');
    expect(
      untouched.updatedAt.microsecondsSinceEpoch,
      beforeUntouched.updatedAt.microsecondsSinceEpoch,
    );
    expect(untouched.definition, beforeUntouched.definition);
    expect(untouched.name, beforeUntouched.name);
    expect(untouched.createdAt, beforeUntouched.createdAt);
    expect(store.putAllCalls, 1);
    expect(store.putCalls, 0);
  });

  test(
    'rewriteTagId writes nothing when no filter references the tag',
    () async {
      await repository.saveFilter(_entity('filter-1', required: {'tag-other'}));
      store.putAllCalls = 0;
      store.putCalls = 0;

      await repository.rewriteTagId(
        sourceTagId: 'tag-source',
        targetTagId: 'tag-target',
      );

      expect(store.putAllCalls, 0);
      expect(store.putCalls, 0);
      expect(
        (await repository.getFilterById('filter-1'))!.definition.requiredTagIds,
        {'tag-other'},
      );
    },
  );

  test(
    'removeTagId strips the tag from every set but keeps the filters',
    () async {
      await repository.saveFilter(
        _entity(
          'filter-1',
          required: {'tag-gone', 'tag-keep'},
          optional: {'tag-gone'},
          excluded: {'tag-gone'},
        ),
      );
      await repository.saveFilter(_entity('other', required: {'tag-keep'}));
      store.putAllCalls = 0;
      store.putCalls = 0;

      await repository.removeTagId('tag-gone');

      final updated = await repository.getFilterById('filter-1');
      expect(updated, isNotNull);
      expect(updated!.definition.requiredTagIds, {'tag-keep'});
      expect(updated.definition.optionalTagIds, isEmpty);
      expect(updated.definition.excludedTagIds, isEmpty);
      // Emptied filters are kept, not deleted.
      expect(await repository.getFilterById('other'), isNotNull);
      expect(store.putAllCalls, 1);
      expect(store.putCalls, 0);
    },
  );
}
