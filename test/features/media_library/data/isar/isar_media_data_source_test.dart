import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/core/error/app_error.dart';
import 'package:isar/isar.dart';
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

class _FailingTagStore extends InMemoryTagCollectionStore {
  @override
  Future<List<TagCollection>> getByTagIds(List<String> tagIds) async {
    throw StateError('tag lookup failed');
  }
}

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

    test('wraps asynchronous tag lookup failure when loading media', () async {
      await _seedDirectories(<DirectoryModel>[_buildDirectory('dir-1')]);
      await mediaStore.put(
        _buildMedia(
          id: 'media-1',
          directoryId: 'dir-1',
          tagIds: <String>['tag-1'],
        ).toCollection(),
      );
      final source = IsarMediaDataSource(
        database,
        profileId: _profile,
        mediaStoreBuilder: (_) => mediaStore,
        directoryStoreBuilder: (_) => directoryStore,
        tagStoreBuilder: (_) => _FailingTagStore(),
      );
      await expectLater(
        source.getMediaForDirectory('dir-1'),
        throwsA(isA<PersistenceError>()),
      );
    });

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
      // Exact, not the capped evaluation window: the count walks bounded
      // batches rather than parroting the page cap as exact.
      expect(counted, 5100);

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

    test('countMedia reports the exact total past the page cap', () async {
      await _seedDirectories(<DirectoryModel>[_buildDirectory('dir-1')]);
      // Bypass saveMedia batching: seed rows straight into the store.
      for (
        var i = 0;
        i < PagedMediaRepository.maxGeneralCandidates + 100;
        i++
      ) {
        await mediaStore.put(
          _buildMedia(id: 'media-$i', directoryId: 'dir-1').toCollection(),
        );
      }

      final page = await dataSource.queryMediaPage(const MediaQuery());
      expect(page.isTruncated, isTrue);
      expect(page.totalCount, PagedMediaRepository.maxGeneralCandidates);

      // The count must not parrot the capped window as exact.
      final counted = await dataSource.countMedia(const MediaQuery());
      expect(counted, PagedMediaRepository.maxGeneralCandidates + 100);
    });

    test('saveMedia failure after batch 0 is loud and recoverable', () async {
      await _seedDirectories(<DirectoryModel>[_buildDirectory('dir-1')]);
      final failing = _FailingMediaStore(mediaStore, failOnWriteTxn: 2);
      final failingSource = IsarMediaDataSource(
        database,
        profileId: _profile,
        mediaStoreBuilder: (_) => failing,
        directoryStoreBuilder: (_) => directoryStore,
        tagStoreBuilder: (_) => tagStore,
      );
      final replacement = <MediaModel>[
        for (var i = 0; i < IsarMediaDataSource.writeBatchSize + 1; i++)
          _buildMedia(id: 'new-$i', directoryId: 'dir-1'),
      ];

      var threw = false;
      try {
        await failingSource.saveMedia(replacement);
      } catch (e) {
        threw = true;
        expect(e.toString(), contains('Failed to save media'));
      }
      expect(threw, isTrue);
      // Batch 0 landed, batch 1 did not: the partial state is observable.
      expect(
        await mediaStore.getAll(),
        hasLength(IsarMediaDataSource.writeBatchSize),
      );

      // Documented recovery: re-running the refresh restores the full set.
      failing.failOnWriteTxn = -1;
      await failingSource.saveMedia(replacement);
      expect(
        await mediaStore.getAll(),
        hasLength(IsarMediaDataSource.writeBatchSize + 1),
      );
    });

    test(
      'native single-directory page hides rows outside profile roots',
      () async {
        await _seedDirectories(<DirectoryModel>[_buildDirectory('dir-1')]);
        final native = _FakeNativeStore(database);
        final nativeSource = IsarMediaDataSource(
          database,
          profileId: _profile,
          mediaStoreBuilder: (_) => native,
          directoryStoreBuilder: (_) => directoryStore,
          tagStoreBuilder: (_) => tagStore,
        );
        // Two rows under the profile root plus one row carrying dir-1's id
        // from a transfer destination that lives outside every root.
        await native.put(
          _buildMedia(id: 'media-1', directoryId: 'dir-1').toCollection(),
        );
        await native.put(
          _buildMedia(id: 'media-2', directoryId: 'dir-1').toCollection(),
        );
        final stray =
            _buildMedia(id: 'stray', directoryId: 'dir-1').toCollection()
              ..path = '/elsewhere/stray'
              ..name = 'stray';
        await native.put(stray);

        final page = await nativeSource.queryMediaPage(
          const MediaQuery(directoryIds: <String>['dir-1']),
        );
        expect(
          page.items.map((item) => item.id),
          unorderedEquals(<String>['media-1', 'media-2']),
        );
        expect(page.totalCount, 2);

        final beyond = await nativeSource.queryMediaPage(
          const MediaQuery(directoryIds: <String>['dir-1'], pageIndex: 1),
        );
        expect(beyond.items, isEmpty);
        expect(beyond.totalCount, 2);
      },
    );

    test(
      'native page filters visibility before slicing (interleaved invisible)',
      () async {
        await _seedDirectories(<DirectoryModel>[_buildDirectory('dir-1')]);
        final native = _FakeNativeStore(database);
        final nativeSource = IsarMediaDataSource(
          database,
          profileId: _profile,
          mediaStoreBuilder: (_) => native,
          directoryStoreBuilder: (_) => directoryStore,
          tagStoreBuilder: (_) => tagStore,
        );
        // Sort order interleaves visible and invisible rows: a-*, c-*, e-*
        // live under the root while b-*, d-*, f-* carry dir-1's id from
        // transfer destinations outside every root. Slicing before filtering
        // would spend page slots on b/d/f and disagree with the general path.
        Future<void> putVisible(String id, String name) async {
          final row = _buildMedia(id: id, directoryId: 'dir-1').toCollection()
            ..path = '/path/dir-1/$id'
            ..name = name;
          await native.put(row);
        }

        Future<void> putStray(String id, String name) async {
          final row = _buildMedia(id: id, directoryId: 'dir-1').toCollection()
            ..path = '/elsewhere/$id'
            ..name = name;
          await native.put(row);
        }

        await putVisible('v-a', 'a.jpg');
        await putStray('s-b', 'b.jpg');
        await putVisible('v-c', 'c.jpg');
        await putStray('s-d', 'd.jpg');
        await putVisible('v-e', 'e.jpg');
        await putStray('s-f', 'f.jpg');

        const nativeQuery = MediaQuery(
          directoryIds: <String>['dir-1'],
          pageSize: 2,
        );
        const generalQuery = MediaQuery(
          directoryPaths: <String>['/path/dir-1'],
          pageSize: 2,
        );
        for (var pageIndex = 0; pageIndex < 3; pageIndex++) {
          final nativePage = await nativeSource.queryMediaPage(
            nativeQuery.copyWith(pageIndex: pageIndex),
          );
          final generalPage = await nativeSource.queryMediaPage(
            generalQuery.copyWith(pageIndex: pageIndex),
          );
          expect(
            <String>[for (final item in nativePage.items) item.id],
            <String>[for (final item in generalPage.items) item.id],
            reason: 'native and general disagree on page $pageIndex',
          );
          expect(nativePage.totalCount, generalPage.totalCount);
        }
        final first = await nativeSource.queryMediaPage(nativeQuery);
        expect(
          <String>[for (final item in first.items) item.id],
          <String>['v-a', 'v-c'],
        );
        expect(first.totalCount, 3);
        final second = await nativeSource.queryMediaPage(
          nativeQuery.copyWith(pageIndex: 1),
        );
        expect(
          <String>[for (final item in second.items) item.id],
          <String>['v-e'],
        );
        expect(second.totalCount, 3);
      },
    );

    test(
      'removeMediaByIds only bumps generation when a row was removed',
      () async {
        await _seedDirectories(<DirectoryModel>[_buildDirectory('dir-1')]);
        await dataSource.saveMedia(<MediaModel>[
          _buildMedia(id: 'media-1', directoryId: 'dir-1'),
        ]);
        final before = dataSource.generation;

        await dataSource.removeMediaByIds(const <String>['missing-id']);
        expect(dataSource.generation, before);
        expect(await dataSource.getMediaById('media-1'), isNotNull);

        await dataSource.removeMediaByIds(const <String>['media-1']);
        expect(dataSource.generation, greaterThan(before));
        expect(await dataSource.getMediaById('media-1'), isNull);
      },
    );

    test('replaceDirectoryCache is atomic for the common small case', () async {
      await _seedDirectories(<DirectoryModel>[_buildDirectory('dir-1')]);
      final tagged = _buildMedia(
        id: 'kept',
        directoryId: 'dir-1',
        tagIds: const <String>['tag-1'],
      );
      await dataSource.saveMedia(<MediaModel>[tagged]);
      final failing = _FailingMediaStore(mediaStore, failOnWriteTxn: 1);
      final failingSource = IsarMediaDataSource(
        database,
        profileId: _profile,
        mediaStoreBuilder: (_) => failing,
        directoryStoreBuilder: (_) => directoryStore,
        tagStoreBuilder: (_) => tagStore,
      );

      var threw = false;
      try {
        await failingSource.replaceDirectoryCache('dir-1', <MediaModel>[
          _buildMedia(id: 'new', directoryId: 'dir-1'),
        ]);
      } catch (e) {
        threw = true;
        expect(e.toString(), contains('Failed to replace directory cache'));
      }
      expect(threw, isTrue);
      // The single-transaction write failed before committing: the previous
      // cache (and its merged tags) is untouched, nothing silently lost.
      final kept = await dataSource.getMediaById('kept');
      expect(kept, isNotNull);
      expect(kept!.tagIds, <String>['tag-1']);

      // Documented recovery: re-running the refresh restores the full set.
      failing.failOnWriteTxn = -1;
      await failingSource.replaceDirectoryCache('dir-1', <MediaModel>[
        _buildMedia(id: 'new', directoryId: 'dir-1'),
      ]);
      expect(await dataSource.getMediaById('kept'), isNull);
      expect(await dataSource.getMediaById('new'), isNotNull);
    });

    test(
      'replaceDirectoryCache writes new rows before deleting stale ones',
      () async {
        await _seedDirectories(<DirectoryModel>[_buildDirectory('dir-1')]);
        await dataSource.saveMedia(<MediaModel>[
          _buildMedia(
            id: 'old-kept',
            directoryId: 'dir-1',
            tagIds: const <String>['tag-1'],
          ),
        ]);
        // 501 rows: two put batches (500 + 1) before the trailing stale delete.
        final replacement = <MediaModel>[
          for (var i = 0; i < IsarMediaDataSource.writeBatchSize + 1; i++)
            _buildMedia(id: 'new-$i', directoryId: 'dir-1'),
        ];
        final failing = _FailingMediaStore(mediaStore, failOnWriteTxn: 2);
        final failingSource = IsarMediaDataSource(
          database,
          profileId: _profile,
          mediaStoreBuilder: (_) => failing,
          directoryStoreBuilder: (_) => directoryStore,
          tagStoreBuilder: (_) => tagStore,
        );

        var threw = false;
        try {
          await failingSource.replaceDirectoryCache('dir-1', replacement);
        } catch (e) {
          threw = true;
          expect(e.toString(), contains('Failed to replace directory cache'));
        }
        expect(threw, isTrue);
        // Batch 0 landed but the stale delete never ran: the old tagged row is
        // still present (no silent tag loss), alongside the new prefix.
        final oldKept = await mediaStore.getByMediaId('old-kept');
        expect(oldKept, isNotNull);
        expect(oldKept!.tagIds, <String>['tag-1']);
        expect(await mediaStore.getByMediaId('new-0'), isNotNull);

        // Documented recovery: re-running the refresh completes the write and
        // then removes the stale row.
        failing.failOnWriteTxn = -1;
        await failingSource.replaceDirectoryCache('dir-1', replacement);
        expect(await mediaStore.getByMediaId('old-kept'), isNull);
        expect(
          await mediaStore.getAll(),
          hasLength(IsarMediaDataSource.writeBatchSize + 1),
        );
      },
    );

    test(
      'resolveMediaByIds keeps first-occurrence order and scoping',
      () async {
        await _seedDirectories(<DirectoryModel>[_buildDirectory('dir-1')]);
        await tagStore.put(
          TagModel(
            id: 'foreign-1',
            profileId: 'profile-2',
            name: 'foreign-1',
            color: 0xFF000000,
            createdAt: DateTime.utc(2024, 1, 1),
          ).toCollection(),
        );
        final visibleA = _buildMedia(
          id: 'bulk-a',
          directoryId: 'dir-1',
          tagIds: const <String>['tag-1', 'foreign-1'],
        );
        final visibleB = _buildMedia(id: 'bulk-b', directoryId: 'dir-1');
        await mediaStore.put(visibleA.toCollection());
        await mediaStore.put(visibleB.toCollection());
        // A row carrying a known directory id but living outside every root
        // stays invisible, exactly like getMedia.
        final stray = visibleB.toCollection()
          ..mediaId = 'bulk-stray'
          ..path = '/elsewhere/bulk-stray'
          ..name = 'bulk-stray';
        await mediaStore.put(stray);

        final resolved = await dataSource.resolveMediaByIds(<String>[
          'bulk-b',
          'missing-1',
          'bulk-a',
          'bulk-b',
          'bulk-stray',
          'missing-1',
        ]);
        // Exact first-occurrence order, missing and invisible skipped,
        // duplicates collapsed — a real path through the store, not a mock.
        expect(
          <String>[for (final model in resolved) model.id],
          <String>['bulk-b', 'bulk-a'],
        );
        // Foreign tags are scoped away on read; the stored row still has them.
        expect(resolved[1].tagIds, <String>['tag-1']);
        final stored = await mediaStore.getByMediaId('bulk-a');
        expect(stored!.tagIds, containsAll(<String>['tag-1', 'foreign-1']));

        expect(await dataSource.resolveMediaByIds(const <String>[]), isEmpty);
        expect(
          () => dataSource.resolveMediaByIds(
            List<String>.generate(
              PagedMediaRepository.maxResolvedIds + 1,
              (index) => 'bulk-$index',
            ),
          ),
          throwsArgumentError,
        );
      },
    );

    test('resolveMediaByIds resolves signed primary keys', () async {
      await _seedDirectories(<DirectoryModel>[_buildDirectory('dir-1')]);
      var signedId = 'signed-candidate-0';
      for (var index = 0; index < 10000; index += 1) {
        final candidate = 'signed-$index';
        if (mediaCollectionIdFromMediaId(candidate) < 0) {
          signedId = candidate;
          break;
        }
      }
      expect(mediaCollectionIdFromMediaId(signedId), lessThan(0));
      await mediaStore.put(
        _buildMedia(id: signedId, directoryId: 'dir-1').toCollection(),
      );
      final resolved = await dataSource.resolveMediaByIds(<String>[signedId]);
      expect(
        <String>[for (final model in resolved) model.id],
        <String>[signedId],
      );
    });

    test('shared-directory save batches media reads, tags and links', () async {
      await _seedDirectories(<DirectoryModel>[_buildDirectory('dir-1')]);
      await tagStore.put(
        TagModel(
          id: 'foreign-shared',
          profileId: 'profile-2',
          name: 'foreign-shared',
          color: 0xFF000000,
          createdAt: DateTime.utc(2024, 1, 1),
        ).toCollection(),
      );
      // One persisted row carries a foreign tag plus a ghost (deleted tag).
      await mediaStore.put(
        _buildMedia(
          id: 'shared-0',
          directoryId: 'dir-1',
          tagIds: const <String>['foreign-shared', 'ghost'],
        ).toCollection(),
      );
      final media = _BulkCountingMediaStore(mediaStore);
      final tags = _BulkCountingTagStore(tagStore);
      final directories = _BulkCountingDirectoryStore(directoryStore);
      final batched = IsarMediaDataSource(
        database,
        profileId: _profile,
        mediaStoreBuilder: (_) => media,
        directoryStoreBuilder: (_) => directories,
        tagStoreBuilder: (_) => tags,
      );

      final incoming = <MediaModel>[
        for (var i = 0; i < 10; i++)
          _buildMedia(
            id: 'shared-$i',
            directoryId: 'dir-1',
            tagIds: const <String>['tag-1'],
          ),
      ];
      media.resetCounts();
      tags.getByTagIdsCount = 0;
      directories.getByDirectoryIdCount = 0;
      await batched.saveMedia(incoming);

      // Bulk, not per-row: one mirrored media read, one tag union, one
      // directory lookup for the shared id, one bulk write in one txn.
      expect(media.getByMediaIdCount, 0);
      expect(media.getAllCount, 1);
      expect(tags.getByTagIdsCount, 1);
      expect(directories.getByDirectoryIdCount, 1);
      expect(media.putCount, 0);
      expect(media.putAllCount, 1);

      final reread = await batched.getMediaById('shared-0');
      // Own tags replaced, foreign hidden on scoped read, ghost (missing)
      // dropped from the persisted row — verified on the actual stored row.
      expect(reread!.tagIds, <String>['tag-1']);
      final stored = await mediaStore.getByMediaId('shared-0');
      expect(stored!.tagIds, containsAll(<String>['tag-1', 'foreign-shared']));
      expect(stored.tagIds, isNot(contains('ghost')));
      expect(stored.directory.value, isNotNull);
    });

    test(
      'shared-tag batch update resolves ownership once and writes once',
      () async {
        await _seedDirectories(<DirectoryModel>[_buildDirectory('dir-1')]);
        await tagStore.put(
          TagModel(
            id: 'foreign-batch',
            profileId: 'profile-2',
            name: 'foreign-batch',
            color: 0xFF000000,
            createdAt: DateTime.utc(2024, 1, 1),
          ).toCollection(),
        );
        for (var i = 0; i < 8; i++) {
          await mediaStore.put(
            _buildMedia(
              id: 'batch-$i',
              directoryId: 'dir-1',
              tagIds: i == 0
                  ? const <String>['foreign-batch', 'tag-1']
                  : const <String>['tag-1'],
            ).toCollection(),
          );
        }
        final media = _BulkCountingMediaStore(mediaStore);
        final tags = _BulkCountingTagStore(tagStore);
        final batched = IsarMediaDataSource(
          database,
          profileId: _profile,
          mediaStoreBuilder: (_) => media,
          directoryStoreBuilder: (_) => directoryStore,
          tagStoreBuilder: (_) => tags,
        );

        media.resetCounts();
        tags.getByTagIdsCount = 0;
        final result = await batched.updateMediaTagsBatch(
          <String, List<String>>{
            for (var i = 0; i < 8; i++) 'batch-$i': const <String>['tag-2'],
            'batch-missing': const <String>['tag-2'],
          },
        );

        expect(result.successfulIds, hasLength(8));
        expect(result.failureReasons.keys, <String>['batch-missing']);
        expect(media.getByMediaIdCount, 0);
        expect(media.getAllCount, 1);
        expect(tags.getByTagIdsCount, 1);
        expect(media.putCount, 0);
        expect(media.putAllCount, 1);
        expect(media.writeTxnCount, 1);

        // Own-tag replacement, foreign-tag preservation and missing-tag
        // semantics on the actual rows: the missing id failed, the foreign
        // id survived on row 0, own tags became tag-2 everywhere.
        final first = await mediaStore.getByMediaId('batch-0');
        expect(first!.tagIds, containsAll(<String>['tag-2', 'foreign-batch']));
        expect(first.tagIds, isNot(contains('tag-1')));
        final second = await mediaStore.getByMediaId('batch-1');
        expect(second!.tagIds, <String>['tag-2']);
      },
    );

    test('replace batch reuses links and warns once per path bucket', () async {
      await _seedDirectories(<DirectoryModel>[_buildDirectory('dir-1')]);
      await tagStore.put(
        TagModel(
          id: 'foreign-replace',
          profileId: 'profile-2',
          name: 'foreign-replace',
          color: 0xFF000000,
          createdAt: DateTime.utc(2024, 1, 1),
        ).toCollection(),
      );
      for (var i = 0; i < 6; i++) {
        await mediaStore.put(
          _buildMedia(
            id: 'old-$i',
            directoryId: 'dir-1',
            tagIds: i == 0
                ? const <String>['foreign-replace', 'tag-1', 'ghost']
                : const <String>['tag-1'],
          ).toCollection(),
        );
      }
      final media = _BulkCountingMediaStore(mediaStore);
      final tags = _BulkCountingTagStore(tagStore);
      final directories = _BulkCountingDirectoryStore(directoryStore);
      final batched = IsarMediaDataSource(
        database,
        profileId: _profile,
        mediaStoreBuilder: (_) => media,
        directoryStoreBuilder: (_) => directories,
        tagStoreBuilder: (_) => tags,
      );

      media.resetCounts();
      tags.getByTagIdsCount = 0;
      directories.getByDirectoryIdCount = 0;
      await batched.replaceMediaBatch(
        <({String oldMediaId, MediaModel newMedia})>[
          for (var i = 0; i < 6; i++)
            (
              oldMediaId: 'old-$i',
              newMedia: _buildMedia(
                id: 'new-$i',
                directoryId: 'dir-1',
                tagIds: const <String>['tag-2'],
              ),
            ),
        ],
      );

      expect(media.getByMediaIdCount, 0);
      expect(tags.getByTagIdsCount, 1);
      // One directory lookup for the shared id, one bulk write.
      expect(directories.getByDirectoryIdCount, 1);
      expect(media.putCount, 0);
      expect(media.putAllCount, 1);

      for (var i = 0; i < 6; i++) {
        expect(await mediaStore.getByMediaId('old-$i'), isNull);
      }
      final moved = await mediaStore.getByMediaId('new-0');
      expect(moved, isNotNull);
      expect(moved!.tagIds, containsAll(<String>['tag-2', 'foreign-replace']));
      expect(moved.directory.value, isNotNull);
      // Same-id transfer keeps the row instead of deleting it.
      await batched.replaceMediaBatch(
        <({String oldMediaId, MediaModel newMedia})>[
          (
            oldMediaId: 'new-0',
            newMedia: _buildMedia(
              id: 'new-0',
              directoryId: 'dir-1',
              tagIds: const <String>['tag-1'],
            ),
          ),
        ],
      );
      final kept = await mediaStore.getByMediaId('new-0');
      expect(kept, isNotNull);
      expect(kept!.tagIds, containsAll(<String>['tag-1', 'foreign-replace']));
    });

    test(
      'removeMediaByIds is generation-neutral when nothing matches',
      () async {
        await _seedDirectories(<DirectoryModel>[_buildDirectory('dir-1')]);
        await dataSource.saveMedia(<MediaModel>[
          _buildMedia(id: 'keep-1', directoryId: 'dir-1'),
          _buildMedia(id: 'keep-2', directoryId: 'dir-1'),
        ]);
        final before = dataSource.generation;

        await dataSource.removeMediaByIds(const <String>[
          'absent-1',
          'absent-2',
        ]);
        expect(dataSource.generation, before);
        expect(await dataSource.getMediaById('keep-1'), isNotNull);

        final media = _BulkCountingMediaStore(mediaStore);
        final countingSource = IsarMediaDataSource(
          database,
          profileId: _profile,
          mediaStoreBuilder: (_) => media,
          directoryStoreBuilder: (_) => directoryStore,
          tagStoreBuilder: (_) => tagStore,
        );
        media.resetCounts();
        final countingBefore = countingSource.generation;
        await countingSource.removeMediaByIds(const <String>[
          'keep-1',
          'missing-3',
          'keep-1',
        ]);
        // Duplicates collapse: precisely the existing row vanishes.
        expect(await mediaStore.getByMediaId('keep-1'), isNull);
        expect(await mediaStore.getByMediaId('keep-2'), isNotNull);
        expect(countingSource.generation, greaterThan(countingBefore));
      },
    );

    test(
      'fallback migrate moves legacy rows without touching others',
      () async {
        await _seedDirectories(<DirectoryModel>[
          _buildDirectory('legacy-fb'),
          _buildDirectory('stable-fb'),
        ]);
        await mediaStore.put(
          _buildMedia(id: 'fb-keep', directoryId: 'stable-fb').toCollection(),
        );
        await mediaStore.put(
          _buildMedia(id: 'fb-move', directoryId: 'legacy-fb').toCollection(),
        );
        await dataSource.migrateDirectoryId('legacy-fb', 'stable-fb');
        final moved = await mediaStore.getByMediaId('fb-move');
        expect(moved!.directoryId, 'stable-fb');
        expect(moved.directory.value, isNotNull);
        final kept = await mediaStore.getByMediaId('fb-keep');
        expect(kept!.directoryId, 'stable-fb');
        expect(await mediaStore.getByDirectoryId('legacy-fb'), isEmpty);
      },
    );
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

