import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:isar/isar.dart';
import 'package:media_fast_view/core/error/app_error.dart';
import 'package:media_fast_view/core/services/isar_database.dart';
import 'package:media_fast_view/core/services/isar_profile_migration.dart';
import 'package:media_fast_view/features/profiles/data/active_profile_store.dart';
import 'package:media_fast_view/features/profiles/data/isar/isar_profile_data_source.dart';
import 'package:media_fast_view/features/profiles/data/isar/profile_collection.dart';
import 'package:media_fast_view/features/profiles/data/models/profile_model.dart';
import 'package:media_fast_view/features/profiles/domain/profile_bootstrap.dart';

/// Stands in for the native Isar instance. Only [isOpen] is ever consulted:
/// the data source short-circuits on it and never touches the instance, and
/// the bootstrap discards the value [IsarDatabase.open] completes with.
class _StubIsar implements Isar {
  @override
  bool get isOpen => true;

  @override
  Future<bool> close({bool deleteFromDisk = false}) async => true;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// In-memory [ProfileCollectionStore] mirroring production semantics: rows
/// are keyed by the collection's computed Isar id, so `deleteById` lines up
/// with whatever id production hands it.
class _InMemoryProfileStore implements ProfileCollectionStore {
  final Map<Id, ProfileCollection> rows = <Id, ProfileCollection>{};

  /// Awaited at the top of [getAll]; tests complete it to release the op.
  Completer<void>? getAllGate;

  /// If set, [getAll] throws it instead of returning rows.
  Object? getAllError;

  bool getAllCalled = false;
  bool getAllFinished = false;

  void Function(String event)? onEvent;

