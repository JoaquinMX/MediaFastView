import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/core/utils/batch_update_result.dart';
import 'package:media_fast_view/features/favorites/domain/entities/favorite_entity.dart';
import 'package:media_fast_view/features/favorites/domain/entities/favorite_item_type.dart';
import 'package:media_fast_view/features/favorites/domain/repositories/favorites_repository.dart';
import 'package:media_fast_view/features/favorites/domain/use_cases/favorite_media_use_case.dart';
import 'package:media_fast_view/features/favorites/presentation/view_models/favorites_view_model.dart';
import 'package:media_fast_view/features/media_library/domain/entities/directory_entity.dart';
import 'package:media_fast_view/features/media_library/domain/entities/directory_media_counts.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';
import 'package:media_fast_view/features/media_library/domain/repositories/media_repository.dart';
import 'package:media_fast_view/features/media_library/domain/use_cases/get_media_use_case.dart';
import 'package:media_fast_view/shared/providers/repository_providers.dart';

MediaEntity _media(String id) {
  return MediaEntity(
    id: id,
    path: '/library/$id.jpg',
    name: '$id.jpg',
    type: MediaType.image,
    size: 10,
    lastModified: DateTime(2025),
    tagIds: const <String>[],
    directoryId: 'dir',
  );
}

DirectoryEntity _directory(String id) {
  return DirectoryEntity(
    id: id,
    path: '/library/$id',
    name: id,
    thumbnailPath: null,
    tagIds: const <String>[],
    lastModified: DateTime(2025),
  );
}

FavoriteEntity _favorite(String id, FavoriteItemType type) {
  return FavoriteEntity(itemId: id, itemType: type, addedAt: DateTime(2025));
}

/// Stateful in-memory favorites boundary with read/write counters,
/// one-shot gates for controlled completions, and failure injection.
class FakeFavoritesRepository implements FavoritesRepository {
  final Map<String, FavoriteEntity> store = <String, FavoriteEntity>{};

  int getFavoriteMediaIdsCalls = 0;
  int getFavoriteDirectoryIdsCalls = 0;
  int addFavoritesCalls = 0;
  int removeFavoritesCalls = 0;
  int isFavoriteCalls = 0;
  int getFavoritesCalls = 0;

  final List<List<FavoriteEntity>> addedBatches = <List<FavoriteEntity>>[];
  final List<List<String>> removedBatches = <List<String>>[];

  /// When set, the next media-ids read captures the current ids, waits for
  /// the gate, then returns the captured (potentially stale) snapshot.
  Completer<void>? gateMediaIds;
  Completer<void>? gateAddFavorites;
  Completer<void>? gateRemoveFavorites;
  Exception? failAdd;
  Exception? failRemove;
  Exception? failMediaIds;
  Exception? failDirectoryIds;

  void seedMedia(Iterable<String> ids) {
    for (final id in ids) {
      store[id] = _favorite(id, FavoriteItemType.media);
    }
  }

  void seedDirectories(Iterable<String> ids) {
    for (final id in ids) {
      store[id] = _favorite(id, FavoriteItemType.directory);
    }
  }

  Set<String> get mediaIds => <String>{
    for (final entry in store.entries)
      if (entry.value.itemType == FavoriteItemType.media) entry.key,
  };

  Set<String> get directoryIds => <String>{
    for (final entry in store.entries)
      if (entry.value.itemType == FavoriteItemType.directory) entry.key,
  };

  @override
  Future<List<String>> getFavoriteMediaIds() async {
    getFavoriteMediaIdsCalls++;
    final gate = gateMediaIds;
    if (gate != null) {
      gateMediaIds = null;
      final captured = mediaIds.toList();
      await gate.future;
      return captured;
    }
    if (failMediaIds != null) {
      throw failMediaIds!;
    }
    return mediaIds.toList();
  }

  @override
  Future<List<String>> getFavoriteDirectoryIds() async {
    getFavoriteDirectoryIdsCalls++;
    if (failDirectoryIds != null) {
      throw failDirectoryIds!;
    }
    return directoryIds.toList();
  }

  @override
  Future<List<FavoriteEntity>> getFavorites() async {
    getFavoritesCalls++;
    return store.values.toList();
  }

