import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/features/collections/domain/analysis/collection_analysis_coordinator.dart';
import 'package:media_fast_view/features/collections/domain/catalog/library_media_catalog.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_asset.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_entity.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_types.dart';
import 'package:media_fast_view/features/collections/domain/repositories/collections_repository.dart';
import 'package:media_fast_view/features/collections/presentation/screens/collection_detail_screen.dart';
import 'package:media_fast_view/features/collections/presentation/screens/collections_screen.dart';
import 'package:media_fast_view/features/collections/presentation/widgets/subject_suggestion_generation.dart';
import 'package:media_fast_view/shared/providers/active_profile_provider.dart';
import 'package:media_fast_view/shared/providers/collection_analysis_providers.dart';
import 'package:media_fast_view/shared/providers/collection_lifecycle_providers.dart';
import 'package:media_fast_view/shared/providers/collections_providers.dart';
import 'package:media_fast_view/features/collections/application/collection_analysis_lifecycle.dart';

void main() {
  testWidgets('create dialog keeps its controller alive through dismissal', (
    tester,
  ) async {
    final repository = _NameRepository();
    await tester.pumpWidget(
      _providerApp(repository: repository, child: const CollectionsScreen()),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Create collection'));
    await tester.pumpAndSettle();
    const name =
        'A long collection title for testing reverse-animation '
        'controller lifetime safely';
    await tester.enterText(find.byType(TextField).last, name);
    await tester.tap(find.text('Create').last);
    await tester.pump();

    expect(tester.takeException(), isNull);
    await tester.pumpAndSettle();

    expect(repository.createdName, name);
    expect(find.text(name), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('rename dialog keeps its controller alive through dismissal', (
    tester,
  ) async {
    final repository = _NameRepository()..collection = _initialCollection;
    await tester.pumpWidget(
      _providerApp(
        repository: repository,
        child: const CollectionDetailScreen(collectionId: 'collection-1'),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Collection options'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Rename collection'));
    await tester.pumpAndSettle();
    const name =
        'A renamed collection title long enough to test controller '
        'lifetime through route dismissal';
    await tester.enterText(find.byType(TextField).last, name);
    await tester.tap(find.text('Save').last);
    await tester.pump();

    expect(tester.takeException(), isNull);
    await tester.pumpAndSettle();

    expect(repository.renamedName, name);
    expect(find.text(name), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

Widget _providerApp({
  required _NameRepository repository,
  required Widget child,
}) => ProviderScope(
  overrides: <Override>[
    activeProfileIdProvider.overrideWith(
      () => ActiveProfileIdNotifier('profile-1'),
    ),
    collectionsRepositoryProvider.overrideWithValue(repository),
    libraryMediaCatalogProvider.overrideWithValue(_Catalog()),
    collectionLifecycleStatusProvider.overrideWith(
      (ref) => Stream<CollectionLifecycleState>.value(
        const CollectionLifecycleState(profileId: 'profile-1', ready: true),
      ),
    ),
    collectionAnalysisProgressProvider.overrideWith(
      (ref) => Stream<CollectionAnalysisProgress>.value(
        const CollectionAnalysisProgress(
          profileId: 'profile-1',
          jobs: <CollectionAnalysisJobProgress>[],
        ),
      ),
    ),
    subjectSuggestionGenerationProvider(
      'profile-1',
    ).overrideWith((ref) => Stream<int>.value(0)),
  ],
  child: MaterialApp(home: child),
);

final class _NameRepository extends Fake implements CollectionsRepository {
  CollectionEntity? collection;
  String? createdName;
  String? renamedName;

  @override
  Future<CollectionSummaryPage> pageCollections({
    required String profileId,
    String? afterCollectionId,
    CollectionKind? kind,
    String? nameQuery,
    int limit = 100,
  }) async {
    final current = collection;
    return CollectionSummaryPage(
      collections: current == null
          ? const <CollectionSummary>[]
          : <CollectionSummary>[
              CollectionSummary(
                collection: current,
                memberCount: 0,
                availableCount: 0,
              ),
            ],
      nextCursor: null,
      hasMore: false,
    );
  }

  @override
  Future<CollectionEntity> createCollection({
    required String profileId,
    required String name,
    required CollectionKind kind,
    SubjectCollectionRule? subjectRule,
    String? subjectRecipe,
    String? subjectRootScopeKey,
  }) async {
    createdName = name;
    collection = CollectionEntity(
      id: 'collection-1',
      profileId: profileId,
      kind: kind,
      name: name,
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
      subjectRule: subjectRule,
    );
    return collection!;
  }

  @override
  Future<CollectionEntity?> getCollection({
    required String profileId,
    required String collectionId,
  }) async => collection;

  @override
  Future<CollectionMemberPage> getMembers({
    required String profileId,
    required String collectionId,
    String? afterAssetId,
    int limit = 100,
  }) async => const CollectionMemberPage(
    members: <CollectionMember>[],
    nextCursor: null,
    hasMore: false,
    totalCount: 0,
    availableCount: 0,
  );

  @override
  Future<void> renameCollection({
    required String profileId,
    required String collectionId,
    required String name,
  }) async {
    renamedName = name;
    final previous = collection ?? _initialCollection;
    collection = CollectionEntity(
      id: previous.id,
      profileId: previous.profileId,
      kind: previous.kind,
      name: name,
      createdAt: previous.createdAt,
      updatedAt: DateTime.utc(2026, 2),
      coverAssetId: previous.coverAssetId,
      subjectRule: previous.subjectRule,
    );
  }
}

final class _Catalog extends Fake implements LibraryMediaCatalog {
  @override
  int get generation => 0;
}

final CollectionEntity _initialCollection = CollectionEntity(
  id: 'collection-1',
  profileId: 'profile-1',
  kind: CollectionKind.manual,
  name: 'Original name',
  createdAt: DateTime.utc(2026),
  updatedAt: DateTime.utc(2026),
);
