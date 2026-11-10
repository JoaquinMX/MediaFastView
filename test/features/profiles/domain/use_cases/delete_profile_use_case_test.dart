import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/features/favorites/data/isar/favorite_collection.dart';
import 'package:media_fast_view/features/favorites/data/isar/isar_favorites_data_source.dart';
import 'package:media_fast_view/features/favorites/data/models/favorite_model.dart';
import 'package:media_fast_view/features/favorites/domain/entities/favorite_item_type.dart';
import 'package:media_fast_view/features/media_library/data/isar/directory_collection.dart';
import 'package:media_fast_view/features/media_library/data/isar/isar_directory_cover_data_source.dart';
import 'package:media_fast_view/features/media_library/data/isar/isar_directory_data_source.dart';
import 'package:media_fast_view/features/media_library/data/isar/isar_media_data_source.dart';
import 'package:media_fast_view/features/media_library/data/isar/media_collection.dart';
import 'package:media_fast_view/features/media_library/data/models/directory_model.dart';
import 'package:media_fast_view/features/media_library/data/models/media_model.dart';
import 'package:media_fast_view/features/media_library/data/models/tag_model.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';
import 'package:media_fast_view/features/media_library/domain/entities/directory_cover_entity.dart';
import 'package:media_fast_view/features/profiles/domain/entities/profile_entity.dart';
import 'package:media_fast_view/features/profiles/domain/profile_scoped_sources.dart';
import 'package:media_fast_view/features/profiles/domain/profile_validation.dart';
import 'package:media_fast_view/features/profiles/domain/repositories/profile_repository.dart';
import 'package:media_fast_view/features/profiles/domain/use_cases/delete_profile_use_case.dart';
import 'package:media_fast_view/features/tagging/data/isar/isar_saved_filter_data_source.dart';
import 'package:media_fast_view/features/tagging/data/isar/isar_tag_data_source.dart';
import 'package:media_fast_view/features/tagging/data/isar/saved_filter_collection.dart';
import 'package:media_fast_view/features/tagging/data/isar/tag_collection.dart';
import 'package:media_fast_view/features/tagging/data/models/saved_filter_model.dart';

import '../../../../helpers/in_memory_isar_stores.dart';

const String _doomed = 'profile-doomed';
const String _survivor = 'profile-survivor';

class _FakeProfileRepository implements ProfileRepository {
  _FakeProfileRepository(this._profiles, {this.events});

  final List<ProfileEntity> _profiles;
  final List<String>? events;
  final removed = <String>[];

  @override
  Future<List<ProfileEntity>> getProfiles() async => List.of(_profiles);

  @override
  Future<void> saveProfile(ProfileEntity profile) async {}

  @override
  Future<void> removeProfile(String id) async {
    removed.add(id);
    events?.add('profile-removed:$id');
    _profiles.removeWhere((profile) => profile.id == id);
  }
}

ProfileEntity _profile(String id) => ProfileEntity(
  id: id,
  name: id,
  sortOrder: 0,
  createdAt: DateTime(2024, 1, 1),
);

/// Production data sources that record each phase of the deletion so tests
/// can pin the ordering barriers without depending on exact concurrency.
class _RecordingMediaDataSource extends IsarMediaDataSource {
  _RecordingMediaDataSource(
    super.database, {
    required super.profileId,
    required super.mediaStoreBuilder,
    required super.directoryStoreBuilder,
    required super.tagStoreBuilder,
    required this.events,
  });

  final List<String> events;

  @override
  Future<void> removeMediaForDirectory(String directoryId) async {
    events.add('media:$directoryId');
    await super.removeMediaForDirectory(directoryId);
  }
}

class _RecordingDirectoryDataSource extends IsarDirectoryDataSource {
  _RecordingDirectoryDataSource(
    super.database, {
    required super.profileId,
    required super.directoryStoreBuilder,
    required super.tagStoreBuilder,
    required this.events,
  });

  final List<String> events;

