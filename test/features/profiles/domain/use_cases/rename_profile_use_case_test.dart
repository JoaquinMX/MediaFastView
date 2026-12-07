import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/features/profiles/data/isar/isar_profile_data_source.dart';
import 'package:media_fast_view/features/profiles/data/isar/profile_collection.dart';
import 'package:media_fast_view/features/profiles/data/models/profile_model.dart';
import 'package:media_fast_view/features/profiles/data/repositories/profile_repository_impl.dart';
import 'package:media_fast_view/features/profiles/domain/profile_validation.dart';
import 'package:media_fast_view/features/profiles/domain/use_cases/rename_profile_use_case.dart';

import '../../../../helpers/in_memory_isar_stores.dart';

/// Counts persistence transactions so the no-op fast path can prove it
/// performs no store write for an unchanged name.
class _CountingProfileStore extends InMemoryProfileCollectionStore {
  int writeTxns = 0;
  int puts = 0;

  @override
  Future<T> writeTxn<T>(Future<T> Function() action) {
    writeTxns++;
    return super.writeTxn(action);
  }

  @override
  Future<void> put(ProfileCollection profile) {
    puts++;
    return super.put(profile);
  }
}

void main() {
  late FakeIsarDatabase database;
  late _CountingProfileStore profileStore;
  late RenameProfileUseCase renameProfile;

  setUp(() {
    database = FakeIsarDatabase();
    profileStore = _CountingProfileStore();
    final dataSource = IsarProfileDataSource(
      database,
      storeBuilder: (_) => profileStore,
    );
    renameProfile = RenameProfileUseCase(ProfileRepositoryImpl(dataSource));
  });

  Future<void> seedProfile(String id, String name) {
    return IsarProfileDataSource(
      database,
      storeBuilder: (_) => profileStore,
    ).saveProfile(
      ProfileModel(
        id: id,
        name: name,
        sortOrder: 0,
        createdAt: DateTime(2024, 1, 1),
      ),
    );
  }

  test('persists a trimmed rename over the real repository path', () async {
    await seedProfile('p1', 'Work');

    final renamed = await renameProfile('p1', '  Play  ');

    expect(renamed.id, 'p1');
    expect(renamed.name, 'Play');
    final stored = await profileStore.getAll();
    expect(stored, hasLength(1));
    expect(stored.single.toModel().id, 'p1');
    expect(stored.single.toModel().name, 'Play');
  });

  test('rejects a duplicate name held by another profile', () async {
    await seedProfile('p1', 'Work');
    await seedProfile('p2', 'Play');

    expect(
      () => renameProfile('p1', 'play'),
      throwsA(isA<ProfileValidationException>()),
    );
    final stored = await profileStore.getAll();
    final first = stored.firstWhere((p) => p.toModel().id == 'p1');
    expect(first.toModel().name, 'Work');
  });

  test('rejects renaming a profile id that does not exist', () async {
    await seedProfile('p1', 'Work');

    expect(
      () => renameProfile('missing', 'New Name'),
      throwsA(isA<ProfileValidationException>()),
    );
  });

  test('unchanged name performs no store write', () async {
    await seedProfile('p1', 'Work');
    profileStore.writeTxns = 0;
    profileStore.puts = 0;

    final result = await renameProfile('p1', 'Work');

    expect(result.id, 'p1');
    expect(result.name, 'Work');
    expect(
      profileStore.writeTxns,
      0,
      reason: 'an unchanged rename must skip the save transaction entirely',
    );
    expect(profileStore.puts, 0);
  });

  test(
    'unchanged name with surrounding whitespace still skips the write',
    () async {
      await seedProfile('p1', 'Work');
      profileStore.writeTxns = 0;
      profileStore.puts = 0;

      final result = await renameProfile('p1', '  Work  ');

      expect(result.id, 'p1');
      expect(result.name, 'Work');
      expect(profileStore.writeTxns, 0);
      expect(profileStore.puts, 0);
    },
  );

  test('case-only rename still persists', () async {
    await seedProfile('p1', 'work');
    profileStore.writeTxns = 0;
    profileStore.puts = 0;

    final result = await renameProfile('p1', 'Work');

    expect(result.id, 'p1');
    expect(result.name, 'Work');
    expect(
      profileStore.writeTxns,
      greaterThan(0),
      reason: 'a case-only change is a real rename and must be saved',
    );
    final stored = await profileStore.getAll();
    expect(stored.single.toModel().name, 'Work');
  });
}
