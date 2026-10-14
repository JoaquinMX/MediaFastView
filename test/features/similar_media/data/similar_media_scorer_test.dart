import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/features/similar_media/data/services/similar_media_scorer.dart';
import 'package:media_fast_view/features/similar_media/domain/entities/similar_media_descriptor.dart';

void main() {
  const scorer = SimilarMediaScorer(minimumConfidence: 0.2);

  SimilarMediaDescriptor descriptor(List<Map<String, double>> frames) {
    return SimilarMediaDescriptor(
      recipe: 'test',
      visualDescriptors: [
        for (var index = 0; index < frames.length; index++)
          Uint8List.fromList([index + 1]),
      ],
      subjects: frames.first,
      frameSubjects: frames,
      frameTimestampsMs: [
        for (var index = 0; index < frames.length; index++) index * 1000,
      ],
    );
  }

  test('subject score uses full confident vectors and best frame pair', () {
    final source = descriptor([
      const {'cat': 0.8, 'sky': 0.8},
      const {'cat': 0.8},
    ]);
    final candidate = descriptor([
      const {'cat': 0.8, 'dog': 0.8},
      const {'cat': 0.8, 'sky': 0.8},
    ]);

    final score = scorer.subjectScore(source, candidate);

    expect(score, isNotNull);
    expect(score!.sourceFrameIndex, 0);
    expect(score.candidateFrameIndex, 1);
    expect(score.sharedSubjects, ['cat', 'sky']);
    expect(score.similarity, closeTo(1, 0.0001));
  });

  test('subject score reports no concept for unrelated labels', () {
    final source = descriptor([
      const {'cat': 0.8},
    ]);
    final candidate = descriptor([
      const {'tree': 0.9},
    ]);

    expect(scorer.subjectScore(source, candidate), isNull);
  });
}
