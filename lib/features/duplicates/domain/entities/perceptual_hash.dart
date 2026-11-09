import '../../../media_library/domain/entities/media_entity.dart';

/// A perceptual (difference-hash) fingerprint of visual media.
///
/// The [hash] is a 64-bit dHash: the image is squashed to a fixed grid and each
/// bit records whether one cell is brighter than its right-hand neighbour.
/// Visually similar images — a resize, a re-encode, a lightly edited copy — land
/// a small [hammingDistance] apart, which is what the clusterer groups on.
class PerceptualHash {
  const PerceptualHash({
    required this.mediaId,
    required this.hash,
    required this.width,
    required this.height,
    required this.fingerprint,
  });

  /// The stable media id this hash was computed for.
  final String mediaId;

  /// 64-bit difference hash. May be negative — it is 64 raw bits, not a count.
  final int hash;

  /// Intrinsic pixel dimensions of the source image, kept for the keeper
  /// heuristic ("keep the highest resolution copy").
  final int width;
  final int height;

  /// Cheap change-detector: size and mtime of the file when it was hashed. A
  /// cached hash whose fingerprint still matches the file on disk is reused
  /// instead of decoding the image again.
  final String fingerprint;

  int get pixelCount => width * height;

  PerceptualHash copyWith({
    String? mediaId,
    int? hash,
    int? width,
    int? height,
    String? fingerprint,
  }) {
    return PerceptualHash(
      mediaId: mediaId ?? this.mediaId,
      hash: hash ?? this.hash,
      width: width ?? this.width,
      height: height ?? this.height,
      fingerprint: fingerprint ?? this.fingerprint,
    );
  }

  @override
  String toString() =>
      'PerceptualHash(mediaId: $mediaId, hash: $hash, ${width}x$height)';
}

/// The size+mtime fingerprint used to decide whether a cached hash is still
/// valid for the file on disk.
String perceptualFingerprint({
  required int size,
  required DateTime lastModified,
}) {
  return '${size}_${lastModified.millisecondsSinceEpoch}';
}

/// The source fingerprint for an image or the generated video-miniature recipe.
String visualPerceptualFingerprint({
  required MediaType mediaType,
  required int size,
  required DateTime lastModified,
}) {
  final source = perceptualFingerprint(size: size, lastModified: lastModified);
  return mediaType == MediaType.video ? 'video_thumbnail_v1_$source' : source;
}

/// The number of differing bits between two 64-bit hashes — the similarity
/// metric for dHash. Smaller means more alike (0 == identical grids).
///
/// Uses a branch-free SWAR popcount over the xor of the two hashes. Shifts
/// are unsigned (`>>>`) so the sign bit of a negative hash is counted like
/// any other bit, and every mask is a positive `int` constant so the result
/// is the exact 64-bit population count (0..64).
int hammingDistance(int a, int b) {
  var x = a ^ b;
  x = x - ((x >>> 1) & 0x5555555555555555);
  x = (x & 0x3333333333333333) + ((x >>> 2) & 0x3333333333333333);
  x = (x + (x >>> 4)) & 0x0F0F0F0F0F0F0F0F;
  return (x * 0x0101010101010101) >>> 56;
}
