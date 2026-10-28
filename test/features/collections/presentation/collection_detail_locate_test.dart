import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/features/collections/domain/catalog/library_media_catalog.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_asset.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_entity.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_types.dart';
import 'package:media_fast_view/features/collections/domain/repositories/collections_repository.dart';
import 'package:media_fast_view/features/collections/presentation/screens/collection_detail_screen.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';
import 'package:media_fast_view/shared/providers/active_profile_provider.dart';
import 'package:media_fast_view/shared/providers/collections_providers.dart';

void main() {
  testWidgets('profile change during candidate preflight prevents locating', (
    tester,
  ) async {
    final resolveCompleter = Completer<Map<String, LibraryCatalogAsset>>();
    final catalog = _Catalog()..resolveCompleter = resolveCompleter;
    final repository = _Repository();
    await _pumpDetail(tester, catalog: catalog, repository: repository);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(CollectionDetailScreen)),
    );

    await _openAndSelectCandidate(tester);
    container.read(activeProfileIdProvider.notifier).state = 'profile-2';
    resolveCompleter.complete(<String, LibraryCatalogAsset>{
      _candidate.mediaId: _candidate,
    });
    await tester.pumpAndSettle();

    expect(repository.locateCalls, 0);
    expect(find.textContaining('profile or library changed'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'catalog generation change during candidate check prevents locate',
    (tester) async {
      final resolveCompleter = Completer<Map<String, LibraryCatalogAsset>>();
      final catalog = _Catalog()..resolveCompleter = resolveCompleter;
      final repository = _Repository();
      await _pumpDetail(tester, catalog: catalog, repository: repository);

      await _openAndSelectCandidate(tester);
      catalog.currentGeneration = 1;
      resolveCompleter.complete(<String, LibraryCatalogAsset>{
        _candidate.mediaId: _candidate,
      });
      await tester.pumpAndSettle();

      expect(repository.locateCalls, 0);
      expect(find.textContaining('profile or library changed'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('changed candidate revision is rejected before locating', (
    tester,
  ) async {
    final catalog = _Catalog(
      resolvedAsset: _asset(
        mediaId: _candidate.mediaId,
        path: _candidate.path,
        revision: 'new-revision',
      ),
    );
    final repository = _Repository();
    await _pumpDetail(tester, catalog: catalog, repository: repository);

    await _openAndSelectCandidate(tester);
    await tester.pumpAndSettle();

    expect(repository.locateCalls, 0);
    expect(
      find.textContaining('changed or is no longer visible'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('missing, moved, and reidentified candidates are rejected', (
    tester,
  ) async {
    final staleCatalogs = <_Catalog>[
      _Catalog(candidateVisible: false),
      _Catalog(
        resolvedAsset: _asset(
          mediaId: _candidate.mediaId,
          path: '/active/moved.jpg',
          revision: _candidate.revision,
        ),
      ),
      _Catalog(
        resolvedAsset: _asset(
          mediaId: 'replacement-media',
          path: _candidate.path,
          revision: _candidate.revision,
        ),
      ),
    ];

    for (final catalog in staleCatalogs) {
      final repository = _Repository();
      await _pumpDetail(tester, catalog: catalog, repository: repository);
      await _openAndSelectCandidate(tester);
      await tester.pumpAndSettle();

      expect(repository.locateCalls, 0);
      expect(find.byType(SnackBar), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    }
  });
}

Future<void> _pumpDetail(
  WidgetTester tester, {
  required _Catalog catalog,
  required _Repository repository,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: <Override>[
        activeProfileIdProvider.overrideWith(
          () => ActiveProfileIdNotifier('profile-1'),
        ),
        collectionsRepositoryProvider.overrideWithValue(repository),
        libraryMediaCatalogProvider.overrideWithValue(catalog),
      ],
      child: const MaterialApp(
        home: CollectionDetailScreen(collectionId: 'collection-1'),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _openAndSelectCandidate(WidgetTester tester) async {
  await tester.tap(find.byTooltip('Member actions'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Locate indexed file…'));
  await tester.pumpAndSettle();
  await tester.tap(
    find.byKey(ValueKey<String>('locate-${_candidate.mediaId}')),
  );
  await tester.pump();
}

final class _Catalog extends Fake implements LibraryMediaCatalog {
  _Catalog({this.resolvedAsset, this.candidateVisible = true});

  final LibraryCatalogAsset? resolvedAsset;
  final bool candidateVisible;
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
  }) async => LibraryMediaPage(
    assets: <LibraryCatalogAsset>[_candidate],
    nextCursor: null,
    hasMore: false,
    generation: currentGeneration,
  );

  @override
  Future<Map<String, LibraryCatalogAsset>> resolveMediaIds({
    required String profileId,
    required Iterable<String> mediaIds,
    List<String> rootDirectoryIds = const <String>[],
  }) async {
    final completer = resolveCompleter;
    if (completer != null) {
      return completer.future;
    }
    if (!candidateVisible) {
      return const <String, LibraryCatalogAsset>{};
    }
    final current = resolvedAsset ?? _candidate;
    return <String, LibraryCatalogAsset>{
      if (mediaIds.contains(current.mediaId)) current.mediaId: current,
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
  int locateCalls = 0;

  @override
  Future<CollectionEntity?> getCollection({
    required String profileId,
    required String collectionId,
  }) async => CollectionEntity(
    id: collectionId,
    profileId: profileId,
    kind: CollectionKind.manual,
    name: 'Trip',
    createdAt: DateTime.utc(2026),
    updatedAt: DateTime.utc(2026),
  );

  @override
  Future<CollectionMemberPage> getMembers({
    required String profileId,
    required String collectionId,
    String? afterAssetId,
    int limit = 100,
  }) async => CollectionMemberPage(
    members: <CollectionMember>[_unavailableMember(profileId)],
    nextCursor: null,
    hasMore: false,
    totalCount: 1,
    availableCount: 0,
  );

  @override
  Future<String> locateAsset({
    required String profileId,
    required String assetId,
    required CollectionAsset currentAsset,
  }) async {
    locateCalls += 1;
    return assetId;
  }
}

CollectionMember _unavailableMember(String profileId) => CollectionMember(
  asset: CollectionAssetRef(
    assetId: 'member-asset',
    profileId: profileId,
    mediaId: 'missing-media',
    path: '/missing/photo.jpg',
    name: 'photo.jpg',
    revision: 'old-revision',
    type: MediaType.image,
    size: 1024,
    lastModified: DateTime.utc(2026),
    directoryId: 'old-root',
    availability: CollectionAssetAvailability.accessDenied,
    lastObservedAt: DateTime.utc(2026),
  ),
  contributions: const <CollectionMembershipContribution>[],
);

final LibraryCatalogAsset _candidate = _asset(
  mediaId: 'current-media',
  path: '/active/current.jpg',
  revision: 'current-revision',
);

LibraryCatalogAsset _asset({
  required String mediaId,
  required String path,
  required String revision,
}) => LibraryCatalogAsset(
  mediaId: mediaId,
  path: path,
  name: 'current.jpg',
  revision: revision,
  type: MediaType.image,
  size: 1024,
  lastModified: DateTime.utc(2026),
  directoryId: 'active-root',
  bookmarkData: 'current-bookmark',
);
