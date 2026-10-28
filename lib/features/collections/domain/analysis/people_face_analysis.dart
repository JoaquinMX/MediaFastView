import 'dart:typed_data';

import 'package:media_fast_view/features/collections/domain/entities/collection_analysis_records.dart';

/// One cached face detection and its optional groupable SFace vector.
class PeopleCachedFace {
  PeopleCachedFace({
    required this.anchor,
    Float32List? descriptor,
    this.sourceWidth = 0,
    this.sourceHeight = 0,
  }) : descriptor = descriptor == null
           ? null
           : Float32List.fromList(descriptor);

  final FaceAnchor anchor;
  final Float32List? descriptor;
  final int sourceWidth;
  final int sourceHeight;
}

/// Complete native result for one indexed photo and exact model recipe.
class PeopleFaceAnalysisProjection {
  PeopleFaceAnalysisProjection({
    required this.profileId,
    required this.assetId,
    required this.mediaId,
    required this.path,
    required this.directoryId,
    required this.revision,
    required this.modelVersion,
    required this.recipe,
    required this.sourceWidth,
    required this.sourceHeight,
    required List<PeopleCachedFace> faces,
    required this.updatedAt,
  }) : faces = List<PeopleCachedFace>.unmodifiable(faces);

  final String profileId;
  final String assetId;
  final String mediaId;
  final String path;
  final String directoryId;
  final String revision;
  final String modelVersion;
  final String recipe;
  final int sourceWidth;
  final int sourceHeight;
  final List<PeopleCachedFace> faces;
  final DateTime updatedAt;

  bool get hasNoFaces => faces.isEmpty;
}

/// One bounded page of groupable descriptors for native shard replacement.
class PeopleFaceDescriptorPage {
  PeopleFaceDescriptorPage({
    required List<PeopleCachedFace> faces,
    required this.nextAssetId,
    required this.hasMore,
  }) : faces = List<PeopleCachedFace>.unmodifiable(faces);

  final List<PeopleCachedFace> faces;
  final String? nextAssetId;
  final bool hasMore;
}
