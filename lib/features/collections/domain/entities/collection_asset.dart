import 'collection_types.dart';
import '../../../media_library/domain/entities/media_entity.dart';

/// A collection-owned, stable reference to an indexed media file.
class CollectionAssetRef {
  const CollectionAssetRef({
    required this.assetId,
    required this.profileId,
    required this.mediaId,
    required this.path,
    required this.name,
    required this.revision,
    required this.type,
    required this.size,
    required this.lastModified,
    required this.directoryId,
    this.tagIds = const <String>[],
    required this.availability,
    required this.lastObservedAt,
    this.bookmarkData,
  });

  /// UUID owned by Collections and stable when the library media id changes.
  final String assetId;
  final String profileId;
  final String mediaId;
  final String path;
  final String name;
  final String revision;
  final MediaType type;
  final int size;
  final DateTime lastModified;
  final String directoryId;
  final List<String> tagIds;
  final CollectionAssetAvailability availability;
  final DateTime lastObservedAt;
  final String? bookmarkData;
}

/// One independently removable reason an asset belongs to a collection.
class CollectionMembershipContribution {
  const CollectionMembershipContribution({
    required this.id,
    required this.profileId,
    required this.collectionId,
    required this.assetId,
    required this.source,
    required this.sourceId,
    required this.revision,
    required this.createdAt,
    this.provenance,
  });

  final String id;
  final String profileId;
  final String collectionId;
  final String assetId;
  final CollectionContributionSource source;

  /// Stable source key, such as a face anchor or a classification projection.
  final String sourceId;
  final String revision;
  final String? provenance;
  final DateTime createdAt;
}

/// Whether a member has only subject-generated contributions from older files.
///
/// This permits a new subject revision to be reviewed without removing the
/// historical membership. Explicit, face-generated, current, or malformed
/// contributions keep the member out of subject review.
bool hasOnlyStaleSubjectContributionsAtRevision({
  required Iterable<CollectionMembershipContribution> contributions,
  required String revision,
}) {
  final rows = contributions.toList(growable: false);
  return rows.isNotEmpty &&
      rows.every(
        (contribution) =>
            contribution.source == CollectionContributionSource.subject &&
            contribution.revision.isNotEmpty &&
            contribution.revision != revision,
      );
}

/// A current catalog file plus its collection-owned identity, if one exists.
class CollectionAsset {
  const CollectionAsset({
    required this.mediaId,
    required this.path,
    required this.revision,
    required this.type,
    required this.size,
    required this.lastModified,
    this.directoryId = '',
    this.tagIds = const <String>[],
    this.assetId,
    this.bookmarkData,
  });

  final String mediaId;
  final String path;
  final String revision;
  final MediaType type;
  final int size;
  final DateTime lastModified;
  final String directoryId;
  final List<String> tagIds;
  final String? assetId;
  final String? bookmarkData;
}

/// A bounded page of unique assets and their optional video evidence.
///
/// Manual collection saves consume these pages inside one transaction, so a
/// large selection never needs to be materialized as one asset list.
final class ManualCollectionSavePage {
  ManualCollectionSavePage({
    required Iterable<CollectionAsset> assets,
    Map<String, int> videoTimestampMillisecondsByPath = const <String, int>{},
  }) : assets = List<CollectionAsset>.unmodifiable(assets),
       videoTimestampMillisecondsByPath = Map<String, int>.unmodifiable(
         videoTimestampMillisecondsByPath,
       );

  final List<CollectionAsset> assets;
  final Map<String, int> videoTimestampMillisecondsByPath;
}

/// A visible collection member and all active reasons it belongs there.
class CollectionMember {
  const CollectionMember({required this.asset, required this.contributions});

  final CollectionAssetRef asset;
  final List<CollectionMembershipContribution> contributions;

  /// Whether a generated membership was confirmed against an older revision.
  bool get hasStaleDerivedEvidence => contributions.any(
    (contribution) =>
        contribution.source != CollectionContributionSource.explicit &&
        contribution.revision != asset.revision,
  );

  /// Whether current evidence may be reviewed while preserving older member
  /// contributions until the user confirms or rejects the new revision.
  bool canReviewSubjectCandidateAtRevision(String revision) =>
      asset.revision == revision &&
      hasOnlyStaleSubjectContributionsAtRevision(
        contributions: contributions,
        revision: revision,
      );
}

/// A keyset page of collection members.
class CollectionMemberPage {
  const CollectionMemberPage({
    required this.members,
    required this.nextCursor,
    required this.hasMore,
    required this.totalCount,
    required this.availableCount,
  });

  final List<CollectionMember> members;
  final String? nextCursor;
  final bool hasMore;
  final int totalCount;
  final int availableCount;
}

/// Opaque keyset cursor for stable asset-reference paging.
class CollectionAssetRefCursor {
  const CollectionAssetRefCursor(this.isarId);

  final int isarId;
}

/// A bounded page of asset references, optionally filtered to a path subtree.
class CollectionAssetRefPage {
  const CollectionAssetRefPage({
    required this.references,
    required this.nextCursor,
    required this.hasMore,
  });

  final List<CollectionAssetRef> references;
  final CollectionAssetRefCursor? nextCursor;
  final bool hasMore;
}
