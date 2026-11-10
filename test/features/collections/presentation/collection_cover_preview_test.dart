import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/features/collections/domain/analysis/people_grouping_service.dart';
import 'package:media_fast_view/features/collections/domain/catalog/library_media_catalog.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_analysis_records.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_asset.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_entity.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_types.dart';
import 'package:media_fast_view/features/collections/domain/repositories/collections_repository.dart';
import 'package:media_fast_view/features/collections/presentation/collection_summary_comparison.dart';
import 'package:media_fast_view/features/collections/presentation/widgets/collection_summary_card.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';
import 'package:media_fast_view/features/thumbnails/presentation/media_thumbnail.dart';
import 'package:media_fast_view/features/thumbnails/presentation/thumbnail_providers.dart';
import 'package:media_fast_view/shared/providers/collection_analysis_providers.dart';
import 'package:media_fast_view/shared/providers/collections_providers.dart';
import 'package:media_fast_view/shared/providers/settings_providers.dart';

void main() {
  testWidgets('person collection card crops its current assigned cover face', (
    tester,
  ) async {
    final catalog = _Catalog();
    final grouping = _Grouping(_face());
    await _pumpCoverCard(
      tester,
      catalog: catalog,
      grouping: grouping,
      assignment: FaceAssignment(
        anchorId: 'anchor-1',
        profileId: 'profile-1',
        personCollectionId: 'person-1',
        assignedAt: DateTime.utc(2026),
      ),
    );

    expect(find.byKey(const Key('collection-face-cover-crop')), findsOneWidget);
    expect(find.byKey(const Key('collection-cover-media')), findsOneWidget);
    final media = tester.widget<MediaThumbnail>(
      find.byKey(const Key('collection-cover-media')),
    );
    expect(media.fit, BoxFit.fill);
    expect(media.media.path, '/profile-1/family-photo.jpg');
    expect(media.bookmarkData, 'fresh-profile-bookmark');
    expect(catalog.lastProfileId, 'profile-1');
    expect(grouping.faceDetailsCalls, 1);
    expect(grouping.lastProfileId, 'profile-1');
    expect(grouping.lastAnchorId, 'anchor-1');
    expect(grouping.lastRootDirectoryIds, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'changed or reassigned face falls back to the current full photo',
    (tester) async {
      for (final scenario
          in <
            ({
              String revision,
              String faceRevision,
              String assignedPerson,
              int expectedFaceDetailsCalls,
            })
          >[
            (
              revision: 'revision-2',
              faceRevision: 'revision-1',
              assignedPerson: 'person-1',
              expectedFaceDetailsCalls: 0,
            ),
            (
              revision: 'revision-1',
              faceRevision: 'revision-1',
              assignedPerson: 'person-2',
              expectedFaceDetailsCalls: 0,
            ),
            (
              revision: 'revision-1',
              faceRevision: 'revision-2',
              assignedPerson: 'person-1',
              expectedFaceDetailsCalls: 1,
            ),
          ]) {
        final catalog = _Catalog(revision: scenario.revision);
        final grouping = _Grouping(_face(revision: scenario.faceRevision));
        await _pumpCoverCard(
          tester,
          catalog: catalog,
          grouping: grouping,
          assignment: FaceAssignment(
            anchorId: 'anchor-1',
            profileId: 'profile-1',
            personCollectionId: scenario.assignedPerson,
            assignedAt: DateTime.utc(2026),
          ),
        );

        expect(
          find.byKey(const Key('collection-face-cover-crop')),
          findsNothing,
        );
        final media = tester.widget<MediaThumbnail>(
          find.byKey(const Key('collection-cover-media')),
        );
        expect(media.fit, BoxFit.cover);
        expect(media.media.bookmarkData, 'fresh-profile-bookmark');
        expect(grouping.faceDetailsCalls, scenario.expectedFaceDetailsCalls);
        expect(tester.takeException(), isNull);
      }
    },
  );

  testWidgets('unavailable cover never loads its stored face anchor', (
    tester,
  ) async {
    final catalog = _Catalog(available: false);
    final grouping = _Grouping(_face());
    await _pumpCoverCard(
      tester,
      catalog: catalog,
      grouping: grouping,
      assignment: FaceAssignment(
        anchorId: 'anchor-1',
        profileId: 'profile-1',
        personCollectionId: 'person-1',
        assignedAt: DateTime.utc(2026),
      ),
    );

    expect(find.byKey(const Key('collection-face-cover-crop')), findsNothing);
    expect(find.byKey(const Key('collection-cover-media')), findsNothing);
    expect(find.byIcon(Icons.collections_bookmark_outlined), findsOneWidget);
    expect(grouping.faceDetailsCalls, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('changed cover asset resolves the new photo exactly once', (
    tester,
  ) async {
    final members = _CountingMembers();
    final catalog = _CountingCatalog();
    final grouping = _AnchorGrouping();
    final summary = ValueNotifier<CollectionSummary>(
      _personCover(assetId: 'asset-1', anchorId: 'anchor-1'),
    );
    addTearDown(summary.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: <Override>[
          collectionsRepositoryProvider.overrideWithValue(members),
          libraryMediaCatalogProvider.overrideWithValue(catalog),
          peopleOrganizationRepositoryProvider.overrideWithValue(
            _MappingPeople(),
          ),
          peopleGroupingServiceProvider.overrideWithValue(grouping),
          thumbnailDiskCacheEnabledProvider.overrideWithValue(false),
          thumbnailProvider.overrideWith(
            (ref, request) async => throw StateError('No decoder in test'),
          ),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 320,
                height: 246,
                child: ValueListenableBuilder<CollectionSummary>(
                  valueListenable: summary,
                  builder: (context, value, _) => CollectionSummaryCard(
                    profileId: 'profile-1',
                    summary: value,
                    onTap: () {},
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('collection-face-cover-crop')), findsOneWidget);
    expect(
      tester
          .widget<MediaThumbnail>(
            find.byKey(const Key('collection-cover-media')),
          )
          .media
          .path,
      '/profile-1/asset-1.jpg',
    );
    expect(members.memberCalls, 1);
    expect(grouping.faceDetailsCalls, 1);

    // An equivalent fresh object reuses the settled cover resolution.
    summary.value = _personCover(assetId: 'asset-1', anchorId: 'anchor-1');
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('collection-face-cover-crop')), findsOneWidget);
    expect(members.memberCalls, 1);
    expect(grouping.faceDetailsCalls, 1);

    // A changed cover asset resolves exactly once and is displayed.
    summary.value = _personCover(assetId: 'asset-2', anchorId: 'anchor-2');
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('collection-face-cover-crop')), findsOneWidget);
    expect(
      tester
          .widget<MediaThumbnail>(
            find.byKey(const Key('collection-cover-media')),
          )
          .media
          .path,
      '/profile-1/asset-2.jpg',
    );
    expect(members.memberCalls, 2);
    expect(grouping.faceDetailsCalls, 2);
    expect(tester.takeException(), isNull);
  });

  group('collection summary comparison', () {
    CollectionSummary card({
      String id = 'card-1',
      String profileId = 'profile-1',
      CollectionKind kind = CollectionKind.manual,
      String name = 'Card',
      String? coverAssetId,
      String? coverAnchorId,
      int memberCount = 3,
      int availableCount = 3,
      int pendingCount = 0,
      int unavailableCount = 0,
      bool initializing = false,
      int bootstrapRevision = 0,
      String? bootstrapError,
      SubjectCollectionRule? rule,
      DateTime? updatedAt,
    }) => CollectionSummary(
      collection: CollectionEntity(
        id: id,
        profileId: profileId,
        kind: kind,
        name: name,
        coverAssetId: coverAssetId,
        coverFaceAnchorId: coverAnchorId,
        subjectRule: rule,
        isInitializingSubjectCandidates: initializing,
        subjectCandidateBootstrapRevision: bootstrapRevision,
        subjectCandidateBootstrapError: bootstrapError,
        createdAt: DateTime.utc(2026),
        updatedAt: updatedAt ?? DateTime.utc(2026),
      ),
      memberCount: memberCount,
      availableCount: availableCount,
      pendingCount: pendingCount,
      unavailableCount: unavailableCount,
    );

    bool pagesEquivalent(
      List<CollectionSummary> current,
      List<CollectionSummary> next,
    ) => collectionSummaryPagesEquivalent(
      current: current,
      next: next,
      currentCursor: null,
      nextCursor: null,
      currentHasMore: false,
      nextHasMore: false,
    );

    test('equivalent fresh objects compare equal', () {
      expect(pagesEquivalent([card()], [card()]), isTrue);
      expect(collectionSummariesEquivalent(card(), card()), isTrue);
    });

    test('mutable bookkeeping alone stays equivalent', () {
      expect(
        pagesEquivalent(
          [card(updatedAt: DateTime.utc(2026))],
          [card(updatedAt: DateTime.utc(2026, 5, 6))],
        ),
        isTrue,
      );
    });

    test(
      'names counts covers bootstrap rules ordering pagination propagate',
      () {
        const rule = SubjectCollectionRule(visionLabel: 'mountain');
        final base = card(
          coverAssetId: 'asset-1',
          coverAnchorId: 'anchor-1',
          rule: rule,
        );
        for (final mutated in <CollectionSummary>[
          card(
            name: 'Renamed',
            coverAssetId: 'asset-1',
            coverAnchorId: 'anchor-1',
            rule: rule,
          ),
          card(
            memberCount: 4,
            coverAssetId: 'asset-1',
            coverAnchorId: 'anchor-1',
            rule: rule,
          ),
          card(
            availableCount: 1,
            coverAssetId: 'asset-1',
            coverAnchorId: 'anchor-1',
            rule: rule,
          ),
          card(
            pendingCount: 1,
            coverAssetId: 'asset-1',
            coverAnchorId: 'anchor-1',
            rule: rule,
          ),
          card(
            unavailableCount: 1,
            coverAssetId: 'asset-1',
            coverAnchorId: 'anchor-1',
            rule: rule,
          ),
          card(coverAssetId: 'asset-2', coverAnchorId: 'anchor-1', rule: rule),
          card(coverAssetId: 'asset-1', coverAnchorId: 'anchor-2', rule: rule),
          card(
            coverAssetId: 'asset-1',
            coverAnchorId: 'anchor-1',
            rule: rule,
            initializing: true,
          ),
          card(
            coverAssetId: 'asset-1',
            coverAnchorId: 'anchor-1',
            rule: rule,
            bootstrapRevision: 2,
          ),
          card(
            coverAssetId: 'asset-1',
            coverAnchorId: 'anchor-1',
            rule: rule,
            bootstrapError: 'retry',
          ),
          card(
            coverAssetId: 'asset-1',
            coverAnchorId: 'anchor-1',
            rule: const SubjectCollectionRule(visionLabel: 'river'),
          ),
          card(
            coverAssetId: 'asset-1',
            coverAnchorId: 'anchor-1',
            rule: const SubjectCollectionRule(
              visionLabel: 'mountain',
              directoryPaths: <String>['/photos/trip'],
            ),
          ),
          card(
            coverAssetId: 'asset-1',
            coverAnchorId: 'anchor-1',
            rule: const SubjectCollectionRule(
              visionLabel: 'mountain',
              strongConfidence: 0.90,
            ),
          ),
          card(
            coverAssetId: 'asset-1',
            coverAnchorId: 'anchor-1',
            rule: const SubjectCollectionRule(
              visionLabel: 'mountain',
              possibleConfidence: 0.40,
            ),
          ),
          card(
            coverAssetId: 'asset-1',
            coverAnchorId: 'anchor-1',
            rule: const SubjectCollectionRule(
              visionLabel: 'mountain',
              minimumStrongFiles: 5,
            ),
          ),
          card(
            profileId: 'profile-2',
            coverAssetId: 'asset-1',
            coverAnchorId: 'anchor-1',
            rule: rule,
          ),
          card(
            kind: CollectionKind.subject,
            coverAssetId: 'asset-1',
            coverAnchorId: 'anchor-1',
            rule: rule,
          ),
          card(
            id: 'card-2',
            coverAssetId: 'asset-1',
            coverAnchorId: 'anchor-1',
            rule: rule,
          ),
        ]) {
          expect(
            collectionSummariesEquivalent(base, mutated),
            isFalse,
            reason: mutated.collection.name,
          );
        }
        expect(
          pagesEquivalent(
            [card(id: 'a'), card(id: 'b')],
            [card(id: 'b'), card(id: 'a')],
          ),
          isFalse,
          reason: 'ordering',
        );
        expect(pagesEquivalent([card()], []), isFalse, reason: 'length');
        expect(
          collectionSummaryPagesEquivalent(
            current: [card()],
            next: [card()],
            currentCursor: null,
            nextCursor: 'card-1',
            currentHasMore: false,
            nextHasMore: false,
          ),
          isFalse,
          reason: 'cursor',
        );
        expect(
          collectionSummaryPagesEquivalent(
            current: [card()],
            next: [card()],
            currentCursor: null,
            nextCursor: null,
            currentHasMore: false,
            nextHasMore: true,
          ),
          isFalse,
          reason: 'hasMore',
        );
      },
    );

    test('subject rule fields each break equivalence', () {
      const base = SubjectCollectionRule(visionLabel: 'mountain');
      expect(subjectCollectionRulesEquivalent(base, base), isTrue);
      expect(
        subjectCollectionRulesEquivalent(
          base,
          const SubjectCollectionRule(
            visionLabel: 'mountain',
            directoryPaths: <String>['/photos/trip'],
          ),
        ),
        isFalse,
        reason: 'directoryPaths',
      );
      expect(
        subjectCollectionRulesEquivalent(
          base,
          const SubjectCollectionRule(
            visionLabel: 'mountain',
            strongConfidence: 0.90,
          ),
        ),
        isFalse,
        reason: 'strongConfidence',
      );
      expect(
        subjectCollectionRulesEquivalent(
          base,
          const SubjectCollectionRule(
            visionLabel: 'mountain',
            possibleConfidence: 0.40,
          ),
        ),
        isFalse,
        reason: 'possibleConfidence',
      );
      expect(
        subjectCollectionRulesEquivalent(
          base,
          const SubjectCollectionRule(
            visionLabel: 'mountain',
            minimumStrongFiles: 5,
          ),
        ),
        isFalse,
        reason: 'minimumStrongFiles',
      );
    });
  });
}

Future<void> _pumpCoverCard(
  WidgetTester tester, {
  required _Catalog catalog,
  required _Grouping grouping,
  required FaceAssignment assignment,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: <Override>[
        collectionsRepositoryProvider.overrideWithValue(_Collections()),
        libraryMediaCatalogProvider.overrideWithValue(catalog),
        peopleOrganizationRepositoryProvider.overrideWithValue(
          _PeopleOrganization(assignment),
        ),
        peopleGroupingServiceProvider.overrideWithValue(grouping),
        thumbnailDiskCacheEnabledProvider.overrideWithValue(false),
        thumbnailProvider.overrideWith(
          (ref, request) async => throw StateError('No decoder in test'),
        ),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 320,
              height: 246,
              child: CollectionSummaryCard(
                summary: CollectionSummary(
                  collection: CollectionEntity(
                    id: 'person-1',
                    profileId: 'profile-1',
                    kind: CollectionKind.person,
                    name: 'Jordan',
                    coverAssetId: 'asset-1',
                    coverFaceAnchorId: 'anchor-1',
                    createdAt: DateTime.utc(2026),
                    updatedAt: DateTime.utc(2026),
                  ),
                  memberCount: 2,
                  availableCount: 2,
                ),
                profileId: 'profile-1',
                onTap: () {},
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

PeopleGroupSuggestionFace _face({String revision = 'revision-1'}) =>
    PeopleGroupSuggestionFace(
      anchorId: 'anchor-1',
      assetId: 'asset-1',
      mediaId: 'media-1',
      path: '/profile-1/family-photo.jpg',
      revision: revision,
      sourceWidth: 1600,
      sourceHeight: 900,
      left: 0.6,
      top: 0.12,
      width: 0.16,
      height: 0.36,
      similarity: 1,
    );

final class _Collections extends Fake implements CollectionsRepository {
  @override
  Future<CollectionMember?> getMember({
    required String profileId,
    required String collectionId,
    required String assetId,
  }) async => CollectionMember(
    asset: CollectionAssetRef(
      assetId: 'asset-1',
      profileId: profileId,
      mediaId: 'old-media-id',
      path: '/profile-1/family-photo.jpg',
      name: 'family-photo.jpg',
      revision: 'revision-1',
      type: MediaType.image,
      size: 100,
      lastModified: DateTime.utc(2026),
      directoryId: 'root-1',
      availability: CollectionAssetAvailability.available,
      lastObservedAt: DateTime.utc(2026),
      bookmarkData: 'old-profile-bookmark',
    ),
    contributions: const <CollectionMembershipContribution>[],
  );
}

final class _Catalog extends Fake implements LibraryMediaCatalog {
  _Catalog({this.revision = 'revision-1', this.available = true});

  final String revision;
  final bool available;
  String? lastProfileId;

  @override
  int get generation => 1;

  @override
  Future<Map<String, LibraryCatalogAsset>> resolvePaths({
    required String profileId,
    required Iterable<String> paths,
    List<String> rootDirectoryIds = const <String>[],
  }) async {
    lastProfileId = profileId;
    if (!available || profileId != 'profile-1') {
      return const <String, LibraryCatalogAsset>{};
    }
    return <String, LibraryCatalogAsset>{
      '/profile-1/family-photo.jpg': LibraryCatalogAsset(
        mediaId: 'current-media-id',
        path: '/profile-1/family-photo.jpg',
        name: 'family-photo.jpg',
        revision: revision,
        type: MediaType.image,
        size: 120,
        lastModified: DateTime.utc(2026, 2),
        directoryId: 'root-1',
        bookmarkData: 'fresh-profile-bookmark',
      ),
    };
  }
}

final class _PeopleOrganization extends Fake
    implements PeopleOrganizationRepository {
  _PeopleOrganization(this.assignment);

  final FaceAssignment assignment;

  @override
  Future<FaceAssignment?> getFaceAssignment({
    required String profileId,
    required String anchorId,
  }) async => assignment;
}

final class _Grouping extends Fake implements PeopleGroupingService {
  _Grouping(this.face);

  final PeopleGroupSuggestionFace face;
  int faceDetailsCalls = 0;
  String? lastProfileId;
  String? lastAnchorId;
  List<String> lastRootDirectoryIds = const <String>[];

  @override
  Future<PeopleGroupSuggestionFace?> getFaceDetails({
    required String profileId,
    required String anchorId,
    required List<String> rootDirectoryIds,
    List<String> directoryPaths = const <String>[],
  }) async {
    faceDetailsCalls++;
    lastProfileId = profileId;
    lastAnchorId = anchorId;
    lastRootDirectoryIds = List<String>.of(rootDirectoryIds);
    return face;
  }
}

CollectionSummary _personCover({
  required String assetId,
  required String anchorId,
}) => CollectionSummary(
  collection: CollectionEntity(
    id: 'person-1',
    profileId: 'profile-1',
    kind: CollectionKind.person,
    name: 'Jordan',
    coverAssetId: assetId,
    coverFaceAnchorId: anchorId,
    createdAt: DateTime.utc(2026),
    updatedAt: DateTime.utc(2026),
  ),
  memberCount: 2,
  availableCount: 2,
);

final class _CountingMembers extends Fake implements CollectionsRepository {
  int memberCalls = 0;

  @override
  Future<CollectionMember?> getMember({
    required String profileId,
    required String collectionId,
    required String assetId,
  }) async {
    memberCalls++;
    return CollectionMember(
      asset: CollectionAssetRef(
        assetId: assetId,
        profileId: profileId,
        mediaId: 'media-$collectionId',
        path: '/profile-1/$assetId.jpg',
        name: '$assetId.jpg',
        revision: 'r1',
        type: MediaType.image,
        size: 100,
        lastModified: DateTime.utc(2026),
        directoryId: 'root-1',
        availability: CollectionAssetAvailability.available,
        lastObservedAt: DateTime.utc(2026),
        bookmarkData: 'test-bookmark',
      ),
      contributions: const <CollectionMembershipContribution>[],
    );
  }
}

final class _CountingCatalog extends Fake implements LibraryMediaCatalog {
  int resolveCalls = 0;

  @override
  int get generation => 1;

  @override
  Future<Map<String, LibraryCatalogAsset>> resolvePaths({
    required String profileId,
    required Iterable<String> paths,
    List<String> rootDirectoryIds = const <String>[],
  }) async {
    resolveCalls++;
    return <String, LibraryCatalogAsset>{
      for (final path in paths)
        path: LibraryCatalogAsset(
          mediaId: 'current-$path',
          path: path,
          name: path.split('/').last,
          revision: 'r1',
          type: MediaType.image,
          size: 120,
          lastModified: DateTime.utc(2026, 2),
          directoryId: 'root-1',
          bookmarkData: 'fresh-profile-bookmark',
        ),
    };
  }
}

final class _MappingPeople extends Fake
    implements PeopleOrganizationRepository {
  @override
  Future<FaceAssignment?> getFaceAssignment({
    required String profileId,
    required String anchorId,
  }) async => FaceAssignment(
    anchorId: anchorId,
    profileId: profileId,
    personCollectionId: 'person-1',
    assignedAt: DateTime.utc(2026),
  );
}

final class _AnchorGrouping extends Fake implements PeopleGroupingService {
  int faceDetailsCalls = 0;

  @override
  Future<PeopleGroupSuggestionFace?> getFaceDetails({
    required String profileId,
    required String anchorId,
    required List<String> rootDirectoryIds,
    List<String> directoryPaths = const <String>[],
  }) async {
    faceDetailsCalls++;
    final assetId = anchorId.replaceFirst('anchor', 'asset');
    return PeopleGroupSuggestionFace(
      anchorId: anchorId,
      assetId: assetId,
      mediaId: 'media-$assetId',
      path: '/profile-1/$assetId.jpg',
      revision: 'r1',
      sourceWidth: 1600,
      sourceHeight: 900,
      left: 0.6,
      top: 0.12,
      width: 0.16,
      height: 0.36,
      similarity: 1,
    );
  }
}
