import 'dart:math' as math;
import 'dart:typed_data';

import 'package:media_fast_view/features/collections/domain/entities/collection_analysis_records.dart';

/// Confidence band for a face-to-confirmed-person review suggestion.
enum PeopleSuggestionConfidence { strong, possible }

/// Named-person candidate after comparing all confirmed exemplars.
class NamedPersonMatch {
  const NamedPersonMatch({
    required this.personCollectionId,
    required this.similarity,
    required this.margin,
    required this.confidence,
  });

  final String personCollectionId;
  final double similarity;
  final double margin;
  final PeopleSuggestionConfidence confidence;
}

/// Chooses diverse confirmed exemplars without promoting suggestions.
List<FaceAnchor> selectDiverseConfirmedExemplars({
  required Iterable<FaceAnchor> anchors,
  required Map<String, Float32List> descriptorsByAnchorId,
  int maximum = 5,
}) {
  if (maximum < 1) {
    return const <FaceAnchor>[];
  }
  final candidates = anchors
      .where((anchor) => descriptorsByAnchorId.containsKey(anchor.id))
      .toList(growable: false);
  final selected = <FaceAnchor>[];
  final selectedMedia = <String>{};
  for (final anchor in candidates) {
    if (selected.length == maximum || !selectedMedia.add(anchor.mediaId)) {
      continue;
    }
    final descriptor = descriptorsByAnchorId[anchor.id]!;
    if (!_validDescriptor(descriptor)) {
      selectedMedia.remove(anchor.mediaId);
      continue;
    }
    // Exact duplicates add no useful coverage; keep a distinct confirmed photo.
    if (selected.any((previous) {
      final previousDescriptor = descriptorsByAnchorId[previous.id]!;
      return cosineSimilarity(previousDescriptor, descriptor) >= 0.9999;
    })) {
      selectedMedia.remove(anchor.mediaId);
      continue;
    }
    selected.add(anchor);
  }
  return List<FaceAnchor>.unmodifiable(selected);
}

/// Applies named-person thresholds and explicit different-person exclusions.
NamedPersonMatch? classifyNamedPersonMatch({
  required Map<String, double> similarityByPerson,
  required Set<(String, String)> differentPeoplePairs,
  required Set<String> rejectedPersonIds,
  double strongThreshold = 0.55,
  double possibleThreshold = 0.363,
  double minimumMargin = 0.08,
}) {
  final ranked =
      similarityByPerson.entries
          .where(
            (entry) =>
                !rejectedPersonIds.contains(entry.key) &&
                entry.value.isFinite &&
                entry.value >= possibleThreshold,
          )
          .toList(growable: false)
        ..sort((first, second) => second.value.compareTo(first.value));
  if (ranked.isEmpty) {
    return null;
  }
  final best = ranked.first;
  final second = ranked.length > 1 ? ranked[1] : null;
  final margin = second == null ? 1.0 : best.value - second.value;
  if (margin < minimumMargin) {
    return null;
  }
  if (second != null &&
      _areDifferent(best.key, second.key, differentPeoplePairs)) {
    return null;
  }
  final confidence = best.value >= strongThreshold
      ? PeopleSuggestionConfidence.strong
      : PeopleSuggestionConfidence.possible;
  return NamedPersonMatch(
    personCollectionId: best.key,
    similarity: best.value,
    margin: margin,
    confidence: confidence,
  );
}

/// Computes exact cosine similarity for persisted normalized SFace vectors.
double cosineSimilarity(Float32List first, Float32List second) {
  if (!_validDescriptor(first) || !_validDescriptor(second)) {
    return -1;
  }
  var dot = 0.0;
  var firstNorm = 0.0;
  var secondNorm = 0.0;
  for (var index = 0; index < first.length; index++) {
    dot += first[index] * second[index];
    firstNorm += first[index] * first[index];
    secondNorm += second[index] * second[index];
  }
  if (firstNorm == 0 || secondNorm == 0) {
    return -1;
  }
  return (dot / math.sqrt(firstNorm * secondNorm)).clamp(-1.0, 1.0);
}

bool _validDescriptor(Float32List descriptor) =>
    descriptor.length == 128 && descriptor.every((value) => value.isFinite);

bool _areDifferent(String first, String second, Set<(String, String)> pairs) =>
    pairs.contains((first, second)) || pairs.contains((second, first));
