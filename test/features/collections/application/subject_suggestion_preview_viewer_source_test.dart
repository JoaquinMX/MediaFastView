import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/features/collections/application/subject_suggestion_preview_viewer_source.dart';
import 'package:media_fast_view/features/collections/domain/analysis/subject_evidence.dart';
import 'package:media_fast_view/features/collections/domain/catalog/library_media_catalog.dart';
import 'package:media_fast_view/features/full_screen/domain/paged_media_viewer_source.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';

void main() {
  test(
    'resolves only the bounded page using fresh profile bookmarks',
    () async {
      final image = _candidate(
        assetId: 'image-1',
        path: '/profile-one/image.jpg',
        revision: 'revision-1',
        type: MediaType.image,
      );
      final video = _candidate(
        assetId: 'video-1',
        path: '/profile-one/video.mp4',
        revision: 'revision-2',
        type: MediaType.video,
        bestVideoTimestampMs: 123000,
      );
      final catalog = _Catalog(<String, LibraryCatalogAsset>{
        image.path: _current(image, bookmarkData: 'fresh-image-grant'),
        video.path: _current(video, bookmarkData: 'fresh-video-grant'),
      });
      final source = _source(
        candidates: <SubjectCollectionCandidate>[image, video],
        catalog: catalog,
      );

      final window = await source.loadWindow(video.assetId);

      expect(window.items, hasLength(2));
      expect(window.currentIndex, 1);
      expect(window.hasEarlier, isFalse);
      expect(window.hasLater, isFalse);
      expect(catalog.lastProfileId, 'profile-one');
      expect(catalog.lastResolvedPaths, <String>[image.path, video.path]);
      expect(window.items[0].media.bookmarkData, 'fresh-image-grant');
      expect(window.items[1].media.bookmarkData, 'fresh-video-grant');
      expect(window.items[1].media.type, MediaType.video);
      expect(window.items[1].available, isTrue);
      expect(source, isNot(isA<OrganizationalPagedMediaViewerSource>()));
    },
  );

  test(
    'marks changed revisions unavailable without reusing old grants',
    () async {
      final candidate = _candidate(
        assetId: 'image-1',
        path: '/profile-one/image.jpg',
        revision: 'old-revision',
        type: MediaType.image,
      );
      final catalog = _Catalog(<String, LibraryCatalogAsset>{
        candidate.path: _current(
          candidate,
          revision: 'new-revision',
          bookmarkData: 'fresh-but-changed-grant',
        ),
      });
      final source = _source(
        candidates: <SubjectCollectionCandidate>[candidate],
        catalog: catalog,
      );

      final window = await source.loadWindow(candidate.assetId);

      expect(window.items.single.available, isFalse);
      expect(window.items.single.media.bookmarkData, isNull);
    },
  );

  test('profile change prevents resolution and opening', () async {
    final candidate = _candidate(
      assetId: 'image-1',
      path: '/profile-one/image.jpg',
      revision: 'revision-1',
      type: MediaType.image,
    );
    final catalog = _Catalog(<String, LibraryCatalogAsset>{});
    final source = _source(
      candidates: <SubjectCollectionCandidate>[candidate],
      catalog: catalog,
      activeProfileId: 'profile-two',
    );

    await expectLater(
      source.loadWindow(candidate.assetId),
      throwsA(isA<StateError>()),
    );
    expect(catalog.resolveCalls, 0);
  });

  test(
    'profile change during fresh resolution rejects the loaded window',
    () async {
      final candidate = _candidate(
        assetId: 'image-1',
        path: '/profile-one/image.jpg',
        revision: 'revision-1',
        type: MediaType.image,
      );
      var activeProfileId = 'profile-one';
      final catalog =
          _Catalog(<String, LibraryCatalogAsset>{
              candidate.path: _current(
                candidate,
                bookmarkData: 'old-profile-grant',
              ),
            })
            ..onResolve = () {
              activeProfileId = 'profile-two';
            };
      final source = SubjectSuggestionPreviewViewerSource(
        profileId: 'profile-one',
        candidates: <SubjectCollectionCandidate>[candidate],
        catalog: catalog,
        activeProfileId: () => activeProfileId,
      );

      await expectLater(
        source.loadWindow(candidate.assetId),
        throwsA(isA<StateError>()),
      );
      expect(catalog.resolveCalls, 1);
    },
  );

  test(
    'viewer source rejects a page larger than the candidate query limit',
    () {
      final candidate = _candidate(
        assetId: 'image-1',
        path: '/profile-one/image.jpg',
        revision: 'revision-1',
        type: MediaType.image,
      );
      expect(
        () => _source(
          candidates: List<SubjectCollectionCandidate>.filled(51, candidate),
          catalog: _Catalog(<String, LibraryCatalogAsset>{}),
        ),
        throwsArgumentError,
      );
    },
  );
}

SubjectSuggestionPreviewViewerSource _source({
  required Iterable<SubjectCollectionCandidate> candidates,
  required _Catalog catalog,
  String activeProfileId = 'profile-one',
}) => SubjectSuggestionPreviewViewerSource(
  profileId: 'profile-one',
  candidates: candidates,
  catalog: catalog,
  activeProfileId: () => activeProfileId,
);

SubjectCollectionCandidate _candidate({
  required String assetId,
  required String path,
  required String revision,
  required MediaType type,
  int? bestVideoTimestampMs,
}) => SubjectCollectionCandidate(
  assetId: assetId,
  mediaId: 'media-$assetId',
  path: path,
  revision: revision,
  type: type,
  size: 100,
  lastModified: DateTime.utc(2026),
  directoryId: 'directory-one',
  bookmarkData: 'stale-candidate-grant',
  visionLabel: 'mountain',
  recipe: 'vision-recipe',
  confidence: 0.8,
  strength: SubjectCandidateStrength.strong,
  bestVideoTimestampMs: bestVideoTimestampMs,
);

LibraryCatalogAsset _current(
  SubjectCollectionCandidate candidate, {
  String? revision,
  String? bookmarkData,
}) => LibraryCatalogAsset(
  mediaId: 'current-${candidate.mediaId}',
  path: candidate.path,
  name: candidate.path.split('/').last,
  revision: revision ?? candidate.revision,
  type: candidate.type,
  size: candidate.size,
  lastModified: candidate.lastModified,
  directoryId: candidate.directoryId,
  bookmarkData: bookmarkData,
);

final class _Catalog extends Fake implements LibraryMediaCatalog {
  _Catalog(this.assets);

  final Map<String, LibraryCatalogAsset> assets;
  int resolveCalls = 0;
  String? lastProfileId;
  List<String> lastResolvedPaths = const <String>[];
  void Function()? onResolve;

  @override
  Future<Map<String, LibraryCatalogAsset>> resolvePaths({
    required String profileId,
    required Iterable<String> paths,
    List<String> rootDirectoryIds = const <String>[],
  }) async {
    resolveCalls++;
    lastProfileId = profileId;
    lastResolvedPaths = paths.toList(growable: false);
    onResolve?.call();
    return <String, LibraryCatalogAsset>{
      for (final path in lastResolvedPaths)
        if (assets[path] case final asset?) path: asset,
    };
  }
}
