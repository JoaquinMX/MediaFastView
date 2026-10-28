import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mockito/mockito.dart';
import 'package:media_fast_view/features/full_screen/domain/entities/viewer_state_entity.dart';
import 'package:media_fast_view/features/full_screen/domain/paged_media_viewer_source.dart';
import 'package:media_fast_view/features/full_screen/presentation/view_models/full_screen_view_model.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';
import 'package:media_fast_view/features/settings/domain/entities/playback_settings.dart';
import 'package:media_fast_view/features/tagging/domain/entities/tag_entity.dart';

import '../mocks.dart';

void main() {
  test(
    'navigates a large collection with bounded windows and no directory scan',
    () async {
      final load = MockLoadMediaForViewingUseCase();
      final viewModel = _viewModel(load);
      addTearDown(viewModel.dispose);
      final source = _Source(100000);
      await viewModel.initializePaged(source, 'asset-450');
      expect(viewModel.currentDirectory, isNull);
      expect(
        (viewModel.state as FullScreenLoaded).currentMedia.bookmarkData,
        'bookmark-0',
      );
      for (var index = 0; index < 450; index++) {
        expect((await viewModel.nextMedia()).mediaAdvanced, isTrue);
        expect(
          (viewModel.state as FullScreenLoaded).mediaList.length,
          lessThanOrEqualTo(300),
        );
      }
      final state = viewModel.state as FullScreenLoaded;
      expect(state.currentMedia.id, 'media-900');
      expect(source.loads, lessThan(10));
      expect(state.currentMedia.bookmarkData, 'bookmark-0');
      await viewModel.previousMedia();
      expect(
        (viewModel.state as FullScreenLoaded).currentMedia.id,
        'media-899',
      );
      expect(
        (viewModel.state as FullScreenLoaded).currentMedia.bookmarkData,
        'bookmark-1',
      );
      verifyZeroInteractions(load);
    },
  );

  test(
    'unavailable item does not erase the stable window and deletion advances',
    () async {
      final viewModel = _viewModel(MockLoadMediaForViewingUseCase());
      addTearDown(viewModel.dispose);
      final source = _Source(500, unavailable: 150);
      await viewModel.initializePaged(source, 'asset-150');
      expect(viewModel.currentAssetAvailable, isFalse);
      expect(await viewModel.removeCurrentMedia(), isTrue);
      expect(
        (viewModel.state as FullScreenLoaded).currentMedia.id,
        'media-151',
      );
      expect(viewModel.currentAssetAvailable, isTrue);
    },
  );

  test(
    'failed organizational removal leaves the current asset unchanged',
    () async {
      final viewModel = _viewModel(MockLoadMediaForViewingUseCase());
      addTearDown(viewModel.dispose);
      final source = _OrganizationSource();
      await viewModel.initializePaged(source, 'asset-150');
      final removal = viewModel.removeCurrentMembership();
      source.removal.completeError(StateError('database unavailable'));
      await expectLater(removal, throwsStateError);
      expect(source.removedAsset, 'asset-150');
      expect(
        (viewModel.state as FullScreenLoaded).currentMedia.id,
        'media-150',
      );
    },
  );

  test(
    'organizational removal preserves a newly selected current asset',
    () async {
      final viewModel = _viewModel(MockLoadMediaForViewingUseCase());
      addTearDown(viewModel.dispose);
      final source = _OrganizationSource();
      await viewModel.initializePaged(source, 'asset-150');
      final removal = viewModel.removeCurrentMembership();
      await viewModel.nextMedia();
      source.removal.complete();
      expect(await removal, isTrue);
      expect(source.removedAsset, 'asset-150');
      expect(
        (viewModel.state as FullScreenLoaded).currentMedia.id,
        'media-151',
      );
    },
  );

  test(
    'late source result after disposal does not publish viewer state',
    () async {
      final viewModel = _viewModel(MockLoadMediaForViewingUseCase());
      final source = _DeferredSource();
      final initializing = viewModel.initializePaged(source, 'asset');
      await Future<void>.delayed(Duration.zero);
      viewModel.dispose();
      source.result.complete(
        PagedMediaViewerWindow(
          items: const <PagedMediaViewerItem>[],
          currentIndex: 0,
          hasEarlier: false,
          hasLater: false,
        ),
      );
      await initializing;
    },
  );
}

FullScreenViewModel _viewModel(MockLoadMediaForViewingUseCase load) {
  final favorites = MockFavoritesRepository();
  final tags = MockTagLookup();
  when(favorites.isFavorite(any)).thenAnswer((_) async => false);
  when(tags.getAllTags()).thenAnswer((_) async => const <TagEntity>[]);
  when(tags.getTagsByIds(any)).thenAnswer((_) async => const <TagEntity>[]);
  return FullScreenViewModel(
    load,
    MockFavoritesViewModel(),
    favorites,
    MockAssignTagUseCase(),
    tags,
    MockTagCacheRefresher(),
    const PlaybackSettings(
      autoplayVideos: false,
      loopVideos: false,
      startMuted: false,
    ),
  );
}

final class _Source implements PagedMediaViewerSource {
  _Source(this.total, {this.unavailable});
  final int total;
  final int? unavailable;
  var loads = 0;

  @override
  Future<PagedMediaViewerWindow> loadWindow(String anchorAssetId) async {
    loads++;
    final anchor = int.parse(anchorAssetId.split('-').last);
    final start = (anchor - 100).clamp(0, total);
    final end = (anchor + 101).clamp(0, total);
    return PagedMediaViewerWindow(
      items: <PagedMediaViewerItem>[
        for (var index = start; index < end; index++)
          PagedMediaViewerItem(
            assetId: 'asset-$index',
            available: index != unavailable,
            media: MediaEntity(
              id: 'media-$index',
              path: '/root-${index % 2}/$index.jpg',
              name: '$index.jpg',
              type: MediaType.image,
              size: 10,
              lastModified: DateTime.utc(2026),
              tagIds: const <String>[],
              directoryId: 'root-${index % 2}',
              bookmarkData: 'bookmark-${index % 2}',
            ),
          ),
      ],
      currentIndex: anchor - start,
      hasEarlier: start > 0,
      hasLater: end < total,
    );
  }
}

final class _DeferredSource implements PagedMediaViewerSource {
  final Completer<PagedMediaViewerWindow> result =
      Completer<PagedMediaViewerWindow>();

  @override
  Future<PagedMediaViewerWindow> loadWindow(String anchorAssetId) =>
      result.future;
}

final class _OrganizationSource
    implements OrganizationalPagedMediaViewerSource {
  final _Source _source = _Source(500);
  final Completer<void> removal = Completer<void>();
  String? removedAsset;

  @override
  String get profileId => 'profile';

  @override
  Future<PagedMediaViewerWindow> loadWindow(String anchorAssetId) =>
      _source.loadWindow(anchorAssetId);

  @override
  Future<void> removeMember(String assetId) {
    removedAsset = assetId;
    return removal.future;
  }
}