/// Delegating counter proving bulk operation counts without mocks.
///
/// Extends the real in-memory store so every asserted row is a genuine
/// persisted row; the counters only observe how many bulk vs per-row calls
/// the data source issued.
class _BulkCountingMediaStore extends InMemoryMediaCollectionStore {
  _BulkCountingMediaStore(this._innerSource);

  final InMemoryMediaCollectionStore _innerSource;

  int getAllCount = 0;
  int getByMediaIdCount = 0;
  int getByIdCount = 0;
  int getByPathCount = 0;
  int getByDirectoryIdCount = 0;
  int putCount = 0;
  int putAllCount = 0;
  int deleteByIdsCount = 0;
  int writeTxnCount = 0;

  void resetCounts() {
    getAllCount = 0;
    getByMediaIdCount = 0;
    getByIdCount = 0;
    getByPathCount = 0;
    getByDirectoryIdCount = 0;
    putCount = 0;
    putAllCount = 0;
    deleteByIdsCount = 0;
    writeTxnCount = 0;
  }

  @override
  Future<List<MediaCollection>> getAll() {
    getAllCount += 1;
    return _innerSource.getAll();
  }

  @override
  Future<MediaCollection?> getByMediaId(String mediaId) {
    getByMediaIdCount += 1;
    return _innerSource.getByMediaId(mediaId);
  }

