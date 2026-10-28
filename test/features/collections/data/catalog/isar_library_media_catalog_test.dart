import 'dart:ffi';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:isar/isar.dart';
import 'package:media_fast_view/core/services/isar_database.dart';
import 'package:media_fast_view/core/services/isar_schemas.dart';
import 'package:media_fast_view/features/collections/data/catalog/isar_library_media_catalog.dart';
import 'package:media_fast_view/features/collections/domain/catalog/library_media_catalog.dart';
import 'package:media_fast_view/features/media_library/data/isar/directory_collection.dart';
import 'package:media_fast_view/features/media_library/data/isar/media_collection.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';
import 'package:media_fast_view/features/tagging/data/isar/tag_collection.dart';

const String _corePath =
    'macos/Flutter/ephemeral/.symlinks/plugins/'
    'isar_flutter_libs/macos/libisar.dylib';

void main() {
  final bool canRun = Platform.isMacOS && File(_corePath).existsSync();

  setUpAll(() async {
    if (!canRun) {
      return;
    }
    await Isar.initializeIsarCore(
      libraries: <Abi, String>{
        Abi.macosArm64: File(_corePath).absolute.path,
        Abi.macosX64: File(_corePath).absolute.path,
      },
    );
  });

  test(
    'keyset pages profile-visible files once with overlapping roots and signed IDs',
    () async {
      final Directory directory = await Directory.systemTemp.createTemp(
        'collections-catalog-',
      );
      final IsarDatabase database = IsarDatabase(
        schemas: isarCollectionSchemas,
        name: 'catalog_${DateTime.now().microsecondsSinceEpoch}',
        directoryResolver: () async => directory,
      );
      await database.open();
      addTearDown(() async {
        await database.close();
        await directory.delete(recursive: true);
      });
      final Isar isar = database.instance;

      final List<String> visibleIds = <String>[];
      var hasNegative = false;
      var hasPositive = false;
      for (var index = 0; visibleIds.length < 12; index += 1) {
        final String mediaId = 'visible-$index';
        visibleIds.add(mediaId);
        final int isarId = mediaCollectionIdFromMediaId(mediaId);
        hasNegative |= isarId < 0;
        hasPositive |= isarId >= 0;
      }
      expect(hasNegative, isTrue);
      expect(hasPositive, isTrue);

      await isar.writeTxn(() async {
        await isar.collection<DirectoryCollection>().putAll(
          <DirectoryCollection>[
            _root('root-main', '/library', const <String>['profile-a']),
            _root('root-overlap', '/library/nested', const <String>[
              'profile-a',
            ]),
            _root('root-private', '/private', const <String>['profile-b']),
          ],
        );
        await isar.collection<TagCollection>().putAll(<TagCollection>[
          _tag('tag-a', 'profile-a'),
          _tag('tag-b', 'profile-b'),
        ]);
        await isar.collection<MediaCollection>().putAll(<MediaCollection>[
          for (var index = 0; index < visibleIds.length; index += 1)
            _media(
              mediaId: visibleIds[index],
              path: index.isEven
                  ? '/library/file-$index.jpg'
                  : '/library/nested/file-$index.jpg',
              directoryId: index.isEven ? 'root-main' : 'root-overlap',
              tagIds: const <String>['tag-a', 'tag-b'],
            ),
          _media(
            mediaId: 'hidden-outside',
            path: '/outside/hidden.jpg',
            directoryId: 'outside',
            tagIds: const <String>['tag-a'],
          ),
          _media(
            mediaId: 'private-file',
            path: '/private/private.jpg',
            directoryId: 'root-private',
            tagIds: const <String>['tag-b'],
          ),
        ]);
      });

      final IsarLibraryMediaCatalog catalog = IsarLibraryMediaCatalog(database);
      addTearDown(catalog.dispose);
      final List<LibraryCatalogAsset> received = <LibraryCatalogAsset>[];
      LibraryCatalogCursor? cursor;
      var hasMore = true;
      while (hasMore) {
        final LibraryMediaPage page = await catalog.pageVisibleMedia(
          profileId: 'profile-a',
          after: cursor,
          limit: 3,
        );
        expect(page.assets.length, lessThanOrEqualTo(3));
        received.addAll(page.assets);
        cursor = page.nextCursor;
        hasMore = page.hasMore;
      }

      expect(received, hasLength(12));
      expect(
        received.every(
          (asset) =>
              asset.cursor?.isarId ==
              mediaCollectionIdFromMediaId(asset.mediaId),
        ),
        isTrue,
      );
      expect(
        received.map((asset) => asset.cursor!.isarId).where((id) => id < 0),
        isNotEmpty,
      );
      expect(received.map((asset) => asset.mediaId).toSet(), hasLength(12));
      expect(
        received.map((asset) => asset.mediaId).toSet(),
        containsAll(visibleIds),
      );
      expect(
        received.every(
          (asset) => asset.tagIds.length == 1 && asset.tagIds.single == 'tag-a',
        ),
        isTrue,
      );

      final LibraryMediaPage narrowed = await catalog.pageVisibleMedia(
        profileId: 'profile-a',
        rootDirectoryIds: const <String>['root-overlap'],
        limit: 256,
      );
      expect(narrowed.assets, hasLength(6));
      expect(
        narrowed.assets.every((asset) => asset.path.contains('/nested/')),
        isTrue,
      );

      final Map<String, LibraryCatalogAsset> byPath = await catalog
          .resolvePaths(
            profileId: 'profile-a',
            paths: const <String>['/library/file-0.jpg'],
          );
      expect(byPath.keys, <String>['/library/file-0.jpg']);
      expect(byPath.values.single.path, '/library/file-0.jpg');
      expect(byPath.values.single.tagIds, <String>['tag-a']);
      expect(
        await catalog.resolvePaths(
          profileId: 'profile-a',
          paths: const <String>['/LIBRARY/FILE-0.JPG'],
        ),
        isEmpty,
      );

      final Map<String, LibraryCatalogAsset> byId = await catalog
          .resolveMediaIds(
            profileId: 'profile-a',
            mediaIds: <String>[visibleIds.first, 'private-file'],
          );
      expect(byId.keys, <String>{visibleIds.first});
    },
    skip: canRun ? false : 'Requires the bundled macOS Isar core.',
  );

  test(
    'catalog path and root matching preserve case',
    () async {
      final Directory directory = await Directory.systemTemp.createTemp(
        'collections-catalog-case-',
      );
      final IsarDatabase database = IsarDatabase(
        schemas: isarCollectionSchemas,
        name: 'catalog_case_${DateTime.now().microsecondsSinceEpoch}',
        directoryResolver: () async => directory,
      );
      await database.open();
      addTearDown(() async {
        await database.close();
        await directory.delete(recursive: true);
      });
      final Isar isar = database.instance;
      await isar.writeTxn(() async {
        await isar.collection<DirectoryCollection>().putAll(
          <DirectoryCollection>[
            _root('upper-root', '/library/Album', const <String>['profile-a']),
          ],
        );
        await isar.collection<MediaCollection>().put(
          _media(
            mediaId: 'upper-file',
            path: '/library/Album/photo.jpg',
            directoryId: 'upper-root',
          ),
        );
      });

      final IsarLibraryMediaCatalog catalog = IsarLibraryMediaCatalog(database);
      addTearDown(catalog.dispose);
      final LibraryMediaPage upperRoot = await catalog.pageVisibleMedia(
        profileId: 'profile-a',
        rootDirectoryIds: const <String>['upper-root'],
      );
      expect(upperRoot.assets.map((asset) => asset.path), <String>[
        '/library/Album/photo.jpg',
      ]);

      await isar.writeTxn(() async {
        final root = await isar.collection<DirectoryCollection>().get(
          computeDirectoryCollectionId('upper-root'),
        );
        root!.path = '/library/album';
        await isar.collection<DirectoryCollection>().put(root);
      });
      final LibraryMediaPage lowerRoot = await catalog.pageVisibleMedia(
        profileId: 'profile-a',
        rootDirectoryIds: const <String>['upper-root'],
      );
      expect(lowerRoot.assets, isEmpty);
      await isar.writeTxn(() async {
        final root = await isar.collection<DirectoryCollection>().get(
          computeDirectoryCollectionId('upper-root'),
        );
        root!.path = '/library/Album';
        await isar.collection<DirectoryCollection>().put(root);
      });

      final Map<String, LibraryCatalogAsset> exact = await catalog.resolvePaths(
        profileId: 'profile-a',
        paths: const <String>['/library/Album/photo.jpg'],
      );
      expect(exact.values.single.path, '/library/Album/photo.jpg');
      expect(
        await catalog.resolvePaths(
          profileId: 'profile-a',
          paths: const <String>['/library/album/photo.jpg'],
        ),
        isEmpty,
      );
    },
    skip: canRun ? false : 'Requires the bundled macOS Isar core.',
  );
}

DirectoryCollection _root(String id, String path, List<String> profileIds) =>
    DirectoryCollection(
      directoryId: id,
      path: path,
      name: id,
      tagIds: const <String>[],
      profileIds: profileIds,
      lastModified: DateTime.utc(2026),
    );

TagCollection _tag(String id, String profileId) => TagCollection(
  tagId: id,
  profileId: profileId,
  name: id,
  color: 0xff123456,
  createdAt: DateTime.utc(2026),
);

MediaCollection _media({
  required String mediaId,
  required String path,
  required String directoryId,
  List<String> tagIds = const <String>[],
}) => MediaCollection(
  mediaId: mediaId,
  path: path,
  name: path.split('/').last,
  type: MediaType.image,
  size: 100,
  lastModified: DateTime.utc(2026, 1, 1),
  tagIds: tagIds,
  directoryId: directoryId,
);
