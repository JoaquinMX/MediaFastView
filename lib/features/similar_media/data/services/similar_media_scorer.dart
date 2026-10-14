import 'dart:math' as math;

import '../../domain/entities/similar_media_descriptor.dart';

/// Scores the subject mode using actual overlapping Vision labels.
class SimilarMediaSubjectScore {
  const SimilarMediaSubjectScore({
    required this.distance,
    required this.similarity,
    required this.sharedSubjects,
    required this.sourceFrameIndex,
    required this.candidateFrameIndex,
  });

  final double distance;
  final double similarity;
  final List<String> sharedSubjects;
  final int sourceFrameIndex;
  final int candidateFrameIndex;
}

/// Pure Dart scoring helpers kept separate from native descriptor generation.
class SimilarMediaScorer {
  const SimilarMediaScorer({this.minimumConfidence = 0.2});

  /// Vision labels below this confidence do not count as a concept.
  final double minimumConfidence;

  bool hasConfidentSubject(SimilarMediaDescriptor descriptor) {
    return descriptor.frameSubjects.any(
          (subjects) =>
              subjects.values.any((value) => value >= minimumConfidence),
        ) ||
        descriptor.subjects.values.any((value) => value >= minimumConfidence);
  }

  /// Returns null when the descriptions have no sufficiently confident shared
  /// concept. This avoids treating two unknown or unrelated vectors as a
  /// perfect subject match.
  SimilarMediaSubjectScore? subjectScore(
    SimilarMediaDescriptor source,
    SimilarMediaDescriptor candidate,
  ) {
    final sourceFrames =
        source.frameSubjects.isEmpty ||
            source.frameSubjects.every((subjects) => subjects.isEmpty)
        ? <Map<String, double>>[source.subjects]
        : source.frameSubjects;
    final candidateFrames =
        candidate.frameSubjects.isEmpty ||
            candidate.frameSubjects.every((subjects) => subjects.isEmpty)
        ? <Map<String, double>>[candidate.subjects]
        : candidate.frameSubjects;

    SimilarMediaSubjectScore? best;
    for (
      var sourceIndex = 0;
      sourceIndex < sourceFrames.length;
      sourceIndex++
    ) {
      final sourceSubjects = sourceFrames[sourceIndex];
      for (
        var candidateIndex = 0;
        candidateIndex < candidateFrames.length;
        candidateIndex++
      ) {
        final candidateSubjects = candidateFrames[candidateIndex];
        final shared = <String>[];
        var dot = 0.0;
        var sourceMagnitude = 0.0;
        var candidateMagnitude = 0.0;
        for (final sourceValue in sourceSubjects.values) {
          if (sourceValue >= minimumConfidence) {
            sourceMagnitude += sourceValue * sourceValue;
          }
        }
        for (final candidateValue in candidateSubjects.values) {
          if (candidateValue >= minimumConfidence) {
            candidateMagnitude += candidateValue * candidateValue;
          }
        }
        for (final label in sourceSubjects.keys) {
          final sourceValue = sourceSubjects[label];
          final candidateValue = candidateSubjects[label];
          if (sourceValue == null ||
              candidateValue == null ||
              sourceValue < minimumConfidence ||
              candidateValue < minimumConfidence) {
            continue;
          }
          shared.add(label);
          dot += sourceValue * candidateValue;
        }
        if (shared.isEmpty || sourceMagnitude == 0 || candidateMagnitude == 0) {
          continue;
        }
        final similarity =
            dot / (math.sqrt(sourceMagnitude) * math.sqrt(candidateMagnitude));
        final score = SimilarMediaSubjectScore(
          distance: (1 - similarity).clamp(0, 1).toDouble(),
          similarity: similarity.clamp(0, 1).toDouble(),
          sharedSubjects: List<String>.unmodifiable(shared..sort()),
          sourceFrameIndex: sourceIndex,
          candidateFrameIndex: candidateIndex,
        );
        if (best == null || score.distance < best.distance) {
          best = score;
        }
      }
    }
    return best;
  }
}