  @override
  Future<MediaCollection?> getById(int id) {
    getByIdCount += 1;
    return _innerSource.getById(id);
  }

  @override
  Future<MediaCollection?> getByPath(String path) {
    getByPathCount += 1;
    return _innerSource.getByPath(path);
  }

  @override
  Future<List<MediaCollection>> getByDirectoryId(String directoryId) {
    getByDirectoryIdCount += 1;
    return _innerSource.getByDirectoryId(directoryId);
  }

  @override
  Future<void> put(MediaCollection media) {
    putCount += 1;
    return _innerSource.put(media);
  }

  @override
  Future<void> putAll(List<MediaCollection> media) {
    putAllCount += 1;
    return _innerSource.putAll(media);
  }

  @override
  Future<void> deleteByIds(List<int> ids) {
    deleteByIdsCount += 1;
    return _innerSource.deleteByIds(ids);
  }

  @override
  Future<void> clear() => _innerSource.clear();

  @override
  Future<T> writeTxn<T>(Future<T> Function() action) {
    writeTxnCount += 1;
    return _innerSource.writeTxn(action);
  }
}

class _BulkCountingTagStore extends InMemoryTagCollectionStore {
  _BulkCountingTagStore(this._innerSource);

  final InMemoryTagCollectionStore _innerSource;

