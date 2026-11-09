import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/features/media_library/data/isar/directory_collection.dart';
import 'package:media_fast_view/features/media_library/data/isar/isar_directory_cover_data_source.dart';
import 'package:media_fast_view/features/media_library/data/isar/isar_media_data_source.dart';
import 'package:media_fast_view/features/media_library/data/isar/isar_media_query.dart';
import 'package:media_fast_view/features/media_library/data/isar/media_collection.dart';
import 'package:media_fast_view/features/media_library/data/models/directory_model.dart';
import 'package:media_fast_view/features/media_library/data/models/media_model.dart';
import 'package:media_fast_view/features/media_library/data/models/tag_model.dart';
import 'package:media_fast_view/features/media_library/domain/entities/directory_cover_entity.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_query.dart';
import 'package:media_fast_view/features/media_library/domain/repositories/paged_media_repository.dart';
import 'package:media_fast_view/features/tagging/data/isar/tag_collection.dart';

import '../../../../helpers/in_memory_isar_stores.dart';

const String _profile = 'profile-1';
const String _otherProfile = 'profile-2';

void main() {
  group('Isar cached query integration', () {
    late FakeIsarDatabase database;
    late InMemoryDirectoryCollectionStore directoryStore;
    late InMemoryMediaCollectionStore mediaStore;
    late InMemoryTagCollectionStore tagStore;
    late IsarMediaDataSource dataSource;

    MediaModel buildMedia({
      required String id,
      required String directoryId,
      required String directoryPath,
      required String name,
      MediaType type = MediaType.image,
      int size = 100,
      DateTime? lastModified,
      List<String> tagIds = const <String>[],
    }) {
      return MediaModel(
        id: id,
        path: '$directoryPath/$id',
        name: name,
        type: type,
        size: size,
        lastModified: lastModified ?? DateTime.utc(2024, 1, 1),
        tagIds: tagIds,
        directoryId: directoryId,
      );
    }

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

      Future<void> seedTag(String tagId, String owner) async {
        await tagStore.put(
          TagModel(
            id: tagId,
            profileId: owner,
            name: tagId,
            color: 0xFF000000,
            createdAt: DateTime.utc(2024, 1, 1),
          ).toCollection(),
        );
      }

      for (final tagId in <String>['t1', 't2', 't3']) {
        await seedTag(tagId, _profile);
      }
      await seedTag('fx', _otherProfile);
      // 'ghost' is deliberately never seeded: assignments to deleted tags are
      // retained on read, not treated as foreign.

      Future<void> seedDirectory(
        String id,
        String path,
        String owner,
      ) async {
        await directoryStore.put(
          DirectoryModel(
            id: id,
            path: path,
            name: 'Directory $id',
            profileIds: <String>[owner],
            lastModified: DateTime.utc(2024, 1, 1),
          ).toCollection(),
        );
      }

      await seedDirectory('dir-a', '/lib/a', _profile);
      await seedDirectory('dir-b', '/lib/b', _profile);
      await seedDirectory('dir-c', '/lib/c', _otherProfile);

      final rows = <MediaModel>[
        buildMedia(
          id: 'm-apple',
          directoryId: 'dir-a',
          directoryPath: '/lib/a',
          name: 'Apple.jpg',
          size: 100,
          lastModified: DateTime.utc(2024, 1, 3),
          tagIds: const <String>['t1'],
        ),
        buildMedia(
          id: 'm-banana',
          directoryId: 'dir-a',
          directoryPath: '/lib/a',
          name: 'banana.PNG',
          size: 200,
          lastModified: DateTime.utc(2024, 1, 2),
          tagIds: const <String>['t1', 't2'],
        ),
        buildMedia(
          id: 'm-cherry',
          directoryId: 'dir-a',
          directoryPath: '/lib/a',
          name: 'CHERRY.jpg',
          size: 300,
          lastModified: DateTime.utc(2024, 1, 1),
        ),
        buildMedia(
          id: 'm-dup-a',
          directoryId: 'dir-a',
          directoryPath: '/lib/a',
          name: 'same.jpg',
          type: MediaType.video,
          size: 400,
          lastModified: DateTime.utc(2024, 1, 4),
          tagIds: const <String>['t2'],
        ),
        buildMedia(
          id: 'm-dup-b',
          directoryId: 'dir-a',
          directoryPath: '/lib/a',
          name: 'Same.JPG',
          type: MediaType.video,
          size: 500,
          lastModified: DateTime.utc(2024, 1, 4),
          tagIds: const <String>['ghost'],
        ),
        buildMedia(
          id: 'm-clip',
          directoryId: 'dir-a',
          directoryPath: '/lib/a',
          name: 'clip.mp4',
          type: MediaType.video,
          size: 50,
          lastModified: DateTime.utc(2024, 1, 5),
          tagIds: const <String>['fx'],
        ),
        buildMedia(
          id: 'm-doc',
          directoryId: 'dir-b',
          directoryPath: '/lib/b',
          name: 'notes.txt',
          type: MediaType.text,
          size: 10,
          lastModified: DateTime.utc(2024, 1, 6),
          tagIds: const <String>['t3'],
        ),
        buildMedia(
          id: 'm-other',
          directoryId: 'dir-c',
          directoryPath: '/lib/c',
          name: 'other.jpg',
          size: 10,
          lastModified: DateTime.utc(2024, 1, 7),
        ),
      ];
      for (final row in rows) {
        await mediaStore.put(row.toCollection());
      }
    });

    List<String> idsOf(List<MediaEntity> items) =>
        <String>[for (final item in items) item.id];

    List<String> idsOfModels(List<MediaModel> items) =>
        <String>[for (final item in items) item.id];

    test('selects exact multi-page outcomes with global ordering', () async {
      const query = MediaQuery(pageSize: 2);
      final first = await dataSource.queryMediaPage(query);
      final second = await dataSource.queryMediaPage(
        query.copyWith(pageIndex: 1),
      );
      final third = await dataSource.queryMediaPage(
        query.copyWith(pageIndex: 2),
      );
      final fourth = await dataSource.queryMediaPage(
        query.copyWith(pageIndex: 3),
      );
      final pastEnd = await dataSource.queryMediaPage(
        query.copyWith(pageIndex: 4),
      );

      expect(first.totalCount, 7);
      expect(idsOf(first.items), <String>['m-apple', 'm-banana']);
      expect(idsOf(second.items), <String>['m-cherry', 'm-clip']);
      expect(idsOf(third.items), <String>['m-doc', 'm-dup-a']);
      expect(idsOf(fourth.items), <String>['m-dup-b']);
      expect(pastEnd.items, isEmpty);
      expect(pastEnd.totalCount, 7);
      expect(first.hasNext, isTrue);
      expect(fourth.hasNext, isFalse);
      // Equal keys ('same.jpg' vs 'Same.JPG') order by unique id.
      expect(third.items.last.id, 'm-dup-a');
      expect(fourth.items.single.id, 'm-dup-b');
      // Every page of one query shares its generation.
      expect(second.generation, first.generation);
      expect(third.generation, first.generation);
    });

    test('search matches mixed-case names case-insensitively', () async {
      final jpg = await dataSource.queryMediaPage(
        const MediaQuery(search: 'JPG', pageSize: 50),
      );
      expect(
        idsOf(jpg.items),
        <String>['m-apple', 'm-cherry', 'm-dup-a', 'm-dup-b'],
      );

      final apple = await dataSource.queryMediaPage(
        const MediaQuery(search: 'apple', pageSize: 50),
      );
      expect(idsOf(apple.items), <String>['m-apple']);

      final sparse = await dataSource.queryMediaPage(
        const MediaQuery(search: 'zzz-no-match', pageSize: 50),
      );
      expect(sparse.items, isEmpty);
      expect(sparse.totalCount, 0);
    });

    test('sparse filters return empty pages with zero totals', () async {
      final unknownTag = await dataSource.queryMediaPage(
        const MediaQuery(tagIds: <String>['no-such-tag'], pageSize: 50),
      );
      expect(unknownTag.items, isEmpty);
      expect(unknownTag.totalCount, 0);

      final audio = await dataSource.queryMediaPage(
        const MediaQuery(types: <MediaType>{MediaType.audio}, pageSize: 50),
      );
      expect(audio.items, isEmpty);
      expect(audio.totalCount, 0);
    });

    test('profile isolation hides foreign rows and tags', () async {
      final all = await dataSource.queryMediaPage(
        const MediaQuery(pageSize: 50),
      );
      expect(idsOf(all.items), isNot(contains('m-other')));

      final byId = await dataSource.getMediaById('m-other');
      expect(byId, isNull);

      final resolved = await dataSource.resolveMediaByIds(
        <String>['m-apple', 'm-other', 'missing'],
      );
      expect(idsOfModels(resolved), <String>['m-apple']);

      // The foreign tag is hidden on read ...
      final clip = await dataSource.getMediaById('m-clip');
      expect(clip, isNotNull);
      expect(clip!.tagIds, isEmpty);
      // ... while the unknown (deleted-tag) assignment is retained.
      final dup = await dataSource.getMediaById('m-dup-b');
      expect(dup!.tagIds, <String>['ghost']);
    });

    test('tag OR matches any while AND requires every tag', () async {
      final any = await dataSource.queryMediaPage(
        const MediaQuery(
          tagIds: <String>['t1', 't2'],
          tagMatch: MediaTagMatch.any,
          pageSize: 50,
        ),
      );
      expect(idsOf(any.items), <String>['m-apple', 'm-banana', 'm-dup-a']);

      final every = await dataSource.queryMediaPage(
        const MediaQuery(
          tagIds: <String>['t1', 't2'],
          tagMatch: MediaTagMatch.all,
          pageSize: 50,
        ),
      );
      expect(idsOf(every.items), <String>['m-banana']);
    });

    test('favorites, untagged and type predicates apply', () async {
      final favorites = await dataSource.queryMediaPage(
        MediaQuery(
          favoriteIds: <String>{'m-apple', 'm-doc', 'm-other'},
          onlyFavorites: true,
          pageSize: 50,
        ),
      );
      // m-other is a favorite id but invisible to this profile.
      expect(idsOf(favorites.items), <String>['m-apple', 'm-doc']);

      final untagged = await dataSource.queryMediaPage(
        const MediaQuery(onlyUntagged: true, pageSize: 50),
      );
      // m-clip's only tag is foreign, so its scoped list is empty.
      expect(idsOf(untagged.items), <String>['m-cherry', 'm-clip']);

      final videos = await dataSource.queryMediaPage(
        const MediaQuery(types: <MediaType>{MediaType.video}, pageSize: 50),
      );
      expect(idsOf(videos.items), <String>['m-clip', 'm-dup-a', 'm-dup-b']);
    });

    test('target location restricts the scope', () async {
      final scoped = await dataSource.queryMediaPage(
        const MediaQuery(targetDirectoryPath: '/lib/b', pageSize: 50),
      );
      expect(idsOf(scoped.items), <String>['m-doc']);
      expect(scoped.totalCount, 1);

      final counted = await dataSource.countMedia(
        const MediaQuery(targetDirectoryPath: '/lib/b'),
      );
      expect(counted, 1);
    });

    test('single-id lookup resolves without loading the library', () async {
      final found = await dataSource.getMediaById('m-banana');
      expect(found, isNotNull);
      expect(found!.name, 'banana.PNG');
      expect(found.tagIds, <String>['t1', 't2']);

      expect(await dataSource.getMediaById('missing'), isNull);
    });

    test('id resolution is bounded and skips unknown ids', () async {
      final resolved = await dataSource.resolveMediaByIds(
        <String>['m-doc', 'missing', 'm-doc'],
      );
      expect(idsOfModels(resolved), <String>['m-doc']);

      expect(
        () => dataSource.resolveMediaByIds(
          List<String>.generate(
            PagedMediaRepository.maxResolvedIds + 1,
            (index) => 'm-$index',
          ),
        ),
        throwsArgumentError,
      );
    });

    test('signed ids resolve through the primary key', () async {
      var signedId = 'm-apple';
      for (var index = 0; index < 10000; index += 1) {
        final candidate = 'signed-$index';
        if (mediaCollectionIdFromMediaId(candidate) < 0) {
          signedId = candidate;
          break;
        }
      }
      expect(mediaCollectionIdFromMediaId(signedId), lessThan(0));

      await mediaStore.put(
        MediaModel(
          id: signedId,
          path: '/lib/a/$signedId',
          name: '$signedId.jpg',
          type: MediaType.image,
          size: 7,
          lastModified: DateTime.utc(2024, 1, 8),
          tagIds: const <String>['t1'],
          directoryId: 'dir-a',
        ).toCollection(),
      );

      final resolved = await dataSource.resolveMediaByIds(<String>[signedId]);
      expect(idsOfModels(resolved), <String>[signedId]);
      expect(await dataSource.getMediaById(signedId), isNotNull);
    });

    test('generation moves on writes', () async {
      final before = await dataSource.queryMediaPage(const MediaQuery());
      await dataSource.updateMediaTags('m-apple', const <String>['t3']);
      final after = await dataSource.queryMediaPage(const MediaQuery());
      expect(after.generation, greaterThan(before.generation));

      final tagged = await dataSource.queryMediaPage(
        const MediaQuery(tagIds: <String>['t3'], pageSize: 50),
      );
      expect(idsOf(tagged.items), contains('m-apple'));
    });

    test('batch tag updates report successes and failures', () async {
      final result = await dataSource.updateMediaTagsBatch(
        <String, List<String>>{
          'm-apple': <String>['t2'],
          'missing': <String>['t1'],
        },
      );
      expect(result.successfulIds, <String>['m-apple']);
      expect(result.failureReasons.keys, contains('missing'));

      final updated = await dataSource.getMediaById('m-apple');
      expect(updated!.tagIds, <String>['t2']);
    });

    test('cover deletion removes the last selection and subtrees', () async {
      final store = InMemoryDirectoryCoverCollectionStore();
      final scoped = IsarDirectoryCoverDataSource(
        database,
        profileId: _profile,
        storeBuilder: (_) => store,
      );

      await scoped.saveCover(
        DirectoryCoverEntity.images(
          directoryPath: '/lib/a',
          sourceFileNames: <String>['one.jpg', 'two.jpg'],
          updatedAt: DateTime(2025),
        ),
      );
      await scoped.removeCoverForSource('/lib/a/one.jpg');
      expect(
        (await scoped.getCover('/lib/a'))?.sourceFileNames,
        <String>['two.jpg'],
      );
      // Deleting the final selection deletes the row itself.
      await scoped.removeCoverForSource('/lib/a/two.jpg');
      expect(await scoped.getCover('/lib/a'), isNull);

      await scoped.saveCover(
        DirectoryCoverEntity.images(
          directoryPath: '/lib/a/nested',
          sourceFileNames: <String>['deep.jpg'],
          updatedAt: DateTime(2025),
        ),
      );
      await scoped.removeCoversUnder('/lib/a');
      expect(await scoped.getCover('/lib/a/nested'), isNull);
    });

    test('ordering cache keeps compact id lists with a bound', () async {
      final cache = MediaOrderingCache(maxGenerations: 2);
      cache.store(1, const <String>['a']);
      cache.store(2, const <String>['b']);
      cache.store(3, const <String>['c']);
      expect(cache.length, 2);
      expect(cache.lookup(1), isNull);
      expect(cache.lookup(3), <String>['c']);
    });

    test('media query value semantics round-trip', () async {
      const query = MediaQuery(
        directoryIds: <String>['dir-a'],
        search: 'Apple',
        tagIds: <String>['t1'],
        pageSize: 10,
      );
      final altered = query.copyWith(pageIndex: 2);
      expect(altered, isNot(equals(query)));
      expect(altered.pageIndex, 2);
      expect(altered.search, 'Apple');
      expect(
        query,
        equals(
          const MediaQuery().copyWith(
            directoryIds: <String>['dir-a'],
            search: () => 'Apple',
            tagIds: <String>['t1'],
            pageSize: 10,
          ),
        ),
      );
    });
  });
}
