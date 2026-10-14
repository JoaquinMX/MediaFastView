import '../../../duplicates/domain/entities/image_lookup_source.dart';

/// A single source for a similar-media query.
///
/// A null [timestampMs] asks native Vision to describe all useful sampled
/// scenes in a video. Supplying a timestamp limits the source to that frame.
class SimilarMediaSource {
  const SimilarMediaSource({required this.media, this.timestampMs});

  final ImageLookupSource media;
  final int? timestampMs;

  String get path => media.path;
  String get name => media.name;

  SimilarMediaSource copyWith({
    ImageLookupSource? media,
    int? timestampMs,
    bool clearTimestamp = false,
  }) {
    return SimilarMediaSource(
      media: media ?? this.media,
      timestampMs: clearTimestamp ? null : timestampMs ?? this.timestampMs,
    );
  }
}