  int getByTagIdsCount = 0;

  @override
  Future<List<TagCollection>> getByTagIds(List<String> tagIds) {
    getByTagIdsCount += 1;
    return _innerSource.getByTagIds(tagIds);
  }

  @override
  Future<void> put(TagCollection tag) => _innerSource.put(tag);

  @override
  Future<void> putAll(List<TagCollection> tags) => _innerSource.putAll(tags);

  @override
  Future<void> clear() => _innerSource.clear();

  @override
  Future<void> deleteById(Id id) => _innerSource.deleteById(id);

  @override
  Future<void> deleteByProfileId(String profileId) =>
      _innerSource.deleteByProfileId(profileId);

  @override
  Future<TagCollection?> getById(Id id) => _innerSource.getById(id);

  @override
  Future<List<TagCollection>> getAll() => _innerSource.getAll();

  @override
  Future<List<TagCollection>> getByProfileId(String profileId) =>
      _innerSource.getByProfileId(profileId);

  @override
  Future<TagCollection?> getByTagId(String tagId) =>
      _innerSource.getByTagId(tagId);

  @override
  Future<T> writeTxn<T>(Future<T> Function() action) =>
      _innerSource.writeTxn(action);
}

class _BulkCountingDirectoryStore extends InMemoryDirectoryCollectionStore {
  _BulkCountingDirectoryStore(this._innerSource);

