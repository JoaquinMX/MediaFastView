import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/features/media_library/data/isar/directory_collection.dart';
import 'package:media_fast_view/features/media_library/data/isar/isar_media_data_source.dart';
import 'package:media_fast_view/features/media_library/data/isar/isar_media_query.dart';
import 'package:media_fast_view/features/media_library/data/isar/media_collection.dart';
import 'package:media_fast_view/features/media_library/data/models/directory_model.dart';
import 'package:media_fast_view/features/media_library/data/models/media_model.dart';
import 'package:media_fast_view/features/media_library/data/models/tag_model.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_query.dart';
import 'package:media_fast_view/features/media_library/domain/repositories/paged_media_repository.dart';
import 'package:media_fast_view/features/tagging/data/isar/tag_collection.dart';

import '../../../../helpers/in_memory_isar_stores.dart';

const String _profile = 'profile-1';

void main() {
  group('IsarMediaDataSource', () {
    late FakeIsarDatabase database;
    late InMemoryDirectoryCollectionStore directoryStore;
    late InMemoryMediaCollectionStore mediaStore;
    late InMemoryTagCollectionStore tagStore;
    late IsarMediaDataSource dataSource;

    setUp(() async {
      database = FakeIsarDatabase();
      directoryStore = InMemoryDirectoryCollectionStore();
      mediaStore = InMemoryMediaCollectionStore();
      tagStore = InMemoryTagCollectionStore();
      dataSource = IsarMediaDataSource(
        database,
        profileId: _profile,
        mediaStoreBuilder: (_) => mediaStore,
        directoryStoreBuilder: (_) => directoryStore,
        tagStoreBuilder: (_) => tagStore,
      );

      for (final tagId in <String>['tag-1', 'tag-2', 'a', 'b', 'c']) {
        await tagStore.put(
          TagModel(
            id: tagId,
            profileId: _profile,
            name: tagId,
            color: 0xFF000000,
            createdAt: DateTime.utc(2024, 1, 1),
          ).toCollection(),
        );
      }
    });

    DirectoryModel _buildDirectory(String id) {
      return DirectoryModel(
        id: id,
        path: '/path/$id',
        name: 'Directory $id',
        profileIds: const <String>[_profile],
        lastModified: DateTime.utc(2024, 1, 1),
      );
    }

    MediaModel _buildMedia({
      required String id,
      required String directoryId,
      List<String> tagIds = const <String>[],
    }) {
      return MediaModel(
        id: id,
        // Under its directory's path: a profile sees media through the
        // directories it owns, and `getMedia` matches on path containment.
        path: '/path/$directoryId/$id',
        name: 'Media $id',
        type: MediaType.image,
        size: 1024,
        lastModified: DateTime.utc(2024, 2, 1),
        tagIds: tagIds,
        directoryId: directoryId,
      );
    }

    Future<void> _seedDirectories(List<DirectoryModel> directories) async {
      for (final directory in directories) {
        await directoryStore.put(directory.toCollection());
      }
    }

    test('returns empty list when no media persisted', () async {
      final media = await dataSource.getMedia();

      expect(media, isEmpty);
    });

    test('saveMedia replaces stored media', () async {
      await _seedDirectories(<DirectoryModel>[_buildDirectory('dir-1')]);
      final initial = _buildMedia(id: 'media-1', directoryId: 'dir-1');
      await dataSource.saveMedia(<MediaModel>[initial]);

      final replacement = _buildMedia(id: 'media-2', directoryId: 'dir-1');
      await dataSource.saveMedia(<MediaModel>[replacement]);

      final media = await dataSource.getMedia();
      expect(media, equals(<MediaModel>[replacement]));
    });

    test('upsertMedia inserts and updates media entries', () async {
      await _seedDirectories(<DirectoryModel>[_buildDirectory('dir-1')]);
      final original = _buildMedia(id: 'media-1', directoryId: 'dir-1');
      await dataSource.saveMedia(<MediaModel>[original]);

      final updated = original.copyWith(name: 'Updated Media');
      final newItem = _buildMedia(id: 'media-2', directoryId: 'dir-1');
      await dataSource.upsertMedia(<MediaModel>[updated, newItem]);

      final media = await dataSource.getMedia();
      expect(media, hasLength(2));
      expect(media, containsAll(<MediaModel>[updated, newItem]));
    });

    test('physical rekey preserves another profile tags', () async {
      await _seedDirectories(<DirectoryModel>[_buildDirectory('dir-1')]);
      await tagStore.put(
        TagModel(
          id: 'foreign-tag',
          profileId: 'profile-2',
          name: 'Other profile tag',
          color: 0xFF000000,
          createdAt: DateTime.utc(2024),
        ).toCollection(),
      );
      final original = _buildMedia(
        id: 'before',
        directoryId: 'dir-1',
        tagIds: <String>['tag-1', 'foreign-tag'],
      );
      await mediaStore.put(original.toCollection());
      await dataSource.replaceMedia(
        oldMediaId: original.id,
        newMedia: original.copyWith(
          id: 'after',
          path: '/path/dir-1/after',
          tagIds: <String>['tag-2'],
        ),
      );
      final saved = await mediaStore.getByMediaId('after');
      expect(saved!.tagIds, containsAll(<String>['tag-2', 'foreign-tag']));
      expect(saved.tagIds, isNot(contains('tag-1')));
    });

    test('getMediaForDirectory filters by directory', () async {
      await _seedDirectories(<DirectoryModel>[
        _buildDirectory('dir-1'),
        _buildDirectory('dir-2'),
      ]);
      await dataSource.saveMedia(<MediaModel>[
        _buildMedia(id: 'media-1', directoryId: 'dir-1'),
        _buildMedia(id: 'media-2', directoryId: 'dir-2'),
      ]);

      final media = await dataSource.getMediaForDirectory('dir-1');
      expect(
        media,
        equals(<MediaModel>[_buildMedia(id: 'media-1', directoryId: 'dir-1')]),
      );
    });

    test('addMedia appends new entries', () async {
      await _seedDirectories(<DirectoryModel>[
        _buildDirectory('dir-1'),
        _buildDirectory('dir-2'),
      ]);
      await dataSource.saveMedia(<MediaModel>[
        _buildMedia(id: 'media-1', directoryId: 'dir-1'),
      ]);

      await dataSource.addMedia(<MediaModel>[
        _buildMedia(id: 'media-2', directoryId: 'dir-2'),
      ]);

      final media = await dataSource.getMedia();
      expect(media, hasLength(2));
    });

    test('updateMediaTags overwrites tag assignments', () async {
      await _seedDirectories(<DirectoryModel>[_buildDirectory('dir-1')]);
      final mediaModel = _buildMedia(
        id: 'media-1',
        directoryId: 'dir-1',
        tagIds: const <String>['old'],
      );
      await dataSource.saveMedia(<MediaModel>[mediaModel]);

      await dataSource.updateMediaTags('media-1', <String>['new', 'tags']);

      final media = await dataSource.getMedia();
      expect(media.single.tagIds, equals(<String>['new', 'tags']));
    });

    test('updateMediaTagsBatch updates only targeted entries', () async {
      await _seedDirectories(<DirectoryModel>[_buildDirectory('dir-1')]);
      final mediaModels = <MediaModel>[
        _buildMedia(
          id: 'media-1',
          directoryId: 'dir-1',
          tagIds: const <String>['keep'],
        ),
        _buildMedia(
          id: 'media-2',
          directoryId: 'dir-1',
          tagIds: const <String>['original'],
        ),
      ];
      await dataSource.saveMedia(mediaModels);

      final result = await dataSource.updateMediaTagsBatch(
        <String, List<String>>{
          'media-1': <String>['new'],
          'missing-media': const <String>['ignored'],
        },
      );

      final media = await dataSource.getMedia();
      final updated = media.firstWhere((m) => m.id == 'media-1');
      final untouched = media.firstWhere((m) => m.id == 'media-2');

      expect(updated.tagIds, equals(<String>['new']));
      expect(untouched.tagIds, equals(<String>['original']));
      expect(result.successfulIds, equals(<String>['media-1']));
      expect(result.failureReasons.keys, contains('missing-media'));
    });

    test('removeMediaForDirectory deletes matching entries', () async {
      await _seedDirectories(<DirectoryModel>[
        _buildDirectory('dir-1'),
        _buildDirectory('dir-2'),
      ]);
      await dataSource.saveMedia(<MediaModel>[
        _buildMedia(id: 'media-1', directoryId: 'dir-1'),
        _buildMedia(id: 'media-2', directoryId: 'dir-2'),
      ]);

      await dataSource.removeMediaForDirectory('dir-1');

      final media = await dataSource.getMedia();
      expect(
        media,
        equals(<MediaModel>[_buildMedia(id: 'media-2', directoryId: 'dir-2')]),
      );
    });

    test('migrateDirectoryId updates legacy references', () async {
      await _seedDirectories(<DirectoryModel>[
        _buildDirectory('legacy'),
        _buildDirectory('stable'),
      ]);
      await dataSource.saveMedia(<MediaModel>[
        _buildMedia(id: 'media-1', directoryId: 'legacy'),
      ]);

      await dataSource.migrateDirectoryId('legacy', 'stable');

      final media = await dataSource.getMedia();
      expect(media.single.directoryId, equals('stable'));
    });

    test('migrateDirectoryId is no-op when ids match', () async {
      await _seedDirectories(<DirectoryModel>[_buildDirectory('dir-1')]);
      await dataSource.saveMedia(<MediaModel>[
        _buildMedia(id: 'media-1', directoryId: 'dir-1'),
      ]);

      await dataSource.migrateDirectoryId('dir-1', 'dir-1');

      final media = await dataSource.getMedia();
      expect(media.single.directoryId, equals('dir-1'));
    });

    test('rows stored exactly at a profile root stay visible', () async {
      await _seedDirectories(<DirectoryModel>[_buildDirectory('dir-1')]);
      final atRoot = MediaModel(
        id: 'media-root',
        // Exactly the profile root, not beneath it.
        path: '/path/dir-1',
        name: 'dir-1',
        type: MediaType.image,
        size: 10,
        lastModified: DateTime.utc(2024, 2, 1),
        tagIds: const <String>[],
        directoryId: 'dir-1',
      );
      await dataSource.saveMedia(<MediaModel>[atRoot]);

      expect(await dataSource.getMedia(), contains(atRoot));
      expect(await dataSource.getMediaById('media-root'), isNotNull);

      final page = await dataSource.queryMediaPage(
        const MediaQuery(pageSize: 50),
      );
      expect(<String>[
        for (final item in page.items) item.id,
      ], contains('media-root'));
    });

    test('general path caps candidates and signals truncation', () async {
      await _seedDirectories(<DirectoryModel>[_buildDirectory('dir-1')]);
      for (var index = 0; index < 5100; index += 1) {
        await mediaStore.put(
          _buildMedia(id: 'bulk-$index', directoryId: 'dir-1').toCollection(),
        );
      }

      final page = await dataSource.queryMediaPage(
        const MediaQuery(pageSize: 500),
      );
      expect(page.isTruncated, isTrue);
      expect(page.totalCount, PagedMediaRepository.maxGeneralCandidates);
      expect(page.items, hasLength(500));

      final counted = await dataSource.countMedia(const MediaQuery());
      expect(counted, PagedMediaRepository.maxGeneralCandidates);

      // A selective query over the same data stays below the cap and is
      // reported as complete.
      final selective = await dataSource.queryMediaPage(
        const MediaQuery(search: 'bulk-5099', pageSize: 50),
      );
      expect(selective.isTruncated, isFalse);
      expect(selective.totalCount, 1);
    });

    test('pages carry the generation observed at query start', () async {
      await _seedDirectories(<DirectoryModel>[_buildDirectory('dir-1')]);
      await mediaStore.put(
        _buildMedia(id: 'media-1', directoryId: 'dir-1').toCollection(),
      );
      final before = dataSource.generation;

      final pending = dataSource.queryMediaPage(
        const MediaQuery(search: 'media', pageSize: 50),
      );
      await dataSource.addMedia(<MediaModel>[
        _buildMedia(id: 'media-2', directoryId: 'dir-1'),
      ]);
      final page = await pending;

      expect(page.generation, before);
      expect(dataSource.generation, greaterThan(before));
      expect(<String>[
        for (final item in page.items) item.id,
      ], contains('media-1'));
    });

    test('streamMediaBatches chunks boundedly with union equality', () async {
      await _seedDirectories(<DirectoryModel>[
        _buildDirectory('dir-1'),
        _buildDirectory('dir-2'),
      ]);
      for (var index = 0; index < 600; index += 1) {
        await mediaStore.put(
          _buildMedia(
            id: 'stream-$index',
            directoryId: index.isEven ? 'dir-1' : 'dir-2',
          ).toCollection(),
        );
      }

      final batches = <List<MediaModel>>[];
      await for (final batch in dataSource.streamMediaBatches()) {
        batches.add(batch);
      }

      expect(batches, hasLength(3));
      expect(batches[0], hasLength(256));
      expect(batches[1], hasLength(256));
      expect(batches[2], hasLength(88));
      final streamedIds = <String>{
        for (final batch in batches)
          for (final item in batch) item.id,
      };
      final all = await dataSource.getMedia();
      expect(streamedIds, <String>{for (final item in all) item.id});
      expect(all, hasLength(600));

      // The same seed exercises the bounded general path end to end.
      expect(await dataSource.countMedia(const MediaQuery()), 600);
      final first = await dataSource.queryMediaPage(
        const MediaQuery(pageSize: 500),
      );
      expect(first.isTruncated, isFalse);
      expect(first.totalCount, 600);
    });

    test(
      'removeMediaNotInDirectories only deletes positively-orphaned rows',
      () async {
        await _seedDirectories(<DirectoryModel>[
          _buildDirectory('dir-1'),
          _buildDirectory('dir-3'),
        ]);
        await mediaStore.put(
          _buildMedia(
            id: 'listed',
            directoryId: 'dir-1',
            tagIds: const <String>['tag-1'],
          ).toCollection(),
        );
        await mediaStore.put(
          _buildMedia(id: 'unknown-dir', directoryId: 'dir-2').toCollection(),
        );
        await mediaStore.put(
          _buildMedia(
            id: 'known-but-unlisted',
            directoryId: 'dir-3',
            tagIds: const <String>['tag-2'],
          ).toCollection(),
        );

        // dir-3 has a directory record but is absent from the list: a partial
        // list, so its rows must survive. dir-2 resolves to nothing and goes.
        await dataSource.removeMediaNotInDirectories(<String>['dir-1']);

        expect(await mediaStore.getByMediaId('listed'), isNotNull);
        final retained = await mediaStore.getByMediaId('known-but-unlisted');
        expect(retained, isNotNull);
        expect(retained!.tagIds, <String>['tag-2']);
        expect(await mediaStore.getByMediaId('unknown-dir'), isNull);
        final listedAfter = await mediaStore.getByMediaId('listed');
        expect(listedAfter!.tagIds, <String>['tag-1']);
      },
    );

    test('saveMedia and addMedia persist in bounded write batches', () async {
      await _seedDirectories(<DirectoryModel>[_buildDirectory('dir-1')]);
      final counting = _CountingMediaStore(mediaStore);
      final batched = IsarMediaDataSource(
        database,
        profileId: _profile,
        mediaStoreBuilder: (_) => counting,
        directoryStoreBuilder: (_) => directoryStore,
        tagStoreBuilder: (_) => tagStore,
      );
      List<MediaModel> buildBatch(String prefix) {
        return <MediaModel>[
          for (var index = 0; index < 600; index += 1)
            _buildMedia(
              id: '$prefix-$index',
              directoryId: 'dir-1',
              tagIds: index == 0 ? const <String>['tag-1'] : const <String>[],
            ),
        ];
      }

      await batched.saveMedia(buildBatch('s'));

      expect(counting.putAllSizes, <int>[500, 100]);
      expect(counting.writeTxnCount, 2);
      expect(await batched.getMedia(), hasLength(600));

      // A batched re-save still merges this profile's tags per row.
      final updated = buildBatch('s');
      updated[0] = updated[0].copyWith(tagIds: const <String>['tag-2']);
      await batched.saveMedia(updated);
      final reread = await batched.getMediaById('s-0');
      expect(reread!.tagIds, <String>['tag-2']);

      await batched.addMedia(buildBatch('a'));
      expect(counting.putAllSizes, <int>[500, 100, 500, 100, 500, 100]);
      expect(await batched.getMedia(), hasLength(1200));
    });

    test('isNativeFriendly gates native execution', () {
      MediaQuery query({
        List<String> directoryIds = const <String>['dir-1'],
        List<String> directoryPaths = const <String>[],
        String? search,
        List<String> tagIds = const <String>[],
        MediaTagMatch tagMatch = MediaTagMatch.any,
        Set<String>? favoriteIds,
        bool onlyFavorites = false,
        bool onlyUntagged = false,
        Set<MediaType> types = const <MediaType>{},
        String? targetDirectoryPath,
      }) {
        return MediaQuery(
          directoryIds: directoryIds,
          directoryPaths: directoryPaths,
          search: search,
          tagIds: tagIds,
          tagMatch: tagMatch,
          favoriteIds: favoriteIds,
          onlyFavorites: onlyFavorites,
          onlyUntagged: onlyUntagged,
          types: types,
          targetDirectoryPath: targetDirectoryPath,
        );
      }

      expect(IsarMediaQuery.isNativeFriendly(query()), isTrue);
      // Zero or several directories cannot use the single-directory path.
      expect(
        IsarMediaQuery.isNativeFriendly(query(directoryIds: const <String>[])),
        isFalse,
      );
      expect(
        IsarMediaQuery.isNativeFriendly(
          query(directoryIds: const <String>['a', 'b']),
        ),
        isFalse,
      );
      // Every computed predicate opts out of the native path.
      expect(
        IsarMediaQuery.isNativeFriendly(
          query(directoryPaths: const <String>['/lib']),
        ),
        isFalse,
      );
      expect(IsarMediaQuery.isNativeFriendly(query(search: 'apple')), isFalse);
      expect(
        IsarMediaQuery.isNativeFriendly(query(tagIds: const <String>['tag-1'])),
        isFalse,
      );
      expect(
        IsarMediaQuery.isNativeFriendly(
          query(favoriteIds: <String>{'m-1'}, onlyFavorites: true),
        ),
        isFalse,
      );
      expect(
        IsarMediaQuery.isNativeFriendly(query(onlyUntagged: true)),
        isFalse,
      );
      expect(
        IsarMediaQuery.isNativeFriendly(
          query(types: <MediaType>{MediaType.image}),
        ),
        isFalse,
      );
      expect(
        IsarMediaQuery.isNativeFriendly(query(targetDirectoryPath: '/lib/a')),
        isFalse,
      );
    });
  });
}

