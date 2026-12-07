import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:isar/isar.dart';
import 'package:media_fast_view/core/services/isar_database.dart';
import 'package:media_fast_view/features/profiles/data/isar/isar_profile_data_source.dart';
import 'package:media_fast_view/features/profiles/data/isar/profile_collection.dart';
import 'package:media_fast_view/features/profiles/data/models/profile_model.dart';
import 'package:media_fast_view/features/profiles/data/repositories/profile_repository_impl.dart';
import 'package:media_fast_view/features/profiles/domain/entities/profile_entity.dart';

/// Stands in for the native Isar instance. Only [isOpen] is ever consulted by
/// [IsarDatabase]: the repository under test reaches the rows through
/// [_InMemoryProfileStore], never through Isar itself.
class _StubIsar implements Isar {
  @override
  bool get isOpen => true;

  @override
  Future<bool> close({bool deleteFromDisk = false}) async => true;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// In-memory [ProfileCollectionStore] mirroring production semantics: rows are
/// keyed by the collection's computed Isar id, so a `put` of an existing id
/// replaces the row and `deleteById` addresses exactly that key.
class _InMemoryProfileStore implements ProfileCollectionStore {
  final Map<Id, ProfileCollection> rows = <Id, ProfileCollection>{};

  @override
  Future<List<ProfileCollection>> getAll() async {
    return rows.values.map(_clone).toList(growable: false);
  }

  @override
  Future<void> put(ProfileCollection profile) async {
    rows[profile.id] = _clone(profile);
  }

  @override
  Future<void> putAll(List<ProfileCollection> profiles) async {
    for (final profile in profiles) {
      await put(profile);
    }
  }

  @override
  Future<void> clear() async {
    rows.clear();
  }

  @override
  Future<void> deleteById(Id id) async {
    rows.remove(id);
  }

  @override
  Future<T> writeTxn<T>(Future<T> Function() action) => action();

  ProfileCollection _clone(ProfileCollection profile) =>
      profile.toModel().toCollection();
}

void main() {
  late _InMemoryProfileStore store;
  late IsarDatabase database;
  late ProfileRepositoryImpl repository;

  setUp(() {
    store = _InMemoryProfileStore();
    database = IsarDatabase(
      schemas: const <CollectionSchema<dynamic>>[],
      directoryResolver: () async => Directory.systemTemp,
      openIsar:
          (
            List<CollectionSchema<dynamic>> schemas, {
            required String directory,
            String name = Isar.defaultName,
          }) async => _StubIsar(),
    );
    repository = ProfileRepositoryImpl(
      IsarProfileDataSource(database, storeBuilder: (_) => store),
    );
    addTearDown(() {
      unawaited(database.close());
    });
  });

  // NOTE: ProfileEntity.== compares ids only, so every assertion below pins
  // each of the four fields explicitly instead of comparing entities.
  test('getProfiles maps every stored field onto the entities', () async {
    await store.put(
      ProfileModel(
        id: 'p-a',
        name: 'Work',
        sortOrder: 2,
        createdAt: DateTime(2024, 1, 10),
      ).toCollection(),
    );
    await store.put(
      ProfileModel(
        id: 'p-b',
        name: 'Personal',
        sortOrder: 1,
        createdAt: DateTime(2024, 2, 20),
      ).toCollection(),
    );

    final entities = await repository.getProfiles();

    expect(entities, hasLength(2));
    final work = entities.firstWhere((entity) => entity.id == 'p-a');
    expect(work.id, 'p-a');
    expect(work.name, 'Work');
    expect(work.sortOrder, 2);
    expect(work.createdAt, DateTime(2024, 1, 10));
    final personal = entities.firstWhere((entity) => entity.id == 'p-b');
    expect(personal.id, 'p-b');
    expect(personal.name, 'Personal');
    expect(personal.sortOrder, 1);
    expect(personal.createdAt, DateTime(2024, 2, 20));
  });

  test('getProfiles returns empty when nothing is stored', () async {
    expect(await repository.getProfiles(), isEmpty);
  });

  test(
    'saveProfile persists every entity field through the data source',
    () async {
      final createdAt = DateTime(2024, 7, 8, 9, 10, 11);
      await repository.saveProfile(
        ProfileEntity(
          id: 'p-a',
          name: 'Work',
          sortOrder: 4,
          createdAt: createdAt,
        ),
      );

      final rows = await store.getAll();
      expect(rows, hasLength(1));
      expect(rows.single.profileId, 'p-a');
      expect(rows.single.name, 'Work');
      expect(rows.single.sortOrder, 4);
      expect(rows.single.createdAt, createdAt);
    },
  );

  test('saveProfile round-trips back through getProfiles unchanged', () async {
    final createdAt = DateTime(2024, 3, 4, 5, 6, 7);
    final entity = ProfileEntity(
      id: 'p-a',
      name: 'Travel',
      sortOrder: 7,
      createdAt: createdAt,
    );

    await repository.saveProfile(entity);
    final entities = await repository.getProfiles();

    expect(entities, hasLength(1));
    expect(entities.single.id, 'p-a');
    expect(entities.single.name, 'Travel');
    expect(entities.single.sortOrder, 7);
    expect(entities.single.createdAt, createdAt);
  });

  test('saveProfile replaces the row stored under the same id', () async {
    await repository.saveProfile(
      ProfileEntity(
        id: 'p-a',
        name: 'Old',
        sortOrder: 1,
        createdAt: DateTime(2024, 1, 1),
      ),
    );
    await repository.saveProfile(
      ProfileEntity(
        id: 'p-a',
        name: 'New',
        sortOrder: 9,
        createdAt: DateTime(2024, 8, 1),
      ),
    );

    final entities = await repository.getProfiles();
    expect(entities, hasLength(1));
    expect(entities.single.id, 'p-a');
    expect(entities.single.name, 'New');
    expect(entities.single.sortOrder, 9);
    expect(entities.single.createdAt, DateTime(2024, 8, 1));
  });

  test('removeProfile deletes only the targeted row', () async {
    await repository.saveProfile(
      ProfileEntity(
        id: 'p-keep',
        name: 'Keep',
        sortOrder: 0,
        createdAt: DateTime(2024, 1, 1),
      ),
    );
    await repository.saveProfile(
      ProfileEntity(
        id: 'p-drop',
        name: 'Drop',
        sortOrder: 1,
        createdAt: DateTime(2024, 2, 1),
      ),
    );

    await repository.removeProfile('p-drop');

    final entities = await repository.getProfiles();
    expect(entities, hasLength(1));
    expect(entities.single.id, 'p-keep');
    expect(entities.single.name, 'Keep');
    expect(entities.single.sortOrder, 0);
    expect(entities.single.createdAt, DateTime(2024, 1, 1));
  });

  test(
    'removeProfile of an unknown id leaves existing rows untouched',
    () async {
      await repository.saveProfile(
        ProfileEntity(
          id: 'p-only',
          name: 'Only',
          sortOrder: 0,
          createdAt: DateTime(2024, 1, 1),
        ),
      );

      await repository.removeProfile('p-missing');

      final entities = await repository.getProfiles();
      expect(entities, hasLength(1));
      expect(entities.single.id, 'p-only');
      expect(entities.single.name, 'Only');
    },
  );
}
