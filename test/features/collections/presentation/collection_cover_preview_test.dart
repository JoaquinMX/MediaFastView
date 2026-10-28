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
