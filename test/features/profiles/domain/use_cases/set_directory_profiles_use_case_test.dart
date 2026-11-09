import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/core/utils/batch_update_result.dart';
import 'package:media_fast_view/features/favorites/data/isar/isar_favorites_data_source.dart';
import 'package:media_fast_view/features/media_library/data/isar/directory_collection.dart';
import 'package:media_fast_view/features/media_library/data/isar/isar_directory_data_source.dart';
import 'package:media_fast_view/features/media_library/data/isar/isar_media_data_source.dart';
import 'package:media_fast_view/features/media_library/data/isar/media_collection.dart';
import 'package:media_fast_view/features/media_library/data/models/directory_model.dart';
import 'package:media_fast_view/features/media_library/data/models/media_model.dart';
import 'package:media_fast_view/features/media_library/data/models/tag_model.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';
import 'package:media_fast_view/features/profiles/domain/profile_scoped_sources.dart';
import 'package:media_fast_view/features/profiles/domain/profile_validation.dart';
import 'package:media_fast_view/features/profiles/domain/use_cases/set_directory_profiles_use_case.dart';
import 'package:media_fast_view/features/tagging/data/isar/isar_saved_filter_data_source.dart';
import 'package:media_fast_view/features/tagging/data/isar/isar_tag_data_source.dart';
import 'package:media_fast_view/features/tagging/data/isar/tag_collection.dart';

import '../../../../helpers/in_memory_isar_stores.dart';

/// Delays the unscoped directory lookup so the test can mutate the caller's
/// set mid-flight and prove the use case kept its pre-await snapshot.
class _GatedDirectoryStore extends InMemoryDirectoryCollectionStore {
  _GatedDirectoryStore(this.entered, this.gate);

  final Completer<void> entered;
  final Completer<void> gate;

  @override
  Future<DirectoryCollection?> getByPath(String path) async {
    if (!entered.isCompleted) {
      entered.complete();
    }
    await gate.future;
    return super.getByPath(path);
  }
}

/// A media source that fails tag cleanup for the removed profile, modelling
/// an ancillary failure after membership persistence.
class _FailingMediaDataSource extends IsarMediaDataSource {
  _FailingMediaDataSource(
    super.database, {
    required super.profileId,
    required super.mediaStoreBuilder,
    required super.directoryStoreBuilder,
    required super.tagStoreBuilder,
  });

  @override
  Future<BatchUpdateResult> updateMediaTagsBatch(
    Map<String, List<String>> mediaTags,
  ) async {
    throw StateError('simulated tag cleanup failure');
  }
}

