import 'dart:ffi';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:isar/isar.dart';
import 'package:media_fast_view/core/services/bookmark_service.dart';
import 'package:media_fast_view/core/services/isar_database.dart';
import 'package:media_fast_view/core/services/isar_schemas.dart';
import 'package:media_fast_view/features/collections/data/catalog/isar_library_media_catalog.dart';
import 'package:media_fast_view/features/collections/domain/catalog/library_media_catalog.dart';
import 'package:media_fast_view/features/media_library/data/isar/directory_collection.dart';
import 'package:media_fast_view/features/media_library/data/isar/media_collection.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';
import 'package:path/path.dart' as p;

const String _corePath =
    'macos/Flutter/ephemeral/.symlinks/plugins/'
    'isar_flutter_libs/macos/libisar.dylib';

class _FakeBookmarkService implements BookmarkService {
  _FakeBookmarkService(this.paths);

  final Map<String, String> paths;
  final List<String> starts = <String>[];
  final List<String> stops = <String>[];
  final Set<String> revoked = <String>{};

  @override
  Future<String> startAccessingBookmark(String bookmarkData) async {
    if (revoked.contains(bookmarkData)) {
      throw StateError('Bookmark revoked');
    }
    starts.add(bookmarkData);
    return paths[bookmarkData]!;
  }

