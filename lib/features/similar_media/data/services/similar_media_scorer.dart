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

/// Confident subject vectors for one descriptor, prepared once and reused
/// across every pair comparison in a search.
class SimilarMediaPreparedSubjects {
  const SimilarMediaPreparedSubjects._(this._frames);

  final List<_PreparedSubjectFrame> _frames;
}

class _PreparedSubjectFrame {
  const _PreparedSubjectFrame({
    required this.index,
    required this.values,
    required this.sumSquares,
    required this.root,
  });

  /// Index into the derived frame list (aggregate fallback yields index 0).
  final int index;

  /// Only labels at or above the scorer threshold.
  final Map<String, double> values;
  final double sumSquares;
  final double root;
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

  /// Prepares the source descriptor once so a whole search can reuse its
  /// confident vectors, per-frame norms, and square roots.
  SimilarMediaPreparedSubjects prepareSourceSubjects(
    SimilarMediaDescriptor source,
  ) {
    return SimilarMediaPreparedSubjects._(_prepareFrames(source));
  }

  /// Scores [candidate] against an already prepared source.
  SimilarMediaSubjectScore? subjectScoreWithPreparedSource(
    SimilarMediaPreparedSubjects preparedSource,
    SimilarMediaDescriptor candidate,
  ) {
    final candidateFrames = _prepareFrames(candidate);
    return _scorePrepared(preparedSource._frames, candidateFrames);
  }

  /// Returns null when the descriptions have no sufficiently confident shared
  /// concept. This avoids treating two unknown or unrelated vectors as a
  /// perfect subject match.
  SimilarMediaSubjectScore? subjectScore(
    SimilarMediaDescriptor source,
    SimilarMediaDescriptor candidate,
  ) {
    final sourceFrames = _prepareFrames(source);
    final candidateFrames = _prepareFrames(candidate);
    return _scorePrepared(sourceFrames, candidateFrames);
  }

  List<_PreparedSubjectFrame> _prepareFrames(
    SimilarMediaDescriptor descriptor,
  ) {
    final rawFrames =
        descriptor.frameSubjects.isEmpty ||
            descriptor.frameSubjects.every((subjects) => subjects.isEmpty)
        ? <Map<String, double>>[descriptor.subjects]
        : descriptor.frameSubjects;
    final prepared = <_PreparedSubjectFrame>[];
    for (var index = 0; index < rawFrames.length; index++) {
      final subjects = rawFrames[index];
      Map<String, double>? confident;
      var sumSquares = 0.0;
      subjects.forEach((label, value) {
        if (value >= minimumConfidence) {
          (confident ??= <String, double>{})[label] = value;
          sumSquares += value * value;
        }
      });
      prepared.add(
        _PreparedSubjectFrame(
          index: index,
          values: confident ?? const <String, double>{},
          sumSquares: sumSquares,
          root: sumSquares == 0 ? 0 : math.sqrt(sumSquares),
        ),
      );
    }
    return prepared;
  }

  SimilarMediaSubjectScore? _scorePrepared(
    List<_PreparedSubjectFrame> sourceFrames,
    List<_PreparedSubjectFrame> candidateFrames,
  ) {
    var hasBest = false;
    var bestDistance = double.infinity;
    var bestSimilarity = 0.0;
    _PreparedSubjectFrame? bestSource;
    _PreparedSubjectFrame? bestCandidate;
    for (var sourcePos = 0; sourcePos < sourceFrames.length; sourcePos++) {
      final sourceFrame = sourceFrames[sourcePos];
      if (sourceFrame.values.isEmpty || sourceFrame.sumSquares == 0) {
        continue;
      }
      for (
        var candidatePos = 0;
        candidatePos < candidateFrames.length;
        candidatePos++
      ) {
        final candidateFrame = candidateFrames[candidatePos];
        if (candidateFrame.values.isEmpty || candidateFrame.sumSquares == 0) {
          continue;
        }
        var dot = 0.0;
        if (sourceFrame.values.length <= candidateFrame.values.length) {
          for (final entry in sourceFrame.values.entries) {
            final candidateValue = candidateFrame.values[entry.key];
            if (candidateValue != null) {
              dot += entry.value * candidateValue;
            }
          }
        } else {
          for (final entry in candidateFrame.values.entries) {
            final sourceValue = sourceFrame.values[entry.key];
            if (sourceValue != null) {
              dot += sourceValue * entry.value;
            }
          }
        }
        if (dot == 0) {
          continue;
        }
        final similarity =
            dot / (sourceFrame.root * candidateFrame.root);
        final distance = (1 - similarity).clamp(0, 1).toDouble();
        if (!hasBest || distance < bestDistance) {
          hasBest = true;
          bestDistance = distance;
          bestSimilarity = similarity.clamp(0, 1).toDouble();
          bestSource = sourceFrame;
          bestCandidate = candidateFrame;
          if (distance == 0) {
            final shared = _sharedLabels(sourceFrame, candidateFrame);
            return SimilarMediaSubjectScore(
              distance: bestDistance,
              similarity: bestSimilarity,
              sharedSubjects: shared,
              sourceFrameIndex: bestSource.index,
              candidateFrameIndex: bestCandidate.index,
            );
          }
        }
      }
    }
    if (!hasBest || bestSource == null || bestCandidate == null) {
      return null;
    }
    return SimilarMediaSubjectScore(
      distance: bestDistance,
      similarity: bestSimilarity,
      sharedSubjects: _sharedLabels(bestSource, bestCandidate),
      sourceFrameIndex: bestSource.index,
      candidateFrameIndex: bestCandidate.index,
    );
  }

  List<String> _sharedLabels(
    _PreparedSubjectFrame source,
    _PreparedSubjectFrame candidate,
  ) {
    final Map<String, double> smaller;
    final Map<String, double> larger;
    if (source.values.length <= candidate.values.length) {
      smaller = source.values;
      larger = candidate.values;
    } else {
      smaller = candidate.values;
      larger = source.values;
    }
    final shared = <String>[];
    for (final label in smaller.keys) {
      if (larger.containsKey(label)) {
        shared.add(label);
      }
    }
    shared.sort();
    return List<String>.unmodifiable(shared);
  }
}
