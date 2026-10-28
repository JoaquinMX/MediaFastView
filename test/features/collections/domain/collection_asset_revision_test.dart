import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/features/collections/domain/catalog/collection_asset_revision.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_asset.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_types.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';

void main() {
  test('asset revision is path-independent and changes with file metadata', () {
    final DateTime modified = DateTime.utc(2026, 1, 1, 12);
    final String firstPathRevision = collectionAssetRevision(
      size: 2048,
      lastModified: modified,
    );
    final String movedPathRevision = collectionAssetRevision(
      size: 2048,
      lastModified: modified,
    );
    final String changedFileRevision = collectionAssetRevision(
      size: 2048,
      lastModified: modified.add(const Duration(seconds: 1)),
    );

    expect(firstPathRevision, movedPathRevision);
    expect(changedFileRevision, isNot(firstPathRevision));
  });

  test('only old generated membership evidence is flagged as stale', () {
    final CollectionAssetRef asset = CollectionAssetRef(
      assetId: 'asset-a',
      profileId: 'profile-a',
      mediaId: 'media-a',
      path: '/library/a.jpg',
      name: 'a.jpg',
      revision: 'revision-2',
      type: MediaType.image,
      size: 10,
      lastModified: DateTime.utc(2026),
      directoryId: 'root-a',
      availability: CollectionAssetAvailability.available,
      lastObservedAt: DateTime.utc(2026),
    );

    CollectionMembershipContribution contribution(
      CollectionContributionSource source,
    ) => CollectionMembershipContribution(
      id: source.name,
      profileId: 'profile-a',
      collectionId: 'collection-a',
      assetId: asset.assetId,
      source: source,
      sourceId: source.name,
      revision: 'revision-1',
      createdAt: DateTime.utc(2026),
    );

    expect(
      CollectionMember(
        asset: asset,
        contributions: <CollectionMembershipContribution>[
          contribution(CollectionContributionSource.explicit),
        ],
      ).hasStaleDerivedEvidence,
      isFalse,
    );
    expect(
      CollectionMember(
        asset: asset,
        contributions: <CollectionMembershipContribution>[
          contribution(CollectionContributionSource.face),
        ],
      ).hasStaleDerivedEvidence,
      isTrue,
    );
  });
}