  @override
  Future<void> clearDirectories() async {
    events.add('directories');
    await super.clearDirectories();
  }
}

class _RecordingFilterDataSource extends IsarSavedFilterDataSource {
  _RecordingFilterDataSource(
    super.database, {
    required super.profileId,
    required super.storeBuilder,
    required this.events,
  });

  final List<String> events;

  @override
  Future<void> clearFilters() async {
    events.add('filters');
    await super.clearFilters();
  }
}

class _RecordingFavoriteDataSource extends IsarFavoritesDataSource {
  _RecordingFavoriteDataSource(
    super.database, {
    required super.profileId,
    required super.favoriteStoreBuilder,
    required super.mediaStoreBuilder,
    required super.directoryStoreBuilder,
    required this.events,
  });

  final List<String> events;

  @override
  Future<void> clearFavorites() async {
    events.add('favorites');
    await super.clearFavorites();
  }
}

class _RecordingTagDataSource extends IsarTagDataSource {
  _RecordingTagDataSource(
    super.database, {
    required super.profileId,
    required super.tagStoreBuilder,
    required super.directoryStoreBuilder,
    required super.mediaStoreBuilder,
    required this.events,
  });

  final List<String> events;

  @override
  Future<void> clearTags() async {
    events.add('tags');
    await super.clearTags();
  }
}

class _RecordingCoverDataSource extends IsarDirectoryCoverDataSource {
  _RecordingCoverDataSource(
    super.database, {
    required super.profileId,
    required super.storeBuilder,
    required this.events,
  });

  final List<String> events;

  @override
  Future<void> clearCovers() async {
    events.add('covers');
    await super.clearCovers();
  }
}

/// A media source that throws for one directory, modelling a mid-deletion
/// failure after earlier orphans were already cleaned.
class _FailingMediaDataSource extends IsarMediaDataSource {
  _FailingMediaDataSource(
    super.database, {
    required super.profileId,
    required super.mediaStoreBuilder,
    required super.directoryStoreBuilder,
    required super.tagStoreBuilder,
    required this.failOn,
    required this.events,
  });

  final String failOn;
  final List<String> events;

  @override
  Future<void> removeMediaForDirectory(String directoryId) async {
    events.add('media:$directoryId');
    if (directoryId == failOn) {
      throw StateError('simulated media cleanup failure for $directoryId');
    }
    await super.removeMediaForDirectory(directoryId);
  }
}

