import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:isar/isar.dart';
import 'package:media_fast_view/core/error/app_error.dart';
import 'package:media_fast_view/core/services/isar_database.dart';
import 'package:media_fast_view/features/profiles/data/isar/isar_profile_data_source.dart';
import 'package:media_fast_view/features/profiles/data/isar/profile_collection.dart';
import 'package:media_fast_view/features/profiles/data/models/profile_model.dart';

/// Stands in for the native Isar instance. Only [isOpen] is ever consulted by
/// [IsarDatabase]: the data source under test talks to [_InMemoryProfileStore],
/// never to Isar itself.
class _StubIsar implements Isar {
  bool _open = true;

  @override
  bool get isOpen => _open;

  @override
  Future<bool> close({bool deleteFromDisk = false}) async {
    _open = false;
    return true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// In-memory [ProfileCollectionStore] mirroring production semantics: rows are
/// keyed by the collection's computed Isar id, so `deleteById` lines up with
/// the id production hands it and a `put` of an existing id replaces the row
/// instead of adding a second one.
class _InMemoryProfileStore implements ProfileCollectionStore {
  final Map<Id, ProfileCollection> rows = <Id, ProfileCollection>{};

  /// If set, [getAll] throws it instead of returning rows.
  Object? getAllError;

  /// If set, [put] throws it instead of storing the row.
  Object? putError;

  /// If set, [deleteById] throws it instead of removing the row.
  Object? deleteError;

  @override
  Future<List<ProfileCollection>> getAll() async {
    final error = getAllError;
    if (error != null) {
      throw error;
    }
    return rows.values.map(_clone).toList(growable: false);
  }

  @override
  Future<void> put(ProfileCollection profile) async {
    final error = putError;
    if (error != null) {
      throw error;
    }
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
    final error = deleteError;
    if (error != null) {
      throw error;
    }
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
  late IsarProfileDataSource dataSource;
  late int openCalls;

  setUp(() {
    store = _InMemoryProfileStore();
    openCalls = 0;
    database = IsarDatabase(
      schemas: const <CollectionSchema<dynamic>>[],
      directoryResolver: () async => Directory.systemTemp,
      openIsar:
          (
            List<CollectionSchema<dynamic>> schemas, {
            required String directory,
            String name = Isar.defaultName,
          }) async {
            openCalls++;
            return _StubIsar();
          },
    );
    dataSource = IsarProfileDataSource(database, storeBuilder: (_) => store);
    addTearDown(() {
      unawaited(database.close());
    });
  });

  ProfileModel makeModel(
    String id, {
    String? name,
    int sortOrder = 0,
    DateTime? createdAt,
  }) {
    return ProfileModel(
      id: id,
      name: name ?? 'Profile $id',
      sortOrder: sortOrder,
      createdAt: createdAt ?? DateTime(2024, 1, 1),
    );
  }

  test(
    'opens a closed database on first use and returns no profiles',
    () async {
      expect(database.isOpen, isFalse);

      final profiles = await dataSource.getProfiles();

      expect(profiles, isEmpty);
      expect(database.isOpen, isTrue);
      expect(openCalls, 1);
    },
  );

  test('orders profiles by sortOrder, not insertion order', () async {
    await dataSource.saveProfile(makeModel('p-last', sortOrder: 2));
    await dataSource.saveProfile(makeModel('p-first', sortOrder: 0));
    await dataSource.saveProfile(makeModel('p-middle', sortOrder: 1));

    final profiles = await dataSource.getProfiles();

    expect(profiles.map((profile) => profile.id).toList(), <String>[
      'p-first',
      'p-middle',
      'p-last',
    ]);
    expect(openCalls, 1, reason: 'one open serves every call');
  });

  test('breaks sortOrder ties by createdAt', () async {
    await dataSource.saveProfile(
      makeModel('p-newer', sortOrder: 0, createdAt: DateTime(2024, 3, 1)),
    );
    await dataSource.saveProfile(
      makeModel('p-older', sortOrder: 0, createdAt: DateTime(2024, 1, 1)),
    );
    await dataSource.saveProfile(
      makeModel('p-mid', sortOrder: 0, createdAt: DateTime(2024, 2, 1)),
    );

    final profiles = await dataSource.getProfiles();

    expect(profiles.map((profile) => profile.id).toList(), <String>[
      'p-older',
      'p-mid',
      'p-newer',
    ]);
  });

  test('round-trips every field of a saved profile', () async {
    final createdAt = DateTime(2024, 5, 6, 7, 8, 9);
    await dataSource.saveProfile(
      makeModel('p-a', name: 'Work', sortOrder: 3, createdAt: createdAt),
    );

    final profiles = await dataSource.getProfiles();

    expect(profiles, hasLength(1));
    expect(profiles.single.id, 'p-a');
    expect(profiles.single.name, 'Work');
    expect(profiles.single.sortOrder, 3);
    expect(profiles.single.createdAt, createdAt);
  });

  test(
    'saving an existing id replaces the row without duplicating it',
    () async {
      await dataSource.saveProfile(makeModel('p-a', name: 'Old', sortOrder: 5));
      await dataSource.saveProfile(
        makeModel(
          'p-a',
          name: 'New',
          sortOrder: 1,
          createdAt: DateTime(2024, 6, 1),
        ),
      );

      final profiles = await dataSource.getProfiles();

      expect(profiles, hasLength(1));
      expect(profiles.single.id, 'p-a');
      expect(profiles.single.name, 'New');
      expect(profiles.single.sortOrder, 1);
      expect(profiles.single.createdAt, DateTime(2024, 6, 1));
      expect(store.rows, hasLength(1));
    },
  );

  test('delete removes only the row stored under the computed key', () async {
    await dataSource.saveProfile(
      makeModel('p-keep', name: 'Keep', sortOrder: 0),
    );
    await dataSource.saveProfile(
      makeModel('p-drop', name: 'Drop', sortOrder: 1),
    );

    await dataSource.removeProfile('p-drop');

    final profiles = await dataSource.getProfiles();
    expect(profiles, hasLength(1));
    expect(profiles.single.id, 'p-keep');
    expect(profiles.single.name, 'Keep');
    expect(store.rows.keys.single, profileCollectionId('p-keep'));
  });

  test('deleting an unknown id leaves existing rows untouched', () async {
    await dataSource.saveProfile(makeModel('p-only', name: 'Only'));

    await dataSource.removeProfile('p-missing');

    final profiles = await dataSource.getProfiles();
    expect(profiles, hasLength(1));
    expect(profiles.single.id, 'p-only');
  });

  test('reopens the database after it was closed', () async {
    await dataSource.saveProfile(makeModel('p-a', name: 'Persisted'));
    expect(openCalls, 1);

    await database.close();
    expect(database.isOpen, isFalse);

    final profiles = await dataSource.getProfiles();

    expect(database.isOpen, isTrue);
    expect(openCalls, 2);
    expect(profiles, hasLength(1));
    expect(profiles.single.id, 'p-a');
    expect(profiles.single.name, 'Persisted');
  });

  test('maps a load failure to PersistenceError', () async {
    store.getAllError = StateError('disk gone');

    await expectLater(
      dataSource.getProfiles(),
      throwsA(
        isA<PersistenceError>().having(
          (error) => error.message,
          'message',
          contains('Failed to load profiles'),
        ),
      ),
    );
  });

  test('maps a save failure to PersistenceError', () async {
    store.putError = StateError('disk gone');

    await expectLater(
      dataSource.saveProfile(makeModel('p-a')),
      throwsA(
        isA<PersistenceError>().having(
          (error) => error.message,
          'message',
          contains('Failed to save profile'),
        ),
      ),
    );
  });

  test('maps a remove failure to PersistenceError', () async {
    store.deleteError = StateError('disk gone');

    await expectLater(
      dataSource.removeProfile('p-a'),
      throwsA(
        isA<PersistenceError>().having(
          (error) => error.message,
          'message',
          contains('Failed to remove profile'),
        ),
      ),
    );
  });
}
