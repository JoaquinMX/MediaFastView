import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mockito/annotations.dart';
import 'package:mockito/mockito.dart';

import 'package:media_fast_view/core/error/app_error.dart';
import 'package:media_fast_view/core/services/bookmark_service.dart';
import 'package:media_fast_view/core/services/permission_service.dart';
import 'package:media_fast_view/features/media_library/data/data_sources/filesystem_media_data_source.dart';
import 'package:media_fast_view/features/media_library/data/isar/directory_collection.dart';
import 'package:media_fast_view/features/media_library/data/isar/media_collection.dart';
import 'package:media_fast_view/features/media_library/data/models/directory_model.dart';
import 'package:media_fast_view/features/media_library/data/models/media_model.dart';
import 'package:media_fast_view/features/media_library/data/isar/isar_media_data_source.dart';
import 'package:media_fast_view/features/media_library/data/repositories/filesystem_media_repository_impl.dart';
import 'package:media_fast_view/features/media_library/domain/entities/directory_entity.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart'
    show MediaType;
import 'package:media_fast_view/features/media_library/domain/entities/media_query.dart';
import 'package:media_fast_view/features/media_library/domain/repositories/directory_repository.dart';
import 'package:media_fast_view/shared/utils/directory_id_utils.dart';

import '../../../../helpers/in_memory_isar_stores.dart';
import 'filesystem_media_repository_impl_test.mocks.dart';

