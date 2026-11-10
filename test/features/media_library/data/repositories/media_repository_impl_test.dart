import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/features/media_library/data/isar/directory_collection.dart';
import 'package:media_fast_view/features/media_library/data/isar/isar_media_data_source.dart';
import 'package:media_fast_view/features/media_library/data/isar/media_collection.dart';
import 'package:media_fast_view/features/media_library/data/models/directory_model.dart';
import 'package:media_fast_view/features/media_library/data/models/media_model.dart';
import 'package:media_fast_view/features/media_library/data/models/tag_model.dart';
import 'package:media_fast_view/features/media_library/data/repositories/media_repository_impl.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_query.dart';
import 'package:media_fast_view/features/media_library/domain/repositories/paged_media_repository.dart';
import 'package:media_fast_view/features/tagging/data/isar/tag_collection.dart';

import '../../../../helpers/in_memory_isar_stores.dart';

const String _profile = 'profile-1';

void main() {
  group('MediaRepositoryImpl', () {
    late InMemoryDirectoryCollectionStore directoryStore;
    late InMemoryMediaCollectionStore mediaStore;
    late InMemoryTagCollectionStore tagStore;
    late MediaRepositoryImpl repository;

    MediaModel buildMedia({
      required String id,
      required String directoryId,
      required String directoryPath,
      required String name,
      List<String> tagIds = const <String>[],
    }) {
      return MediaModel(
        id: id,
        path: '$directoryPath/$id',
        name: name,
        type: MediaType.image,
        size: 10,
        lastModified: DateTime.utc(2024, 1, 1),
        tagIds: tagIds,
        directoryId: directoryId,
      );
    }

    setUp(() async {
      directoryStore = InMemoryDirectoryCollectionStore();
      mediaStore = InMemoryMediaCollectionStore();
      tagStore = InMemoryTagCollectionStore();
      final dataSource = IsarMediaDataSource(
        FakeIsarDatabase(),
        profileId: _profile,
        mediaStoreBuilder: (_) => mediaStore,
        directoryStoreBuilder: (_) => directoryStore,
        tagStoreBuilder: (_) => tagStore,
      );
      repository = MediaRepositoryImpl(dataSource);

      await tagStore.put(
        TagModel(
          id: 't1',
          profileId: _profile,
          name: 't1',
          color: 0xFF000000,
          createdAt: DateTime.utc(2024, 1, 1),
        ).toCollection(),
      );
      await directoryStore.put(
        DirectoryModel(
          id: 'dir-1',
          path: '/lib/one',
          name: 'one',
          profileIds: const <String>[_profile],
          lastModified: DateTime.utc(2024, 1, 1),
        ).toCollection(),
      );
      await directoryStore.put(
        DirectoryModel(
          id: 'dir-2',
          path: '/lib/two',
          name: 'two',
          profileIds: const <String>['profile-2'],
          lastModified: DateTime.utc(2024, 1, 1),
        ).toCollection(),
      );
      for (final row in <MediaModel>[
        buildMedia(
          id: 'r-a',
          directoryId: 'dir-1',
          directoryPath: '/lib/one',
          name: 'a.jpg',
          tagIds: const <String>['t1'],
        ),
        buildMedia(
          id: 'r-b',
          directoryId: 'dir-1',
          directoryPath: '/lib/one',
          name: 'B.jpg',
        ),
        buildMedia(
          id: 'r-c',
          directoryId: 'dir-1',
          directoryPath: '/lib/one',
          name: 'c.jpg',
        ),
        buildMedia(
          id: 'r-x',
          directoryId: 'dir-2',
          directoryPath: '/lib/two',
          name: 'x.jpg',
        ),
      ]) {
        await mediaStore.put(row.toCollection());
      }
    });

    test('getMediaById uses a bounded lookup with visibility', () async {
      final found = await repository.getMediaById('r-a');
      expect(found, isNotNull);
      expect(found!.tagIds, <String>['t1']);

      // Another profile's row resolves to nothing.
      expect(await repository.getMediaById('r-x'), isNull);
      expect(await repository.getMediaById('missing'), isNull);
    });

    test('legacy list apis keep working', () async {
      final all = await repository.getAllMedia();
      expect(
        <String>{for (final item in all) item.id},
        <String>{'r-a', 'r-b', 'r-c'},
      );

      final forDirectory = await repository.getMediaForDirectory('dir-1');
      expect(forDirectory, hasLength(3));

      final filtered = await repository.filterMediaByTags(const <String>[
        't1',
      ]);
      expect(
        <String>[for (final item in filtered) item.id],
        <String>['r-a'],
      );
    });

    test('paged queries return exact pages with totals', () async {
      final first = await repository.queryMediaPage(
        const MediaQuery(pageSize: 2),
      );
      expect(first.totalCount, 3);
      expect(
        <String>[for (final item in first.items) item.id],
        <String>['r-a', 'r-b'],
      );
      expect(first.hasNext, isTrue);

      final second = await repository.queryMediaPage(
        const MediaQuery(pageSize: 2, pageIndex: 1),
      );
      expect(
        <String>[for (final item in second.items) item.id],
        <String>['r-c'],
      );
      expect(second.hasNext, isFalse);
      expect(second.generation, first.generation);

      expect(await repository.countMedia(const MediaQuery()), 3);
    });

    test('resolves ids in a bounded call', () async {
      final resolved = await repository.resolveMediaByIds(
        const <String>['r-a', 'r-x', 'missing'],
      );
      expect(
        <String>[for (final item in resolved) item.id],
        <String>['r-a'],
      );
      expect(
        () => repository.resolveMediaByIds(
          List<String>.generate(
            PagedMediaRepository.maxResolvedIds + 1,
            (index) => 'r-$index',
          ),
        ),
        throwsArgumentError,
      );
    });

    test('counts media per directory through the stream', () async {
      final counts = await repository.getDirectoryMediaCounts();
      expect(counts['dir-1']!.totalMediaCount, 3);
      expect(counts['dir-1']!.taggedMediaCount, 1);
      expect(counts.containsKey('dir-2'), isFalse);
    });

    test('prune and rescan report zero without filesystem access', () async {
      expect(await repository.pruneMissingMedia(), 0);
      expect(await repository.rescanLibrary(), 0);
    });
  });
}