/// [MediaCollectionStore] decorator recording write batching behavior while
/// delegating everything to a real in-memory store.
class _CountingMediaStore implements MediaCollectionStore {
  _CountingMediaStore(this._inner);

  final InMemoryMediaCollectionStore _inner;

  final List<int> putAllSizes = <int>[];
  int writeTxnCount = 0;

  @override
  Future<List<MediaCollection>> getAll() => _inner.getAll();

  @override
  Future<void> putAll(List<MediaCollection> media) {
    putAllSizes.add(media.length);
    return _inner.putAll(media);
  }

  @override
  Future<void> put(MediaCollection media) => _inner.put(media);

  @override
  Future<void> clear() => _inner.clear();

  @override
  Future<MediaCollection?> getById(int id) => _inner.getById(id);

  @override
  Future<MediaCollection?> getByMediaId(String mediaId) =>
      _inner.getByMediaId(mediaId);

  @override
  Future<MediaCollection?> getByPath(String path) => _inner.getByPath(path);

  @override
  Future<List<MediaCollection>> getByDirectoryId(String directoryId) =>
      _inner.getByDirectoryId(directoryId);

  @override
  Future<void> deleteByIds(List<int> ids) => _inner.deleteByIds(ids);

  @override
  Future<T> writeTxn<T>(Future<T> Function() action) {
    writeTxnCount += 1;
    return _inner.writeTxn(action);
  }
}
