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
import '../../support/full_screen_test_fakes.dart';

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
      final emitted = <FullScreenState>[];
      viewModel.addListener(emitted.add, fireImmediately: false);
      final initializing = viewModel.initializePaged(source, 'asset');
      await Future<void>.delayed(Duration.zero);
      expect(emitted, hasLength(1));
      expect(emitted.single, isA<FullScreenLoading>());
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
      // No Loaded (or any other) state was published after disposal; the
      // late window was discarded by the generation/mounted guards. The
      // state itself is never read after dispose (StateNotifier forbids it).
      expect(emitted, hasLength(1));
      expect(emitted.whereType<FullScreenLoaded>(), isEmpty);
    },
  );

  test(
    'local steps complete while a boundary refill stays unresolved',
    () async {
      final viewModel = _viewModel(MockLoadMediaForViewingUseCase());
      addTearDown(viewModel.dispose);
      final held = Completer<PagedMediaViewerWindow>();
      var calls = 0;
      final source = CountingPagedSource(
        onLoad: (anchor) {
          calls++;
          if (calls == 1) {
            return Future.value(windowAround(total: 20, anchor: 5, radius: 2));
          }
          return held.future;
        },
      );

      await viewModel.initializePaged(source, 'asset-5');
      expect((viewModel.state as FullScreenLoaded).currentMedia.id, 'media-5');

      final advancing = await viewModel.nextMedia();
      expect(advancing.mediaAdvanced, isTrue);
      expect((viewModel.state as FullScreenLoaded).currentMedia.id, 'media-6');
      expect(calls, 2);
      expect(held.isCompleted, isFalse);

      final second = await viewModel.nextMedia();
      expect(second.mediaAdvanced, isTrue);
      expect(calls, 2);
      unawaited(held.future.then((_) {}, onError: (_) {}));
      held.complete(windowAround(total: 20, anchor: 7, radius: 2));
      await Future<void>.delayed(Duration.zero);
      expect((viewModel.state as FullScreenLoaded).currentMedia.id, 'media-7');
    },
  );

  test('overlapping boundary steps share one in-flight refill', () async {
    final viewModel = _viewModel(MockLoadMediaForViewingUseCase());
    addTearDown(viewModel.dispose);
    final refill = Completer<PagedMediaViewerWindow>();
    var calls = 0;
    final source = CountingPagedSource(
      onLoad: (anchor) {
        calls++;
        if (calls == 1) {
          return Future.value(
            PagedMediaViewerWindow(
              items: [testWindowItem(0)],
              currentIndex: 0,
              hasEarlier: false,
              hasLater: true,
            ),
          );
        }
        return refill.future;
      },
    );

    await viewModel.initializePaged(source, 'asset-0');
    final first = viewModel.nextMedia();
    await Future<void>.delayed(Duration.zero);
    final second = viewModel.nextMedia();
    await Future<void>.delayed(Duration.zero);
    expect(calls, 2);

    refill.complete(
      PagedMediaViewerWindow(
        items: [testWindowItem(0), testWindowItem(1)],
        currentIndex: 0,
        hasEarlier: false,
        hasLater: true,
      ),
    );
    final results = await Future.wait([first, second]);

    expect(calls, 2);
    expect(results.where((r) => r.mediaAdvanced), hasLength(1));
    expect((viewModel.state as FullScreenLoaded).currentMedia.id, 'media-1');
  });

  test(
    'overlapping directory navigation advances twice without loss',
    () async {
      final load = MockLoadMediaForViewingUseCase();
      final viewModel = _viewModel(load);
      addTearDown(viewModel.dispose);
      await viewModel.initialize(
        '/dir',
        mediaList: [
          testMedia(id: 'a'),
          testMedia(id: 'b'),
          testMedia(id: 'c'),
        ],
      );

      final results = await Future.wait([
        viewModel.nextMedia(),
        viewModel.nextMedia(),
      ]);

      expect(results.every((r) => r.mediaAdvanced), isTrue);
      expect((viewModel.state as FullScreenLoaded).currentIndex, 2);
      verifyZeroInteractions(load);
    },
  );

  test('source replacement discards the stale window', () async {
    final viewModel = _viewModel(MockLoadMediaForViewingUseCase());
    addTearDown(viewModel.dispose);
    final slow = Completer<PagedMediaViewerWindow>();
    final sourceA = CountingPagedSource(onLoad: (_) => slow.future);
    final sourceB = CountingPagedSource(
      onLoad: (_) async => windowAround(total: 10, anchor: 9, radius: 2),
    );

    final stale = viewModel.initializePaged(sourceA, 'asset-1');
    await Future<void>.delayed(Duration.zero);
    await viewModel.initializePaged(sourceB, 'asset-9');
    slow.complete(windowAround(total: 10, anchor: 1, radius: 2));
    await stale;

    expect((viewModel.state as FullScreenLoaded).currentMedia.id, 'media-9');
  });

  test('failed init surfaces an error and a later init recovers', () async {
    final viewModel = _viewModel(MockLoadMediaForViewingUseCase());
    addTearDown(viewModel.dispose);
    final failing = CountingPagedSource(
      onLoad: (_) async => throw StateError('collection gone'),
    );

    await viewModel.initializePaged(failing, 'asset-0');
    expect(viewModel.state, isA<FullScreenError>());

    final recovering = CountingPagedSource(
      onLoad: (_) async => windowAround(total: 10, anchor: 3, radius: 2),
    );
    await viewModel.initializePaged(recovering, 'asset-3');
    expect((viewModel.state as FullScreenLoaded).currentMedia.id, 'media-3');
  });

  test('empty window installs the collection-empty error', () async {
    final viewModel = _viewModel(MockLoadMediaForViewingUseCase());
    addTearDown(viewModel.dispose);
    final source = CountingPagedSource(
      onLoad: (_) async => PagedMediaViewerWindow(
        items: const <PagedMediaViewerItem>[],
        currentIndex: 0,
        hasEarlier: false,
        hasLater: false,
      ),
    );

    await viewModel.initializePaged(source, 'asset-0');

    final state = viewModel.state;
    expect(state, isA<FullScreenError>());
    expect(
      (state as FullScreenError).message,
      'This collection has no remaining members.',
    );
  });

  test('availability gates neighbors without blocking navigation', () async {
    final viewModel = _viewModel(MockLoadMediaForViewingUseCase());
    addTearDown(viewModel.dispose);
    final source = CountingPagedSource(
      onLoad: (_) async =>
          windowAround(total: 10, anchor: 4, radius: 2, unavailable: const {5}),
    );

    await viewModel.initializePaged(source, 'asset-4');
    expect(viewModel.currentAssetAvailable, isTrue);
    expect(viewModel.getNeighborMedia(1), isNull);
    expect(viewModel.getNeighborMedia(-1)?.id, 'media-3');

    expect((await viewModel.nextMedia()).mediaAdvanced, isTrue);
    expect((viewModel.state as FullScreenLoaded).currentMedia.id, 'media-5');
    expect(viewModel.currentAssetAvailable, isFalse);
  });

  test('non-organizational removal returns false', () async {
    final viewModel = _viewModel(MockLoadMediaForViewingUseCase());
    addTearDown(viewModel.dispose);
    final source = CountingPagedSource(
      onLoad: (_) async => windowAround(total: 10, anchor: 4, radius: 2),
    );

    await viewModel.initializePaged(source, 'asset-4');

    expect(viewModel.canRemoveCurrentMembership, isFalse);
    expect(await viewModel.removeCurrentMembership(), isFalse);
    expect((viewModel.state as FullScreenLoaded).currentMedia.id, 'media-4');
  });

  test('paged goTo resolves within the window with no scan', () async {
    final load = MockLoadMediaForViewingUseCase();
    final viewModel = _viewModel(load);
    addTearDown(viewModel.dispose);
    final source = CountingPagedSource(
      onLoad: (anchor) async => windowAround(total: 50, anchor: 25, radius: 5),
    );

    await viewModel.initializePaged(source, 'asset-25');
    final before = source.loads;
    await viewModel.goToMedia(2);

    expect((viewModel.state as FullScreenLoaded).currentIndex, 2);
    expect(source.loads, before);
    verifyZeroInteractions(load);
  });

  test('boundary refill recomputes shortcut tags for the new window', () async {
    final tag1 = TagEntity(
      id: 't1',
      name: 't1',
      color: 0xFF0000FF,
      createdAt: DateTime.utc(2023),
    );
    final tag2 = TagEntity(
      id: 't2',
      name: 't2',
      color: 0xFF00FF00,
      createdAt: DateTime.utc(2023),
    );
    final favorites = MockFavoritesRepository();
    final tags = MockTagLookup();
    when(favorites.isFavorite(any)).thenAnswer((_) async => false);
    when(tags.getAllTags()).thenAnswer((_) async => [tag1, tag2]);
    when(tags.getTagsByIds(any)).thenAnswer((_) async => const <TagEntity>[]);
    final viewModel = FullScreenViewModel(
      MockLoadMediaForViewingUseCase(),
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
    addTearDown(viewModel.dispose);

    MediaEntity item(String id, String tagId) => MediaEntity(
      id: id,
      path: '/root/$id.jpg',
      name: '$id.jpg',
      type: MediaType.image,
      size: 10,
      lastModified: DateTime.utc(2026),
      tagIds: <String>[tagId],
      directoryId: 'dir-1',
    );
    PagedMediaViewerItem windowItem(String id, String tagId) =>
        PagedMediaViewerItem(
          assetId: 'asset-$id',
          available: true,
          media: item(id, tagId),
        );

    // A single-item window: stepping forward forces a boundary refill whose
    // membership differs from the installed window.
    final first = PagedMediaViewerWindow(
      items: [windowItem('m0', 't1')],
      currentIndex: 0,
      hasEarlier: false,
      hasLater: true,
    );
    final refilled = PagedMediaViewerWindow(
      items: [
        windowItem('m0', 't1'),
        windowItem('m1', 't2'),
        windowItem('m2', 't2'),
      ],
      currentIndex: 0,
      hasEarlier: false,
      hasLater: true,
    );
    var calls = 0;
    final source = CountingPagedSource(
      onLoad: (_) async => calls++ == 0 ? first : refilled,
    );

    await viewModel.initializePaged(source, 'asset-m0');
    expect(
      (viewModel.state as FullScreenLoaded).shortcutTags.map((t) => t.id),
      ['t1'],
    );

    expect((await viewModel.nextMedia()).mediaAdvanced, isTrue);
    final loaded = viewModel.state as FullScreenLoaded;
    expect(loaded.currentMedia.id, 'm1');
    // t2 appears twice in the refilled window and outranks t1: the commit
    // recomputes from the new window instead of reusing the stale cache.
    expect(loaded.shortcutTags.map((t) => t.id), ['t2', 't1']);
  });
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