void main() {
  late FakeIsarDatabase database;
  late InMemoryDirectoryCollectionStore directoryStore;
  late InMemoryMediaCollectionStore mediaStore;
  late InMemoryDirectoryCoverCollectionStore coverStore;
  late InMemoryTagCollectionStore tagStore;
  late InMemoryFavoriteCollectionStore favoriteStore;
  late InMemorySavedFilterCollectionStore filterStore;
  late _FakeProfileRepository profiles;
  late DeleteProfileUseCase deleteProfile;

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
      covers: IsarDirectoryCoverDataSource(
        database,
        profileId: profileId,
        storeBuilder: (_) => coverStore,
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

  Future<void> seedDirectory(
    String id, {
    required List<String> profileIds,
    List<String> tagIds = const <String>[],
  }) {
    return directoryStore.put(
      DirectoryModel(
        id: id,
        path: '/library/$id',
        name: id,
        tagIds: tagIds,
        profileIds: profileIds,
        lastModified: DateTime(2024, 1, 1),
        bookmarkData: 'bookmark-$id',
        lastScanAt: DateTime(2024, 2, 1),
      ).toCollection(),
    );
  }

  Future<void> seedMedia(String id, String directoryId) {
    return mediaStore.put(
      MediaModel(
        id: id,
        path: '/library/$directoryId/$id',
        name: id,
        type: MediaType.image,
        size: 10,
        lastModified: DateTime(2024, 1, 1),
        directoryId: directoryId,
      ).toCollection(),
    );
  }

  setUp(() {
    database = FakeIsarDatabase();
    directoryStore = InMemoryDirectoryCollectionStore();
    mediaStore = InMemoryMediaCollectionStore();
    coverStore = InMemoryDirectoryCoverCollectionStore();
    tagStore = InMemoryTagCollectionStore();
    favoriteStore = InMemoryFavoriteCollectionStore();
    filterStore = InMemorySavedFilterCollectionStore();
    profiles = _FakeProfileRepository(<ProfileEntity>[
      _profile(_doomed),
      _profile(_survivor),
    ]);
    deleteProfile = DeleteProfileUseCase(profiles, sourcesFor);
  });

  test('refuses to delete the last profile', () async {
    final only = _FakeProfileRepository(<ProfileEntity>[_profile(_doomed)]);

    expect(
      () => DeleteProfileUseCase(only, sourcesFor)(_doomed),
      throwsA(isA<ProfileValidationException>()),
    );
  });

  test('drops a directory no other profile tracks, and its media', () async {
    await seedDirectory('solo', profileIds: <String>[_doomed]);
    await seedMedia('media-1', 'solo');

    final report = await deleteProfile(_doomed);

    expect(await directoryStore.getByDirectoryId('solo'), isNull);
    expect(await mediaStore.getAll(), isEmpty);
    expect(report.directoriesDropped, 1);
    expect(report.directoriesKept, 0);
  });

  test(
    'keeps a shared directory whole, with its bookmark and scan cache',
    () async {
      await seedTag('tag-mine', _doomed);
      await seedTag('tag-theirs', _survivor);
      await seedDirectory(
        'shared',
        profileIds: <String>[_doomed, _survivor],
        tagIds: <String>['tag-mine', 'tag-theirs'],
      );
      await seedMedia('media-1', 'shared');

      final report = await deleteProfile(_doomed);

      final survivor = await directoryStore.getByDirectoryId('shared');
      expect(survivor, isNotNull);
      expect(survivor!.profileIds, equals(<String>[_survivor]));
      expect(survivor.bookmarkData, 'bookmark-shared');
      expect(
        survivor.lastScanAt,
        DateTime(2024, 2, 1),
        reason: 'the surviving profile should not have to rescan',
      );
      expect(
        survivor.tagIds,
        equals(<String>['tag-theirs']),
        reason: "the deleted profile's tags go; the survivor's stay",
      );
      expect(
        await mediaStore.getAll(),
        hasLength(1),
        reason: 'the scan cache is shared, so it survives with the directory',
      );

      expect(report.directoriesDropped, 0);
      expect(report.directoriesKept, 1);
    },
  );

  test(
    "deletes the profile's tags, favorites and filters, and no others",
    () async {
      await seedTag('tag-mine', _doomed);
      await seedTag('tag-theirs', _survivor);
      await favoriteStore.put(
        FavoriteModel(
          itemId: 'media-1',
          profileId: _doomed,
          itemType: FavoriteItemType.media,
          addedAt: DateTime(2024, 1, 1),
        ).toCollection(),
      );
      await favoriteStore.put(
        FavoriteModel(
          itemId: 'media-1',
          profileId: _survivor,
          itemType: FavoriteItemType.media,
          addedAt: DateTime(2024, 1, 1),
        ).toCollection(),
      );
      await filterStore.put(
        SavedFilterModel(
          id: 'filter-mine',
          profileId: _doomed,
          name: 'mine',
          createdAt: DateTime(2024, 1, 1),
          updatedAt: DateTime(2024, 1, 1),
        ).toCollection(),
      );
      await filterStore.put(
        SavedFilterModel(
          id: 'filter-theirs',
          profileId: _survivor,
          name: 'theirs',
          createdAt: DateTime(2024, 1, 1),
          updatedAt: DateTime(2024, 1, 1),
        ).toCollection(),
      );

      await deleteProfile(_doomed);

      expect(await tagStore.getByProfileId(_doomed), isEmpty);
      expect(await tagStore.getByProfileId(_survivor), hasLength(1));
      expect(await favoriteStore.getByProfileId(_doomed), isEmpty);
      expect(
        await favoriteStore.getByProfileId(_survivor),
        hasLength(1),
        reason:
            'the same media favorited in both profiles is two separate rows',
      );
      expect(await filterStore.getByProfileId(_doomed), isEmpty);
      expect(await filterStore.getByProfileId(_survivor), hasLength(1));

      expect(profiles.removed, equals(<String>[_doomed]));
    },
  );

  test("deletes only the removed profile's directory covers", () async {
    final doomedCovers = IsarDirectoryCoverDataSource(
      database,
      profileId: _doomed,
      storeBuilder: (_) => coverStore,
    );
    final survivorCovers = IsarDirectoryCoverDataSource(
      database,
      profileId: _survivor,
      storeBuilder: (_) => coverStore,
    );
    final cover = DirectoryCoverEntity.media(
      directoryPath: '/library/photos',
      sourceFileName: 'cover.jpg',
      mediaType: MediaType.image,
      updatedAt: DateTime(2025),
    );
    await doomedCovers.saveCover(cover);
    await survivorCovers.saveCover(cover);

    await deleteProfile(_doomed);

    expect(await doomedCovers.getCover('/library/photos'), isNull);
    expect(await survivorCovers.getCover('/library/photos'), isNotNull);
  });

  test(
    'invokes managed lookup cleanup without touching user originals',
    () async {
      final cleaned = <String>[];
      final useCase = DeleteProfileUseCase(
        profiles,
        sourcesFor,
        cleanupLookup: (profileId) async => cleaned.add(profileId),
      );

      await useCase(_doomed);

      expect(cleaned, equals(<String>[_doomed]));
      expect(profiles.removed, contains(_doomed));
    },
  );

  test(
    'drops several orphans while the shared directory keeps survivor state',
    () async {
      await seedTag('tag-mine', _doomed);
      await seedTag('tag-theirs', _survivor);
      for (final id in <String>['orphan-a', 'orphan-b', 'orphan-c']) {
        await seedDirectory(id, profileIds: <String>[_doomed]);
        await seedMedia('media-$id-1', id);
        await seedMedia('media-$id-2', id);
      }
      await seedDirectory(
        'shared',
        profileIds: <String>[_doomed, _survivor],
        tagIds: <String>['tag-mine', 'tag-theirs'],
      );
      await seedMedia('media-shared-1', 'shared');
      await seedMedia('media-shared-2', 'shared');
      await favoriteStore.put(
        FavoriteModel(
          itemId: 'media-shared-1',
          profileId: _survivor,
          itemType: FavoriteItemType.media,
          addedAt: DateTime(2024, 1, 1),
        ).toCollection(),
      );
      await filterStore.put(
        SavedFilterModel(
          id: 'filter-theirs',
          profileId: _survivor,
          name: 'theirs',
          createdAt: DateTime(2024, 1, 1),
          updatedAt: DateTime(2024, 1, 1),
        ).toCollection(),
      );

      final report = await deleteProfile(_doomed);

      expect(report.directoriesDropped, 3);
      expect(report.directoriesKept, 1);

      for (final id in <String>['orphan-a', 'orphan-b', 'orphan-c']) {
        expect(
          await directoryStore.getByDirectoryId(id),
          isNull,
          reason: '$id was owned only by the deleted profile',
        );
        expect(
          await mediaStore.getByDirectoryId(id),
          isEmpty,
          reason: 'orphan media must go with its directory',
        );
      }

      final survivor = await directoryStore.getByDirectoryId('shared');
      expect(survivor, isNotNull);
      expect(survivor!.profileIds, equals(<String>[_survivor]));
      expect(survivor.bookmarkData, 'bookmark-shared');
      expect(
        survivor.lastScanAt,
        DateTime(2024, 2, 1),
        reason: 'the surviving profile should not have to rescan',
      );
      expect(
        survivor.tagIds,
        equals(<String>['tag-theirs']),
        reason: "the deleted profile's tags go; the survivor's stay",
      );
      expect(
        await mediaStore.getByDirectoryId('shared'),
        hasLength(2),
        reason: 'the scan cache is shared, so it survives with the directory',
      );

      expect(await tagStore.getByProfileId(_doomed), isEmpty);
      expect(await tagStore.getByProfileId(_survivor), hasLength(1));
      expect(await favoriteStore.getByProfileId(_survivor), hasLength(1));
      expect(await filterStore.getByProfileId(_survivor), hasLength(1));
      expect(profiles.removed, equals(<String>[_doomed]));
    },
  );

  test('keeps every deletion phase behind its dependency barrier', () async {
    final events = <String>[];
    final recordingProfiles = _FakeProfileRepository(
      <ProfileEntity>[_profile(_doomed), _profile(_survivor)],
      events: events,
    );

    ProfileScopedSources recordingSources(String profileId) {
      return ProfileScopedSources(
        directories: _RecordingDirectoryDataSource(
          database,
          profileId: profileId,
          directoryStoreBuilder: (_) => directoryStore,
          tagStoreBuilder: (_) => tagStore,
          events: events,
        ),
        media: _RecordingMediaDataSource(
          database,
          profileId: profileId,
          mediaStoreBuilder: (_) => mediaStore,
          directoryStoreBuilder: (_) => directoryStore,
          tagStoreBuilder: (_) => tagStore,
          events: events,
        ),
        tags: _RecordingTagDataSource(
          database,
          profileId: profileId,
          tagStoreBuilder: (_) => tagStore,
          directoryStoreBuilder: (_) => directoryStore,
          mediaStoreBuilder: (_) => mediaStore,
          events: events,
        ),
        favorites: _RecordingFavoriteDataSource(
          database,
          profileId: profileId,
          favoriteStoreBuilder: (_) => favoriteStore,
          mediaStoreBuilder: (_) => mediaStore,
          directoryStoreBuilder: (_) => directoryStore,
          events: events,
        ),
        filters: _RecordingFilterDataSource(
          database,
          profileId: profileId,
          storeBuilder: (_) => filterStore,
          events: events,
        ),
        covers: _RecordingCoverDataSource(
          database,
          profileId: profileId,
          storeBuilder: (_) => coverStore,
          events: events,
        ),
      );
    }

    for (final id in <String>['orphan-a', 'orphan-b']) {
      await seedDirectory(id, profileIds: <String>[_doomed]);
      await seedMedia('media-$id', id);
    }
    await seedDirectory(
      'shared',
      profileIds: <String>[_doomed, _survivor],
    );
    await seedMedia('media-shared', 'shared');

    final useCase = DeleteProfileUseCase(
      recordingProfiles,
      recordingSources,
      cleanupCollections: (id) async => events.add('collections:$id'),
      cleanupLookup: (id) async => events.add('lookup:$id'),
      cleanupPreparationFailures: (id) async => events.add('prep:$id'),
    );

    await useCase(_doomed);

    // Collections cancel first, before any scoped data moves.
    expect(events.first, 'collections:$_doomed');

    // Every orphan's media goes before the directories move; the shared
    // directory's scan cache is never a removal target.
    final mediaIndexes = events
        .asMap()
        .entries
        .where((entry) => entry.value.startsWith('media:'))
        .map((entry) => entry.key)
        .toList(growable: false);
    expect(mediaIndexes, hasLength(2));
    final directoriesIndex = events.indexOf('directories');
    expect(directoriesIndex, isNot(-1));
    expect(
      mediaIndexes.every((index) => index < directoriesIndex),
      isTrue,
      reason: 'media rows hang off the directory and must go first',
    );
    expect(
      events.any((event) => event == 'media:shared'),
      isFalse,
      reason: 'shared scan cache survives with its directory',
    );

    // Directories move before filters and favorites; both of those join
    // before tags, which reference tag ids.
    final filtersIndex = events.indexOf('filters');
    final favoritesIndex = events.indexOf('favorites');
    final tagsIndex = events.indexOf('tags');
    expect(filtersIndex, greaterThan(directoriesIndex));
    expect(favoritesIndex, greaterThan(directoriesIndex));
    expect(tagsIndex, greaterThan(filtersIndex));
    expect(tagsIndex, greaterThan(favoritesIndex));

    // Covers, lookup history, preparation diagnostics, then the row last.
    expect(events.indexOf('covers'), greaterThan(tagsIndex));
    expect(
      events.indexOf('lookup:$_doomed'),
      greaterThan(events.indexOf('covers')),
    );
    expect(
      events.indexOf('prep:$_doomed'),
      greaterThan(events.indexOf('lookup:$_doomed')),
    );
    expect(
      events.indexOf('profile-removed:$_doomed'),
      greaterThan(events.indexOf('prep:$_doomed')),
    );
    expect(events.last, 'profile-removed:$_doomed');
  });

  test(
    'mid-deletion failure stops later work, keeps the row, and retry heals',
    () async {
      for (final id in <String>['orphan-a', 'orphan-b', 'orphan-c']) {
        await seedDirectory(id, profileIds: <String>[_doomed]);
        await seedMedia('media-$id', id);
      }
      await seedDirectory(
        'shared',
        profileIds: <String>[_doomed, _survivor],
      );
      await seedTag('tag-mine', _doomed);
      await filterStore.put(
        SavedFilterModel(
          id: 'filter-mine',
          profileId: _doomed,
          name: 'mine',
          createdAt: DateTime(2024, 1, 1),
          updatedAt: DateTime(2024, 1, 1),
        ).toCollection(),
      );

      final events = <String>[];
      ProfileScopedSources failingSources(String profileId) {
        final intact = sourcesFor(profileId);
        return ProfileScopedSources(
          directories: intact.directories,
          media: _FailingMediaDataSource(
            database,
            profileId: profileId,
            mediaStoreBuilder: (_) => mediaStore,
            directoryStoreBuilder: (_) => directoryStore,
            tagStoreBuilder: (_) => tagStore,
            failOn: 'orphan-b',
            events: events,
          ),
          tags: intact.tags,
          favorites: intact.favorites,
          filters: intact.filters,
          covers: intact.covers,
        );
      }

      await expectLater(
        DeleteProfileUseCase(profiles, failingSources)(_doomed),
        throwsA(isA<StateError>()),
      );

      // Serial execution joins each step, so the failure trivially drains the
      // started work and stops every later batch and phase.
      expect(events, equals(<String>['media:orphan-a', 'media:orphan-b']));
      expect(await mediaStore.getByDirectoryId('orphan-a'), isEmpty);
      expect(
        await mediaStore.getByDirectoryId('orphan-b'),
        hasLength(1),
        reason: 'the failed write leaves its own rows in place',
      );
      expect(
        await mediaStore.getByDirectoryId('orphan-c'),
        hasLength(1),
        reason: 'later orphans are never attempted after a failure',
      );
      expect(
        await directoryStore.getByDirectoryId('orphan-a'),
        isNotNull,
        reason: 'directories only move after all orphan media is gone',
      );
      expect(await tagStore.getByProfileId(_doomed), hasLength(1));
      expect(await filterStore.getByProfileId(_doomed), hasLength(1));
      expect(profiles.removed, isEmpty);

      final report = await deleteProfile(_doomed);

      expect(report.directoriesDropped, 3);
      expect(report.directoriesKept, 1);
      expect(await mediaStore.getAll(), hasLength(0));
      expect(await directoryStore.getByDirectoryId('shared'), isNotNull);
      expect(await tagStore.getByProfileId(_doomed), isEmpty);
      expect(await filterStore.getByProfileId(_doomed), isEmpty);
      expect(profiles.removed, equals(<String>[_doomed]));
    },
  );
}
