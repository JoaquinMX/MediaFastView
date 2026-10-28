import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/features/collections/domain/analysis/collection_analysis_coordinator.dart';
import 'package:media_fast_view/features/collections/domain/analysis/subject_evidence.dart';
import 'package:media_fast_view/features/collections/domain/analysis/subject_suggestion_engine.dart';
import 'package:media_fast_view/features/collections/domain/catalog/library_media_catalog.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_entity.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_types.dart';
import 'package:media_fast_view/features/collections/application/collection_analysis_lifecycle.dart';
import 'package:media_fast_view/features/collections/presentation/widgets/subject_collection_review_panel.dart';
import 'package:media_fast_view/features/collections/presentation/widgets/subject_suggestion_generation.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';
import 'package:media_fast_view/features/thumbnails/domain/thumbnail_result.dart';
import 'package:media_fast_view/features/thumbnails/presentation/thumbnail_providers.dart';
import 'package:media_fast_view/shared/providers/collection_analysis_providers.dart';
import 'package:media_fast_view/shared/providers/collection_lifecycle_providers.dart';
import 'package:media_fast_view/shared/providers/collections_providers.dart';

void main() {
  testWidgets(
    'subject review separates confidence and confirms only selected',
    (tester) async {
      tester.view.physicalSize = const Size(320, 760);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final engine = _SubjectEngine();
      final generations = StreamController<int>();
      addTearDown(generations.close);
      generations.add(0);
      await tester.pumpWidget(
        ProviderScope(
          overrides: <Override>[
            subjectSuggestionEngineProvider.overrideWithValue(engine),
            collectionAnalysisCoordinatorProvider.overrideWithValue(
              _Coordinator(),
            ),
            libraryMediaCatalogProvider.overrideWithValue(_Catalog()),
            collectionLifecycleStatusProvider.overrideWith(
              (ref) => Stream<CollectionLifecycleState>.value(
                const CollectionLifecycleState(
                  profileId: 'profile-1',
                  ready: true,
                ),
              ),
            ),
            subjectSuggestionGenerationProvider(
              'profile-1',
            ).overrideWith((ref) => generations.stream),
            thumbnailProvider.overrideWith(
              (ref, request) async => ThumbnailResult(
                payload: MemoryThumbnailPayload(Uint8List.fromList(_pixel)),
                isCacheHit: true,
              ),
            ),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: SubjectCollectionReviewPanel(
                profileId: 'profile-1',
                collection: _subjectCollection(),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Strong matches'), findsOneWidget);
      expect(find.text('Possible matches · verify carefully'), findsOneWidget);
      expect(engine.confirmedAssetIds, isEmpty);

      generations.add(1);
      await tester.pumpAndSettle();
      final arrivalsButton = tester.widget<OutlinedButton>(
        find.byKey(const Key('subject-new-candidates')),
      );
      expect(arrivalsButton.onPressed, isNotNull);
      expect(engine.pageCalls, 1);
      await tester.tap(find.byKey(const Key('subject-new-candidates')));
      await tester.pumpAndSettle();
      expect(engine.pageCalls, 2);

      await tester.tap(
        find.byKey(const ValueKey<String>('subject-asset-strong')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('subject-confirm-selected')));
      await tester.pumpAndSettle();

      expect(engine.confirmedAssetIds, <String>['asset-strong']);
      expect(tester.takeException(), isNull);
    },
  );
}

const List<int> _pixel = <int>[
  0x89,
  0x50,
  0x4e,
  0x47,
  0x0d,
  0x0a,
  0x1a,
  0x0a,
  0x00,
  0x00,
  0x00,
  0x0d,
  0x49,
  0x48,
  0x44,
  0x52,
  0x00,
  0x00,
  0x00,
  0x01,
  0x00,
  0x00,
  0x00,
  0x01,
  0x08,
  0x06,
  0x00,
  0x00,
  0x00,
  0x1f,
  0x15,
  0xc4,
  0x89,
  0x00,
  0x00,
  0x00,
  0x0b,
  0x49,
  0x44,
  0x41,
  0x54,
  0x78,
  0x9c,
  0x63,
  0x00,
  0x02,
  0x00,
  0x00,
  0x05,
  0x00,
  0x01,
  0xa5,
  0xf6,
  0x45,
  0x40,
  0x00,
  0x00,
  0x00,
  0x00,
  0x49,
  0x45,
  0x4e,
  0x44,
  0xae,
  0x42,
  0x60,
  0x82,
];

CollectionEntity _subjectCollection() => CollectionEntity(
  id: 'subject-1',
  profileId: 'profile-1',
  kind: CollectionKind.subject,
  name: 'Mountains',
  subjectRule: const SubjectCollectionRule(visionLabel: 'mountain'),
  createdAt: DateTime.utc(2026),
  updatedAt: DateTime.utc(2026),
);

final class _Coordinator extends Fake implements CollectionAnalysisCoordinator {
  @override
  Future<CollectionAnalysisSelection?> getSelection({
    required String profileId,
  }) async => const CollectionAnalysisSelection(
    subjectsEnabled: true,
    rootDirectoryIds: <String>[],
  );
}

final class _Catalog extends Fake implements LibraryMediaCatalog {
  final LibraryCatalogAsset _asset = LibraryCatalogAsset(
    mediaId: 'media-strong',
    path: '/visible/mountain.jpg',
    name: 'mountain.jpg',
    revision: 'revision-1',
    type: MediaType.image,
    size: 100,
    lastModified: DateTime.utc(2026),
    bookmarkData: 'current-profile-bookmark',
  );

  @override
  int get generation => 0;

  @override
  Future<Map<String, LibraryCatalogAsset>> resolvePaths({
    required String profileId,
    required Iterable<String> paths,
    List<String> rootDirectoryIds = const <String>[],
  }) async => <String, LibraryCatalogAsset>{
    if (paths.contains(_asset.path)) _asset.path: _asset,
  };
}

final class _SubjectEngine extends Fake implements SubjectSuggestionEngine {
  final List<String> confirmedAssetIds = <String>[];
  int pageCalls = 0;

  @override
  Future<SubjectCollectionCandidatePage> pageCollectionCandidates({
    required String profileId,
    required String collectionId,
    required String recipe,
    required List<String> rootDirectoryIds,
    String? afterAssetId,
    int limit = 50,
  }) async => SubjectCollectionCandidatePage(
    items: _buildPageItems(),
    nextCursor: null,
    hasMore: false,
  );

  List<SubjectCollectionCandidate> _buildPageItems() {
    pageCalls++;
    return <SubjectCollectionCandidate>[
      _candidate('asset-strong', SubjectCandidateStrength.strong, 0.84),
      _candidate('asset-possible', SubjectCandidateStrength.possible, 0.31),
    ];
  }

  @override
  Future<void> confirmSelectedCandidates({
    required String profileId,
    required String collectionId,
    required String recipe,
    required List<String> rootDirectoryIds,
    required List<SubjectCollectionCandidate> candidates,
  }) async {
    confirmedAssetIds.addAll(candidates.map((candidate) => candidate.assetId));
  }

  static SubjectCollectionCandidate _candidate(
    String assetId,
    SubjectCandidateStrength strength,
    double confidence,
  ) => SubjectCollectionCandidate(
    assetId: assetId,
    mediaId: 'media-strong',
    path: '/visible/mountain.jpg',
    revision: 'revision-1',
    type: MediaType.image,
    size: 100,
    lastModified: DateTime.utc(2026),
    directoryId: 'directory-1',
    bookmarkData: 'current-profile-bookmark',
    visionLabel: 'mountain',
    recipe: 'test-recipe',
    confidence: confidence,
    strength: strength,
    bestVideoTimestampMs: null,
  );
}
