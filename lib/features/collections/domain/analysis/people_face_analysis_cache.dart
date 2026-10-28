import 'people_face_analysis.dart';

/// Durable profile-scoped People detections and exact-revision descriptors.
abstract interface class PeopleFaceAnalysisCache {
  Future<PeopleFaceAnalysisProjection?> get({
    required String profileId,
    required String assetId,
    required String revision,
    required String modelVersion,
    required String recipe,
  });

  Future<void> put(PeopleFaceAnalysisProjection projection);

  /// Pages one visible directory's descriptors in anchor-ID order.
  Future<PeopleFaceDescriptorPage> pageDirectoryDescriptors({
    required String profileId,
    required String directoryId,
    required String modelVersion,
    required String recipe,
    String? afterAssetId,
    int limit = 256,
  });

  Future<void> deleteProfile({required String profileId});
}
