import 'package:path/path.dart' as p;

import 'package:media_fast_view/features/collections/domain/analysis/subject_evidence.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';
import 'package:media_fast_view/features/media_library/presentation/models/directory_preview.dart';

/// Converts a current suggestion result into the existing lazy thumbnail input.
MediaEntity subjectCandidateMedia(SubjectCollectionCandidate candidate) =>
    MediaEntity(
      id: candidate.mediaId,
      path: candidate.path,
      name: p.basename(candidate.path),
      type: candidate.type,
      size: candidate.size,
      lastModified: candidate.lastModified,
      tagIds: const <String>[],
      directoryId: candidate.directoryId,
      bookmarkData: candidate.bookmarkData,
    );

/// Builds a collage from up to four unique, current candidate files.
List<DirectoryPreview> subjectCandidatePreviews(
  Iterable<SubjectCollectionCandidate> candidates,
) {
  final previews = <DirectoryPreview>[];
  final seenAssetIds = <String>{};
  final seenMediaIds = <String>{};
  for (final candidate in candidates) {
    if (previews.length == 4 ||
        !seenAssetIds.add(candidate.assetId) ||
        !seenMediaIds.add(candidate.mediaId)) {
      continue;
    }
    previews.add(
      DirectoryCustomPreview(
        media: subjectCandidateMedia(candidate),
        bookmarkData: candidate.bookmarkData,
      ),
    );
  }
  return List<DirectoryPreview>.unmodifiable(previews);
}

/// Formats the strongest sampled video frame as a short, visible caption.
String formatSubjectEvidenceTimestamp(int milliseconds) {
  final totalSeconds = milliseconds ~/ 1000;
  final hours = totalSeconds ~/ 3600;
  final minutes = (totalSeconds % 3600) ~/ 60;
  final seconds = totalSeconds % 60;
  String twoDigit(int value) => value.toString().padLeft(2, '0');
  if (hours > 0) {
    return '${twoDigit(hours)}:${twoDigit(minutes)}:${twoDigit(seconds)}';
  }
  return '${twoDigit(minutes)}:${twoDigit(seconds)}';
}
