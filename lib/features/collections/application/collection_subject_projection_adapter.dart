import 'dart:convert';

import 'package:path/path.dart' as p;

import 'package:media_fast_view/features/media_analysis/domain/entities/media_analysis_preparation.dart';
import 'package:media_fast_view/features/media_analysis/domain/entities/media_analysis_request.dart';
import 'package:media_fast_view/features/media_analysis/domain/repositories/media_analysis_repository.dart';
import 'package:media_fast_view/features/collections/domain/catalog/library_media_catalog.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_asset.dart';
import 'package:media_fast_view/features/collections/domain/repositories/collection_projection_repository.dart';
import 'package:media_fast_view/features/collections/domain/repositories/collections_repository.dart';

/// Resolves successful Vision work to current library-owned subject evidence.
final class CollectionSubjectProjectionAdapter
    implements MediaAnalysisProjectionSink {
  const CollectionSubjectProjectionAdapter({
    required LibraryMediaCatalog catalog,
    required CollectionsRepository collections,
    required CollectionProjectionRepository projections,
    required Future<bool> Function(String profileId) profileExists,
  }) : _catalog = catalog,
       _collections = collections,
       _projections = projections,
       _profileExists = profileExists;

  final LibraryMediaCatalog _catalog;
  final CollectionsRepository _collections;
  final CollectionProjectionRepository _projections;
  final Future<bool> Function(String profileId) _profileExists;

  /// Query images outside the indexed profile return no projection identity.
  Future<MediaAnalysisProjectionIdentity?> resolveIdentity(
    MediaAnalysisRequest request,
    MediaAnalysisPreparation preparation,
  ) async {
    if (!await _profileExists(request.profileId)) {
      return null;
    }
    final path = p.normalize(p.absolute(request.path));
    final resolved = await _catalog.resolvePaths(
      profileId: request.profileId,
      paths: <String>[path],
    );
    final current = resolved[path];
    if (current == null ||
        current.type != request.mediaType ||
        current.size != preparation.metadata.size ||
        current.lastModified != preparation.metadata.lastModified ||
        (request.revision != null && current.revision != request.revision)) {
      return null;
    }
    final reference = await _collections.ensureAsset(
      profileId: request.profileId,
      asset: CollectionAsset(
        mediaId: current.mediaId,
        path: current.path,
        revision: current.revision,
        type: current.type,
        size: current.size,
        lastModified: current.lastModified,
        bookmarkData: current.bookmarkData,
        directoryId: current.directoryId,
        tagIds: current.tagIds,
      ),
    );
    final generation = _catalog.generation;
    return MediaAnalysisProjectionIdentity(
      assetId: reference.assetId,
      mediaId: current.mediaId,
      revision: current.revision,
      path: current.path,
      isStillCurrent: () =>
          _catalog.generation == generation &&
          (request.isStillCurrent?.call() ?? true),
    );
  }

  @override
  Future<void> upsert(MediaAnalysisProjection projection) async {
    if (!await _profileExists(projection.profileId)) {
      return;
    }
    // Recheck asynchronous scope changes immediately before the durable upsert.
    final resolved = await _catalog.resolvePaths(
      profileId: projection.profileId,
      paths: <String>[projection.path],
    );
    final current = resolved[projection.path];
    if (current == null ||
        current.revision != projection.revision ||
        current.mediaId != projection.mediaId) {
      return;
    }
    final description = projection.description;
    await _projections.upsertSubjectProjection(
      SubjectClassificationProjection(
        profileId: projection.profileId,
        assetId: projection.assetId,
        mediaId: projection.mediaId,
        revision: projection.revision,
        recipe: projection.recipe,
        updatedAt: DateTime.now(),
        payload: jsonEncode(<String, Object?>{
          'path': projection.path,
          'subjects': description.subjects,
          'frames': <Map<String, Object?>>[
            for (
              var index = 0;
              index < description.frameSubjects.length;
              index++
            )
              <String, Object?>{
                'timestampMs': index < description.frameTimestampsMs.length
                    ? description.frameTimestampsMs[index]
                    : null,
                'subjects': description.frameSubjects[index],
              },
          ],
          'durationMs': description.durationMs,
          'coverage': current.type.name == 'video'
              ? 'sampled moments'
              : 'whole image',
        }),
      ),
    );
  }
}
