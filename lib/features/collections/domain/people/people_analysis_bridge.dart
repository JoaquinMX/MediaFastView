import 'dart:typed_data';

/// Exposes offline face analysis and the profile-scoped vector index.
///
/// Implementations may report that analysis is unavailable on the current
/// platform. Callers should check [capabilities] before offering People work.
abstract interface class PeopleAnalysisBridge {
  /// Returns the installed native engine and model capability.
  Future<PeopleAnalysisCapabilities> capabilities();

  /// Detects and describes faces in one indexed photo.
  ///
  /// An empty [PeopleAnalysisResult.faces] list is a successful no-face result
  /// and should be cached separately from Vision image descriptions.
  Future<PeopleAnalysisResult> analyze(PeopleAnalysisRequest request);

  /// Cancels a pending request. Repeated cancellation is harmless.
  Future<void> cancel(String requestId);

  /// Atomically replaces one index shard with its complete set of entries.
  ///
  /// A shard cannot contain more than 50,000 vectors.
  Future<PeopleIndexShardMetadata> replaceIndexShard({
    required String directory,
    required String shardId,
    required String modelVersion,
    required List<PeopleIndexEntry> entries,
  });

  /// Searches profile shards in bounded batches and returns exact reranked
  /// cosine neighbors.
  ///
  /// Implementations accept up to 128 queries per call and return no more than
  /// 50 neighbors per query.
  Future<List<PeopleIndexNeighbor>> searchIndex({
    required String directory,
    required String modelVersion,
    required List<PeopleIndexQuery> queries,
    int limit = 50,
  });

  /// Removes an obsolete shard and its metadata, if present.
  Future<void> removeIndexShard({
    required String directory,
    required String shardId,
  });
}

/// Installed support state and the exact recipe used to create descriptors.
class PeopleAnalysisCapabilities {
  const PeopleAnalysisCapabilities({
    required this.supported,
    required this.modelVersion,
    required this.recipe,
    this.unsupportedReason,
  });

  final bool supported;
  final String modelVersion;
  final String recipe;
  final String? unsupportedReason;
}

/// Inputs for analysis of one indexed photo.
class PeopleAnalysisRequest {
  const PeopleAnalysisRequest({
    required this.requestId,
    required this.profileId,
    required this.assetId,
    required this.mediaId,
    required this.path,
    required this.revision,
    this.bookmarkData,
  });

  final String requestId;
  final String profileId;
  final String assetId;
  final String mediaId;
  final String path;
  final String revision;
  final String? bookmarkData;
}

/// All face detections from one oriented, bounded working image.
class PeopleAnalysisResult {
  const PeopleAnalysisResult({
    required this.requestId,
    required this.assetId,
    required this.mediaId,
    required this.revision,
    required this.sourceWidth,
    required this.sourceHeight,
    required this.modelVersion,
    required this.recipe,
    required this.faces,
  });

  final String requestId;
  final String assetId;
  final String mediaId;
  final String revision;
  final int sourceWidth;
  final int sourceHeight;
  final String modelVersion;
  final String recipe;
  final List<PeopleDetectedFace> faces;

  bool get hasNoFaces => faces.isEmpty;
}

/// One face box, five landmarks, and an optional grouping descriptor.
class PeopleDetectedFace {
  const PeopleDetectedFace({
    required this.detectionIndex,
    required this.bounds,
    required this.landmarks,
    required this.confidence,
    required this.descriptor,
  });

  final int detectionIndex;
  final PeopleNormalizedRect bounds;
  final List<PeopleNormalizedPoint> landmarks;
  final double confidence;

  /// L2-normalized 128D SFace embedding, omitted for unusable or small faces.
  final Float32List? descriptor;

  /// Whether this face can contribute to automatic grouping.
  bool get isGroupable =>
      descriptor != null &&
      descriptor!.length == PeopleIndexEntry.descriptorLength &&
      landmarks.length == 5;
}

/// A point normalized to the oriented working image.
class PeopleNormalizedPoint {
  const PeopleNormalizedPoint({required this.x, required this.y});

  final double x;
  final double y;
}

/// A rectangle normalized to the oriented working image.
class PeopleNormalizedRect {
  const PeopleNormalizedRect({
    required this.left,
    required this.top,
    required this.width,
    required this.height,
  });

  final double left;
  final double top;
  final double width;
  final double height;
}

/// One stable face-anchor identifier and its normalized descriptor.
class PeopleIndexEntry {
  const PeopleIndexEntry({required this.faceId, required this.descriptor});

  static const int descriptorLength = 128;

  final String faceId;
  final Float32List descriptor;
}

/// One descriptor used to query all profile index shards.
class PeopleIndexQuery {
  const PeopleIndexQuery({required this.queryId, required this.descriptor});

  final String queryId;
  final Float32List descriptor;
}

/// A persisted shard summary returned after an atomic replacement.
class PeopleIndexShardMetadata {
  const PeopleIndexShardMetadata({
    required this.shardId,
    required this.modelVersion,
    required this.entryCount,
    required this.contentHash,
  });

  final String shardId;
  final String modelVersion;
  final int entryCount;
  final String contentHash;
}

/// A candidate found in the exact-cosine reranked global neighbor set.
class PeopleIndexNeighbor {
  const PeopleIndexNeighbor({
    required this.queryId,
    required this.faceId,
    required this.cosineSimilarity,
  });

  final String queryId;
  final String faceId;
  final double cosineSimilarity;
}

/// Stable failures returned by the native platform implementation.
class PeopleAnalysisException implements Exception {
  const PeopleAnalysisException(this.code, this.message, {this.details});

  final String code;
  final String message;
  final Object? details;

  @override
  String toString() => 'PeopleAnalysisException($code): $message';
}