void main() {
  late FakeIsarDatabase database;
  late InMemoryDirectoryCollectionStore directoryStore;
  late InMemoryMediaCollectionStore mediaStore;
  late InMemoryTagCollectionStore tagStore;
  late InMemoryFavoriteCollectionStore favoriteStore;
  late InMemorySavedFilterCollectionStore filterStore;

  ProfileScopedSources sourcesFor(String profileId) {
    return ProfileScopedSources(
      directories: IsarDirectoryDataSource(
        database,
        profileId: profileId,
        directoryStoreBuilder: (_) => directoryStore,
        tagStoreBuilder: (_) => tagStore,
      ),
      media: IsarMediaDataSource(
        database,
        profileId: profileId,
        mediaStoreBuilder: (_) => mediaStore,
        directoryStoreBuilder: (_) => directoryStore,
        tagStoreBuilder: (_) => tagStore,
      ),
      tags: IsarTagDataSource(
        database,
        profileId: profileId,
        tagStoreBuilder: (_) => tagStore,
        directoryStoreBuilder: (_) => directoryStore,
        mediaStoreBuilder: (_) => mediaStore,
      ),
      favorites: IsarFavoritesDataSource(
        database,
        profileId: profileId,
        favoriteStoreBuilder: (_) => favoriteStore,
        mediaStoreBuilder: (_) => mediaStore,
        directoryStoreBuilder: (_) => directoryStore,
      ),
      filters: IsarSavedFilterDataSource(
        database,
        profileId: profileId,
        storeBuilder: (_) => filterStore,
      ),
    );
  }

  Future<void> seedTag(String tagId, String profileId) {
    return tagStore.put(
      TagModel(
        id: tagId,
        profileId: profileId,
        name: tagId,
        color: 0xFF000000,
        createdAt: DateTime(2024, 1, 1),
      ).toCollection(),
    );
  }

  Future<void> seedDirectory({
    required String id,
    required String path,
    required List<String> profileIds,
    List<String> tagIds = const <String>[],
  }) {
    return directoryStore.put(
      DirectoryModel(
        id: id,
        path: path,
        name: id,
        tagIds: tagIds,
        profileIds: profileIds,
        lastModified: DateTime(2024, 1, 1),
        bookmarkData: 'bookmark-$id',
        lastScanAt: DateTime(2024, 2, 1),
      ).toCollection(),
    );
  }

  Future<void> seedMedia(
    String id,
    String directoryId, {
    List<String> tagIds = const <String>[],
  }) {
    return mediaStore.put(
      MediaModel(
        id: id,
        path: '/library/$directoryId/$id',
        name: id,
        type: MediaType.image,
        size: 10,
        lastModified: DateTime(2024, 1, 1),
        tagIds: tagIds,
        directoryId: directoryId,
      ).toCollection(),
    );
  }

  setUp(() {
    database = FakeIsarDatabase();
    directoryStore = InMemoryDirectoryCollectionStore();
    mediaStore = InMemoryMediaCollectionStore();
    tagStore = InMemoryTagCollectionStore();
    favoriteStore = InMemoryFavoriteCollectionStore();
    filterStore = InMemorySavedFilterCollectionStore();
  });

  test(
    'removing two memberships clears their tags while the survivor keeps '
    'tags, media, bookmark and scan metadata',
    () async {
      await seedTag('tag-a', 'profile-a');
      await seedTag('tag-b', 'profile-b');
      await seedTag('tag-c', 'profile-c');
      await seedDirectory(
        id: 'dir1',
        path: '/library/dir1',
        profileIds: <String>['profile-a', 'profile-b', 'profile-c'],
        tagIds: <String>['tag-a', 'tag-b', 'tag-c'],
      );
      await seedMedia(
        'media-1',
        'dir1',
        tagIds: <String>['tag-a', 'tag-b', 'tag-c'],
      );

      await SetDirectoryProfilesUseCase(
        sourcesFor,
      )('/library/dir1', <String>{'profile-c'});

      final persisted = await directoryStore.getByDirectoryId('dir1');
      expect(persisted, isNotNull);
      expect(persisted!.profileIds, equals(<String>['profile-c']));
      expect(
        persisted.tagIds,
        equals(<String>['tag-c']),
        reason: 'both removed profiles lose their tag assignments',
      );
      expect(persisted.bookmarkData, 'bookmark-dir1');
      expect(persisted.lastScanAt, DateTime(2024, 2, 1));
      final media = await mediaStore.getByMediaId('media-1');
      expect(media, isNotNull);
      expect(
        media!.tagIds,
        equals(<String>['tag-c']),
        reason: 'the scan cache survives; only the removed tags are stripped',
      );
    },
  );

  test('rejects an empty profile set', () async {
    await seedDirectory(
      id: 'dir1',
      path: '/library/dir1',
      profileIds: <String>['profile-a'],
    );

    expect(
      () => SetDirectoryProfilesUseCase(sourcesFor)(
        '/library/dir1',
        <String>{},
      ),
      throwsA(isA<ProfileValidationException>()),
    );
  });

  test('rejects a directory that is not in the library', () async {
    expect(
      () => SetDirectoryProfilesUseCase(
        sourcesFor,
      )('/library/missing', <String>{'profile-a'}),
      throwsA(isA<ProfileValidationException>()),
    );
  });

  test(
    'caller-set mutation during the gated lookup still persists the '
    'original submission',
    () async {
      await seedTag('tag-c', 'profile-c');
      await seedMedia('media-1', 'dir1');

      final entered = Completer<void>();
      final gate = Completer<void>();
      final gatedStore = _GatedDirectoryStore(entered, gate);
      directoryStore = gatedStore;
      await seedDirectory(
        id: 'dir1',
        path: '/library/dir1',
        profileIds: <String>['profile-a', 'profile-b', 'profile-c'],
        tagIds: <String>['tag-c'],
      );

      final submitted = <String>{'profile-c'};
      final pending = SetDirectoryProfilesUseCase(
        sourcesFor,
      )('/library/dir1', submitted);
      await entered.future;
      // The caller mutates its set while the lookup is in flight. The
      // defensive copy taken before the first await must win.
      submitted
        ..clear()
        ..addAll(<String>['profile-a', 'profile-b']);
      gate.complete();
      await pending;

      final persisted = await gatedStore.getByDirectoryId('dir1');
      expect(
        persisted!.profileIds,
        equals(<String>['profile-c']),
        reason: 'the original submission survives caller mutation',
      );
    },
  );

  test(
    'onScopeChanged fires after persist even when ancillary cleanup throws',
    () async {
      await seedTag('tag-a', 'profile-a');
      await seedTag('tag-b', 'profile-b');
      await seedDirectory(
        id: 'dir1',
        path: '/library/dir1',
        profileIds: <String>['profile-a', 'profile-b'],
        tagIds: <String>['tag-a', 'tag-b'],
      );
      await seedMedia(
        'media-1',
        'dir1',
        tagIds: <String>['tag-a', 'tag-b'],
      );

      final notified = <Set<String>>[];
      ProfileScopedSources failingSources(String profileId) {
        final intact = sourcesFor(profileId);
        if (profileId == 'profile-a') {
          return ProfileScopedSources(
            directories: intact.directories,
            media: _FailingMediaDataSource(
              database,
              profileId: profileId,
              mediaStoreBuilder: (_) => mediaStore,
              directoryStoreBuilder: (_) => directoryStore,
              tagStoreBuilder: (_) => tagStore,
            ),
            tags: intact.tags,
            favorites: intact.favorites,
            filters: intact.filters,
          );
        }
        return intact;
      }

      await expectLater(
        SetDirectoryProfilesUseCase(
          failingSources,
          onScopeChanged: notified.add,
        )('/library/dir1', <String>{'profile-b'}),
        throwsA(isA<StateError>()),
      );

      expect(notified, hasLength(1));
      final persisted = await directoryStore.getByDirectoryId('dir1');
      expect(
        persisted!.profileIds,
        equals(<String>['profile-b']),
        reason: 'membership persistence precedes ancillary cleanup',
      );
    },
  );
}