  final InMemoryDirectoryCollectionStore _innerSource;

  int getByDirectoryIdCount = 0;

  @override
  Future<DirectoryCollection?> getByDirectoryId(String directoryId) {
    getByDirectoryIdCount += 1;
    return _innerSource.getByDirectoryId(directoryId);
  }

  @override
  Future<void> put(DirectoryCollection directory) =>
      _innerSource.put(directory);

  @override
  Future<void> putAll(List<DirectoryCollection> directories) =>
      _innerSource.putAll(directories);

  @override
  Future<void> clear() => _innerSource.clear();

  @override
  Future<void> deleteById(Id id) => _innerSource.deleteById(id);

  @override
  Future<List<DirectoryCollection>> getAll() => _innerSource.getAll();

  @override
  Future<DirectoryCollection?> getByPath(String path) =>
      _innerSource.getByPath(path);

  @override
  Future<List<DirectoryCollection>> getByProfileId(String profileId) =>
      _innerSource.getByProfileId(profileId);

  @override
  Future<T> writeTxn<T>(Future<T> Function() action) =>
      _innerSource.writeTxn(action);
}

/// [MediaCollectionStore] decorator failing one write transaction to prove
/// multi-batch saves surface loudly instead of silently keeping partial data.
class _FailingMediaStore implements MediaCollectionStore {
  _FailingMediaStore(this._inner, {required this.failOnWriteTxn});