@GenerateMocks([
  DirectoryRepository,
  IsarMediaDataSource,
  BookmarkService,
  FilesystemMediaDataSource,
  PermissionService,
])
void main() {
  late FilesystemMediaRepositoryImpl repository;
  late MockBookmarkService bookmarkService;
  late MockDirectoryRepository directoryRepository;
  late MockFilesystemMediaDataSource filesystemDataSource;
  late MockPermissionService permissionService;
  late MockIsarMediaDataSource isarMediaDataSource;

  setUp(() {
    bookmarkService = MockBookmarkService();
    directoryRepository = MockDirectoryRepository();
    filesystemDataSource = MockFilesystemMediaDataSource();
    permissionService = MockPermissionService();
    isarMediaDataSource = MockIsarMediaDataSource();

    when(
      isarMediaDataSource.getMedia(),
    ).thenAnswer((_) async => <MediaModel>[]);
    when(
      isarMediaDataSource.getMediaById(any),
    ).thenAnswer((_) async => null);
    when(
      isarMediaDataSource.resolveMediaByIds(any),
    ).thenAnswer((_) async => <MediaModel>[]);
    when(
      isarMediaDataSource.getMediaForDirectory(any),
    ).thenAnswer((_) async => <MediaModel>[]);
    when(isarMediaDataSource.saveMedia(any)).thenAnswer((_) async {});
    when(isarMediaDataSource.addMedia(any)).thenAnswer((_) async {});
    when(isarMediaDataSource.upsertMedia(any)).thenAnswer((_) async {});
    when(
      isarMediaDataSource.updateMediaTags(any, any),
    ).thenAnswer((_) async {});
    when(
      isarMediaDataSource.removeMediaForDirectory(any),
    ).thenAnswer((_) async {});
    when(
      isarMediaDataSource.replaceDirectoryCache(any, any),
    ).thenAnswer((_) async {});
    when(
      isarMediaDataSource.migrateDirectoryId(any, any),
    ).thenAnswer((_) async {});
    when(
      filesystemDataSource.validateDirectoryAccess(
        any,
        bookmarkData: anyNamed('bookmarkData'),
      ),
    ).thenAnswer(
      (_) async => const PermissionValidationResult(
        canAccess: true,
        requiresRecovery: false,
      ),
    );
    when(
      directoryRepository.updateDirectoryBookmark(any, any),
    ).thenAnswer((_) async {});

    repository = FilesystemMediaRepositoryImpl(
      bookmarkService,
      directoryRepository,
      isarMediaDataSource,
      permissionService: permissionService,
      filesystemDataSource: filesystemDataSource,
    );
  });

  group('getMediaForDirectoryPath', () {
    test('persists renewed bookmarks before scanning', () async {
      const directoryPath = '/test/renew';
      final directoryId = generateDirectoryId(directoryPath);
      const refreshedBookmark = 'renewed-bookmark';

      when(
        filesystemDataSource.validateDirectoryAccess(
          any,
          bookmarkData: anyNamed('bookmarkData'),
        ),
      ).thenAnswer(
        (_) async => const PermissionValidationResult(
          canAccess: true,
          requiresRecovery: false,
          renewedBookmarkData: refreshedBookmark,
        ),
      );

      when(
        filesystemDataSource.scanMediaForDirectory(
          any,
          any,
          bookmarkData: anyNamed('bookmarkData'),
        ),
      ).thenAnswer((_) async => <MediaModel>[]);

      await repository.getMediaForDirectoryPath(
        directoryPath,
        bookmarkData: 'stale-bookmark',
      );

      verify(
        directoryRepository.updateDirectoryBookmark(
          directoryId,
          refreshedBookmark,
        ),
      ).called(1);
      verify(
        filesystemDataSource.scanMediaForDirectory(
          directoryPath,
          directoryId,
          bookmarkData: refreshedBookmark,
        ),
      ).called(1);
    });

    test(
      'replaces cached rows for directory and preserves tags for scanned IDs',
      () async {
        const directoryPath = '/test/scoped';
        final directoryId = generateDirectoryId(directoryPath);
        final scannedModel = MediaModel(
          id: 'media-1',
          path: '$directoryPath/file.jpg',
          name: 'file.jpg',
          type: MediaType.image,
          size: 128,
          lastModified: DateTime(2024),
          tagIds: const ['from-scan'],
          directoryId: directoryId,
        );
        final persistedModel = scannedModel.copyWith(
          tagIds: const ['from-cache'],
        );
        final removedModel = MediaModel(
          id: 'media-removed',
          path: '$directoryPath/removed.jpg',
          name: 'removed.jpg',
          type: MediaType.image,
          size: 64,
          lastModified: DateTime(2024),
          tagIds: const ['removed-tag'],
          directoryId: directoryId,
        );

        when(
          filesystemDataSource.scanMediaForDirectory(
            any,
            any,
            bookmarkData: anyNamed('bookmarkData'),
          ),
        ).thenAnswer((_) async => <MediaModel>[scannedModel]);
        when(
          isarMediaDataSource.getMediaForDirectory(directoryId),
        ).thenAnswer((_) async => <MediaModel>[persistedModel, removedModel]);

        final media = await repository.getMediaForDirectoryPath(directoryPath);

        expect(media, hasLength(1));
        expect(
          media.first.tagIds,
          containsAll(const ['from-scan', 'from-cache']),
        );
        verify(isarMediaDataSource.getMediaForDirectory(directoryId)).called(1);
        // Atomic single-call refresh: one replace, never a remove-then-add
        // split that could strand deleted-but-not-rewritten rows.
        final captured = verify(
          isarMediaDataSource.replaceDirectoryCache(
            directoryId,
            captureAny,
          ),
        ).captured;
        final persisted = captured.single as List<MediaModel>;
        expect(persisted.map((model) => model.id), equals(const ['media-1']));
        verifyNever(isarMediaDataSource.removeMediaForDirectory(any));
        verifyNever(isarMediaDataSource.addMedia(any));
        verifyNever(isarMediaDataSource.getMedia());
      },
    );
  });

  group('filterMediaByTagsForDirectory', () {
    test(
      'replaces cached rows for directory and removes deleted files',
      () async {
        const directoryPath = '/test/filter';
        final directoryId = generateDirectoryId(directoryPath);
        final scannedModel = MediaModel(
          id: 'media-filter',
          path: '$directoryPath/filter.jpg',
          name: 'filter.jpg',
          type: MediaType.image,
          size: 512,
          lastModified: DateTime(2024),
          tagIds: const ['from-scan'],
          directoryId: directoryId,
        );
        final persistedModel = scannedModel.copyWith(
          tagIds: const ['from-cache'],
        );
        final removedModel = MediaModel(
          id: 'media-filter-removed',
          path: '$directoryPath/removed.jpg',
          name: 'removed.jpg',
          type: MediaType.image,
          size: 700,
          lastModified: DateTime(2024),
          tagIds: const ['from-cache'],
          directoryId: directoryId,
        );

        when(
          filesystemDataSource.filterMediaByTags(
            any,
            any,
            any,
            bookmarkData: anyNamed('bookmarkData'),
            mediaPersistence: anyNamed('mediaPersistence'),
          ),
        ).thenAnswer((_) async => <MediaModel>[scannedModel]);
        when(
          isarMediaDataSource.getMediaForDirectory(directoryId),
        ).thenAnswer((_) async => <MediaModel>[persistedModel, removedModel]);

        final media = await repository.filterMediaByTagsForDirectory(const [
          'tag-1',
        ], directoryPath);

        expect(media, hasLength(1));
        expect(
          media.first.tagIds,
          containsAll(const ['from-scan', 'from-cache']),
        );
        verify(isarMediaDataSource.getMediaForDirectory(directoryId)).called(1);
        final captured = verify(
          isarMediaDataSource.replaceDirectoryCache(
            directoryId,
            captureAny,
          ),
        ).captured;
        final persisted = captured.single as List<MediaModel>;
        expect(
          persisted.map((model) => model.id),
          equals(const ['media-filter']),
        );
        verifyNever(isarMediaDataSource.removeMediaForDirectory(any));
        verifyNever(isarMediaDataSource.addMedia(any));
        verifyNever(isarMediaDataSource.getMedia());
      },
    );
  });

  group('filterMediaByTagsFromDirectory', () {
    test(
      'replaces only target directory cache and preserves scanned tags',
      () async {
        const directoryPath = '/test/filter/from-directory';
        final directoryId = generateDirectoryId(directoryPath);
        final scannedModel = MediaModel(
          id: 'media-filter-directory',
          path: '$directoryPath/file.jpg',
          name: 'file.jpg',
          type: MediaType.image,
          size: 512,
          lastModified: DateTime(2024),
          tagIds: const ['from-scan'],
          directoryId: directoryId,
        );
        final persistedModel = scannedModel.copyWith(
          tagIds: const ['from-cache'],
        );
        final removedModel = scannedModel.copyWith(
          id: 'media-filter-directory-removed',
          path: '$directoryPath/removed.jpg',
        );

        when(
          filesystemDataSource.filterMediaByTags(
            any,
            any,
            any,
            bookmarkData: anyNamed('bookmarkData'),
            mediaPersistence: anyNamed('mediaPersistence'),
          ),
        ).thenAnswer((_) async => <MediaModel>[scannedModel]);
        when(
          isarMediaDataSource.getMediaForDirectory(directoryId),
        ).thenAnswer((_) async => <MediaModel>[persistedModel, removedModel]);

        final media = await repository.filterMediaByTagsFromDirectory(
          const ['tag-1'],
          directoryPath,
          directoryId,
        );

        expect(media, hasLength(1));
        expect(
          media.first.tagIds,
          containsAll(const ['from-scan', 'from-cache']),
        );
        verify(isarMediaDataSource.getMediaForDirectory(directoryId)).called(1);
        final captured = verify(
          isarMediaDataSource.replaceDirectoryCache(
            directoryId,
            captureAny,
          ),
        ).captured;
        final persisted = captured.single as List<MediaModel>;
        expect(
          persisted.map((model) => model.id),
          equals(const ['media-filter-directory']),
        );
        verifyNever(isarMediaDataSource.removeMediaForDirectory(any));
        verifyNever(isarMediaDataSource.addMedia(any));
        verifyNever(
          isarMediaDataSource.replaceDirectoryCache(
            'other-directory',
            any,
          ),
        );
      },
    );
  });

  group('getMediaById', () {
    test('merges persisted tag IDs with refreshed media', () async {
      final directoryPath = '/test/directory';
      final directoryId = generateDirectoryId(directoryPath);
      final persistedModel = MediaModel(
        id: 'media-1',
        path: '$directoryPath/file.jpg',
        name: 'file.jpg',
        type: MediaType.image,
        size: 512,
        lastModified: DateTime(2024),
        tagIds: const ['tag-a'],
        directoryId: directoryId,
      );
      final refreshedModel = persistedModel.copyWith(
        size: 1024,
        tagIds: const [],
      );
      final directory = DirectoryEntity(
        id: directoryId,
        path: directoryPath,
        name: 'directory',
        thumbnailPath: null,
        tagIds: const [],
        lastModified: DateTime(2024),
      );

      when(
        isarMediaDataSource.getMediaById(any),
      ).thenAnswer((_) async => persistedModel);
      when(
        directoryRepository.getDirectoryById(directoryId),
      ).thenAnswer((_) async => directory);
      when(
        filesystemDataSource.getMediaById(
          any,
          any,
          any,
          bookmarkData: anyNamed('bookmarkData'),
        ),
      ).thenAnswer((_) async => refreshedModel);

      final result = await repository.getMediaById('media-1');

      expect(result, isNotNull);
      expect(result!.tagIds, equals(const ['tag-a']));
      expect(result.size, equals(1024));
      verify(isarMediaDataSource.getMediaById('media-1')).called(1);
      verifyNever(isarMediaDataSource.getMedia());
    });

    test('falls back to persisted data when rescan fails', () async {
      final directoryPath = '/test/directory';
      final directoryId = generateDirectoryId(directoryPath);
      final persistedModel = MediaModel(
        id: 'media-2',
        path: '$directoryPath/file2.jpg',
        name: 'file2.jpg',
        type: MediaType.image,
        size: 256,
        lastModified: DateTime(2024),
        tagIds: const ['tag-b'],
        directoryId: directoryId,
      );
      final directory = DirectoryEntity(
        id: directoryId,
        path: directoryPath,
        name: 'directory',
        thumbnailPath: null,
        tagIds: const [],
        lastModified: DateTime(2024),
      );

      when(
        isarMediaDataSource.getMediaById(any),
      ).thenAnswer((_) async => persistedModel);
      when(
        directoryRepository.getDirectoryById(directoryId),
      ).thenAnswer((_) async => directory);
      when(
        filesystemDataSource.getMediaById(
          any,
          any,
          any,
          bookmarkData: anyNamed('bookmarkData'),
        ),
      ).thenAnswer((_) async => null);

      final result = await repository.getMediaById('media-2');

      expect(result, isNotNull);
      expect(result!.tagIds, equals(const ['tag-b']));
      expect(result.size, equals(256));
    });

    test('scans directories when media is not persisted locally', () async {
      final directoryPath = '/fallback/directory';
      final directoryId = generateDirectoryId(directoryPath);
      final directory = DirectoryEntity(
        id: directoryId,
        path: directoryPath,
        name: 'fallback',
        thumbnailPath: null,
        tagIds: const [],
        lastModified: DateTime(2024),
      );
      final scannedModel = MediaModel(
        id: 'media-3',
        path: '$directoryPath/file3.jpg',
        name: 'file3.jpg',
        type: MediaType.image,
        size: 2048,
        lastModified: DateTime(2024),
        tagIds: const ['tag-c'],
        directoryId: directoryId,
      );

      when(
        isarMediaDataSource.getMediaById(any),
      ).thenAnswer((_) async => null);
      when(
        directoryRepository.getDirectories(),
      ).thenAnswer((_) async => [directory]);
      when(
        filesystemDataSource.getMediaById(
          any,
          any,
          any,
          bookmarkData: anyNamed('bookmarkData'),
        ),
      ).thenAnswer((invocation) async {
        final requestedDirectoryId =
            invocation.positionalArguments[2] as String;
        if (requestedDirectoryId == directoryId) {
          return scannedModel;
        }
        return null;
      });

      final result = await repository.getMediaById('media-3');

      expect(result, isNotNull);
      expect(result!.tagIds, equals(const ['tag-c']));
      expect(result.size, equals(2048));
      verify(directoryRepository.getDirectories()).called(1);
      verify(isarMediaDataSource.getMediaById('media-3')).called(1);
      verifyNever(isarMediaDataSource.getMedia());
    });
  });

  group('getMediaById with real cache', () {
    late Directory tempRoot;
    late InMemoryDirectoryCollectionStore realDirectoryStore;
    late InMemoryMediaCollectionStore realMediaStore;
    late InMemoryTagCollectionStore realTagStore;
    late _CountingIsarMediaDataSource realMediaDataSource;
    late _StaticDirectoryRepository staticDirectories;

    DirectoryEntity rootEntity(String path) {
      return DirectoryEntity(
        id: generateDirectoryId(path),
        path: path,
        name: path.split(Platform.pathSeparator).last,
        thumbnailPath: null,
        tagIds: const [],
        profileIds: const ['repo-profile'],
        lastModified: DateTime(2024),
        bookmarkData: path,
      );
    }

    Future<void> seedDirectoryRow(String path) async {
      await realDirectoryStore.put(
        DirectoryModel(
          id: generateDirectoryId(path),
          path: path,
          name: path.split(Platform.pathSeparator).last,
          profileIds: const ['repo-profile'],
          lastModified: DateTime(2024),
        ).toCollection(),
      );
    }

    FilesystemMediaRepositoryImpl buildRepository() {
      final bookmark = _EchoBookmarkService();
      final permissions = _GrantingPermissionService();
      return FilesystemMediaRepositoryImpl(
        bookmark,
        staticDirectories,
        realMediaDataSource,
        permissionService: permissions,
        filesystemDataSource: FilesystemMediaDataSource(bookmark, permissions),
      );
    }

    setUp(() async {
      tempRoot = await Directory.systemTemp.createTemp('p2-repo-lookup-');
      addTearDown(() async {
        if (await tempRoot.exists()) {
          await tempRoot.delete(recursive: true);
        }
      });
      realDirectoryStore = InMemoryDirectoryCollectionStore();
      realMediaStore = InMemoryMediaCollectionStore();
      realTagStore = InMemoryTagCollectionStore();
      realMediaDataSource = _CountingIsarMediaDataSource(
        FakeIsarDatabase(),
        profileId: 'repo-profile',
        mediaStoreBuilder: (_) => realMediaStore,
        directoryStoreBuilder: (_) => realDirectoryStore,
        tagStoreBuilder: (_) => realTagStore,
      );
      staticDirectories = _StaticDirectoryRepository(<DirectoryEntity>[]);
    });

    testWidgets('returns refreshed metadata with preserved tags', (tester) async {
      await tester.runAsync(() async {
        File('${tempRoot.path}/keep.jpg').writeAsBytesSync(const <int>[1, 2, 3, 4]);
      });
      staticDirectories.directories.add(rootEntity(tempRoot.path));
      await seedDirectoryRow(tempRoot.path);
      final realRepository = buildRepository();

      final first = (await tester.runAsync(
        () => realRepository.getMediaForDirectoryPath(tempRoot.path),
      ))!;
      final keep = first.firstWhere((item) => item.name == 'keep.jpg');
      // Corrupt the cached row: stale size, retained tags. The lookup must
      // return the disk truth (size 4) with the cached tags preserved.
      final stale = MediaModel(
        id: keep.id,
        path: keep.path,
        name: keep.name,
        type: keep.type,
        size: 1,
        lastModified: keep.lastModified,
        tagIds: const <String>['retained'],
        directoryId: keep.directoryId,
      );
      await tester.runAsync(() => realMediaStore.put(stale.toCollection()));
      realMediaDataSource.getMediaCalls = 0;
      realMediaDataSource.getMediaByIdCalls = 0;

      final found = (await tester.runAsync(
        () => realRepository.getMediaById(keep.id),
      ))!;

      expect(found, isNotNull);
      expect(found.name, 'keep.jpg');
      expect(found.size, keep.size);
      expect(found.size, isNot(1));
      expect(found.tagIds, contains('retained'));
      expect(realMediaDataSource.getMediaCalls, 0);
      expect(realMediaDataSource.getMediaByIdCalls, 1);
    });

    testWidgets('falls back to cached rows when the directory is missing',
        (tester) async {
      await seedDirectoryRow(tempRoot.path);
      final realRepository = buildRepository();
      const staleId = 'orphan-1';
      await tester.runAsync(
        () => realMediaStore.put(
          MediaModel(
            id: staleId,
            path: '${tempRoot.path}/orphan.jpg',
            name: 'orphan.jpg',
            type: MediaType.image,
            size: 17,
            lastModified: DateTime(2024),
            tagIds: const <String>['orphan-tag'],
            directoryId: 'no-such-directory',
          ).toCollection(),
        ),
      );

      final found = (await tester.runAsync(
        () => realRepository.getMediaById(staleId),
      ))!;

      expect(found, isNotNull);
      expect(found.name, 'orphan.jpg');
      expect(found.size, 17);
      expect(found.tagIds, equals(const <String>['orphan-tag']));
      expect(realMediaDataSource.getMediaCalls, 0);
      expect(realMediaDataSource.getMediaByIdCalls, 1);
    });

    testWidgets('falls back to cached rows when the rescan misses', (tester) async {
      await tester.runAsync(() async {
        File('${tempRoot.path}/stay.jpg').writeAsBytesSync(const <int>[9]);
      });
      staticDirectories.directories.add(rootEntity(tempRoot.path));
      await seedDirectoryRow(tempRoot.path);
      final realRepository = buildRepository();

      final first = (await tester.runAsync(
        () => realRepository.getMediaForDirectoryPath(tempRoot.path),
      ))!;
      final stay = first.firstWhere((item) => item.name == 'stay.jpg');
      await tester.runAsync(
        () => realMediaDataSource.updateMediaTags(stay.id, const <String>['kept']),
      );
      await tester.runAsync(() async {
        File('${tempRoot.path}/stay.jpg').deleteSync();
      });
      realMediaDataSource.getMediaCalls = 0;
      realMediaDataSource.getMediaByIdCalls = 0;

      final found = (await tester.runAsync(
        () => realRepository.getMediaById(stay.id),
      ))!;

      expect(found, isNotNull);
      expect(found.name, 'stay.jpg');
      expect(found.tagIds, contains('kept'));
      expect(realMediaDataSource.getMediaCalls, 0);
      expect(realMediaDataSource.getMediaByIdCalls, 1);
    });

    testWidgets('falls back to scanning directories for unknown ids',
        (tester) async {
      await tester.runAsync(() async {
        File('${tempRoot.path}/fallback.jpg').writeAsBytesSync(const <int>[5, 6]);
      });
      staticDirectories.directories.add(rootEntity(tempRoot.path));
      await seedDirectoryRow(tempRoot.path);
      final realRepository = buildRepository();
      final probe = FilesystemMediaDataSource(
        _EchoBookmarkService(),
        _GrantingPermissionService(),
      );
      final scanned = (await tester.runAsync(
        () => probe.scanMediaForDirectory(
          tempRoot.path,
          generateDirectoryId(tempRoot.path),
        ),
      ))!;
      final target = scanned.firstWhere((item) => item.name == 'fallback.jpg');

      final found = (await tester.runAsync(
        () => realRepository.getMediaById(target.id),
      ))!;

      expect(found, isNotNull);
      expect(found.name, 'fallback.jpg');
      expect(found.id, target.id);
      final missing = await tester.runAsync(
        () => realRepository.getMediaById('no-such-id'),
      );
      expect(missing, isNull);
      expect(realMediaDataSource.getMediaCalls, 0);
      expect(realMediaDataSource.getMediaByIdCalls, 2);
    });

    testWidgets('hides rows outside the active profile', (tester) async {
      final outsidePath = '${tempRoot.path}-outside';
      await tester.runAsync(() async {
        Directory(outsidePath).createSync(recursive: true);
        File('$outsidePath/ghost.jpg').writeAsBytesSync(const <int>[7]);
      });
      addTearDown(() async {
        final outside = Directory(outsidePath);
        if (await outside.exists()) {
          await outside.delete(recursive: true);
        }
      });
      staticDirectories.directories.add(rootEntity(tempRoot.path));
      await seedDirectoryRow(tempRoot.path);
      final realRepository = buildRepository();
      const ghostId = 'ghost-outside';
      await tester.runAsync(
        () => realMediaStore.put(
          MediaModel(
            id: ghostId,
            path: '$outsidePath/ghost.jpg',
            name: 'ghost.jpg',
            type: MediaType.image,
            size: 7,
            lastModified: DateTime(2024),
            tagIds: const <String>['ghost-tag'],
            directoryId: generateDirectoryId(outsidePath),
          ).toCollection(),
        ),
      );
      // Sanity: the row exists in the store yet is invisible to the profile.
      expect(await realMediaStore.getByMediaId(ghostId), isNotNull);

      final found = await tester.runAsync(
        () => realRepository.getMediaById(ghostId),
      );

      expect(found, isNull);
      expect(realMediaDataSource.getMediaCalls, 0);
      expect(realMediaDataSource.getMediaByIdCalls, 1);
    });
  });

  group('failure-safe refresh', () {
    test('a failed scan leaves the previous cache untouched', () async {
      when(
        filesystemDataSource.scanMediaForDirectory(
          any,
          any,
          bookmarkData: anyNamed('bookmarkData'),
        ),
      ).thenThrow(DirectoryScanError('disk vanished'));

      await expectLater(
        repository.getMediaForDirectoryPath('/test/failing'),
        throwsA(isA<DirectoryScanError>()),
      );
      verifyNever(isarMediaDataSource.replaceDirectoryCache(any, any));
      verifyNever(isarMediaDataSource.removeMediaForDirectory(any));
      verifyNever(isarMediaDataSource.addMedia(any));
    });

    test('a failing replace surfaces loudly without silent tag loss',
        () async {
      const directoryPath = '/test/loud-failure';
      final directoryId = generateDirectoryId(directoryPath);
      final scannedModel = MediaModel(
        id: 'media-loud',
        path: '$directoryPath/file.jpg',
        name: 'file.jpg',
        type: MediaType.image,
        size: 128,
        lastModified: DateTime(2024),
        tagIds: const [],
        directoryId: directoryId,
      );
      when(
        filesystemDataSource.scanMediaForDirectory(
          any,
          any,
          bookmarkData: anyNamed('bookmarkData'),
        ),
      ).thenAnswer((_) async => <MediaModel>[scannedModel]);
      when(
        isarMediaDataSource.getMediaForDirectory(directoryId),
      ).thenAnswer((_) async => <MediaModel>[]);
      when(
        isarMediaDataSource.replaceDirectoryCache(any, any),
      ).thenThrow(Exception('injected replace failure'));

      await expectLater(
        repository.getMediaForDirectoryPath(directoryPath),
        throwsA(isA<DirectoryScanError>()),
      );
      verify(
        isarMediaDataSource.replaceDirectoryCache(directoryId, any),
      ).called(1);
    });
  });

  group('temp-filesystem refresh with real stores', () {
    late Directory tempRoot;
    late InMemoryDirectoryCollectionStore realDirectoryStore;
    late InMemoryMediaCollectionStore realMediaStore;
    late InMemoryTagCollectionStore realTagStore;
    late IsarMediaDataSource realMediaDataSource;
    late _StaticDirectoryRepository staticDirectories;

    DirectoryEntity rootEntity(String path) {
      return DirectoryEntity(
        id: generateDirectoryId(path),
        path: path,
        name: path.split(Platform.pathSeparator).last,
        thumbnailPath: null,
        tagIds: const [],
        profileIds: const ['repo-profile'],
        lastModified: DateTime(2024),
        bookmarkData: path,
      );
    }

    Future<void> seedDirectoryRow(String path) async {
      await realDirectoryStore.put(
        DirectoryModel(
          id: generateDirectoryId(path),
          path: path,
          name: path.split(Platform.pathSeparator).last,
          profileIds: const ['repo-profile'],
          lastModified: DateTime(2024),
        ).toCollection(),
      );
    }

    FilesystemMediaRepositoryImpl buildRepository() {
      final bookmark = _EchoBookmarkService();
      final permissions = _GrantingPermissionService();
      return FilesystemMediaRepositoryImpl(
        bookmark,
        staticDirectories,
        realMediaDataSource,
        permissionService: permissions,
        filesystemDataSource: FilesystemMediaDataSource(bookmark, permissions),
      );
    }

    setUp(() async {
      tempRoot = await Directory.systemTemp.createTemp('p1-repo-');
      addTearDown(() async {
        if (await tempRoot.exists()) {
          await tempRoot.delete(recursive: true);
        }
      });
      realDirectoryStore = InMemoryDirectoryCollectionStore();
      realMediaStore = InMemoryMediaCollectionStore();
      realTagStore = InMemoryTagCollectionStore();
      realMediaDataSource = IsarMediaDataSource(
        FakeIsarDatabase(),
        profileId: 'repo-profile',
        mediaStoreBuilder: (_) => realMediaStore,
        directoryStoreBuilder: (_) => realDirectoryStore,
        tagStoreBuilder: (_) => realTagStore,
      );
      staticDirectories = _StaticDirectoryRepository(<DirectoryEntity>[]);
    });

    test(
      'rescan picks up changes once, skips hidden and nested roots',
      () async {
        final sub = Directory('${tempRoot.path}/sub')..createSync();
        Directory('${tempRoot.path}/other').createSync();
        Directory('${tempRoot.path}/.hidden').createSync();
        File('${tempRoot.path}/keep.jpg').writeAsBytesSync(const <int>[1]);
        File('${tempRoot.path}/gone.jpg').writeAsBytesSync(const <int>[1]);
        File('${sub.path}/nested.jpg').writeAsBytesSync(const <int>[1]);
        File(
          '${tempRoot.path}/.hidden/secret.jpg',
        ).writeAsBytesSync(const <int>[1]);

        staticDirectories.directories.addAll(<DirectoryEntity>[
          rootEntity(tempRoot.path),
          rootEntity(sub.path),
        ]);
        await seedDirectoryRow(tempRoot.path);
        await seedDirectoryRow(sub.path);
        final realRepository = buildRepository();

        final rootId = generateDirectoryId(tempRoot.path);
        await realRepository.getMediaForDirectoryPath(tempRoot.path);
        final cached = await realMediaDataSource.getMediaForDirectory(rootId);
        final keep = cached.firstWhere((item) => item.name == 'keep.jpg');
        await realMediaDataSource.updateMediaTags(keep.id, const <String>[
          'retained',
        ]);

        File('${tempRoot.path}/gone.jpg').deleteSync();
        File('${tempRoot.path}/new.jpg').writeAsBytesSync(const <int>[1]);

        final progress = <List<int>>[];
        final total = await realRepository.rescanLibrary(
          onProgress: (done, whole) => progress.add(<int>[done, whole]),
        );

        // root, the nested root (its own pass), and other — hidden skipped and
        // the nested subtree never walked twice.
        expect(total, 3);
        expect(progress.last, <int>[3, 3]);
        expect(progress.map((entry) => entry[1]).toSet(), <int>{3});

        final after = await realMediaDataSource.getMedia();
        final names = <String>{for (final item in after) item.name};
        expect(
          names,
          containsAll(<String>[
            'keep.jpg',
            'new.jpg',
            'sub',
            'other',
            'nested.jpg',
          ]),
        );
        expect(names, isNot(contains('gone.jpg')));
        expect(names, isNot(contains('secret.jpg')));
        final keepAfter = after.firstWhere((item) => item.name == 'keep.jpg');
        expect(keepAfter.tagIds, contains('retained'));
      },
    );

    test(
      'nested tracked roots are rescanned below their first level',
      () async {
        // A/B/C layout: B is tracked inside A, C is an untracked child of B.
        final rootA = Directory('${tempRoot.path}/a')..createSync();
        final rootB = Directory('${rootA.path}/b')..createSync();
        final dirC = Directory('${rootB.path}/c')..createSync();
        File('${rootA.path}/f.jpg').writeAsBytesSync(const <int>[1]);
        File('${rootB.path}/g.jpg').writeAsBytesSync(const <int>[1]);
        File('${dirC.path}/h.jpg').writeAsBytesSync(const <int>[1]);
        // A scanner-excluded directory name: enumeration must use the same
        // exclusion predicate as the scan, not just the dot-directory check.
        final excluded = Directory('${rootA.path}/Thumbs.db')..createSync();
        File('${excluded.path}/junk.jpg').writeAsBytesSync(const <int>[1]);

        staticDirectories.directories.addAll(<DirectoryEntity>[
          rootEntity(tempRoot.path),
          rootEntity(rootA.path),
          rootEntity(rootB.path),
        ]);
        await seedDirectoryRow(tempRoot.path);
        await seedDirectoryRow(rootA.path);
        await seedDirectoryRow(rootB.path);
        final realRepository = buildRepository();

        final total = await realRepository.rescanLibrary();

        // tempRoot, a, b and c — but never the excluded directory. B keeps
        // its own bookmark-scoped pass, and that pass descends below B's
        // first level to find C.
        expect(total, 4);
        final after = await realMediaDataSource.getMedia();
        final names = <String>{for (final item in after) item.name};
        expect(
          names,
          containsAll(<String>['f.jpg', 'g.jpg', 'c', 'h.jpg']),
        );
        expect(names, isNot(contains('junk.jpg')));
      },
    );

    test(
      'prune removes confirmed-missing rows, retains unverifiable ones',
      () async {
        final verifiedDir = Directory('${tempRoot.path}/verified')
          ..createSync();
        // Tracked root with a null bookmark: rows beneath it resolve to a
        // null bookmark, so prune must retain them as unverifiable via the
        // bookmark==null branch (not the outside-every-root filter).
        final unverifiableDir = Directory('${tempRoot.path}/unverifiable')
          ..createSync();
        File('${verifiedDir.path}/stay.jpg').writeAsBytesSync(const <int>[1]);
        File('${verifiedDir.path}/doomed.jpg').writeAsBytesSync(const <int>[1]);

        staticDirectories.directories.add(rootEntity(verifiedDir.path));
        staticDirectories.directories.add(
          DirectoryEntity(
            id: generateDirectoryId(unverifiableDir.path),
            path: unverifiableDir.path,
            name: 'unverifiable',
            thumbnailPath: null,
            tagIds: const [],
            profileIds: const ['repo-profile'],
            lastModified: DateTime(2024),
            bookmarkData: null,
          ),
        );
        await seedDirectoryRow(verifiedDir.path);
        await seedDirectoryRow(unverifiableDir.path);
        final realRepository = buildRepository();

        await realRepository.getMediaForDirectoryPath(verifiedDir.path);
        final cached = await realMediaDataSource.getMedia();
        final stay = cached.firstWhere((item) => item.name == 'stay.jpg');
        final doomed = cached.firstWhere((item) => item.name == 'doomed.jpg');
        await realMediaDataSource.updateMediaTags(stay.id, const <String>[
          'kept-tag',
        ]);
        // Cached but under a null-bookmark root: missing on disk, yet
        // unverifiable, so it must be retained with its tags.
        await realMediaStore.put(
          MediaModel(
            id: 'ghost-1',
            path: '${unverifiableDir.path}/ghost.jpg',
            name: 'ghost.jpg',
            type: MediaType.image,
            size: 1,
            lastModified: DateTime(2024),
            tagIds: const <String>['ghost-tag'],
            directoryId: generateDirectoryId(unverifiableDir.path),
          ).toCollection(),
        );

        File('${verifiedDir.path}/doomed.jpg').deleteSync();

        final pruned = await realRepository.pruneMissingMedia();
        expect(pruned, 1);
        expect(await realMediaStore.getByMediaId(doomed.id), isNull);

        final stayAfter = await realMediaStore.getByMediaId(stay.id);
        expect(stayAfter, isNotNull);
        expect(stayAfter!.tagIds, contains('kept-tag'));

        final ghostAfter = await realMediaStore.getByMediaId('ghost-1');
        expect(ghostAfter, isNotNull);
        expect(ghostAfter!.tagIds, contains('ghost-tag'));
      },
    );
    test(
      'streams, counts and prunes a 300-row cache in bounded batches',
      () async {
        for (var index = 0; index < 300; index += 1) {
          File(
            '${tempRoot.path}/f-$index.jpg',
          ).writeAsBytesSync(const <int>[1]);
        }

        staticDirectories.directories.add(rootEntity(tempRoot.path));
        await seedDirectoryRow(tempRoot.path);
        final realRepository = buildRepository();

        await realRepository.getMediaForDirectoryPath(tempRoot.path);

        // One seed, three assertions: bounded streaming, union equality with
        // the cached library, and an exact count over the same rows.
        final batches = <List<MediaModel>>[];
        await for (final batch in realMediaDataSource.streamMediaBatches()) {
          batches.add(batch);
        }
        expect(batches.length, 2);
        expect(batches[0].length, 256);
        expect(batches[1].length, 44);
        final cached = await realMediaDataSource.getMedia();
        expect(cached, hasLength(300));
        expect(
          <String>{
            for (final batch in batches)
              for (final item in batch) item.id,
          },
          <String>{for (final item in cached) item.id},
        );
        expect(
          await realMediaDataSource.countMedia(const MediaQuery(pageSize: 100)),
          300,
        );

        File('${tempRoot.path}/f-0.jpg').deleteSync();
        expect(await realRepository.pruneMissingMedia(), 1);
        expect(
          await realMediaDataSource.countMedia(const MediaQuery(pageSize: 100)),
          299,
        );
      },
    );
  });
}

