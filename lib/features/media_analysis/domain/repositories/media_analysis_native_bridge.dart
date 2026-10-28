import '../../../media_library/domain/entities/media_entity.dart';
import '../entities/media_analysis_description.dart';

/// Native Vision operations needed by shared media preparation.
abstract interface class MediaAnalysisNativeBridge {
  Future<MediaAnalysisDescription> describeMedia({
    required String requestId,
    required String path,
    required MediaType mediaType,
    String? bookmarkData,
    int? timestampMs,
  });

  Future<void> cancel(String requestId);
}
