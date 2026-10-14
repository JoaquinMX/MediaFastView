import '../../../media_library/domain/entities/media_entity.dart';

/// The best source/candidate pairing for one library media item.
class SimilarMediaMatch {
  const SimilarMediaMatch({
    required this.media,
    required this.distance,
    this.score,
    this.sourceTimestampMs,
    this.candidateTimestampMs,
    this.sourceDurationMs,
    this.candidateDurationMs,
    this.sharedSubjects = const <String>[],
  });

  final MediaEntity media;

  /// Lower is better for both modes. Visual distance comes from Vision;
  /// subject distance is `1 - cosineSimilarity` over shared labels.
  final double distance;

  /// Subject cosine similarity, when this is a subject result.
  final double? score;
  final int? sourceTimestampMs;
  final int? candidateTimestampMs;

  /// Optional durations used by video thumbnail and playback positioning.
  final int? sourceDurationMs;
  final int? candidateDurationMs;
  final List<String> sharedSubjects;

  SimilarMediaMatch copyWith({
    MediaEntity? media,
    double? distance,
    double? score,
    int? sourceTimestampMs,
    int? candidateTimestampMs,
    int? sourceDurationMs,
    int? candidateDurationMs,
    List<String>? sharedSubjects,
  }) {
    return SimilarMediaMatch(
      media: media ?? this.media,
      distance: distance ?? this.distance,
      score: score ?? this.score,
      sourceTimestampMs: sourceTimestampMs ?? this.sourceTimestampMs,
      candidateTimestampMs: candidateTimestampMs ?? this.candidateTimestampMs,
      sourceDurationMs: sourceDurationMs ?? this.sourceDurationMs,
      candidateDurationMs: candidateDurationMs ?? this.candidateDurationMs,
      sharedSubjects: sharedSubjects ?? this.sharedSubjects,
    );
  }
}