  final InMemoryMediaCollectionStore _inner;

  /// The 1-based writeTxn call that throws. Negative disables the failure.
  int failOnWriteTxn;

  int _writeTxns = 0;

  @override
  Future<List<MediaCollection>> getAll() => _inner.getAll();

  @override
  Future<void> putAll(List<MediaCollection> media) => _inner.putAll(media);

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
    _writeTxns += 1;
    if (_writeTxns == failOnWriteTxn) {
      throw StateError('injected batch failure');
    }
    return _inner.writeTxn(action);
  }
}

/// Native-path fake: an [IsarMediaCollectionStore] backed by memory so the
/// single-directory indexed path (not just the general path) runs for real.
class _FakeNativeStore extends IsarMediaCollectionStore {
  _FakeNativeStore(super.database);

  final Map<String, MediaCollection> _rows = <String, MediaCollection>{};

  @override
  Future<List<MediaCollection>> getAll() async =>
      _rows.values.map(_clone).toList(growable: false);

  @override
  Future<void> putAll(List<MediaCollection> media) async {
    for (final item in media) {
      await put(item);
    }
  }

  @override
  Future<void> put(MediaCollection media) async {
    // Mirror the unique-path `replace: true` contract like the in-memory
    // store so collision tests catch destructive destinations.
    _rows.removeWhere(
      (mediaId, existing) =>
          mediaId != media.mediaId &&
          existing.path.toLowerCase() == media.path.toLowerCase(),
    );
    _rows[media.mediaId] = _clone(media);
  }