  @override
  Future<List<ProfileCollection>> getAll() async {
    getAllCalled = true;
    onEvent?.call('profiles.getAll');
    try {
      final gate = getAllGate;
      if (gate != null) {
        await gate.future;
      }
      final error = getAllError;
      if (error != null) {
        throw error;
      }
      return rows.values.map(_clone).toList(growable: false);
    } finally {
      getAllFinished = true;
    }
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

/// In-memory [ActiveProfileStore] boundary. Returns the seeded id raw on
/// purpose: production maps an empty string to null, but the bootstrap must
/// fall back to the first profile either way.
class _FakeActiveProfileStore extends ActiveProfileStore {
  _FakeActiveProfileStore([this._stored]);

  String? _stored;
  int readCalls = 0;
  int writeCalls = 0;
  String? lastWritten;
  bool readFinished = false;

  /// Awaited at the top of [read]; tests complete it to release the op.
  Completer<void>? readGate;

  /// If set, [read] throws it instead of returning the stored id.
  Object? readError;

  void Function(String event)? onEvent;

  @override
  Future<String?> read() async {
    readCalls++;
    onEvent?.call('store.read');
    try {
      final gate = readGate;
      if (gate != null) {
        await gate.future;
      }
      final error = readError;
      if (error != null) {
        throw error;
      }
      return _stored;
    } finally {
      readFinished = true;
    }
  }

  @override
  Future<void> write(String profileId) async {
    writeCalls++;
    lastWritten = profileId;
    _stored = profileId;
  }
}

class _Harness {
  _Harness({String? stored}) : store = _FakeActiveProfileStore(stored) {
    collectionStore.onEvent = events.add;
    store.onEvent = events.add;
  }

  final _FakeActiveProfileStore store;
  final _InMemoryProfileStore collectionStore = _InMemoryProfileStore();
  final _StubIsar stubIsar = _StubIsar();
  final List<String> events = <String>[];

  /// Awaited inside the injected `openIsar`; tests hold it to prove nothing
  /// runs before `open()` — the migration barrier — completes.
  Completer<void>? openGate;
  int openCalls = 0;
  bool migrationRan = false;

  late final IsarDatabase database = IsarDatabase(
    schemas: const <CollectionSchema<dynamic>>[],
    directoryResolver: () async => Directory.systemTemp,
    openIsar:
        (
          List<CollectionSchema<dynamic>> schemas, {
          required String directory,
          String name = Isar.defaultName,
        }) async {
          openCalls++;
          final gate = openGate;
          if (gate != null) {
            await gate.future;
          }
          return stubIsar;
        },
    migrate: (Isar isar, Future<void> Function() backUp) async {
      events.add('migrate');
      migrationRan = true;
    },
  );

  late final IsarProfileDataSource dataSource = IsarProfileDataSource(
    database,
    storeBuilder: (_) => collectionStore,
  );

  late final ProfileBootstrap bootstrap = ProfileBootstrap(
    database: database,
    profiles: dataSource,
    store: store,
  );

  Future<void> seedProfile(
    String id, {
    required int sortOrder,
    required DateTime createdAt,
  }) {
    return collectionStore.put(
      ProfileModel(
        id: id,
        name: 'Profile $id',
        sortOrder: sortOrder,
        createdAt: createdAt,
      ).toCollection(),
    );
  }

  /// Two profiles where switcher order disagrees with creation order, so the
  /// fallback choice proves the sort rather than insertion order.
  Future<void> seedTwoProfiles() async {
    await seedProfile(
      'p-second',
      sortOrder: 1,
      createdAt: DateTime(2024, 1, 1),
    );
    await seedProfile('p-first', sortOrder: 0, createdAt: DateTime(2024, 2, 1));
  }
}

/// Lets already-started async work drain without asserting anything about
/// timing: the operations under test are released by completers, never by
/// clocks, so any finite number of yields is enough for unblocked work to
/// finish.
Future<void> _yield([int times = 3]) async {
  for (var i = 0; i < times; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  group('ProfileBootstrap.resolve', () {
    test(
      'resolves the stored id when it names a profile, without writing',
      () async {
        final harness = _Harness(stored: 'p-second');
        addTearDown(() {
          unawaited(harness.database.close());
        });
        await harness.seedTwoProfiles();

        final resolved = await harness.bootstrap.resolve();

        expect(resolved, 'p-second');
        expect(harness.store.writeCalls, 0);
        expect(harness.database.isOpen, isTrue);
        expect(
          harness.openCalls,
          1,
          reason: 'a single open serves every reader',
        );
        expect(harness.migrationRan, isTrue);
        expect(
          harness.collectionStore.rows.keys,
          containsAll(<Id>[
            profileCollectionId('p-first'),
            profileCollectionId('p-second'),
          ]),
          reason: 'resolution must not add or drop rows',
        );
      },
    );

    test(
      'falls back to the first profile in switcher order when absent',
      () async {
        final harness = _Harness();
        addTearDown(() {
          unawaited(harness.database.close());
        });
        await harness.seedTwoProfiles();

        final resolved = await harness.bootstrap.resolve();

        expect(resolved, 'p-first');
        expect(harness.store.writeCalls, 1);
        expect(harness.store.lastWritten, 'p-first');
        expect(await harness.store.read(), 'p-first');
      },
    );

    test('treats an empty stored id like an absent one', () async {
      final harness = _Harness(stored: '');
      addTearDown(() {
        unawaited(harness.database.close());
      });
      await harness.seedTwoProfiles();

      final resolved = await harness.bootstrap.resolve();

      expect(resolved, 'p-first');
      expect(harness.store.writeCalls, 1);
      expect(harness.store.lastWritten, 'p-first');
    });

    test('falls back when the stored id names a deleted profile', () async {
      final harness = _Harness(stored: 'p-second');
      addTearDown(() {
        unawaited(harness.database.close());
      });
      await harness.seedTwoProfiles();
      await harness.collectionStore.deleteById(profileCollectionId('p-second'));

      final resolved = await harness.bootstrap.resolve();

      expect(resolved, 'p-first');
      expect(harness.store.writeCalls, 1);
      expect(harness.store.lastWritten, 'p-first');
      expect(
        await harness.dataSource.getProfiles(),
        hasLength(1),
        reason: 'the deleted row stays deleted; only the pointer is repaired',
      );
    });

    test(
      'creates exactly one default profile when the store is empty',
      () async {
        final harness = _Harness();
        addTearDown(() {
          unawaited(harness.database.close());
        });

        final resolved = await harness.bootstrap.resolve();

        expect(resolved, isNotEmpty);
        expect(
          harness.collectionStore.rows,
          hasLength(1),
          reason: 'a fresh install mints a single profile, never zero or two',
        );
        final row = harness.collectionStore.rows.values.single;
        expect(row.profileId, resolved);
        expect(row.name, defaultProfileName);
        expect(row.sortOrder, 0);
        expect(harness.store.writeCalls, 1);
        expect(harness.store.lastWritten, resolved);
        final reread = await harness.dataSource.getProfiles();
        expect(reread, hasLength(1));
        expect(reread.single.id, resolved);
      },
    );

    test('runs the stored-id read with the profile load, after open', () async {
      final harness = _Harness(stored: 'p-first');
      addTearDown(() {
        unawaited(harness.database.close());
      });
      await harness.seedTwoProfiles();
      // Hold `open()` shut: nothing may start before the migration barrier.
      harness.openGate = Completer<void>();
      // Hold the profile load shut once it starts: the stored-id read must
      // still finish while it is blocked, which only overlap allows.
      final profilesRelease = Completer<void>();
      harness.collectionStore.getAllGate = profilesRelease;

      final pending = harness.bootstrap.resolve();
      await _yield();
      expect(harness.collectionStore.getAllCalled, isFalse);
      expect(harness.store.readCalls, 0);

      harness.openGate!.complete();
      await _yield(10);
      expect(harness.collectionStore.getAllCalled, isTrue);
      expect(
        harness.store.readFinished,
        isTrue,
        reason: 'the store read finished while the profile load was blocked',
      );
      expect(harness.collectionStore.getAllFinished, isFalse);
      expect(
        harness.events,
        contains('migrate'),
        reason:
            'the migration must emit an event, otherwise the ordering '
            'asserts below compare indexOf == -1 and pass vacuously',
      );
      expect(harness.events.indexOf('migrate'), isNot(-1));
      expect(
        harness.events.indexOf('migrate'),
        lessThan(harness.events.indexOf('profiles.getAll')),
      );
      expect(
        harness.events.indexOf('migrate'),
        lessThan(harness.events.indexOf('store.read')),
      );

      profilesRelease.complete();
      expect(await pending, 'p-first');
      expect(harness.store.writeCalls, 0);
    });

    test('surfaces a failure loading profiles', () async {
      final harness = _Harness();
      addTearDown(() {
        unawaited(harness.database.close());
      });
      await harness.seedTwoProfiles();
      final failure = StateError('profiles unavailable');
      harness.collectionStore.getAllError = failure;

      await expectLater(
        harness.bootstrap.resolve(),
        throwsA(isA<PersistenceError>()),
      );
      expect(
        harness.store.readFinished,
        isTrue,
        reason: 'the joined store read still ran to completion',
      );
      expect(harness.store.writeCalls, 0);
    });

    test('surfaces a failure reading the stored id', () async {
      final harness = _Harness();
      addTearDown(() {
        unawaited(harness.database.close());
      });
      await harness.seedProfile(
        'p-only',
        sortOrder: 0,
        createdAt: DateTime(2024, 1, 1),
      );
      final failure = StateError('preferences unavailable');
      harness.store.readError = failure;

      await expectLater(harness.bootstrap.resolve(), throwsA(same(failure)));
      expect(
        harness.collectionStore.getAllFinished,
        isTrue,
        reason: 'the joined profile load still ran to completion',
      );
      expect(harness.store.writeCalls, 0);
      expect(
        harness.collectionStore.rows,
        hasLength(1),
        reason: 'the failed resolve must not add or drop rows',
      );
    });

    test('when both operations fail, the first failure in time surfaces and '
        'both are observed', () async {
      final harness = _Harness();
      addTearDown(() {
        unawaited(harness.database.close());
      });
      await harness.seedTwoProfiles();
      // Block the profile load so the store read is guaranteed to fail first
      // in time; temporal order, not list order, decides what surfaces.
      final profilesRelease = Completer<void>();
      harness.collectionStore.getAllGate = profilesRelease;
      final storeFailure = StateError('preferences unavailable');
      final profilesFailure = StateError('profiles unavailable');
      harness.store.readError = storeFailure;
      harness.collectionStore.getAllError = profilesFailure;

      final pending = harness.bootstrap.resolve();
      for (var i = 0; i < 100; i++) {
        if (harness.collectionStore.getAllCalled) {
          break;
        }
        await Future<void>.delayed(Duration.zero);
      }
      expect(harness.collectionStore.getAllCalled, isTrue);
      expect(harness.store.readFinished, isTrue);

      profilesRelease.complete();
      await expectLater(pending, throwsA(same(storeFailure)));
      expect(
        harness.collectionStore.getAllFinished,
        isTrue,
        reason:
            'the losing failure was joined, not abandoned or left unhandled',
      );
      expect(harness.store.writeCalls, 0);
    });

    test(
      'a profiles failure waits for a gated store read before surfacing',
      () async {
        final harness = _Harness(stored: 'p-second');
        addTearDown(() {
          unawaited(harness.database.close());
        });
        await harness.seedTwoProfiles();
        harness.collectionStore.getAllError = StateError(
          'profiles unavailable',
        );
        final storeRelease = Completer<void>();
        harness.store.readGate = storeRelease;

        final pending = harness.bootstrap.resolve();
        var settled = false;
        unawaited(
          pending.then<void>(
            (_) => settled = true,
            onError: (Object error, StackTrace stack) => settled = true,
          ),
        );
        await _yield(10);
        expect(
          harness.collectionStore.getAllFinished,
          isTrue,
          reason: 'the profiles branch already failed fast',
        );
        expect(harness.store.readFinished, isFalse);
        expect(settled, isFalse);
        expect(harness.store.writeCalls, 0);

        storeRelease.complete();
        await expectLater(pending, throwsA(isA<PersistenceError>()));
        expect(settled, isTrue);
        expect(harness.store.readFinished, isTrue);
        expect(harness.store.writeCalls, 0);
        expect(
          harness.collectionStore.rows,
          hasLength(2),
          reason: 'the failed resolve must not add or drop rows',
        );
      },
    );

    test(
      'a store failure waits for a gated profile load before surfacing',
      () async {
        final harness = _Harness();
        addTearDown(() {
          unawaited(harness.database.close());
        });
        await harness.seedTwoProfiles();
        final storeFailure = StateError('preferences unavailable');
        harness.store.readError = storeFailure;
        final profilesRelease = Completer<void>();
        harness.collectionStore.getAllGate = profilesRelease;

        final pending = harness.bootstrap.resolve();
        var settled = false;
        unawaited(
          pending.then<void>(
            (_) => settled = true,
            onError: (Object error, StackTrace stack) => settled = true,
          ),
        );
        await _yield(10);
        expect(
          harness.store.readFinished,
          isTrue,
          reason: 'the store branch already failed fast',
        );
        expect(harness.collectionStore.getAllFinished, isFalse);
        expect(settled, isFalse);
        expect(harness.store.writeCalls, 0);

        profilesRelease.complete();
        await expectLater(pending, throwsA(same(storeFailure)));
        expect(settled, isTrue);
        expect(harness.collectionStore.getAllFinished, isTrue);
        expect(harness.store.writeCalls, 0);
        expect(
          harness.collectionStore.rows,
          hasLength(2),
          reason: 'the failed resolve must not add or drop rows',
        );
      },
    );

    test(
      'dual failure surfacing the profiles failure when it is first in time',
      () async {
        final harness = _Harness();
        addTearDown(() {
          unawaited(harness.database.close());
        });
        await harness.seedTwoProfiles();
        harness.collectionStore.getAllError = StateError(
          'profiles unavailable',
        );
        final storeRelease = Completer<void>();
        harness.store.readGate = storeRelease;
        harness.store.readError = StateError('preferences unavailable');

        final pending = harness.bootstrap.resolve();
        var settled = false;
        unawaited(
          pending.then<void>(
            (_) => settled = true,
            onError: (Object error, StackTrace stack) => settled = true,
          ),
        );
        await _yield(10);
        expect(harness.collectionStore.getAllFinished, isTrue);
        expect(harness.store.readFinished, isFalse);
        expect(settled, isFalse);

        storeRelease.complete();
        await expectLater(pending, throwsA(isA<PersistenceError>()));
        expect(settled, isTrue);
        expect(harness.store.readFinished, isTrue);
        expect(harness.collectionStore.getAllFinished, isTrue);
        expect(harness.store.writeCalls, 0);
      },
    );

    test(
      'dual failure surfacing the store failure when it is first in time',
      () async {
        final harness = _Harness();
        addTearDown(() {
          unawaited(harness.database.close());
        });
        await harness.seedTwoProfiles();
        final storeFailure = StateError('preferences unavailable');
        harness.store.readError = storeFailure;
        final profilesRelease = Completer<void>();
        harness.collectionStore.getAllGate = profilesRelease;
        harness.collectionStore.getAllError = StateError(
          'profiles unavailable',
        );

        final pending = harness.bootstrap.resolve();
        var settled = false;
        unawaited(
          pending.then<void>(
            (_) => settled = true,
            onError: (Object error, StackTrace stack) => settled = true,
          ),
        );
        await _yield(10);
        expect(harness.store.readFinished, isTrue);
        expect(harness.collectionStore.getAllFinished, isFalse);
        expect(settled, isFalse);

        profilesRelease.complete();
        await expectLater(pending, throwsA(same(storeFailure)));
        expect(settled, isTrue);
        expect(harness.collectionStore.getAllFinished, isTrue);
        expect(harness.store.writeCalls, 0);
      },
    );
  });
}
