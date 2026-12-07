import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/features/profiles/data/isar/isar_profile_data_source.dart';
import 'package:media_fast_view/features/profiles/data/isar/profile_collection.dart';
import 'package:media_fast_view/features/profiles/data/repositories/profile_repository_impl.dart';
import 'package:media_fast_view/features/profiles/domain/entities/profile_entity.dart';
import 'package:media_fast_view/features/profiles/domain/profile_validation.dart';
import 'package:media_fast_view/features/profiles/domain/use_cases/create_profile_use_case.dart';

import '../../../../helpers/in_memory_isar_stores.dart';

void main() {
  late FakeIsarDatabase database;
  late InMemoryProfileCollectionStore profileStore;
  late CreateProfileUseCase createProfile;

  setUp(() {
    database = FakeIsarDatabase();
    profileStore = InMemoryProfileCollectionStore();
    final dataSource = IsarProfileDataSource(
      database,
      storeBuilder: (_) => profileStore,
    );
    createProfile = CreateProfileUseCase(ProfileRepositoryImpl(dataSource));
  });

  ProfileEntity profileNamed(String id, String name) => ProfileEntity(
    id: id,
    name: name,
    sortOrder: 0,
    createdAt: DateTime(2024, 1, 1),
  );

  test('persists the trimmed name over the real repository path', () async {
    final created = await createProfile('  New Profile  ');

    expect(created.name, 'New Profile');
    expect(created.id, isNotEmpty);
    final stored = await profileStore.getAll();
    expect(stored, hasLength(1));
    expect(stored.single.toModel().name, 'New Profile');
    expect(stored.single.toModel().id, created.id);
  });

  test('rejects a duplicate name case-insensitively', () async {
    final dataSource = IsarProfileDataSource(
      database,
      storeBuilder: (_) => profileStore,
    );
    final repository = ProfileRepositoryImpl(dataSource);
    await repository.saveProfile(profileNamed('p1', 'Work'));
    final duplicate = CreateProfileUseCase(repository);

    expect(() => duplicate('work'), throwsA(isA<ProfileValidationException>()));
    expect(
      () => duplicate('  WORK  '),
      throwsA(isA<ProfileValidationException>()),
    );
    expect(await profileStore.getAll(), hasLength(1));
  });

  test('rejects empty names', () async {
    expect(() => createProfile(''), throwsA(isA<ProfileValidationException>()));
    expect(
      () => createProfile('   '),
      throwsA(isA<ProfileValidationException>()),
    );
  });

  test('rejects names shorter than the minimum length', () async {
    expect(
      () => createProfile('a'),
      throwsA(isA<ProfileValidationException>()),
    );
    expect(
      () => createProfile('  a  '),
      throwsA(isA<ProfileValidationException>()),
    );
  });

  test('rejects names with invalid characters', () async {
    expect(
      () => createProfile('bad<name'),
      throwsA(isA<ProfileValidationException>()),
    );
    expect(
      () => createProfile('bad/name'),
      throwsA(isA<ProfileValidationException>()),
    );
  });
}
