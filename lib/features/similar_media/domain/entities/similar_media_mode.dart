/// The two independent ways of finding media similar to a source.
enum SimilarMediaMode { visual, subject }

/// Native Vision revision used by both independent ranking modes.
const String similarMediaVisionRecipe =
    'vision-feature-print-revision1+classify-image-revision1-v2';

extension SimilarMediaModeX on SimilarMediaMode {
  /// The stable recipe sent to native Vision and persisted in cache keys.
  String get recipe => similarMediaVisionRecipe;

  String get label => switch (this) {
    SimilarMediaMode.visual => 'Visual similarity',
    SimilarMediaMode.subject => 'Subject & scene',
  };
}