class _EchoBookmarkService extends Fake implements BookmarkService {
  @override
  Future<bool> isBookmarkValid(String bookmarkData) async => true;

  @override
  Future<String> startAccessingBookmark(String bookmarkData) async =>
      bookmarkData;

  @override
  Future<void> stopAccessingBookmark(String bookmarkData) async {}
}

class _GrantingPermissionService extends Fake implements PermissionService {
  @override
  Future<PermissionStatus> checkDirectoryAccess(
    String directoryPath, {
    String? bookmarkData,
  }) async {
    return PermissionStatus.granted;
  }

  @override
  Future<BookmarkValidationResult> validateBookmark(String bookmarkData) async {
    return const BookmarkValidationResult(isValid: true);
  }

  @override
  void logPermissionEvent(
    String event, {
    String? path,
    String? error,
    String? details,
  }) {}
}

class _StaticDirectoryRepository extends Fake implements DirectoryRepository {
  _StaticDirectoryRepository(this.directories);

  final List<DirectoryEntity> directories;

  @override
  Future<List<DirectoryEntity>> getDirectories() async =>
      List<DirectoryEntity>.of(directories);

  @override
  Future<DirectoryEntity?> getDirectoryById(String id) async {
    for (final directory in directories) {
      if (directory.id == id) {
        return directory;
      }
    }
    return null;
  }

  @override
  Future<void> updateDirectoryBookmark(
    String directoryId,
    String? bookmarkData,
  ) async {}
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
