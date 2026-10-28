import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/features/collections/domain/catalog/library_media_catalog.dart';
import 'package:media_fast_view/features/collections/presentation/widgets/locate_collection_member_dialog.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';

void main() {
  testWidgets('locate dialog selects from the active profile catalog page', (
    tester,
  ) async {
    final catalog = _Catalog();
    LibraryCatalogAsset? selected;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: ElevatedButton(
              onPressed: () async {
                selected = await showDialog<LibraryCatalogAsset>(
                  context: context,
                  builder: (_) => LocateCollectionMemberDialog(
                    profileId: 'profile-1',
                    catalog: catalog,
                  ),
                );
              },
              child: const Text('Open locator'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open locator'));
    await tester.pumpAndSettle();

    expect(
      find.text(
        'Choose a currently indexed file visible in this profile. No external path will be saved.',
      ),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('locate-visible-media')),
      findsOneWidget,
    );
    expect(find.text('/active/profile/photo.jpg'), findsOneWidget);

    await tester.tap(
      find.byKey(const ValueKey<String>('locate-visible-media')),
    );
    await tester.pumpAndSettle();

    expect(selected?.mediaId, 'visible-media');
    expect(catalog.lastProfileId, 'profile-1');
    expect(tester.takeException(), isNull);
  });

  testWidgets('locator discards a page after catalog generation changes', (
    tester,
  ) async {
    final catalog = _Catalog(
      assets: List<LibraryCatalogAsset>.generate(
        130,
        (index) => _asset(
          mediaId: 'media-$index',
          path: '/active/media-$index.jpg',
          name: 'media-$index.jpg',
        ),
      ),
    )..pageGeneration = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () => showDialog<LibraryCatalogAsset>(
                context: context,
                builder: (_) => LocateCollectionMemberDialog(
                  profileId: 'profile-1',
                  catalog: catalog,
                ),
              ),
              child: const Text('Open locator'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open locator'));
    await tester.pumpAndSettle();
    catalog.currentGeneration = 1;
    await tester.tap(find.byTooltip('Next page'));
    await tester.pumpAndSettle();

    expect(find.textContaining('The library changed'), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('locate-visible-media')),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('locator keeps one page and reloads previous pages', (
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
    await _pumpLocator(tester, catalog);

    final firstAssetKey = const ValueKey<String>('locate-media-0');
    expect(find.byKey(firstAssetKey), findsOneWidget);
    for (var page = 0; page < 3; page++) {
      await tester.tap(find.byTooltip('Next page'));
      await tester.pumpAndSettle();
    }
    expect(find.text('Page 4'), findsOneWidget);
    expect(find.byKey(firstAssetKey), findsNothing);
    expect(catalog.pageCursors, <int?>[null, 127, 255, 383]);

    for (var page = 0; page < 3; page++) {
      await tester.tap(find.byTooltip('Previous page'));
      await tester.pumpAndSettle();
    }
    expect(find.text('Page 1'), findsOneWidget);
    expect(find.byKey(firstAssetKey), findsOneWidget);
    expect(catalog.pageCursors, <int?>[null, 127, 255, 383, 255, 127, null]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('locator advances across an empty intermediate page', (
    tester,
  ) async {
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
    await _pumpLocator(tester, catalog);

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
      find.byKey(const ValueKey<String>('locate-media-256')),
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

  testWidgets('locator dialog fits a 320 px viewport', (tester) async {
    tester.view.physicalSize = const Size(320, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await _pumpLocator(tester, _Catalog());

    expect(find.byTooltip('Previous page'), findsOneWidget);
    expect(find.byTooltip('Next page'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('locator keeps case-distinct indexed paths visible', (
    tester,
  ) async {
    final catalog = _Catalog(
      assets: <LibraryCatalogAsset>[
        _asset(mediaId: 'upper', path: '/active/A.jpg', name: 'A.jpg'),
        _asset(mediaId: 'lower', path: '/active/a.jpg', name: 'a.jpg'),
      ],
    );
    LibraryCatalogAsset? selected;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: ElevatedButton(
              onPressed: () async {
                selected = await showDialog<LibraryCatalogAsset>(
                  context: context,
                  builder: (_) => LocateCollectionMemberDialog(
                    profileId: 'profile-1',
                    catalog: catalog,
                  ),
                );
              },
              child: const Text('Open locator'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open locator'));
    await tester.pumpAndSettle();

    expect(find.text('/active/A.jpg'), findsOneWidget);
    expect(find.text('/active/a.jpg'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey<String>('locate-lower')));
    await tester.pumpAndSettle();

    expect(selected?.path, '/active/a.jpg');
    expect(tester.takeException(), isNull);
  });
}

Future<void> _pumpLocator(WidgetTester tester, _Catalog catalog) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: ElevatedButton(
            onPressed: () => showDialog<LibraryCatalogAsset>(
              context: context,
              builder: (_) => LocateCollectionMemberDialog(
                profileId: 'profile-1',
                catalog: catalog,
              ),
            ),
            child: const Text('Open locator'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open locator'));
  await tester.pumpAndSettle();
}

final class _Catalog extends Fake implements LibraryMediaCatalog {
  _Catalog({List<LibraryCatalogAsset>? assets, this.emptyPageAfterCursor})
    : assets = assets ?? <LibraryCatalogAsset>[_visibleAsset];

  final List<LibraryCatalogAsset> assets;
  final int? emptyPageAfterCursor;
  int pageGeneration = 0;
  int currentGeneration = 0;
  String? lastProfileId;
  final List<int?> pageCursors = <int?>[];

  @override
  int get generation => currentGeneration;

  @override
  Future<LibraryMediaPage> pageVisibleMedia({
    required String profileId,
    List<String> rootDirectoryIds = const <String>[],
    LibraryCatalogCursor? after,
    int limit = 256,
  }) async {
    lastProfileId = profileId;
    pageCursors.add(after?.isarId);
    if (emptyPageAfterCursor != null && after?.isarId == emptyPageAfterCursor) {
      final end = (after!.isarId + limit + 1).clamp(0, assets.length).toInt();
      return LibraryMediaPage(
        assets: const <LibraryCatalogAsset>[],
        nextCursor: LibraryCatalogCursor(end - 1),
        hasMore: end < assets.length,
        generation: pageGeneration,
      );
    }
    final start = (after?.isarId ?? -1) + 1;
    final end = (start + limit).clamp(0, assets.length).toInt();
    final hasMore = end < assets.length;
    return LibraryMediaPage(
      assets: assets.sublist(start, end),
      nextCursor: hasMore ? LibraryCatalogCursor(end - 1) : null,
      hasMore: hasMore,
      generation: pageGeneration,
    );
  }

  @override
  Future<Map<String, LibraryCatalogAsset>> resolveMediaIds({
    required String profileId,
    required Iterable<String> mediaIds,
    List<String> rootDirectoryIds = const <String>[],
  }) async => <String, LibraryCatalogAsset>{
    for (final asset in assets)
      if (mediaIds.contains(asset.mediaId)) asset.mediaId: asset,
  };

  @override
  Future<Map<String, LibraryCatalogAsset>> resolvePaths({
    required String profileId,
    required Iterable<String> paths,
    List<String> rootDirectoryIds = const <String>[],
  }) async => <String, LibraryCatalogAsset>{
    for (final asset in assets)
      if (paths.contains(asset.path)) asset.path: asset,
  };

  static final LibraryCatalogAsset _visibleAsset = LibraryCatalogAsset(
    mediaId: 'visible-media',
    path: '/active/profile/photo.jpg',
    name: 'photo.jpg',
    revision: 'revision-1',
    type: MediaType.image,
    size: 1024,
    lastModified: DateTime.utc(2026),
    directoryId: 'active-root',
    bookmarkData: 'active-profile-bookmark',
  );
}

LibraryCatalogAsset _asset({
  required String mediaId,
  required String path,
  required String name,
}) => LibraryCatalogAsset(
  mediaId: mediaId,
  path: path,
  name: name,
  revision: 'revision-$mediaId',
  type: MediaType.image,
  size: 1024,
  lastModified: DateTime.utc(2026),
  directoryId: 'active-root',
);
