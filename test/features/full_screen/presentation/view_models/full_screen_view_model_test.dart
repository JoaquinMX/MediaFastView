import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mockito/mockito.dart';

import 'package:media_fast_view/core/utils/batch_update_result.dart';
import 'package:media_fast_view/features/full_screen/domain/entities/viewer_state_entity.dart';
import 'package:media_fast_view/features/full_screen/presentation/view_models/full_screen_view_model.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';
import 'package:media_fast_view/features/media_library/presentation/models/directory_navigation_target.dart';
import 'package:media_fast_view/features/tagging/domain/entities/tag_entity.dart';
import 'package:media_fast_view/features/settings/domain/entities/playback_settings.dart';
import 'package:media_fast_view/shared/utils/tag_mutation_service.dart';
import 'package:media_fast_view/shared/utils/tag_usage_ranker.dart';

import '../mocks.dart';

void main() {
  late MockLoadMediaForViewingUseCase loadMediaForViewingUseCase;
  late MockFavoritesViewModel favoritesViewModel;
  late MockFavoritesRepository favoritesRepository;
  late MockAssignTagUseCase assignTagUseCase;
  late MockTagLookup tagLookup;
  late MockTagCacheRefresher tagCacheRefresher;
  late FullScreenViewModel viewModel;

  const playbackSettings = PlaybackSettings(
    autoplayVideos: false,
    loopVideos: false,
    startMuted: false,
  );

  setUp(() {
    loadMediaForViewingUseCase = MockLoadMediaForViewingUseCase();
    favoritesViewModel = MockFavoritesViewModel();
    favoritesRepository = MockFavoritesRepository();
    assignTagUseCase = MockAssignTagUseCase();
    tagLookup = MockTagLookup();
    tagCacheRefresher = MockTagCacheRefresher();

    viewModel = FullScreenViewModel(
      loadMediaForViewingUseCase,
      favoritesViewModel,
      favoritesRepository,
      assignTagUseCase,
      tagLookup,
      tagCacheRefresher,
      playbackSettings,
      tagUsageRanker: const TagUsageRanker(limit: 10),
    );
    addTearDown(viewModel.dispose);
  });

  MediaEntity media(
    String id, {
    MediaType type = MediaType.image,
    List<String> tagIds = const <String>[],
  }) {
    return MediaEntity(
      id: id,
      path: '/tmp/$id.jpg',
      name: '$id.jpg',
      type: type,
      size: 0,
      lastModified: DateTime(2024, 1, 1),
      tagIds: tagIds,
      directoryId: 'dir-1',
    );
  }

  FullScreenLoaded loadedState(List<MediaEntity> items, {int index = 0}) {
    return FullScreenLoaded(
      mediaList: items,
      currentIndex: index,
      isPlaying: false,
      isMuted: false,
      isLooping: false,
      playbackSpeed: 1.0,
      currentPosition: Duration.zero,
      totalDuration: Duration.zero,
      isFavorite: false,
      currentMediaTags: const <TagEntity>[],
      allTags: const <TagEntity>[],
      shortcutTags: const <TagEntity>[],
    );
  }

  void stubImmediateMetadata({bool favorite = false}) {
    when(favoritesRepository.isFavorite(any)).thenAnswer((_) async => favorite);
    when(tagLookup.getAllTags()).thenAnswer((_) async => const <TagEntity>[]);
  }

  test('toggleTagOnCurrentMedia adds tag and refreshes caches', () async {
    final item = media('media-1');
    final tag = TagEntity(
      id: 'tag-1',
      name: 'Favorite',
      color: 0xFF0000FF,
      createdAt: DateTime(2023, 1, 1),
    );

    viewModel.state = loadedState([item]);

    when(
      assignTagUseCase.assignTagToMedia(item.id, tag),
    ).thenAnswer((_) async {});
    when(tagLookup.getTagsByIds(['tag-1'])).thenAnswer((_) async => [tag]);
    when(tagLookup.refresh()).thenAnswer((_) async {});
    when(tagCacheRefresher.refresh()).thenAnswer((_) async {});

    final result = await viewModel.toggleTagOnCurrentMedia(tag);

    expect(result.outcome, TagMutationOutcome.added);
    final updatedState = viewModel.state as FullScreenLoaded;
    expect(updatedState.currentMedia.tagIds, ['tag-1']);
    expect(updatedState.currentMediaTags, [tag]);
    expect(updatedState.shortcutTags, [tag]);

    verify(assignTagUseCase.assignTagToMedia(item.id, tag)).called(1);
    verify(tagLookup.refresh()).called(1);
    verify(tagCacheRefresher.refresh()).called(1);
  });

  test(
    'timeline-only updates reuse the tagIds list; tag edits install a new one',
    () async {
      // Identity-select contract for the media-surface and metadata selects:
      // they watch the tagIds list instance (identity equality) instead of a
      // per-tick join, so ticks must reuse it and tag edits must replace it.
      final item = media('media-1');
      final tag = TagEntity(
        id: 'tag-1',
        name: 'Favorite',
        color: 0xFF0000FF,
        createdAt: DateTime(2023, 1, 1),
      );
      viewModel.state = loadedState([item]);

      final before = (viewModel.state as FullScreenLoaded).currentMedia.tagIds;
      viewModel.updateVideoPosition(const Duration(seconds: 1));
      viewModel.updateVideoDuration(const Duration(seconds: 5));
      viewModel.updatePlayingState(true);
      final afterTicks = viewModel.state as FullScreenLoaded;
      expect(afterTicks.currentPosition, const Duration(seconds: 1));
      expect(identical(afterTicks.currentMedia.tagIds, before), isTrue);

      when(
        assignTagUseCase.assignTagToMedia(item.id, tag),
      ).thenAnswer((_) async {});
      when(tagLookup.getTagsByIds(['tag-1'])).thenAnswer((_) async => [tag]);
      when(tagLookup.refresh()).thenAnswer((_) async {});
      when(tagCacheRefresher.refresh()).thenAnswer((_) async {});

      final result = await viewModel.toggleTagOnCurrentMedia(tag);
      expect(result.outcome, TagMutationOutcome.added);
      final afterEdit = viewModel.state as FullScreenLoaded;
      expect(afterEdit.currentMedia.tagIds, ['tag-1']);
      expect(identical(afterEdit.currentMedia.tagIds, before), isFalse);
    },
  );

  test(
    'setTagsForCurrentMedia with identical tags emits no new state',
    () async {
      // No-op saves keep the durable write + cache refreshes (they also pick
      // up external edits) but must not emit: identity-based selects would
      // otherwise rebuild once where the old join-based select would not.
      final item = media('media-1', tagIds: const ['tag-1']);
      viewModel.state = loadedState([item]);

      when(assignTagUseCase.setTagsForMedia(any, any)).thenAnswer(
        (_) async => const BatchUpdateResult(successfulIds: ['media-1']),
      );
      when(
        tagLookup.getTagsByIds(any),
      ).thenAnswer((_) async => const <TagEntity>[]);
      when(tagLookup.refresh()).thenAnswer((_) async {});
      when(tagCacheRefresher.refresh()).thenAnswer((_) async {});

      final before = viewModel.state;
      final result = await viewModel.setTagsForCurrentMedia(const ['tag-1']);

      expect(result.addedCount, 0);
      expect(result.removedCount, 0);
      expect(identical(viewModel.state, before), isTrue);
      verify(assignTagUseCase.setTagsForMedia(any, any)).called(1);
      verify(tagCacheRefresher.refresh()).called(1);
    },
  );

  test('toggleTagOnCurrentMedia removes tag and refreshes caches', () async {
    final tag = TagEntity(
      id: 'tag-1',
      name: 'Favorite',
      color: 0xFF0000FF,
      createdAt: DateTime(2023, 1, 1),
    );
    final item = media('media-1', tagIds: const ['tag-1']);

    viewModel.state = FullScreenLoaded(
      mediaList: [item],
      currentIndex: 0,
      isPlaying: false,
      isMuted: false,
      isLooping: false,
      playbackSpeed: 1.0,
      currentPosition: Duration.zero,
      totalDuration: Duration.zero,
      isFavorite: false,
      currentMediaTags: [tag],
      allTags: const <TagEntity>[],
      shortcutTags: [tag],
    );

    when(
      assignTagUseCase.removeTagFromMedia(item.id, tag),
    ).thenAnswer((_) async {});
    when(
      tagLookup.getTagsByIds(const <String>[]),
    ).thenAnswer((_) async => const <TagEntity>[]);
    when(tagLookup.refresh()).thenAnswer((_) async {});
    when(tagCacheRefresher.refresh()).thenAnswer((_) async {});

    final result = await viewModel.toggleTagOnCurrentMedia(tag);

    expect(result.outcome, TagMutationOutcome.removed);
    final updatedState = viewModel.state as FullScreenLoaded;
    expect(updatedState.currentMedia.tagIds, isEmpty);
    expect(updatedState.currentMediaTags, isEmpty);
    expect(updatedState.shortcutTags, isEmpty);

    verify(assignTagUseCase.removeTagFromMedia(item.id, tag)).called(1);
    verify(tagLookup.refresh()).called(1);
    verify(tagCacheRefresher.refresh()).called(1);
  });

  test('setTagsForCurrentMedia replaces tags and reports changes', () async {
    final originalTag = TagEntity(
      id: 'tag-1',
      name: 'Original',
      color: 0xFF0000FF,
      createdAt: DateTime(2023, 1, 1),
    );
    final replacementTag = TagEntity(
      id: 'tag-2',
      name: 'Replacement',
      color: 0xFF00FF00,
      createdAt: DateTime(2023, 6, 1),
    );
    final item = media('media-1', tagIds: const ['tag-1']);

    viewModel.state = FullScreenLoaded(
      mediaList: [item],
      currentIndex: 0,
      isPlaying: false,
      isMuted: false,
      isLooping: false,
      playbackSpeed: 1.0,
      currentPosition: Duration.zero,
      totalDuration: Duration.zero,
      isFavorite: false,
      currentMediaTags: [originalTag],
      allTags: const <TagEntity>[],
      shortcutTags: [originalTag],
    );

    when(
      assignTagUseCase.setTagsForMedia(['media-1'], ['tag-2', 'tag-1']),
    ).thenAnswer((_) async => BatchUpdateResult.empty);
    when(tagLookup.getTagsByIds(any)).thenAnswer((invocation) async {
      final ids = List<String>.from(invocation.positionalArguments.first);
      if (ids.length == 2 && ids.first == 'tag-2') {
        return [replacementTag, originalTag];
      }
      if (ids.length == 2 && ids.first == 'tag-1') {
        return [originalTag, replacementTag];
      }
      return const <TagEntity>[];
    });
    when(tagLookup.refresh()).thenAnswer((_) async {});
    when(tagCacheRefresher.refresh()).thenAnswer((_) async {});

    final result = await viewModel.setTagsForCurrentMedia([
      'tag-2',
      'tag-1',
      'tag-2',
    ]);

    expect(result.addedCount, 1);
    expect(result.removedCount, 0);

    final updatedState = viewModel.state as FullScreenLoaded;
    expect(updatedState.currentMedia.tagIds, ['tag-2', 'tag-1']);
    expect(updatedState.currentMediaTags, [replacementTag, originalTag]);
    expect(updatedState.shortcutTags, [originalTag, replacementTag]);

    verify(
      assignTagUseCase.setTagsForMedia(['media-1'], ['tag-2', 'tag-1']),
    ).called(1);
    verify(tagLookup.refresh()).called(1);
    verify(tagCacheRefresher.refresh()).called(1);
  });

  group('directory initialization ordering', () {
    test('favorite + tag snapshot start before either resolves, terminal state '
        'installed before initialize completes', () async {
      final items = [media('a'), media('b')];
      final favoriteGate = Completer<bool>();
      final tagGate = Completer<List<TagEntity>>();
      unawaited(
        Future.wait([
          favoriteGate.future,
          tagGate.future,
        ]).then((_) {}, onError: (_) {}),
      );
      when(
        favoritesRepository.isFavorite(any),
      ).thenAnswer((_) => favoriteGate.future);
      when(tagLookup.getAllTags()).thenAnswer((_) => tagGate.future);

      final initializing = viewModel.initialize('/dir', mediaList: items);
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);

      verify(favoritesRepository.isFavorite('a')).called(1);
      verify(tagLookup.getAllTags()).called(1);
      expect(viewModel.state, isA<FullScreenLoading>());

      favoriteGate.complete(true);
      tagGate.complete(const <TagEntity>[]);
      await initializing;

      final state = viewModel.state;
      expect(state, isA<FullScreenLoaded>());
      expect((state as FullScreenLoaded).isFavorite, isTrue);
      expect(state.mediaList, same(items));
      verifyZeroInteractions(loadMediaForViewingUseCase);
    });

    test('stale init completion cannot overwrite a newer init', () async {
      final first = [media('first-0'), media('first-1')];
      final second = [media('second-0')];
      final favoriteGate = Completer<bool>();
      final tagGate = Completer<List<TagEntity>>();
      when(
        favoritesRepository.isFavorite(any),
      ).thenAnswer((_) => favoriteGate.future);
      when(tagLookup.getAllTags()).thenAnswer((_) => tagGate.future);

      final stale = viewModel.initialize('/dir', mediaList: first);
      await Future<void>.delayed(Duration.zero);
      final current = viewModel.initialize('/dir', mediaList: second);
      await Future<void>.delayed(Duration.zero);

      favoriteGate.complete(false);
      tagGate.complete(const <TagEntity>[]);
      await current;
      await stale;

      final state = viewModel.state as FullScreenLoaded;
      expect(state.mediaList, same(second));
      expect(state.currentMedia.id, 'second-0');
    });

    test(
      'stale navigation commit is discarded after an intervening init',
      () async {
        stubImmediateMetadata();
        viewModel.state = loadedState([media('a'), media('b')]);

        final favoriteGate = Completer<bool>();
        final tagGate = Completer<List<TagEntity>>();
        when(
          favoritesRepository.isFavorite(any),
        ).thenAnswer((_) => favoriteGate.future);
        when(tagLookup.getAllTags()).thenAnswer((_) => tagGate.future);

        final navigating = viewModel.nextMedia();
        await Future<void>.delayed(Duration.zero);
        stubImmediateMetadata();
        await viewModel.initialize('/other', mediaList: [media('other-0')]);

        favoriteGate.complete(false);
        tagGate.complete(const <TagEntity>[]);
        final advanced = await navigating;

        expect(advanced.mediaAdvanced, isFalse);
        final state = viewModel.state as FullScreenLoaded;
        expect(state.currentMedia.id, 'other-0');
      },
    );

    test(
      'overlapping nextMedia commands serialize FIFO without loss',
      () async {
        stubImmediateMetadata();
        viewModel.state = loadedState([media('a'), media('b'), media('c')]);

        final first = viewModel.nextMedia();
        final second = viewModel.nextMedia();
        final results = await Future.wait([first, second]);

        expect(results.map((r) => r.mediaAdvanced), [isTrue, isTrue]);
        expect((viewModel.state as FullScreenLoaded).currentIndex, 2);
      },
    );

    test(
      'terminal error state is installed before initialize completes',
      () async {
        when(
          loadMediaForViewingUseCase.call(any, any),
        ).thenAnswer((_) async => throw StateError('disk gone'));

        await viewModel.initialize('/dir');

        expect(viewModel.state, isA<FullScreenError>());
      },
    );

    test('missing anchor reports an error without scanning further', () async {
      stubImmediateMetadata();

      await viewModel.initialize(
        '/dir',
        mediaList: [media('a')],
        initialMediaId: 'missing',
      );

      final state = viewModel.state;
      expect(state, isA<FullScreenError>());
      expect((state as FullScreenError).message, 'Initial media not found');
      verifyZeroInteractions(loadMediaForViewingUseCase);
      verifyNever(favoritesRepository.isFavorite(any));
    });

    test('empty media list reports no-media error', () async {
      stubImmediateMetadata();

      await viewModel.initialize('/dir', mediaList: const []);

      expect(viewModel.state, isA<FullScreenError>());
      expect((viewModel.state as FullScreenError).message, 'No media found');
    });

    test('permission failure maps to the revoked state', () async {
      when(loadMediaForViewingUseCase.call(any, any)).thenAnswer(
        (_) async => throw Exception('Operation not permitted (errno = 1)'),
      );

      await viewModel.initialize('/dir');

      expect(viewModel.state, isA<FullScreenPermissionRevoked>());
    });

    test('boundary next exposes the sibling directory target', () async {
      stubImmediateMetadata();
      const siblings = [
        DirectoryNavigationTarget(path: '/a', name: 'a'),
        DirectoryNavigationTarget(path: '/b', name: 'b'),
      ];

      await viewModel.initialize(
        '/a',
        mediaList: [media('a')],
        siblingDirectories: siblings,
        currentDirectoryIndex: 0,
      );
      final result = await viewModel.nextMedia();

      expect(result.mediaAdvanced, isFalse);
      expect(result.hasDirectoryOption, isTrue);
      expect(result.directoryTarget?.path, '/b');
    });

    test('goToMedia ignores out-of-range indexes without emitting', () async {
      stubImmediateMetadata();
      viewModel.state = loadedState([media('a'), media('b')]);
      var emissions = 0;
      final removeListener = viewModel.addListener(
        (_) => emissions++,
        fireImmediately: false,
      );
      addTearDown(removeListener);

      await viewModel.goToMedia(-1);
      await viewModel.goToMedia(99);
      await viewModel.goToMedia(0);

      expect(emissions, 0);
      expect((viewModel.state as FullScreenLoaded).currentIndex, 0);
    });
  });

  group('tick dedup + metadata reuse', () {
    test('duplicate ticks emit no state', () async {
      viewModel.state = loadedState([
        media('v', type: MediaType.video),
      ], index: 0);
      var emissions = 0;
      final removeListener = viewModel.addListener(
        (_) => emissions++,
        fireImmediately: false,
      );
      addTearDown(removeListener);

      viewModel.updateVideoPosition(const Duration(seconds: 3));
      expect(emissions, 1);
      viewModel.updateVideoPosition(const Duration(seconds: 3));
      expect(emissions, 1);

      viewModel.updateVideoDuration(const Duration(seconds: 10));
      expect(emissions, 2);
      viewModel.updateVideoDuration(const Duration(seconds: 10));
      expect(emissions, 2);

      viewModel.updatePlayingState(true);
      expect(emissions, 3);
      viewModel.updatePlayingState(true);
      expect(emissions, 3);

      viewModel.seekTo(const Duration(seconds: 3));
      expect(emissions, 3);
    });

    test('navigation reuses one snapshot per install, no list reads', () async {
      stubImmediateMetadata();
      await viewModel.initialize(
        '/dir',
        mediaList: [media('a'), media('b'), media('c')],
      );
      await viewModel.nextMedia();
      await viewModel.previousMedia();

      verify(tagLookup.getAllTags()).called(3);
      verifyNever(tagLookup.getTagsByIds(any));
    });
  });

  group('neighbor + removal regressions', () {
    test('neighbor getter only exposes adjacent available images', () async {
      stubImmediateMetadata();
      await viewModel.initialize(
        '/dir',
        mediaList: [
          media('img-0'),
          media('vid-1', type: MediaType.video),
          media('img-2'),
        ],
      );

      expect(viewModel.getNeighborMedia(0), isNull);
      expect(viewModel.getNeighborMedia(2), isNull);
      expect(viewModel.getNeighborMedia(-1), isNull);
      expect(viewModel.getNeighborMedia(1), isNull);

      await viewModel.goToMedia(2);
      expect(viewModel.getNeighborMedia(-1), isNull);
    });

    test('removeCurrentMembership is a no-op for directory sources', () async {
      stubImmediateMetadata();
      await viewModel.initialize('/dir', mediaList: [media('a')]);

      expect(viewModel.canRemoveCurrentMembership, isFalse);
      expect(await viewModel.removeCurrentMembership(), isFalse);
      expect((viewModel.state as FullScreenLoaded).currentMedia.id, 'a');
    });

    test('removeCurrentMedia advances then reports close at the end', () async {
      stubImmediateMetadata();
      await viewModel.initialize('/dir', mediaList: [media('a'), media('b')]);

      expect(await viewModel.removeCurrentMedia(), isTrue);
      expect((viewModel.state as FullScreenLoaded).currentMedia.id, 'b');
      expect(await viewModel.removeCurrentMedia(), isFalse);
    });

    test(
      'removal overlapped by initialization keeps the newer state',
      () async {
        stubImmediateMetadata();
        await viewModel.initialize('/dir', mediaList: [media('a'), media('b')]);

        // Hold the removal's metadata read open, then install a newer list.
        final favoriteGate = Completer<bool>();
        final tagGate = Completer<List<TagEntity>>();
        when(
          favoritesRepository.isFavorite(any),
        ).thenAnswer((_) => favoriteGate.future);
        when(tagLookup.getAllTags()).thenAnswer((_) => tagGate.future);

        final removal = viewModel.removeCurrentMedia();
        await Future<void>.delayed(Duration.zero);
        stubImmediateMetadata();
        await viewModel.initialize('/other', mediaList: [media('x')]);

        favoriteGate.complete(false);
        tagGate.complete(const <TagEntity>[]);
        // The stale removal commits nothing (and never proves the newer list
        // empty), so the viewer stays open on the initialized state.
        expect(await removal, isTrue);
        final state = viewModel.state as FullScreenLoaded;
        expect(state.mediaList.map((m) => m.id), ['x']);
        expect(state.currentMedia.id, 'x');
      },
    );
  });

  group('audio playback controls', () {
    FullScreenLoaded audioState({
      bool isPlaying = false,
      bool isMuted = false,
      bool isLooping = false,
      double playbackSpeed = 1.0,
    }) {
      final audio = media('audio-1', type: MediaType.audio);

      return FullScreenLoaded(
        mediaList: [audio],
        currentIndex: 0,
        isPlaying: isPlaying,
        isMuted: isMuted,
        isLooping: isLooping,
        playbackSpeed: playbackSpeed,
        currentPosition: Duration.zero,
        totalDuration: Duration.zero,
        isFavorite: false,
        currentMediaTags: const <TagEntity>[],
        allTags: const <TagEntity>[],
        shortcutTags: const <TagEntity>[],
      );
    }

    test('togglePlayPause flips isPlaying for audio', () {
      viewModel.state = audioState(isPlaying: false);
      viewModel.togglePlayPause();
      expect((viewModel.state as FullScreenLoaded).isPlaying, isTrue);
    });

    test('toggleMute flips isMuted for audio', () {
      viewModel.state = audioState(isMuted: false);
      viewModel.toggleMute();
      expect((viewModel.state as FullScreenLoaded).isMuted, isTrue);
    });

    test('toggleLoop flips isLooping for audio', () {
      viewModel.state = audioState(isLooping: false);
      viewModel.toggleLoop();
      expect((viewModel.state as FullScreenLoaded).isLooping, isTrue);
    });

    test('setPlaybackSpeed updates speed for audio', () {
      viewModel.state = audioState();
      viewModel.setPlaybackSpeed(2.0);
      expect((viewModel.state as FullScreenLoaded).playbackSpeed, 2.0);
    });

    test('setPlaybackSpeed snaps and clamps speed for audio', () {
      viewModel.state = audioState();

      viewModel.setPlaybackSpeed(2.6);
      expect((viewModel.state as FullScreenLoaded).playbackSpeed, 2.5);

      viewModel.setPlaybackSpeed(100);
      expect((viewModel.state as FullScreenLoaded).playbackSpeed, 16.0);

      viewModel.setPlaybackSpeed(0.1);
      expect((viewModel.state as FullScreenLoaded).playbackSpeed, 0.5);
    });

    test('setPlaybackSpeed ignores non-finite speed', () {
      viewModel.state = audioState(playbackSpeed: 2.0);

      viewModel.setPlaybackSpeed(double.nan);

      expect((viewModel.state as FullScreenLoaded).playbackSpeed, 2.0);
    });

    test('seekTo updates position for audio', () {
      viewModel.state = audioState();
      viewModel.seekTo(const Duration(seconds: 5));
      expect(
        (viewModel.state as FullScreenLoaded).currentPosition,
        const Duration(seconds: 5),
      );
    });

    test('playback toggles ignore still images', () {
      viewModel.state = loadedState([media('img', type: MediaType.image)]);

      viewModel.togglePlayPause();
      viewModel.toggleMute();
      viewModel.toggleLoop();

      final state = viewModel.state as FullScreenLoaded;
      expect(state.isPlaying, isFalse);
      expect(state.isMuted, isFalse);
      expect(state.isLooping, isFalse);
    });

    test('loop override pins looping against preference updates', () {
      final video = media('v', type: MediaType.video);
      viewModel.state = loadedState([video]);
      viewModel.toggleLoop();
      expect((viewModel.state as FullScreenLoaded).isLooping, isTrue);

      viewModel.updatePlaybackPreferences(
        const PlaybackSettings(
          autoplayVideos: false,
          loopVideos: false,
          startMuted: false,
        ),
      );

      expect((viewModel.state as FullScreenLoaded).isLooping, isTrue);
    });
  });
}
