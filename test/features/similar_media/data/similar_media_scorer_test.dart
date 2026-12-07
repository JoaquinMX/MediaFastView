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

  test('subject score normalizes over full confident vectors', () {
    final source = descriptor([
      const {'cat': 0.8, 'sky': 0.8},
    ]);
    final candidate = descriptor([
      const {'cat': 0.8, 'dog': 0.8},
    ]);

    final score = scorer.subjectScore(source, candidate);

    expect(score, isNotNull);
    // dot=0.64, |s|=|c|=sqrt(1.28); 0.64/1.28 = 0.5 computed independently.
    expect(score!.similarity, closeTo(0.5, 1e-9));
    expect(score.distance, closeTo(0.5, 1e-9));
    expect(score.sharedSubjects, ['cat']);
  });

  test('subject score keeps inclusive confidence threshold', () {
    final source = descriptor([
      const {'a': 0.2, 'b': 0.19},
    ]);
    final candidate = descriptor([
      const {'a': 0.2, 'b': 0.9},
    ]);

    final score = scorer.subjectScore(source, candidate);

    expect(score, isNotNull);
    // 'b' below threshold in source is excluded, so only 'a' is shared:
    // dot=0.04, |s|=0.2, |c|=sqrt(0.85); sim=0.21693... computed independently.
    expect(score!.sharedSubjects, ['a']);
    expect(score.similarity, closeTo(0.2169304578, 1e-9));
    expect(score.distance, closeTo(0.7830695422, 1e-9));
  });

  test('subject score excludes sub-threshold magnitudes entirely', () {
    final source = descriptor([
      const {'dim': 0.19},
    ]);
    final candidate = descriptor([
      const {'dim': 0.19},
    ]);

    expect(scorer.subjectScore(source, candidate), isNull);
  });

  test('subject score falls back to aggregate subjects', () {
    final source = SimilarMediaDescriptor(
      recipe: 'test',
      visualDescriptors: [
        Uint8List.fromList([1]),
      ],
      subjects: const {'cat': 0.9},
      frameSubjects: const <Map<String, double>>[],
      frameTimestampsMs: const <int?>[7000],
    );
    final candidate = SimilarMediaDescriptor(
      recipe: 'test',
      visualDescriptors: [
        Uint8List.fromList([2]),
      ],
      subjects: const {'cat': 0.9},
      frameSubjects: const <Map<String, double>>[],
      frameTimestampsMs: const <int?>[8000],
    );

    final score = scorer.subjectScore(source, candidate);

    expect(score, isNotNull);
    expect(score!.similarity, closeTo(1, 1e-9));
    expect(score.distance, 0);
    expect(score.sourceFrameIndex, 0);
    expect(score.candidateFrameIndex, 0);
  });

  test('subject score keeps first source-major pair on ties', () {
    final source = descriptor([
      const {'cat': 0.8},
      const {'cat': 0.8},
    ]);
    final candidate = descriptor([
      const {'cat': 0.8},
      const {'cat': 0.8},
    ]);

    final score = scorer.subjectScore(source, candidate);

    expect(score, isNotNull);
    expect(score!.distance, 0);
    expect(score.sourceFrameIndex, 0);
    expect(score.candidateFrameIndex, 0);
  });

  test('subject score sorts shared labels', () {
    final source = descriptor([
      const {'zebra': 0.8, 'apple': 0.8, 'mango': 0.8},
    ]);
    final candidate = descriptor([
      const {'mango': 0.8, 'zebra': 0.8, 'apple': 0.8},
    ]);

    final score = scorer.subjectScore(source, candidate);

    expect(score, isNotNull);
    expect(score!.sharedSubjects, ['apple', 'mango', 'zebra']);
    expect(score.similarity, closeTo(1, 1e-9));
  });

  test('subject score prefers a later perfect pair', () {
    final source = descriptor([
      const {'cat': 0.8, 'dog': 0.8},
      const {'cat': 0.9},
    ]);
    final candidate = descriptor([
      const {'dog': 0.8},
      const {'cat': 0.9},
    ]);

    final score = scorer.subjectScore(source, candidate);

    expect(score, isNotNull);
    // Pair (0,0) shares only 'dog' with distance ~0.2929 while pair (1,0)
    // is disjoint, so the later perfect pair (1,1) must win.
    expect(score!.sourceFrameIndex, 1);
    expect(score.candidateFrameIndex, 1);
    expect(score.distance, 0);
    expect(score.similarity, closeTo(1, 1e-9));
  });

  test('prepared source matches direct scoring', () {
    final source = descriptor([
      const {'cat': 0.8, 'sky': 0.8},
      const {'cat': 0.8},
    ]);
    final candidate = descriptor([
      const {'cat': 0.8, 'dog': 0.8},
      const {'cat': 0.8, 'sky': 0.8},
    ]);

    final prepared = scorer.prepareSourceSubjects(source);
    final viaPrepared = scorer.subjectScoreWithPreparedSource(
      prepared,
      candidate,
    );
    final direct = scorer.subjectScore(source, candidate);

    expect(viaPrepared, isNotNull);
    expect(direct, isNotNull);
    expect(viaPrepared!.distance, direct!.distance);
    expect(viaPrepared.similarity, direct.similarity);
    expect(viaPrepared.sharedSubjects, direct.sharedSubjects);
    expect(viaPrepared.sourceFrameIndex, direct.sourceFrameIndex);
    expect(viaPrepared.candidateFrameIndex, direct.candidateFrameIndex);
  });
}
