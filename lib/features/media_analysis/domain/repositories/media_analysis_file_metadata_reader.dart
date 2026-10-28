import '../entities/media_analysis_preparation.dart';

/// Reads the current filesystem identity while holding any bookmark scope.
abstract interface class MediaAnalysisFileMetadataReader {
  Future<MediaAnalysisFileMetadata?> read({
    required String path,
    String? bookmarkData,
  });
}