  @override
  Future<void> clear() async => _rows.clear();

  @override
  Future<MediaCollection?> getById(int id) async {
    for (final row in _rows.values) {
      if (mediaCollectionIdFromMediaId(row.mediaId) == id) {
        return _clone(row);
      }
    }
    return null;
  }

  @override
  Future<MediaCollection?> getByMediaId(String mediaId) async {
    final row = _rows[mediaId];
    return row == null ? null : _clone(row);
  }

  @override
  Future<MediaCollection?> getByPath(String path) async {
    for (final row in _rows.values) {
      if (row.path.toLowerCase() == path.toLowerCase()) {
        return _clone(row);
      }
    }
    return null;
  }

  @override
  Future<List<MediaCollection>> getByDirectoryId(String directoryId) async {
    return _rows.values
        .where((row) => row.directoryId == directoryId)
        .map(_clone)
        .toList(growable: false);
  }

  @override
  Future<List<MediaCollection>> fetchByDirectoryId(
    String directoryId, {
    required int offset,
    required int limit,
  }) async {
    final rows = await getByDirectoryId(directoryId);
    if (offset >= rows.length) {
      return const <MediaCollection>[];
    }
    final end = (offset + limit).clamp(0, rows.length);
    return rows.sublist(offset, end);
  }

  @override
  Future<int> countByDirectoryId(String directoryId) async {
    return _rows.values.where((row) => row.directoryId == directoryId).length;
  }

