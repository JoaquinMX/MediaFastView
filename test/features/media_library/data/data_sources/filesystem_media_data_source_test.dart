import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/core/services/bookmark_service.dart';
import 'package:media_fast_view/core/services/permission_service.dart';
import 'package:media_fast_view/features/media_library/data/data_sources/filesystem_media_data_source.dart';
import 'package:media_fast_view/features/media_library/data/isar/directory_collection.dart';
import 'package:media_fast_view/features/media_library/data/isar/isar_media_data_source.dart';
import 'package:media_fast_view/features/media_library/data/models/directory_model.dart';
import 'package:media_fast_view/features/media_library/data/models/media_model.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';
import 'package:media_fast_view/features/tagging/data/isar/tag_collection.dart';
import 'package:media_fast_view/shared/utils/directory_id_utils.dart';

import '../../../../helpers/in_memory_isar_stores.dart';

void main() {
  group('FilesystemMediaDataSource', () {
    late Directory tempRoot;
    late FilesystemMediaDataSource scanner;

    setUp(() {
      scanner = FilesystemMediaDataSource(
        BookmarkService.instance,
        PermissionService(),
      );
    });

    setUp(() async {
      tempRoot = await Directory.systemTemp.createTemp('p1-scanner-');
      addTearDown(() async {
        if (await tempRoot.exists()) {
          await tempRoot.delete(recursive: true);
        }
      });
    });

    Future<void> writeFile(String relativePath) async {
      final file = File('${tempRoot.path}/$relativePath');
      await file.parent.create(recursive: true);
      await file.writeAsBytes(<int>[1, 2, 3, 4]);
    }

    test('scans top-level media, skips hidden and excluded files', () async {
      await writeFile('a.jpg');
      await writeFile('B.PNG');
      await writeFile('clip.mp4');
      await writeFile('note.txt');
      await writeFile('song.mp3');
      await writeFile('skip.xyz');
      await writeFile('.DS_Store');
      await writeFile('sub/nested.jpg');
      await writeFile('.hidden/secret.jpg');

      final directoryId = generateDirectoryId(tempRoot.path);
      final media = await scanner.scanMediaForDirectory(
        tempRoot.path,
        directoryId,
      );
      final names = <String>{for (final item in media) item.name};

      expect(names, <String>{
        'a.jpg',
        'B.PNG',
        'clip.mp4',
        'note.txt',
        'song.mp3',
        'sub',
      });
      final sub = media.firstWhere((item) => item.name == 'sub');
      expect(sub.type, MediaType.directory);
      // The scan is shallow: nested files surface through their own folder.
      expect(names, isNot(contains('nested.jpg')));
      expect(names, isNot(contains('secret.jpg')));
      expect(names, isNot(contains('.hidden')));
    });

    test(
      'streamed batches union to the full scan within batch bounds',
      () async {
        for (var index = 0; index < 300; index += 1) {
          await writeFile('file-$index.jpg');
        }

        final directoryId = generateDirectoryId(tempRoot.path);
        final full = await scanner.scanMediaForDirectory(
          tempRoot.path,
          directoryId,
        );
        final batches = <List<MediaModel>>[];
        await for (final batch in scanner.streamMediaForDirectory(
          tempRoot.path,
          directoryId,
        )) {
          batches.add(batch);
        }

        expect(batches, isNotEmpty);
        for (final batch in batches) {
          expect(
            batch.length,
            lessThanOrEqualTo(FilesystemMediaDataSource.scanBatchSize),
          );
        }
        final streamedIds = <String>{
          for (final batch in batches)
            for (final item in batch) item.id,
        };
        expect(streamedIds, <String>{for (final item in full) item.id});
        // 300 files stream as 256 + 44 with no subdirectory batch here.
        expect(batches.length, 2);
      },
    );

    test('large subdirectory sets stream in bounded batches', () async {
      for (var index = 0; index < 300; index += 1) {
        Directory('${tempRoot.path}/dir-$index').createSync();
      }
      for (var index = 0; index < 10; index += 1) {
        await writeFile('file-$index.jpg');
      }

      final directoryId = generateDirectoryId(tempRoot.path);
      final full = await scanner.scanMediaForDirectory(
        tempRoot.path,
        directoryId,
      );
      final batches = <List<MediaModel>>[];
      await for (final batch in scanner.streamMediaForDirectory(
        tempRoot.path,
        directoryId,
      )) {
        batches.add(batch);
      }

      // Subdirectory entries stream first in bounded batches instead of one
      // unbounded batch: 300 dirs in 256 + 44, then the 10 files.
      expect(batches.length, 3);
      for (final batch in batches) {
        expect(
          batch.length,
          lessThanOrEqualTo(FilesystemMediaDataSource.scanBatchSize),
        );
      }
      expect(batches[0].length, FilesystemMediaDataSource.scanBatchSize);
      expect(batches[1].length, 44);
      expect(batches[2].length, 10);
      final streamedIds = <String>{
        for (final batch in batches)
          for (final item in batch) item.id,
      };
      expect(streamedIds, <String>{for (final item in full) item.id});
      expect(full, hasLength(310));
    });

    test('gets media by id through a rescan', () async {
      await writeFile('target.jpg');
      final directoryId = generateDirectoryId(tempRoot.path);
      final scanned = await scanner.scanMediaForDirectory(
        tempRoot.path,
        directoryId,
      );
      final expected = scanned.firstWhere((item) => item.name == 'target.jpg');

      final found = await scanner.getMediaById(
        expected.id,
        tempRoot.path,
        directoryId,
      );
      expect(found, isNotNull);
      expect(found!.id, expected.id);

      final missing = await scanner.getMediaById(
        'no-such-id',
        tempRoot.path,
        directoryId,
      );
      expect(missing, isNull);
    });

    test('filter merges persisted tags onto rescanned rows', () async {
      await writeFile('tagged.jpg');
      await writeFile('plain.jpg');
      final directoryId = generateDirectoryId(tempRoot.path);
      final scanned = await scanner.scanMediaForDirectory(
        tempRoot.path,
        directoryId,
      );

      final database = FakeIsarDatabase();
      final directoryStore = InMemoryDirectoryCollectionStore();
      final mediaStore = InMemoryMediaCollectionStore();
      final tagStore = InMemoryTagCollectionStore();
      await directoryStore.put(
        DirectoryModel(
          id: directoryId,
          path: tempRoot.path,
          name: 'root',
          profileIds: const <String>['profile-1'],
          lastModified: DateTime.utc(2024, 1, 1),
        ).toCollection(),
      );
      final persistence = IsarMediaDataSource(
        database,
        profileId: 'profile-1',
        mediaStoreBuilder: (_) => mediaStore,
        directoryStoreBuilder: (_) => directoryStore,
        tagStoreBuilder: (_) => tagStore,
      );
      final tagged = scanned.firstWhere((item) => item.name == 'tagged.jpg');
      await persistence.saveMedia(<MediaModel>[
        tagged.copyWith(tagIds: const <String>['keep-me']),
      ]);

      final filtered = await scanner.filterMediaByTags(
        tempRoot.path,
        directoryId,
        const <String>['keep-me'],
        mediaPersistence: persistence,
      );
      expect(
        <String>[for (final item in filtered) item.name],
        <String>['tagged.jpg'],
      );

      final unfiltered = await scanner.filterMediaByTags(
        tempRoot.path,
        directoryId,
        const <String>[],
        mediaPersistence: persistence,
      );
      expect(unfiltered.length, scanned.length);
    });

    testWidgets(
      'filter recovers persisted tags through bounded id resolution',
      (tester) async {
        const fileCount = 300;
        await tester.runAsync(() async {
          for (var index = 0; index < fileCount; index += 1) {
            final name = 'clip-${index.toString().padLeft(3, '0')}.jpg';
            final file = File('${tempRoot.path}/$name');
            await file.writeAsBytes(<int>[1, 2, 3, 4, index % 251]);
          }
        });

        final directoryId = generateDirectoryId(tempRoot.path);
        final scanned = (await tester.runAsync(
          () => scanner.scanMediaForDirectory(tempRoot.path, directoryId),
        ))!;
        expect(scanned, hasLength(fileCount));

        final database = FakeIsarDatabase();
        final directoryStore = InMemoryDirectoryCollectionStore();
        final mediaStore = InMemoryMediaCollectionStore();
        final tagStore = InMemoryTagCollectionStore();
        await directoryStore.put(
          DirectoryModel(
            id: directoryId,
            path: tempRoot.path,
            name: 'root',
            profileIds: const <String>['profile-1'],
            lastModified: DateTime.utc(2024, 1, 1),
          ).toCollection(),
        );
        final persistence = _CountingIsarMediaDataSource(
          database,
          profileId: 'profile-1',
          mediaStoreBuilder: (_) => mediaStore,
          directoryStoreBuilder: (_) => directoryStore,
          tagStoreBuilder: (_) => tagStore,
        );
        await tagStore.put(
          TagCollection(
            tagId: 'keep-me',
            profileId: 'profile-1',
            name: 'Keep',
            color: 0xFF112233,
            createdAt: DateTime.utc(2024, 1, 1),
          ),
        );
        await tagStore.put(
          TagCollection(
            tagId: 'foreign-tag',
            profileId: 'profile-2',
            name: 'Foreign',
            color: 0xFF445566,
            createdAt: DateTime.utc(2024, 1, 1),
          ),
        );

        final sortedNames = <String>[
          for (final item in scanned) item.name,
        ]..sort();
        final keepNames = sortedNames.sublist(0, 10);
        final mixedName = sortedNames[10];
        final foreignOnlyName = sortedNames[11];
        final mismatchedName = sortedNames[12];
        final byName = <String, MediaModel>{
          for (final item in scanned) item.name: item,
        };
        final seeds = <MediaModel>[
          for (final name in keepNames)
            byName[name]!.copyWith(tagIds: const <String>['keep-me']),
          byName[mixedName]!.copyWith(
            tagIds: const <String>['keep-me', 'foreign-tag', 'ghost-missing'],
          ),
          byName[foreignOnlyName]!.copyWith(
            tagIds: const <String>['foreign-tag'],
          ),
          byName[mismatchedName]!.copyWith(
            tagIds: const <String>['keep-me'],
            directoryId: 'stale-directory-id',
          ),
          for (var index = 0; index < 120; index += 1)
            MediaModel(
              id: 'unrelated-$index',
              path: '${tempRoot.path}/unrelated-$index.jpg',
              name: 'unrelated-$index.jpg',
              type: MediaType.image,
              size: 8,
              lastModified: DateTime.utc(2024, 1, 1),
              tagIds: const <String>['keep-me'],
              directoryId: directoryId,
            ),
        ];
        await tester.runAsync(() => persistence.addMedia(seeds));

        // Duplicate and unknown filter tags must not duplicate or widen rows.
        final filtered = (await tester.runAsync(
          () => scanner.filterMediaByTags(
            tempRoot.path,
            directoryId,
            const <String>['keep-me', 'keep-me', 'no-such-tag'],
            mediaPersistence: persistence,
          ),
        ))!;

        // No whole-library read: tag recovery runs through bounded id
        // resolution only, and every request stays within the 256 cap.
        expect(persistence.getMediaCalls, 0);
        expect(persistence.resolveBatchSizes, hasLength(2));
        for (final size in persistence.resolveBatchSizes) {
          expect(size, lessThanOrEqualTo(256));
        }
        expect(
          persistence.resolveBatchSizes.reduce((a, b) => a + b),
          fileCount,
        );

        final expectedKeepIds = <String>{
          for (final name in keepNames) byName[name]!.id,
          byName[mixedName]!.id,
          byName[mismatchedName]!.id,
        };
        final expectedFilteredIds = <String>[
          for (final item in scanned)
            if (expectedKeepIds.contains(item.id)) item.id,
        ];
        // Real outcomes: exact rows in scan order, not just counts.
        expect(filtered, hasLength(12));
        expect(
          <String>[for (final item in filtered) item.id],
          expectedFilteredIds,
        );
        expect(
          <String>{for (final item in filtered) item.name},
          containsAll(<String>[...keepNames, mixedName, mismatchedName]),
        );
        expect(
          filtered.any((item) => item.name == foreignOnlyName),
          isFalse,
        );
        expect(
          filtered.any((item) => item.name.startsWith('unrelated-')),
          isFalse,
        );
        final mixed = filtered.firstWhere((item) => item.name == mixedName);
        expect(mixed.tagIds, containsAll(const <String>['keep-me']));
        expect(mixed.tagIds, contains('ghost-missing'));
        expect(mixed.tagIds, isNot(contains('foreign-tag')));
        final mismatched = filtered.firstWhere(
          (item) => item.name == mismatchedName,
        );
        // Tag recovery is ID-based: the stale directory attribution on the
        // cached row does not block the merge.
        expect(mismatched.tagIds, contains('keep-me'));

        // Unfiltered keeps every scanned row in scan order with merged tags.
        persistence.resolveBatchSizes.clear();
        final unfiltered = (await tester.runAsync(
          () => scanner.filterMediaByTags(
            tempRoot.path,
            directoryId,
            const <String>[],
            mediaPersistence: persistence,
          ),
        ))!;
        expect(persistence.getMediaCalls, 0);
        expect(persistence.getMediaByIdCalls, 0);
        expect(persistence.resolveBatchSizes, hasLength(2));
        for (final size in persistence.resolveBatchSizes) {
          expect(size, lessThanOrEqualTo(256));
        }
        expect(
          <String>[for (final item in unfiltered) item.id],
          <String>[for (final item in scanned) item.id],
        );
        final unfilteredMixed = unfiltered.firstWhere(
          (item) => item.name == mixedName,
        );
        expect(
          unfilteredMixed.tagIds,
          containsAll(const <String>['keep-me', 'ghost-missing']),
        );
        expect(unfilteredMixed.tagIds, isNot(contains('foreign-tag')));
        final unfilteredForeignOnly = unfiltered.firstWhere(
          (item) => item.name == foreignOnlyName,
        );
        expect(unfilteredForeignOnly.tagIds, isEmpty);
        expect(
          unfiltered.any((item) => item.name.startsWith('unrelated-')),
          isFalse,
        );
      },
    );

    test('deduplicates overlapping and repeated roots', () async {
      final deduped = FilesystemMediaDataSource.deduplicateRoots(<String>[
        '/lib',
        '/lib/a',
        '/LIB',
        '/lib/a/b',
        '/other',
      ]);
      expect(deduped, <String>['/lib', '/other']);
      expect(
        FilesystemMediaDataSource.deduplicateRoots(const <String>[]),
        isEmpty,
      );
    });

    test('identifies skipped enumeration directories', () async {
      expect(
        FilesystemMediaDataSource.isSkippedEnumerationDirectory('/lib/.hidden'),
        isTrue,
      );
      expect(
        FilesystemMediaDataSource.isSkippedEnumerationDirectory('/lib/sub'),
        isFalse,
      );
    });
  });
}

class _CountingIsarMediaDataSource extends IsarMediaDataSource {
  _CountingIsarMediaDataSource(
    super.database, {
    required super.profileId,
    super.mediaStoreBuilder,
    super.directoryStoreBuilder,
    super.tagStoreBuilder,
  });

  int getMediaCalls = 0;
  int getMediaByIdCalls = 0;
  final List<int> resolveBatchSizes = <int>[];

  @override
  Future<List<MediaModel>> getMedia() {
    getMediaCalls += 1;
    return super.getMedia();
  }

  @override
  Future<MediaModel?> getMediaById(String mediaId) {
    getMediaByIdCalls += 1;
    return super.getMediaById(mediaId);
  }

  @override
  Future<List<MediaModel>> resolveMediaByIds(List<String> mediaIds) {
    resolveBatchSizes.add(mediaIds.length);
    return super.resolveMediaByIds(mediaIds);
  }
}