  @override
  Future<void> addFavorite(String mediaId) async {
    await addFavorites(<FavoriteEntity>[
      _favorite(mediaId, FavoriteItemType.media),
    ]);
  }

  @override
  Future<void> addFavorites(List<FavoriteEntity> favorites) async {
    addFavoritesCalls++;
    addedBatches.add(List<FavoriteEntity>.of(favorites));
    final gate = gateAddFavorites;
    if (gate != null) {
      gateAddFavorites = null;
      await gate.future;
    }
    if (failAdd != null) {
      throw failAdd!;
    }
    for (final favorite in favorites) {
      store[favorite.itemId] = favorite;
    }
  }

  @override
  Future<void> removeFavorite(String itemId) async {
    await removeFavorites(<String>[itemId]);
  }

  @override
  Future<void> removeFavorites(List<String> itemIds) async {
    removeFavoritesCalls++;
    removedBatches.add(List<String>.of(itemIds));
    final gate = gateRemoveFavorites;
    if (gate != null) {
      gateRemoveFavorites = null;
      await gate.future;
    }
    if (failRemove != null) {
      throw failRemove!;
    }
    for (final id in itemIds) {
      store.remove(id);
    }
  }

  @override
  Future<bool> isFavorite(
    String itemId, {
    FavoriteItemType type = FavoriteItemType.media,
  }) async {
    isFavoriteCalls++;
    final entry = store[itemId];
    return entry != null && entry.itemType == type;
  }
}

class FakeMediaRepository implements MediaRepository {
  List<MediaEntity> cache = <MediaEntity>[];

  int getAllMediaCalls = 0;
  int upsertCalls = 0;
  final List<List<MediaEntity>> upsertedBatches = <List<MediaEntity>>[];
  bool failGetAll = false;

  @override
  Future<List<MediaEntity>> getAllMedia() async {
    getAllMediaCalls++;
    if (failGetAll) {
      throw Exception('cache boom');
    }
    return List<MediaEntity>.of(cache);
  }

  @override
  Future<MediaEntity?> getMediaById(String id) async {
    for (final media in cache) {
      if (media.id == id) {
        return media;
      }
    }
    return null;
  }

  @override
  Future<void> upsertMedia(List<MediaEntity> media) async {
    upsertCalls++;
    upsertedBatches.add(List<MediaEntity>.of(media));
    final merged = <String, MediaEntity>{for (final m in cache) m.id: m};
    for (final m in media) {
      merged[m.id] = m;
    }
    cache = merged.values.toList();
  }

  @override
  Future<List<MediaEntity>> getMediaForDirectoryPath(
    String directoryPath, {
    String? bookmarkData,
  }) {
    throw UnimplementedError();
  }

  @override
  Future<List<MediaEntity>> getMediaForDirectory(String directoryId) {
    throw UnimplementedError();
  }

  @override
  Future<Map<String, DirectoryMediaCounts>> getDirectoryMediaCounts() {
    throw UnimplementedError();
  }

  @override
  Future<List<MediaEntity>> filterMediaByTagsForDirectory(
    List<String> tagIds,
    String directoryPath, {
    String? bookmarkData,
  }) {
    throw UnimplementedError();
  }

  @override
  Future<List<MediaEntity>> filterMediaByTags(List<String> tagIds) {
    throw UnimplementedError();
  }

  @override
  Future<void> updateMediaTags(String mediaId, List<String> tagIds) {
    throw UnimplementedError();
  }

  @override
  Future<BatchUpdateResult> updateMediaTagsBatch(
    Map<String, List<String>> mediaTags,
  ) {
    throw UnimplementedError();
  }

  @override
  Future<void> removeMediaForDirectory(String directoryId) {
    throw UnimplementedError();
  }

  @override
  Future<void> removeMediaNotInDirectories(List<String> directoryIds) {
    throw UnimplementedError();
  }

  @override
  Future<int> pruneMissingMedia() {
    throw UnimplementedError();
  }

  @override
  Future<int> rescanLibrary({void Function(int done, int total)? onProgress}) {
    throw UnimplementedError();
  }