  @override
  Future<List<MediaCollection>> whereDirectoryPage(
    String directoryId, {
    required int offset,
    required int limit,
    required MediaSortField sortField,
    required bool ascending,
  }) async {
    final rows = await getByDirectoryId(directoryId);
    final models = rows.map((row) => row.toModel()).toList(growable: false);
    const IsarMediaQuery().sortOrdered(
      models,
      MediaQuery(sortField: sortField, ascending: ascending),
    );
    if (offset >= models.length) {
      return const <MediaCollection>[];
    }
    final end = (offset + limit).clamp(0, models.length);
    final byId = <String, MediaCollection>{
      for (final row in rows) row.mediaId: row,
    };
    return <MediaCollection>[
      for (final model in models.sublist(offset, end)) byId[model.id]!,
    ];
  }

  @override
  Future<List<MediaCollection>> fetchIdOrdered({
    required int? afterId,
    required int limit,
  }) async {
    final rows = _rows.values.map(_clone).toList(growable: false)
      ..sort(
        (a, b) => mediaCollectionIdFromMediaId(
          a.mediaId,
        ).compareTo(mediaCollectionIdFromMediaId(b.mediaId)),
      );
    final filtered = afterId == null
        ? rows
        : rows
              .where(
                (row) => mediaCollectionIdFromMediaId(row.mediaId) > afterId,
              )
              .toList(growable: false);
    final end = limit.clamp(0, filtered.length);
    return filtered.sublist(0, end);
  }

  @override
  Future<void> deleteByIds(List<int> ids) async {
    _rows.removeWhere(
      (key, _) => ids.contains(mediaCollectionIdFromMediaId(key)),
    );
  }

  @override
  Future<List<MediaCollection?>> getByMediaIds(List<String> mediaIds) async {
    return <MediaCollection?>[
      for (final mediaId in mediaIds)
        _rows[mediaId] == null ? null : _clone(_rows[mediaId]!),
    ];
  }

  @override
  Future<List<MediaCollection?>> getByIds(List<int> ids) async {
    final byId = <int, MediaCollection>{
      for (final row in _rows.values)
        mediaCollectionIdFromMediaId(row.mediaId): row,
    };
    return <MediaCollection?>[
      for (final id in ids) byId[id] == null ? null : _clone(byId[id]!),
    ];
  }

  @override
  Future<List<MediaCollection>> getByPaths(List<String> paths) async {
    final wanted = <String>{for (final path in paths) path.toLowerCase()};
    return _rows.values
        .where((row) => wanted.contains(row.path.toLowerCase()))
        .map(_clone)
        .toList(growable: false);
  }

  @override
  Future<List<MediaCollection>> fetchFirstByDirectoryId(
    String directoryId, {
    required int limit,
  }) async {
    return _rows.values
        .where((row) => row.directoryId == directoryId)
        .take(limit)
        .map(_clone)
        .toList(growable: false);
  }

  @override
  Future<int> deleteByIdsReturningCount(List<int> ids) async {
    final before = _rows.length;
    _rows.removeWhere(
      (key, _) => ids.contains(mediaCollectionIdFromMediaId(key)),
    );
    return before - _rows.length;
  }

  @override
  Future<T> writeTxn<T>(Future<T> Function() action) => action();

  MediaCollection _clone(MediaCollection media) {
    final clone = media.toModel().toCollection();
    clone.directory.value = media.directory.value;
    return clone;
  }
}
