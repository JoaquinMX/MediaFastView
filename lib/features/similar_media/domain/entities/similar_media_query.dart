import '../../../media_library/domain/entities/media_entity.dart';
import 'similar_media_mode.dart';
import 'similar_media_source.dart';

/// Immutable input for one explicit similar-media query.
class SimilarMediaQuery {
  const SimilarMediaQuery({
    required this.source,
    required this.mode,
    int resultLimit = 100,
    this.mediaTypes = const <MediaType>{MediaType.image, MediaType.video},
  }) : resultLimit = resultLimit < 1
           ? 1
           : resultLimit > 100
           ? 100
           : resultLimit;

  final SimilarMediaSource source;
  final SimilarMediaMode mode;
  final int resultLimit;
  final Set<MediaType> mediaTypes;

  SimilarMediaQuery copyWith({
    SimilarMediaSource? source,
    SimilarMediaMode? mode,
    int? resultLimit,
    Set<MediaType>? mediaTypes,
  }) {
    return SimilarMediaQuery(
      source: source ?? this.source,
      mode: mode ?? this.mode,
      resultLimit: resultLimit ?? this.resultLimit,
      mediaTypes: mediaTypes ?? this.mediaTypes,
    );
  }
}