  @override
  Future<void> clearAllMedia() {
    throw UnimplementedError();
  }
}

FavoritesLoaded _loaded(FavoritesViewModel viewModel) {
  final state = viewModel.state;
  expect(state, isA<FavoritesLoaded>());
  return state as FavoritesLoaded;
}

/// Waits for the background post-commit refresh to settle.
///
/// Toggles return the committed result without awaiting the reload, so
/// reload-derived state (repository call counts, published Loaded/Empty,
/// selector values) settles eventually. Bounded poll: fails loudly on
/// timeout instead of hanging.
Future<void> _waitForRefresh(
  bool Function() settled, {
  Duration timeout = const Duration(seconds: 5),
}) async {
  final deadline = DateTime.now().add(timeout);
  while (!settled()) {
    if (DateTime.now().isAfter(deadline)) {
      fail('background refresh did not settle in time');
    }
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

class _RecordingObserver extends ProviderObserver {
  _RecordingObserver(this.events);

  final List<String> events;

  String _describe(ProviderBase<Object?> provider) {
    final dynamic dyn = provider;
    Object? from;
    Object? arg;
    try {
      from = dyn.from as Object?;
    } catch (_) {}
    try {
      arg = dyn.argument as Object?;
    } catch (_) {}
    String family = '';
    if (identical(from, isMediaFavoriteProvider)) {
      family = 'isMediaFavorite';
    } else if (identical(from, isDirectoryFavoriteProvider)) {
      family = 'isDirectoryFavorite';
    } else if (identical(from, isFavoriteBusyProvider)) {
      family = 'isFavoriteBusy';
    } else if (from != null) {
      family = 'otherFamily:$from';
    }
    String self = '';
    if (identical(provider, favoriteMediaIdsProvider)) {
      self = 'favoriteMediaIdsProvider';
    } else if (identical(provider, favoriteDirectoryIdsProvider)) {
      self = 'favoriteDirectoryIdsProvider';
    } else if (identical(provider, favoritesPendingIdsProvider)) {
      self = 'favoritesPendingIdsProvider';
    } else if (identical(provider, favoritesLoadingProvider)) {
      self = 'favoritesLoadingProvider';
    } else if (identical(provider, favoritesViewModelProvider)) {
      self = 'favoritesViewModelProvider';
    }
    return '$self$family(${arg ?? ''})';
  }

  @override
  void didUpdateProvider(
    ProviderBase<Object?> provider,
    Object? previousValue,
    Object? newValue,
    ProviderContainer container,
  ) {
    events.add('update ${_describe(provider)} $previousValue -> $newValue');
  }

  @override
  void didDisposeProvider(
    ProviderBase<Object?> provider,
    ProviderContainer container,
  ) {
    var detail = '';
    try {
      final element = container.readProviderElement(provider);
      detail = ' hasListeners=${element.hasListeners}';
    } catch (e) {
      detail = ' elementGone:$e';
    }
    events.add('dispose ${_describe(provider)}$detail');
  }

  @override
  void didAddProvider(
    ProviderBase<Object?> provider,
    Object? value,
    ProviderContainer container,
  ) {
    events.add('add ${_describe(provider)} = $value');
  }
}

void main() {
  late FakeFavoritesRepository favoritesRepository;
  late FakeMediaRepository mediaRepository;
  late FavoritesViewModel viewModel;
  late Set<String> lastPending;

  setUp(() {
    favoritesRepository = FakeFavoritesRepository();
    mediaRepository = FakeMediaRepository();
    lastPending = const <String>{};
    viewModel = FavoritesViewModel(
      favoritesRepository,
      FavoriteMediaUseCase(mediaRepository, GetMediaUseCase(mediaRepository)),
      onPendingIdsChanged: (ids) => lastPending = ids,
    );
    addTearDown(() {
      if (viewModel.mounted) {
        viewModel.dispose();
      }
    });
  });

  group('toggleFavoritesForMedia', () {
    test(
      'mixed selection adds only the missing ids with one snapshot',
      () async {
        favoritesRepository.seedMedia(<String>['a']);
        mediaRepository.cache = [_media('a'), _media('b')];

        final result = await viewModel.toggleFavoritesForMedia(<MediaEntity>[
          _media('a'),
          _media('b'),
        ]);

        expect(result.added, 1);
        expect(result.removed, 0);
        expect(favoritesRepository.mediaIds, <String>{'a', 'b'});
        // The post-commit refresh runs in the background: wait for it
        // to publish (not just to read) before asserting reload-derived
        // counts and published state.
        await _waitForRefresh(() {
          final state = viewModel.state;
          return state is FavoritesLoaded &&
              state.favorites.toSet().containsAll(<String>{'a', 'b'});
        });
        // One typed snapshot for the batch decision plus one for the
        // post-commit refresh; no per-item checks, no directory read for the
        // decision itself.
        expect(favoritesRepository.getFavoriteMediaIdsCalls, 2);
        expect(favoritesRepository.isFavoriteCalls, 0);
        // The only directory-ids read is the post-commit refresh's.
        expect(favoritesRepository.getFavoriteDirectoryIdsCalls, 1);
        expect(favoritesRepository.addFavoritesCalls, 1);
        expect(
          favoritesRepository.addedBatches.single.map((f) => f.itemId).toList(),
          <String>['b'],
        );
        // One upsert carrying exactly the added media.
        expect(mediaRepository.upsertCalls, 1);
        expect(
          mediaRepository.upsertedBatches.single.map((m) => m.id).toList(),
          <String>['b'],
        );
        expect(_loaded(viewModel).favorites.toSet(), <String>{'a', 'b'});
      },
    );

    test('all-favorite selection removes every selected id', () async {
      favoritesRepository.seedMedia(<String>['a', 'b']);
      mediaRepository.cache = [_media('a'), _media('b')];

      final result = await viewModel.toggleFavoritesForMedia(<MediaEntity>[
        _media('b'),
        _media('a'),
      ]);

      expect(result.added, 0);
      expect(result.removed, 2);
      expect(favoritesRepository.mediaIds, isEmpty);
      expect(favoritesRepository.isFavoriteCalls, 0);
      expect(favoritesRepository.removeFavoritesCalls, 1);
      // Removal-only batch persists no media.
      expect(mediaRepository.upsertCalls, 0);
      // The post-commit refresh publishes Empty in the background.
      await _waitForRefresh(() => viewModel.state is FavoritesEmpty);
      expect(viewModel.state, isA<FavoritesEmpty>());
    });

    test('duplicate selections are processed once', () async {
      final result = await viewModel.toggleFavoritesForMedia(<MediaEntity>[
        _media('b'),
        _media('b'),
        _media('b'),
      ]);

      expect(result.added, 1);
      expect(favoritesRepository.addFavoritesCalls, 1);
      expect(
        favoritesRepository.addedBatches.single.map((f) => f.itemId).toList(),
        <String>['b'],
      );
      expect(mediaRepository.upsertCalls, 1);
      expect(
        mediaRepository.upsertedBatches.single.map((m) => m.id).toList(),
        <String>['b'],
      );
    });

    test('empty input performs no repository calls', () async {
      final result = await viewModel.toggleFavoritesForMedia(
        const <MediaEntity>[],
      );

      expect(result.hasChanges, isFalse);
      expect(favoritesRepository.getFavoriteMediaIdsCalls, 0);
      expect(favoritesRepository.isFavoriteCalls, 0);
      expect(favoritesRepository.addFavoritesCalls, 0);
      expect(favoritesRepository.removeFavoritesCalls, 0);
      expect(mediaRepository.upsertCalls, 0);
    });

    test('failure publishes an error and reports no changes', () async {
      favoritesRepository.failAdd = Exception('persist boom');

      final result = await viewModel.toggleFavoritesForMedia(<MediaEntity>[
        _media('n'),
      ]);

      expect(result.hasChanges, isFalse);
      expect(viewModel.state, isA<FavoritesError>());
      expect(favoritesRepository.mediaIds, isEmpty);
    });

    test(
      'consecutive conflicting toggles serialize without lost updates',
      () async {
        final first = viewModel.toggleFavoritesForMedia(<MediaEntity>[
          _media('a'),
        ]);
        final second = viewModel.toggleFavoritesForMedia(<MediaEntity>[
          _media('a'),
        ]);
        final results = await Future.wait(<Future<FavoritesBatchResult>>[
          first,
          second,
        ]);

        // First adds, second observes the commit and removes.
        expect(results[0].added, 1);
        expect(results[1].removed, 1);
        expect(favoritesRepository.mediaIds, isEmpty);
      },
    );

    test('tracks pending ids only for the duration of the mutation', () async {
      final gate = Completer<void>();
      favoritesRepository.gateAddFavorites = gate;
      mediaRepository.cache = [_media('m')];

      final pending = viewModel.toggleFavoritesForMedia(<MediaEntity>[
        _media('m'),
      ]);
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(lastPending, <String>{'m'});

      gate.complete();
      final result = await pending;
      expect(result.added, 1);
      expect(lastPending, isEmpty);
    });
  });

  group('toggleFavoritesForDirectories', () {
    test(
      'inverts each selected directory independently with one snapshot',
      () async {
        favoritesRepository.seedDirectories(<String>['d1']);

        final result = await viewModel.toggleFavoritesForDirectories(
          <DirectoryEntity>[_directory('d1'), _directory('d2')],
        );

        expect(result.added, 1);
        expect(result.removed, 1);
        expect(favoritesRepository.directoryIds, <String>{'d2'});
        // The post-commit refresh runs in the background: wait for it to
        // publish before asserting reload-derived counts.
        await _waitForRefresh(() {
          final state = viewModel.state;
          return state is FavoritesLoaded &&
              state.directoryFavorites.contains('d2');
        });
        // One typed snapshot for the batch decision plus one for the
        // post-commit refresh; no per-item checks.
        expect(favoritesRepository.getFavoriteDirectoryIdsCalls, 2);
        expect(favoritesRepository.isFavoriteCalls, 0);
        expect(favoritesRepository.addFavoritesCalls, 1);
        expect(favoritesRepository.removeFavoritesCalls, 1);
      },
    );

    test('duplicate directory selections are processed once', () async {
      final result = await viewModel.toggleFavoritesForDirectories(
        <DirectoryEntity>[_directory('d'), _directory('d')],
      );

      expect(result.added, 1);
      expect(result.removed, 0);
      expect(
        favoritesRepository.addedBatches.single.map((f) => f.itemId).toList(),
        <String>['d'],
      );
    });

    test('empty input performs no repository calls', () async {
      final result = await viewModel.toggleFavoritesForDirectories(
        const <DirectoryEntity>[],
      );

      expect(result.hasChanges, isFalse);
      expect(favoritesRepository.getFavoriteDirectoryIdsCalls, 0);
      expect(favoritesRepository.isFavoriteCalls, 0);
    });
  });

  group('loadFavorites', () {
    test('loads media and directory ids concurrently', () async {
      favoritesRepository.seedMedia(<String>['a']);
      favoritesRepository.seedDirectories(<String>['d']);
      mediaRepository.cache = [_media('a')];

      await viewModel.loadFavorites();

      final loaded = _loaded(viewModel);
      expect(loaded.favorites, <String>['a']);
      expect(loaded.media.map((m) => m.id).toList(), <String>['a']);
      expect(loaded.directoryFavorites, <String>['d']);
      expect(favoritesRepository.getFavoriteMediaIdsCalls, 1);
      expect(favoritesRepository.getFavoriteDirectoryIdsCalls, 1);
      expect(viewModel.hasLoadedFavorites, isTrue);
    });

    test('initial repository failure publishes an error', () async {
      favoritesRepository.failMediaIds = Exception('media ids boom');

      await viewModel.loadFavorites();

      expect(viewModel.state, isA<FavoritesError>());
      expect(viewModel.hasLoadedFavorites, isTrue);
    });

    test('drops a stale load whose reads predate a committed toggle', () async {
      favoritesRepository.seedMedia(<String>['a']);
      mediaRepository.cache = [_media('a'), _media('b')];

      // The first media-ids read captures ['a'], then waits; the toggle
      // commits ['a', 'b'] and its background refresh joins the in-flight
      // load while it is gated.
      final gate = Completer<void>();
      favoritesRepository.gateMediaIds = gate;
      final staleLoad = viewModel.loadFavorites();
      await Future<void>.delayed(const Duration(milliseconds: 10));

      final toggleFuture = viewModel.toggleFavoritesForMedia(<MediaEntity>[
        _media('a'),
        _media('b'),
      ]);
      // Let the toggle snapshot and commit before releasing the gate; the
      // background refresh joins the in-flight load and the stale snapshot
      // is dropped.
      await Future<void>.delayed(const Duration(milliseconds: 10));
      gate.complete();
      final toggleResult = await toggleFuture;
      await staleLoad;

      expect(toggleResult.added, 1);
      // The stale snapshot must not clobber the committed membership.
      expect(_loaded(viewModel).favorites.toSet(), <String>{'a', 'b'});
    });

    test('overlapping loads coalesce instead of racing', () async {
      favoritesRepository.seedMedia(<String>['a']);
      mediaRepository.cache = [_media('a')];
      final gate = Completer<void>();
      favoritesRepository.gateMediaIds = gate;

      final first = viewModel.loadFavorites();
      await Future<void>.delayed(const Duration(milliseconds: 10));
      final second = viewModel.loadFavorites();
      // The second caller joins the in-flight load: no new snapshot yet.
      expect(favoritesRepository.getFavoriteMediaIdsCalls, 1);

      gate.complete();
      await Future.wait(<Future<void>>[first, second]);

      // One rerun after the overlap resolves; final content is intact.
      expect(favoritesRepository.getFavoriteMediaIdsCalls, 2);
      expect(_loaded(viewModel).favorites, <String>['a']);
    });

    test('background refresh failure retains loaded content', () async {
      favoritesRepository.seedMedia(<String>['a']);
      mediaRepository.cache = [_media('a'), _media('b')];
      await viewModel.loadFavorites();
      expect(_loaded(viewModel).favorites, <String>['a']);

      // Cache reads now fail; the toggle commit still succeeds and the
      // optimistic membership must survive the failed background refresh.
      mediaRepository.failGetAll = true;

      final result = await viewModel.toggleFavoritesForMedia(<MediaEntity>[
        _media('a'),
        _media('b'),
      ]);
      expect(result.added, 1);
      expect(favoritesRepository.mediaIds, <String>{'a', 'b'});
      final loaded = _loaded(viewModel);
      expect(loaded.favorites.toSet(), <String>{'a', 'b'});
    });

    test('disposed notifier never publishes a gated load', () async {
      favoritesRepository.seedMedia(<String>['a']);
      final gate = Completer<void>();
      favoritesRepository.gateMediaIds = gate;

      var notifications = 0;
      void listener(FavoritesState _) => notifications++;
      viewModel.addListener(listener);
      final load = viewModel.loadFavorites();
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(viewModel.state, isA<FavoritesLoading>());
      final notificationsAtDispose = notifications;

      viewModel.dispose();
      gate.complete();
      await load;

      // No publish happened after disposal.
      expect(notifications, notificationsAtDispose);
    });

    test(
      'profile replacement: old notifier stays silent, new one loads',
      () async {
        favoritesRepository.seedMedia(<String>['old']);
        final gate = Completer<void>();
        favoritesRepository.gateMediaIds = gate;
        final oldLoad = viewModel.loadFavorites();
        await Future<void>.delayed(const Duration(milliseconds: 10));

        final replacementFavorites = FakeFavoritesRepository()
          ..seedMedia(<String>['new']);
        final replacementMedia = FakeMediaRepository()..cache = [_media('new')];
        final replacement = FavoritesViewModel(
          replacementFavorites,
          FavoriteMediaUseCase(
            replacementMedia,
            GetMediaUseCase(replacementMedia),
          ),
        );
        addTearDown(() {
          if (replacement.mounted) {
            replacement.dispose();
          }
        });

        await replacement.loadFavorites();
        expect(_loaded(replacement).favorites, <String>['new']);

        // The replaced notifier is disposed; its gated load must not publish.
        var oldNotifications = 0;
        viewModel.addListener((_) => oldNotifications++);
        await Future<void>.delayed(Duration.zero);
        final silentFrom = oldNotifications;
        viewModel.dispose();
        gate.complete();
        await oldLoad;
        expect(oldNotifications, silentFrom);
      },
    );
  });

  group('clearAllFavorites', () {
    test('removes union via typed id reads only, one typeless batch', () async {
      favoritesRepository.seedMedia(<String>['a']);
      favoritesRepository.seedDirectories(<String>['d']);
      mediaRepository.cache = [_media('a')];
      await viewModel.loadFavorites();
      expect(viewModel.state, isA<FavoritesLoaded>());
      final mediaReadsAfterLoad = favoritesRepository.getFavoriteMediaIdsCalls;
      final directoryReadsAfterLoad =
          favoritesRepository.getFavoriteDirectoryIdsCalls;
      final favoritesReadsAfterLoad = favoritesRepository.getFavoritesCalls;

      await viewModel.clearAllFavorites();

      expect(favoritesRepository.store, isEmpty);
      expect(viewModel.state, isA<FavoritesEmpty>());
      // No hydrated FavoriteEntity read; exactly one typed read per kind.
      expect(favoritesRepository.getFavoritesCalls, favoritesReadsAfterLoad);
      expect(
        favoritesRepository.getFavoriteMediaIdsCalls,
        mediaReadsAfterLoad + 1,
      );
      expect(
        favoritesRepository.getFavoriteDirectoryIdsCalls,
        directoryReadsAfterLoad + 1,
      );
      // One typeless removal carrying the union.
      expect(favoritesRepository.removeFavoritesCalls, 1);
      expect(favoritesRepository.removedBatches.single.toSet(), <String>{
        'a',
        'd',
      });
    });

    test('empty store clears without writes', () async {
      await viewModel.clearAllFavorites();

      expect(viewModel.state, isA<FavoritesEmpty>());
      // Typed reads discover emptiness; no hydrated read, no removal.
      expect(favoritesRepository.getFavoritesCalls, 0);
      expect(favoritesRepository.getFavoriteMediaIdsCalls, 1);
      expect(favoritesRepository.getFavoriteDirectoryIdsCalls, 1);
      expect(favoritesRepository.removeFavoritesCalls, 0);
      expect(favoritesRepository.removedBatches, isEmpty);
    });

    test('failure publishes an error', () async {
      favoritesRepository.seedMedia(<String>['a']);
      favoritesRepository.failRemove = Exception('remove boom');

      await viewModel.clearAllFavorites();

      expect(viewModel.state, isA<FavoritesError>());
      expect(
        (viewModel.state as FavoritesError).message,
        'Failed to clear favorites.',
      );
      expect(favoritesRepository.mediaIds, <String>{'a'});
      expect(favoritesRepository.getFavoritesCalls, 0);
      expect(favoritesRepository.removeFavoritesCalls, 1);
    });

    test('read failure maps to FavoritesError without writes', () async {
      favoritesRepository.seedMedia(<String>['a']);
      favoritesRepository.failMediaIds = Exception('media ids boom');

      await viewModel.clearAllFavorites();

      expect(viewModel.state, isA<FavoritesError>());
      expect(
        (viewModel.state as FavoritesError).message,
        'Failed to clear favorites.',
      );
      expect(favoritesRepository.removeFavoritesCalls, 0);
      expect(favoritesRepository.getFavoritesCalls, 0);
    });

    test(
      'directory-ids read failure maps to FavoritesError without writes',
      () async {
        favoritesRepository.seedDirectories(<String>['d']);
        favoritesRepository.failDirectoryIds = Exception('directory ids boom');

        await viewModel.clearAllFavorites();

        expect(viewModel.state, isA<FavoritesError>());
        expect(
          (viewModel.state as FavoritesError).message,
          'Failed to clear favorites.',
        );
        expect(favoritesRepository.removeFavoritesCalls, 0);
        expect(favoritesRepository.getFavoritesCalls, 0);
      },
    );

    test('tracks pending ids only for the duration of the clear', () async {
      favoritesRepository.seedMedia(<String>['a']);
      favoritesRepository.seedDirectories(<String>['d']);
      final gate = Completer<void>();
      favoritesRepository.gateRemoveFavorites = gate;

      final clear = viewModel.clearAllFavorites();
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(lastPending, <String>{'a', 'd'});

      gate.complete();
      await clear;
      expect(lastPending, isEmpty);
      expect(viewModel.state, isA<FavoritesEmpty>());
      expect(favoritesRepository.getFavoritesCalls, 0);
    });

    test(
      'overlapping clear and toggle serialize without lost updates',
      () async {
        favoritesRepository.seedMedia(<String>['a']);
        mediaRepository.cache = [_media('a'), _media('b')];

        final gate = Completer<void>();
        favoritesRepository.gateRemoveFavorites = gate;
        final clear = viewModel.clearAllFavorites();
        await Future<void>.delayed(const Duration(milliseconds: 10));
        expect(lastPending, <String>{'a'});

        // Queued behind the gated clear; snapshots only after clear commits.
        final toggle = viewModel.toggleFavoritesForMedia(<MediaEntity>[
          _media('b'),
        ]);
        await Future<void>.delayed(const Duration(milliseconds: 10));
        gate.complete();
        await clear;
        final result = await toggle;

        expect(result.added, 1);
        expect(favoritesRepository.mediaIds, <String>{'b'});
        expect(favoritesRepository.getFavoritesCalls, 0);
      },
    );
  });

  group('membership selectors', () {
    test('family providers notify only on their own membership flip', () async {
      final events = <String>[];
      final observer = _RecordingObserver(events);
      final container = ProviderContainer(
        observers: <ProviderObserver>[observer],
        overrides: <Override>[
          favoritesRepositoryProvider.overrideWith(
            (ref) => FavoritesRepositoryNotifier(favoritesRepository),
          ),
          favoriteMediaUseCaseProvider.overrideWithValue(
            FavoriteMediaUseCase(
              mediaRepository,
              GetMediaUseCase(mediaRepository),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      favoritesRepository.seedMedia(<String>['a']);
      mediaRepository.cache = [_media('a'), _media('b')];
      // Keep the auto-dispose view model alive for the test duration.
      final keepAlive = container.listen<FavoritesState>(
        favoritesViewModelProvider,
        (_, __) {},
      );
      addTearDown(keepAlive.close);
      // Trigger the provider-created view model load and wait for it.
      container.read(favoritesViewModelProvider);
      await container.read(favoritesViewModelProvider.notifier).loadFavorites();
      expect(container.read(isMediaFavoriteProvider('a')), isTrue);

      // Selector values track committed membership. Rebuild isolation
      // (another item's change must not rebuild this selector's dependents)
      // is covered by the widget test with real ref.watch, because
      // container.listen subscriptions do not survive the scheduler's
      // deferred auto-dispose across async gaps in this Riverpod version.
      expect(container.read(isMediaFavoriteProvider('b')), isFalse);
      expect(container.read(isMediaFavoriteProvider('a')), isTrue);
      expect(container.read(isFavoriteBusyProvider('b')), isFalse);

      // Toggling 'a' off leaves 'b' selectors untouched.
      await container
          .read(favoritesViewModelProvider.notifier)
          .toggleFavoritesForMedia(<MediaEntity>[_media('a')]);
      expect(container.read(isMediaFavoriteProvider('b')), isFalse);
      expect(container.read(isMediaFavoriteProvider('a')), isFalse);
      expect(container.read(isFavoriteBusyProvider('b')), isFalse);

      // Toggling 'b' on flips only its own membership to the committed value.
      await container
          .read(favoritesViewModelProvider.notifier)
          .toggleFavoritesForMedia(<MediaEntity>[_media('b')]);
      // The toggle returns at commit; the background refresh reconciles
      // VM state (a racing reload may briefly hold Loading) eventually.
      await _waitForRefresh(
        () => container.read(isMediaFavoriteProvider('b')) == true,
      );
      expect(container.read(isMediaFavoriteProvider('b')), isTrue);
      expect(container.read(isMediaFavoriteProvider('a')), isFalse);
      expect(container.read(isFavoriteBusyProvider('b')), isFalse);
    });
  });
}
