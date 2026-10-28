import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/features/collections/domain/catalog/library_media_catalog.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_asset.dart';
import 'package:media_fast_view/features/collections/domain/repositories/collections_repository.dart';
import 'package:media_fast_view/features/collections/presentation/widgets/add_collection_members_dialog.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';
import 'package:media_fast_view/features/thumbnails/presentation/thumbnail_providers.dart';
import 'package:media_fast_view/shared/providers/settings_providers.dart';

void main() {
  testWidgets('both case-distinct indexed paths can be selected and added', (
    tester,
  ) async {
    final catalog = _Catalog(
      resolvedAssets: <String, LibraryCatalogAsset>{
        'upper': _asset(
          mediaId: 'upper',
          path: '/active/A.jpg',
          name: 'A.jpg',
          bookmarkData: 'fresh-upper-bookmark',
        ),
        'lower': _asset(
          mediaId: 'lower',
          path: '/active/a.jpg',
          name: 'a.jpg',
          bookmarkData: 'fresh-lower-bookmark',
        ),
      },
    );
    final repository = _Repository();
    await tester.pumpWidget(
      ProviderScope(
        overrides: <Override>[
          thumbnailDiskCacheEnabledProvider.overrideWithValue(false),
          thumbnailProvider.overrideWith(
            (ref, request) async => throw StateError('thumbnail not needed'),
          ),
        ],
        child: MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: ElevatedButton(
                onPressed: () => showDialog<bool>(
                  context: context,
                  builder: (_) => AddCollectionMembersDialog(
                    profileId: 'profile-1',
                    collectionId: 'collection-1',
                    repository: repository,
                    catalog: catalog,
                  ),
                ),
                child: const Text('Open add dialog'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open add dialog'));
    await tester.pumpAndSettle();

    final upperKey = const ValueKey<String>('add-asset-/active/A.jpg');
    final lowerKey = const ValueKey<String>('add-asset-/active/a.jpg');
    expect(find.byKey(upperKey), findsOneWidget);
    expect(find.byKey(lowerKey), findsOneWidget);
    await tester.tap(find.byKey(upperKey));
    await tester.tap(find.byKey(lowerKey));
    await tester.pump();

    expect(find.text('2 selected'), findsOneWidget);
    await tester.tap(find.text('Add selected'));
    await tester.pumpAndSettle();

    expect(repository.addedAssets.map((asset) => asset.path).toSet(), <String>{
      '/active/A.jpg',
      '/active/a.jpg',
    });
    expect(
      repository.addedAssets.map((asset) => asset.bookmarkData).toSet(),
      <String>{'fresh-upper-bookmark', 'fresh-lower-bookmark'},
    );
    expect(catalog.resolvedBatches, <List<String>>[
      <String>['upper', 'lower'],
    ]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('pages stay bounded and previous reload retains selection', (
    tester,
  ) async {
    final catalog = _Catalog(
      assets: List<LibraryCatalogAsset>.generate(
        512,
        (index) => _asset(
          mediaId: 'media-$index',
          path: '/active/media-$index.jpg',
          name: 'media-$index.jpg',
        ),
      ),
    );
    await _pumpAddDialog(tester, catalog: catalog, repository: _Repository());

    final firstAssetKey = const ValueKey<String>(
      'add-asset-/active/media-0.jpg',
    );
    expect(find.byKey(firstAssetKey), findsOneWidget);
    await tester.tap(find.byKey(firstAssetKey));
    await tester.pump();

    for (var page = 0; page < 3; page++) {
      await tester.tap(find.byTooltip('Next page'));
      await tester.pumpAndSettle();
    }

    expect(find.text('Page 4'), findsOneWidget);
    expect(find.byKey(firstAssetKey), findsNothing);
    expect(find.text('1 selected'), findsOneWidget);
    expect(catalog.pageCursors, <int?>[null, 127, 255, 383]);

    for (var page = 0; page < 3; page++) {
      await tester.tap(find.byTooltip('Previous page'));
      await tester.pumpAndSettle();
    }

    expect(find.text('Page 1'), findsOneWidget);
    expect(find.byKey(firstAssetKey), findsOneWidget);
    expect(
      tester.widget<CheckboxListTile>(find.byKey(firstAssetKey)).value,
      isTrue,
    );
    expect(catalog.pageCursors, <int?>[null, 127, 255, 383, 255, 127, null]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('empty intermediate page can advance and return', (tester) async {
    final catalog = _Catalog(
      assets: List<LibraryCatalogAsset>.generate(
        384,
        (index) => _asset(
          mediaId: 'media-$index',
          path: '/active/media-$index.jpg',
          name: 'media-$index.jpg',
        ),
      ),
      emptyPageAfterCursor: 127,
    );
    await _pumpAddDialog(tester, catalog: catalog, repository: _Repository());

    await tester.tap(find.byTooltip('Next page'));
    await tester.pumpAndSettle();
    expect(find.text('Page 2'), findsOneWidget);
    expect(
      find.text('No files on this page. Try another page.'),
      findsOneWidget,
    );
    expect(find.byTooltip('Next page'), findsOneWidget);

    await tester.tap(find.byTooltip('Next page'));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('add-asset-/active/media-256.jpg')),
      findsOneWidget,
    );
    await tester.tap(find.byTooltip('Previous page'));
    await tester.pumpAndSettle();
    expect(find.text('Page 2'), findsOneWidget);
    expect(
      find.text('No files on this page. Try another page.'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('add dialog fits a 320 px viewport', (tester) async {
    tester.view.physicalSize = const Size(320, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await _pumpAddDialog(
      tester,
      catalog: _Catalog(),
      repository: _Repository(),
    );

    expect(find.byTooltip('Previous page'), findsOneWidget);
    expect(find.byTooltip('Next page'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('stale selected rows are rejected before collection write', (
    tester,
  ) async {
    final catalog = _Catalog(resolvedAssets: <String, LibraryCatalogAsset>{});
    final repository = _Repository();
    await _pumpAddDialog(tester, catalog: catalog, repository: repository);

    await tester.tap(
      find.byKey(const ValueKey<String>('add-asset-/active/A.jpg')),
    );
    await tester.pump();
    await tester.tap(find.text('Add selected'));
    await tester.pumpAndSettle();

    expect(repository.addedAssets, isEmpty);
    expect(repository.addCalls, 0);
    expect(find.textContaining('no longer visible'), findsOneWidget);
    expect(find.byTooltip('Reload library files'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('selected identity, path, and revision must still match', (
    tester,
  ) async {
    final staleRows = <LibraryCatalogAsset>[
      _asset(
        mediaId: 'upper',
        path: '/active/A.jpg',
        name: 'A.jpg',
        revision: 'changed-revision',
      ),
      _asset(mediaId: 'upper', path: '/active/moved.jpg', name: 'A.jpg'),
      _asset(mediaId: 'different-id', path: '/active/A.jpg', name: 'A.jpg'),
    ];

    for (final staleRow in staleRows) {
      final catalog = _Catalog(
        resolvedAssets: <String, LibraryCatalogAsset>{'upper': staleRow},
      );
      final repository = _Repository();
      await _pumpAddDialog(tester, catalog: catalog, repository: repository);
      await tester.tap(
        find.byKey(const ValueKey<String>('add-asset-/active/A.jpg')),
      );
      await tester.pump();
      await tester.tap(find.text('Add selected'));
      await tester.pumpAndSettle();

      expect(repository.addCalls, 0);
      expect(find.textContaining('selected file changed'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    }
  });

  testWidgets('catalog mutation during add preflight prevents the write', (
    tester,
  ) async {
    final resolveCompleter = Completer<Map<String, LibraryCatalogAsset>>();
    final catalog = _Catalog()..resolveCompleter = resolveCompleter;
    final repository = _Repository();
    await _pumpAddDialog(tester, catalog: catalog, repository: repository);

    await tester.tap(
      find.byKey(const ValueKey<String>('add-asset-/active/A.jpg')),
    );
    await tester.pump();
    await tester.tap(find.text('Add selected'));
    await tester.pump();
    catalog.currentGeneration = 1;
    resolveCompleter.complete(<String, LibraryCatalogAsset>{
      for (final asset in catalog.assets) asset.mediaId: asset,
    });
    await tester.pumpAndSettle();

    expect(repository.addCalls, 0);
    expect(find.textContaining('library changed'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

Future<void> _pumpAddDialog(
  WidgetTester tester, {
  required _Catalog catalog,
  required _Repository repository,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: <Override>[
        thumbnailDiskCacheEnabledProvider.overrideWithValue(false),
        thumbnailProvider.overrideWith(
          (ref, request) async => throw StateError('thumbnail not needed'),
        ),
      ],
      child: MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: ElevatedButton(
              onPressed: () => showDialog<bool>(
                context: context,
                builder: (_) => AddCollectionMembersDialog(
                  profileId: 'profile-1',
                  collectionId: 'collection-1',
                  repository: repository,
                  catalog: catalog,
                ),
              ),
              child: const Text('Open add dialog'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open add dialog'));
  await tester.pumpAndSettle();
}

final class _Catalog extends Fake implements LibraryMediaCatalog {
  _Catalog({
    List<LibraryCatalogAsset>? assets,
    this.resolvedAssets,
    this.emptyPageAfterCursor,
  }) : assets =
           assets ??
           <LibraryCatalogAsset>[
             _asset(mediaId: 'upper', path: '/active/A.jpg', name: 'A.jpg'),
             _asset(mediaId: 'lower', path: '/active/a.jpg', name: 'a.jpg'),
           ];

  final List<LibraryCatalogAsset> assets;
  final Map<String, LibraryCatalogAsset>? resolvedAssets;
  final int? emptyPageAfterCursor;
  final List<int?> pageCursors = <int?>[];
  final List<List<String>> resolvedBatches = <List<String>>[];
  Completer<Map<String, LibraryCatalogAsset>>? resolveCompleter;
  int currentGeneration = 0;

  @override
  int get generation => currentGeneration;

  @override
  Future<LibraryMediaPage> pageVisibleMedia({
    required String profileId,
    List<String> rootDirectoryIds = const <String>[],
    LibraryCatalogCursor? after,
    int limit = 256,
  }) async {
    pageCursors.add(after?.isarId);
    if (emptyPageAfterCursor != null && after?.isarId == emptyPageAfterCursor) {
      final end = (after!.isarId + limit + 1).clamp(0, assets.length).toInt();
      return LibraryMediaPage(
        assets: const <LibraryCatalogAsset>[],
        nextCursor: LibraryCatalogCursor(end - 1),
        hasMore: end < assets.length,
        generation: currentGeneration,
      );
    }
    final start = (after?.isarId ?? -1) + 1;
    final end = (start + limit).clamp(0, assets.length).toInt();
    final pageAssets = assets.sublist(start, end);
    final hasMore = end < assets.length;
    return LibraryMediaPage(
      assets: pageAssets,
      nextCursor: hasMore ? LibraryCatalogCursor(end - 1) : null,
      hasMore: hasMore,
      generation: currentGeneration,
    );
  }

  @override
  Future<Map<String, LibraryCatalogAsset>> resolveMediaIds({
    required String profileId,
    required Iterable<String> mediaIds,
    List<String> rootDirectoryIds = const <String>[],
  }) async {
    final ids = mediaIds.toList(growable: false);
    resolvedBatches.add(ids);
    final completer = resolveCompleter;
    if (completer != null) {
      return completer.future;
    }
    final source =
        resolvedAssets ??
        <String, LibraryCatalogAsset>{
          for (final asset in assets) asset.mediaId: asset,
        };
    return <String, LibraryCatalogAsset>{
      for (final id in ids)
        if (source[id] case final asset?) id: asset,
    };
  }

  @override
  Future<Map<String, LibraryCatalogAsset>> resolvePaths({
    required String profileId,
    required Iterable<String> paths,
    List<String> rootDirectoryIds = const <String>[],
  }) async => const <String, LibraryCatalogAsset>{};
}

final class _Repository extends Fake implements CollectionsRepository {
  List<CollectionAsset> addedAssets = <CollectionAsset>[];
  int addCalls = 0;
  final List<int> savedPageSizes = <int>[];

  @override
  Future<void> addExplicitMembers({
    required String profileId,
    required String collectionId,
    required List<CollectionAsset> assets,
    required String provenance,
  }) async {
    addCalls += 1;
    addedAssets = assets;
  }

  @override
  Future<void> addExplicitMemberPages({
    required String profileId,
    required String collectionId,
    required Stream<ManualCollectionSavePage> pages,
    required int expectedAssetCount,
    required String provenance,
    required bool Function() isSnapshotCurrent,
  }) async {
    final stagedAssets = <CollectionAsset>[];
    await for (final page in pages) {
      savedPageSizes.add(page.assets.length);
      stagedAssets.addAll(page.assets);
      if (!isSnapshotCurrent()) {
        throw StateError('The library changed after this selection was shown.');
      }
    }
    if (stagedAssets.length != expectedAssetCount) {
      throw StateError(
        'The selection page source yielded an unexpected count.',
      );
    }
    if (!isSnapshotCurrent()) {
      throw StateError('The library changed after this selection was shown.');
    }
    addCalls += 1;
    addedAssets = stagedAssets;
  }
}

LibraryCatalogAsset _asset({
  required String mediaId,
  required String path,
  required String name,
  String? revision,
  String? bookmarkData,
}) => LibraryCatalogAsset(
  mediaId: mediaId,
  path: path,
  name: name,
  revision: revision ?? 'revision-$mediaId',
  type: MediaType.image,
  size: 1024,
  lastModified: DateTime.utc(2026),
  directoryId: 'active-root',
  bookmarkData: bookmarkData ?? 'profile-bookmark',
);
