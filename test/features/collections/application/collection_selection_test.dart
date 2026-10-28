import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:media_fast_view/features/collections/application/collection_selection.dart';
import 'package:media_fast_view/features/collections/domain/catalog/library_media_catalog.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';

void main() {
  test('case-distinct indexed paths remain separate selected files', () async {
    final snapshot = await CollectionSelectionResolver(_Catalog()).resolve(
      profileId: 'profile',
      items: <CollectionSelectionItem>[
        CollectionSelectionItem(_media('/library/A.jpg', MediaType.image)),
        CollectionSelectionItem(_media('/library/a.jpg', MediaType.image)),
      ],
      source: 'Library',
    );
    expect(snapshot.assets.map((asset) => asset.path), <String>[
      '/library/A.jpg',
      '/library/a.jpg',
    ]);
  });

  test('snapshots distinct indexed files and keeps video evidence', () async {
    final catalog = _Catalog();
    final video = _media('/library/movie.mp4', MediaType.video);
    final snapshot = await CollectionSelectionResolver(catalog).resolve(
      profileId: 'profile',
      items: <CollectionSelectionItem>[
        CollectionSelectionItem(video, timestampMs: 4200),
        CollectionSelectionItem(video, timestampMs: 8000),
        CollectionSelectionItem(
          _media('/temporary/query.jpg', MediaType.image),
        ),
      ],
      source: 'Video from frame',
      partialResults: true,
      displayedResults: true,
      resultLimit: 100,
    );
    expect(snapshot.assets.single.path, video.path);
    expect(snapshot.timestampsByPath, <String, int>{video.path: 4200});
    expect(snapshot.excludedCount, 1);
    expect(snapshot.provenance, contains('Saved from partial results'));
    expect(snapshot.resultLimit, 100);
    expect(catalog.profiles, <String>['profile']);
  });

  test('resolves large selections in batches of at most 256', () async {
    final catalog = _Catalog();
    final selection = List<CollectionSelectionItem>.generate(
      600,
      (index) => CollectionSelectionItem(
        _media('/library/$index.jpg', MediaType.image),
      ),
    );
    final future = CollectionSelectionResolver(
      catalog,
    ).resolve(profileId: 'profile', items: selection, source: 'Library');
    selection.clear();
    final snapshot = await future;
    expect(snapshot.assets, hasLength(600));
    expect(catalog.batchSizes, <int>[256, 256, 88]);
  });

  test(
    'explicit-member selection freezes identities and resolves fresh pages',
    () async {
      const int count = 700;
      final currentAssets = <String, LibraryCatalogAsset>{};
      final selection = CollectionMemberSelection();
      for (var index = 0; index < count; index += 1) {
        final id = 'media-$index';
        final path = '/library/$index.jpg';
        selection.toggle(
          _catalogAsset(
            mediaId: id,
            path: path,
            revision: 'r$index',
            bookmarkData: 'stale-bookmark-$index',
          ),
        );
        currentAssets[id] = _catalogAsset(
          mediaId: id,
          path: path,
          revision: 'r$index',
          bookmarkData: 'fresh-bookmark-$index',
        );
      }

      final snapshot = selection.freeze();
      selection.clear();
      expect(snapshot.length, count);
      expect(snapshot.identities, hasLength(count));
      expect(snapshot.identities.first.mediaId, 'media-0');
      expect(snapshot.identities.last.path, '/library/699.jpg');

      final catalog = _CurrentAssetCatalog(currentAssets);
      final pageSizes = <int>[];
      var totalAssets = 0;
      await for (final page in snapshot.currentAssetPages(
        catalog: catalog,
        profileId: 'profile',
        isSnapshotCurrent: () => catalog.generation == 0,
      )) {
        pageSizes.add(page.assets.length);
        expect(page.assets.length, lessThanOrEqualTo(256));
        totalAssets += page.assets.length;
        expect(
          page.assets.first.bookmarkData,
          'fresh-bookmark-${page.assets.first.mediaId.substring(6)}',
        );
      }

      expect(catalog.batchSizes, <int>[256, 256, 188]);
      expect(pageSizes, catalog.batchSizes);
      expect(totalAssets, count);
    },
  );

  test(
    'explicit-member resolution rejects a generation change between pages',
    () async {
      const int count = 600;
      final assets = <String, LibraryCatalogAsset>{
        for (var index = 0; index < count; index += 1)
          'media-$index': _catalogAsset(
            mediaId: 'media-$index',
            path: '/library/$index.jpg',
            revision: 'r$index',
            bookmarkData: 'bookmark-$index',
          ),
      };
      final catalog = _CurrentAssetCatalog(assets);
      final snapshot = CollectionMemberSelectionSnapshot(
        assets.values.map(
          (asset) => CollectionMemberSelectionIdentity(
            mediaId: asset.mediaId,
            path: asset.path,
            revision: asset.revision,
          ),
        ),
      );
      var yieldedPages = 0;

      await expectLater(() async {
        await for (final _ in snapshot.currentAssetPages(
          catalog: catalog,
          profileId: 'profile',
          isSnapshotCurrent: () => catalog.generation == 0,
        )) {
          yieldedPages += 1;
          catalog.generation += 1;
        }
      }, throwsStateError);

      expect(yieldedPages, 1);
      expect(catalog.batchSizes, <int>[256]);
    },
  );

  test('stages large save snapshots into bounded unique pages', () async {
    final Directory directory = await Directory.systemTemp.createTemp(
      'collection-selection-stage-',
    );
    addTearDown(() => directory.delete(recursive: true));
    final catalog = _Catalog()
      ..canonicalPaths['/library/700.jpg'] = '/library/0.jpg';
    final selection =
        List<CollectionSelectionItem>.generate(1000, (index) {
          final path = index == 800
              ? '/library/$index.mp4'
              : '/library/$index.jpg';
          return CollectionSelectionItem(
            _media(path, index == 800 ? MediaType.video : MediaType.image),
            timestampMs: index == 800 ? 4200 : null,
          );
        })..add(
          CollectionSelectionItem(
            _media('/temporary/query.jpg', MediaType.image),
          ),
        );

    final pending =
        CollectionSelectionResolver(
          catalog,
          temporaryDirectoryProvider: () async => directory,
        ).resolveForSave(
          profileId: 'profile',
          items: selection,
          source: 'Library',
          partialResults: true,
          displayedResults: true,
          resultLimit: 250,
        );
    selection.clear();
    final snapshot = await pending;

    expect(snapshot.assetCount, 999);
    expect(snapshot.assets, hasLength(4));
    expect(snapshot.excludedCount, 1);
    expect(snapshot.provenance, contains('Saved from partial results'));
    expect(snapshot.displayedResults, isTrue);
    expect(snapshot.resultLimit, 250);
    expect(catalog.batchSizes, <int>[256, 256, 256, 233]);

    var total = 0;
    var timestampFound = false;
    await for (final page in snapshot.assetPages()) {
      expect(page.assets.length, lessThanOrEqualTo(256));
      total += page.assets.length;
      if (page.videoTimestampMillisecondsByPath['/library/800.mp4'] == 4200) {
        timestampFound = true;
      }
    }
    expect(total, snapshot.assetCount);
    expect(timestampFound, isTrue);
    await snapshot.dispose();
    final stageDirectory = Directory(
      p.join(directory.path, 'collection_save_snapshots'),
    );
    expect(await stageDirectory.list().toList(), isEmpty);
  });

  test(
    'rejects stale staged snapshots and deletes failed staging files',
    () async {
      final Directory directory = await Directory.systemTemp.createTemp(
        'collection-selection-stale-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final catalog = _Catalog();
      final snapshot =
          await CollectionSelectionResolver(
            catalog,
            temporaryDirectoryProvider: () async => directory,
          ).resolveForSave(
            profileId: 'profile',
            items: List<CollectionSelectionItem>.generate(
              600,
              (index) => CollectionSelectionItem(
                _media('/library/$index.jpg', MediaType.image),
              ),
            ),
            source: 'Library',
          );
      catalog.generation += 1;
      await expectLater(snapshot.assetPages().toList(), throwsStateError);
      await snapshot.dispose();

      final failingCatalog = _Catalog()..mutateAfterBatch = 1;
      await expectLater(
        CollectionSelectionResolver(
          failingCatalog,
          temporaryDirectoryProvider: () async => directory,
        ).resolveForSave(
          profileId: 'profile',
          items: List<CollectionSelectionItem>.generate(
            600,
            (index) => CollectionSelectionItem(
              _media('/library/failure-$index.jpg', MediaType.image),
            ),
          ),
          source: 'Library',
        ),
        throwsStateError,
      );

      final stageDirectory = Directory(
        p.join(directory.path, 'collection_save_snapshots'),
      );
      expect(await stageDirectory.list().toList(), isEmpty);
    },
  );
}

MediaEntity _media(String path, MediaType type) => MediaEntity(
  id: path,
  path: path,
  name: path.split('/').last,
  type: type,
  size: 10,
  lastModified: DateTime.utc(2026),
  tagIds: const <String>[],
  directoryId: 'root',
);

LibraryCatalogAsset _catalogAsset({
  required String mediaId,
  required String path,
  required String revision,
  required String bookmarkData,
}) => LibraryCatalogAsset(
  mediaId: mediaId,
  path: path,
  name: path.split('/').last,
  revision: revision,
  type: MediaType.image,
  size: 10,
  lastModified: DateTime.utc(2026),
  bookmarkData: bookmarkData,
);

final class _Catalog extends Fake implements LibraryMediaCatalog {
  final List<int> batchSizes = <int>[];
  final List<String> profiles = <String>[];
  final Map<String, String> canonicalPaths = <String, String>{};
  @override
  int generation = 0;
  int? mutateAfterBatch;

  @override
  Future<Map<String, LibraryCatalogAsset>> resolvePaths({
    required String profileId,
    required Iterable<String> paths,
    List<String> rootDirectoryIds = const <String>[],
  }) async {
    final batch = paths.toList(growable: false);
    batchSizes.add(batch.length);
    profiles.add(profileId);
    if (mutateAfterBatch == batchSizes.length) {
      generation += 1;
    }
    return <String, LibraryCatalogAsset>{
      for (final path in batch)
        if (path.startsWith('/library/'))
          path: LibraryCatalogAsset(
            name: (canonicalPaths[path] ?? path).split('/').last,
            mediaId: canonicalPaths[path] ?? path,
            path: canonicalPaths[path] ?? path,
            revision: 'revision',
            type: (canonicalPaths[path] ?? path).endsWith('.mp4')
                ? MediaType.video
                : MediaType.image,
            size: 10,
            lastModified: DateTime.utc(2026),
          ),
    };
  }
}

final class _CurrentAssetCatalog extends Fake implements LibraryMediaCatalog {
  _CurrentAssetCatalog(this.assets);

  final Map<String, LibraryCatalogAsset> assets;
  final List<int> batchSizes = <int>[];
  @override
  int generation = 0;

  @override
  Future<Map<String, LibraryCatalogAsset>> resolveMediaIds({
    required String profileId,
    required Iterable<String> mediaIds,
    List<String> rootDirectoryIds = const <String>[],
  }) async {
    final ids = mediaIds.toList(growable: false);
    batchSizes.add(ids.length);
    return <String, LibraryCatalogAsset>{
      for (final id in ids)
        if (assets[id] case final asset?) id: asset,
    };
  }
}