  @override
  Future<void> stopAccessingBookmark(String bookmarkData) async {
    stops.add(bookmarkData);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  final bool canRun =
      Platform.isMacOS &&
      File(_corePath).existsSync() &&
      Directory('/private/tmp').existsSync();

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
    'proves /tmp aliases, maps root and child destinations, and fails closed',
    () async {
      final Directory root = await Directory(
        '/private/tmp',
      ).createTemp('collections-alias-');
      final Directory destination = await Directory(
        p.join(root.path, 'destination'),
      ).create();
      final Directory destinationChild = await Directory(
        p.join(destination.path, 'nested'),
      ).create();
      final Directory photos = await Directory(
        p.join(root.path, 'photos'),
      ).create();
      final Directory sibling = await Directory(
        p.join(root.path, 'destination-evil'),
      ).create();
      final Directory escaped = await Directory(
        p.join(root.path, 'outside'),
      ).create();
      final Link escapeLink = Link(p.join(destination.path, 'linkOutside'));
      await escapeLink.create(escaped.path);
      final File destinationFile = File(
        p.join(destination.path, 'people-one.jpg'),
      );
      await destinationFile.writeAsBytes(<int>[1, 2, 3]);
      final File nullRowBookmarkFile = File(
        p.join(destination.path, 'null-row-bookmark.jpg'),
      );
      await nullRowBookmarkFile.writeAsBytes(<int>[7, 8, 9]);
      final File foreignRowBookmarkFile = File(
        p.join(destination.path, 'foreign-row-bookmark.jpg'),
      );
      await foreignRowBookmarkFile.writeAsBytes(<int>[10, 11, 12]);
      final File escapedFile = File(p.join(escaped.path, 'outside.jpg'));
      await escapedFile.writeAsBytes(<int>[4, 5, 6]);

      final String aliasRoot = p.join('/tmp', p.basename(root.path));
      final String aliasDestination = p.join(aliasRoot, 'destination');
      final String aliasFile = p.join(aliasDestination, 'people-one.jpg');
      final String aliasEscapedFile = p.join(
        aliasDestination,
        'linkOutside',
        'outside.jpg',
      );
      expect(
        await Directory(aliasDestination).resolveSymbolicLinks(),
        await destination.resolveSymbolicLinks(),
      );

      final Directory databaseDirectory = await Directory.systemTemp.createTemp(
        'collections-alias-db-',
      );
      final IsarDatabase database = IsarDatabase(
        schemas: isarCollectionSchemas,
        name: 'catalog_alias_${DateTime.now().microsecondsSinceEpoch}',
        directoryResolver: () async => databaseDirectory,
      );
      await database.open();
      final _FakeBookmarkService bookmarks =
          _FakeBookmarkService(<String, String>{
            'root-a': destination.path,
            'root-b': photos.path,
            'destination': aliasDestination,
            'parent': aliasRoot,
          });
      final IsarLibraryMediaCatalog catalog = IsarLibraryMediaCatalog(
        database,
        bookmarks: bookmarks,
      );
      addTearDown(() async {
        await catalog.dispose();
        await database.close();
        await databaseDirectory.delete(recursive: true);
        await root.delete(recursive: true);
      });

      final Isar isar = database.instance;
      await isar.writeTxn(() async {
        await isar
            .collection<DirectoryCollection>()
            .putAll(<DirectoryCollection>[
              _root(
                id: 'destination-root',
                path: destination.path,
                profileId: 'profile-a',
                bookmarkData: 'root-a',
              ),
              _root(
                id: 'photos-root',
                path: photos.path,
                profileId: 'profile-b',
                bookmarkData: 'root-b',
              ),
            ]);
        await isar.collection<MediaCollection>().putAll(<MediaCollection>[
          _media(
            mediaId: 'moved-people-one',
            path: destinationFile.path,
            directoryId: 'destination-root',
            bookmarkData: 'root-b',
          ),
          _media(
            mediaId: 'null-row-bookmark',
            path: nullRowBookmarkFile.path,
            directoryId: 'destination-root',
          ),
          _media(
            mediaId: 'foreign-row-bookmark',
            path: foreignRowBookmarkFile.path,
            directoryId: 'destination-root',
            bookmarkData: 'root-b',
          ),
          _media(
            mediaId: 'escaped-outside',
            path: p.join(destination.path, 'linkOutside', 'outside.jpg'),
            directoryId: 'destination-root',
          ),
        ]);
      });

      final LibraryCatalogDirectoryResolution? rootResolution = await catalog
          .resolveDestinationDirectory(
            path: aliasDestination,
            bookmarkData: 'destination',
          );
      expect(rootResolution?.path, destination.path);
      expect(rootResolution?.rootPath, destination.path);

      final LibraryCatalogDirectoryResolution? childResolution = await catalog
          .resolveDestinationDirectory(
            path: p.join(aliasDestination, 'nested'),
            bookmarkData: 'destination',
          );
      expect(childResolution?.path, destinationChild.path);
      expect(childResolution?.rootPath, destination.path);

      expect(
        await catalog.resolveDestinationDirectory(
          path: p.join(aliasRoot, p.basename(sibling.path)),
          bookmarkData: 'parent',
        ),
        isNull,
      );

      final Map<String, LibraryCatalogAsset> visible = await catalog
          .resolvePaths(
            profileId: 'profile-a',
            paths: <String>[
              aliasFile,
              nullRowBookmarkFile.path,
              foreignRowBookmarkFile.path,
              aliasEscapedFile,
            ],
          );
      expect(visible.keys, <String>[
        aliasFile,
        nullRowBookmarkFile.path,
        foreignRowBookmarkFile.path,
      ]);
      expect(visible[aliasFile]?.path, destinationFile.path);
      expect(visible[aliasFile]?.bookmarkData, 'root-a');
      expect(visible[nullRowBookmarkFile.path]?.bookmarkData, 'root-a');
      expect(visible[foreignRowBookmarkFile.path]?.bookmarkData, 'root-a');

      final LibraryMediaPage page = await catalog.pageVisibleMedia(
        profileId: 'profile-a',
      );
      expect(
        page.assets.map((asset) => asset.mediaId),
        containsAll(<String>[
          'moved-people-one',
          'null-row-bookmark',
          'foreign-row-bookmark',
        ]),
      );
      expect(
        page.assets.every((asset) => asset.bookmarkData == 'root-a'),
        isTrue,
      );

      final Map<String, LibraryCatalogAsset> byId = await catalog
          .resolveMediaIds(
            profileId: 'profile-a',
            mediaIds: <String>[
              'moved-people-one',
              'null-row-bookmark',
              'foreign-row-bookmark',
            ],
          );
      expect(
        byId.values.every((asset) => asset.bookmarkData == 'root-a'),
        isTrue,
      );

      expect(
        await catalog.resolvePaths(
          profileId: 'profile-b',
          paths: <String>[
            aliasFile,
            nullRowBookmarkFile.path,
            foreignRowBookmarkFile.path,
          ],
        ),
        isEmpty,
      );

      expect(
        await catalog.resolveDestinationDirectory(
          path: aliasDestination,
          bookmarkData: 'destination',
        ),
        isNotNull,
        reason: 'a prior call must not cache bookmark permission',
      );
      bookmarks.revoked.add('root-a');
      expect(
        await catalog.resolvePaths(
          profileId: 'profile-a',
          paths: <String>[aliasFile],
        ),
        isEmpty,
        reason: 'a revoked root bookmark must fail closed on the next call',
      );
      expect(
        (await catalog.pageVisibleMedia(profileId: 'profile-a')).assets,
        isEmpty,
        reason: 'a revoked root cannot lend a bookmark to a later page',
      );
      expect(
        await catalog.resolveMediaIds(
          profileId: 'profile-a',
          mediaIds: const <String>['moved-people-one'],
        ),
        isEmpty,
        reason: 'a revoked root cannot resolve media IDs',
      );
      expect(bookmarks.starts.toSet(), containsAll(bookmarks.stops.toSet()));
      expect(bookmarks.starts.length, bookmarks.stops.length);
    },
    skip: canRun ? false : 'Requires the bundled macOS Isar core.',
  );
}

DirectoryCollection _root({
  required String id,
  required String path,
  required String profileId,
  required String bookmarkData,
}) => DirectoryCollection(
  directoryId: id,
  path: path,
  name: p.basename(path),
  tagIds: const <String>[],
  profileIds: <String>[profileId],
  lastModified: DateTime.utc(2026),
  bookmarkData: bookmarkData,
);

MediaCollection _media({
  required String mediaId,
  required String path,
  required String directoryId,
  String? bookmarkData,
}) => MediaCollection(
  mediaId: mediaId,
  path: path,
  name: p.basename(path),
  type: MediaType.image,
  size: 100,
  lastModified: DateTime.utc(2026, 1, 1),
  tagIds: const <String>[],
  directoryId: directoryId,
  bookmarkData: bookmarkData,
);
