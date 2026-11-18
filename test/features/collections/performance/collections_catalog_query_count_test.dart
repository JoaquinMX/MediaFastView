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

String _path(int index) =>
    '/library/file-${index.toString().padLeft(3, '0')}.jpg';

String _mediaId(int index) => 'query-media-$index';

DirectoryCollection _root() => DirectoryCollection(
  directoryId: 'query-root',
  path: '/library',
  name: 'query-root',
  tagIds: const <String>[],
  profileIds: const <String>['profile-a'],
  lastModified: DateTime.utc(2026),
);

TagCollection _tag() => TagCollection(
  tagId: 'tag-a',
  profileId: 'profile-a',
  name: 'tag-a',
  color: 0xff123456,
  createdAt: DateTime.utc(2026),
);

MediaCollection _media(int index) => MediaCollection(
  mediaId: _mediaId(index),
  path: _path(index),
  name: 'file-${index.toString().padLeft(3, '0')}.jpg',
  type: MediaType.image,
  size: 100,
  lastModified: DateTime.utc(2026, 1, 1),
  tagIds: const <String>['tag-a'],
  directoryId: 'query-root',
);

Future<IsarLibraryMediaCatalog> _openCatalog(
  Directory directory,
  IsarDatabase database,
) async {
  await database.open();
  final Isar isar = database.instance;
  await isar.writeTxn(() async {
    await isar.collection<DirectoryCollection>().putAll(<DirectoryCollection>[
      _root(),
    ]);
    await isar.collection<TagCollection>().putAll(<TagCollection>[_tag()]);
    await isar.collection<MediaCollection>().putAll(<MediaCollection>[
      for (var index = 0; index < 256; index += 1) _media(index),
    ]);
  });
  final IsarLibraryMediaCatalog catalog = IsarLibraryMediaCatalog(database);
  addTearDown(catalog.dispose);
  return catalog;
}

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
    'resolvePaths uses one indexed bulk read for 256 exact visible paths',
    () async {
      final Directory directory = await Directory.systemTemp.createTemp(
        'collections-catalog-query-count-',
      );
      final IsarDatabase database = IsarDatabase(
        schemas: isarCollectionSchemas,
        name: 'catalog_query_${DateTime.now().microsecondsSinceEpoch}',
        directoryResolver: () async => directory,
      );
      addTearDown(() async {
        await database.close();
        await directory.delete(recursive: true);
      });
      final IsarLibraryMediaCatalog catalog = await _openCatalog(
        directory,
        database,
      );

      final List<String> paths = <String>[
        for (var index = 0; index < 256; index += 1) _path(index),
      ];
      catalog.resetQueryCounts();
      final Map<String, LibraryCatalogAsset> resolved = await catalog
          .resolvePaths(profileId: 'profile-a', paths: paths);

      expect(resolved, hasLength(256));
      expect(resolved.keys.toSet(), paths.toSet());
      expect(
        resolved.values.every((asset) => asset.path.startsWith('/library/')),
        isTrue,
      );
      // The `path` index is case-insensitive; exact behavior stays
      // case-sensitive, so every stored record matches its requested key.
      expect(
        resolved.entries.every((entry) => entry.value.path == entry.key),
        isTrue,
      );
      expect(catalog.bulkMediaReads, 1);
      expect(catalog.singleMediaReads, 0);
      expect(catalog.totalStorageReads, lessThanOrEqualTo(3));
    },
    skip: canRun ? false : 'Requires the bundled macOS Isar core.',
  );

  test('resolvePaths with empty input performs no media reads', () async {
    final Directory directory = await Directory.systemTemp.createTemp(
      'collections-catalog-query-empty-',
    );
    final IsarDatabase database = IsarDatabase(
      schemas: isarCollectionSchemas,
      name: 'catalog_query_empty_${DateTime.now().microsecondsSinceEpoch}',
      directoryResolver: () async => directory,
    );
    addTearDown(() async {
      await database.close();
      await directory.delete(recursive: true);
    });
    final IsarLibraryMediaCatalog catalog = await _openCatalog(
      directory,
      database,
    );

    catalog.resetQueryCounts();
    final Map<String, LibraryCatalogAsset> resolved = await catalog
        .resolvePaths(profileId: 'profile-a', paths: const <String>[]);

    expect(resolved, isEmpty);
    expect(catalog.bulkMediaReads, 0);
    expect(catalog.singleMediaReads, 0);
  }, skip: canRun ? false : 'Requires the bundled macOS Isar core.');

  test('resolvePaths with 257 distinct inputs retains ArgumentError', () async {
    final Directory directory = await Directory.systemTemp.createTemp(
      'collections-catalog-query-limit-',
    );
    final IsarDatabase database = IsarDatabase(
      schemas: isarCollectionSchemas,
      name: 'catalog_query_limit_${DateTime.now().microsecondsSinceEpoch}',
      directoryResolver: () async => directory,
    );
    addTearDown(() async {
      await database.close();
      await directory.delete(recursive: true);
    });
    final IsarLibraryMediaCatalog catalog = await _openCatalog(
      directory,
      database,
    );

    final List<String> paths = <String>[
      for (var index = 0; index < 257; index += 1) _path(index),
    ];
    await expectLater(
      catalog.resolvePaths(profileId: 'profile-a', paths: paths),
      throwsArgumentError,
    );
  }, skip: canRun ? false : 'Requires the bundled macOS Isar core.');
}
