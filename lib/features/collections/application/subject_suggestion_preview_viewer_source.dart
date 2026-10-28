import 'package:path/path.dart' as p;

import 'package:media_fast_view/features/collections/domain/analysis/subject_evidence.dart';
import 'package:media_fast_view/features/collections/domain/catalog/library_media_catalog.dart';
import 'package:media_fast_view/features/full_screen/domain/paged_media_viewer_source.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';

/// Supplies a bounded suggestion page to the viewer without organization tools.
final class SubjectSuggestionPreviewViewerSource
    implements PagedMediaViewerSource {
  SubjectSuggestionPreviewViewerSource({
    required this.profileId,
    required Iterable<SubjectCollectionCandidate> candidates,
    required LibraryMediaCatalog catalog,
    required String Function() activeProfileId,
  }) : _candidates = List<SubjectCollectionCandidate>.unmodifiable(candidates),
       _catalog = catalog,
       _activeProfileId = activeProfileId {
    if (_candidates.length > 50) {
      throw ArgumentError(
        'A suggestion viewer page may contain at most 50 items',
      );
    }
  }

  final String profileId;
  final List<SubjectCollectionCandidate> _candidates;
  final LibraryMediaCatalog _catalog;
  final String Function() _activeProfileId;

  @override
  Future<PagedMediaViewerWindow> loadWindow(String anchorAssetId) async {
    _ensureActiveProfile();
    final index = _candidates.indexWhere(
      (candidate) => candidate.assetId == anchorAssetId,
    );
    if (index < 0) {
      throw StateError('This suggestion candidate is no longer on the page.');
    }

    final currentByPath = await _catalog.resolvePaths(
      profileId: profileId,
      paths: _candidates.map((candidate) => candidate.path),
    );
    _ensureActiveProfile();
    final items = _candidates
        .map((candidate) {
          final current = currentByPath[candidate.path];
          final isCurrent =
              current != null && current.revision == candidate.revision;
          return PagedMediaViewerItem(
            assetId: candidate.assetId,
            available: isCurrent,
            media: MediaEntity(
              id: current?.mediaId ?? candidate.mediaId,
              path: candidate.path,
              name: current?.name ?? p.basename(candidate.path),
              type: current?.type ?? candidate.type,
              size: current?.size ?? candidate.size,
              lastModified: current?.lastModified ?? candidate.lastModified,
              tagIds: current?.tagIds ?? const <String>[],
              directoryId: current?.directoryId ?? candidate.directoryId,
              // Only the fresh, profile-scoped catalog result may grant access.
              bookmarkData: isCurrent ? current.bookmarkData : null,
            ),
          );
        })
        .toList(growable: false);
    return PagedMediaViewerWindow(
      items: items,
      currentIndex: index,
      hasEarlier: false,
      hasLater: false,
    );
  }

  void _ensureActiveProfile() {
    if (_activeProfileId() != profileId) {
      throw StateError('The active profile changed before this file opened.');
    }
  }
}
